import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:wakelock_plus/wakelock_plus.dart';

import '../epu/audio/sonidos.dart';
import '../epu/datos/niveles.dart';
import '../epu/juego/estado_juego.dart';
import '../epu/juego/fuente_sticks.dart';
import 'fuente_sticks_ble.dart';
import 'jugador_robot.dart';
import 'motor_eco.dart';

/// Juego de la pantalla de Joaquín con los sticks reales: lee [FuenteSticks.lecturas],
/// mueve [MotorEco] 50 veces por segundo y toca los sonidos.
class JuegoEcoReal implements JuegoEco {
  JuegoEcoReal({
    required this.fuente,
    required NivelEco nivel,
    required EstadoJuegoEco estado,
    required void Function() alTerminar,
    this.alPerderStick,
    DateTime Function()? reloj,
    this.robots = false,
    AjustesEco ajustes = const AjustesEco(),
  })  : _reloj2 = reloj ?? DateTime.now,
        motor = MotorEco(
          nivel: nivel,
          estado: estado,
          ajustes: ajustes,
          tocarTrozo: (i) => unawaited(EpuSonidos.instancia.tocarTrozo(nivel, i)),
          tocarMelodia: () => unawaited(EpuSonidos.instancia.tocarMelodia(nivel)),
          alTerminar: alTerminar,
        );

  /// Niveles que se muestran con la simulación y no se juegan con los sticks. El 7
  /// (mezcla) quedó así a pedido de Joaquín (15-12-2026): su dificultad se escapa de
  /// lo contemplado. [MotorEco] sabe jugarlo; para activarlo basta sacarlo de aquí.
  static const Set<int> simulados = {7};

  /// Juegan dos [JugadorRobot] en vez de los sticks (`EPU_ROBOTS`).
  final bool robots;

  /// Un stick dejó de mandar datos durante [perdidaTras] (se apagó, se fue de
  /// alcance o se le acabó la batería). Abre «Se perdió un stick».
  final void Function(Stick stick)? alPerderStick;

  /// Sin datos de un stick durante este tiempo = stick perdido. El aviso de
  /// desconexión del Bluetooth puede tardar ~5 s; esto avisa antes y también
  /// cubre un stick conectado que dejó de mandar.
  static const Duration perdidaTras = Duration(seconds: 2);

  /// Hora actual (inyectable en las pruebas).
  final DateTime Function() _reloj2;

  late DateTime _inicio = _reloj2();
  bool _perdido = false;

  final FuenteSticks fuente;
  final MotorEco motor;

  /// Una lectura más vieja que esto se toma como «sin datos» (stick quieto en el centro).
  static const Duration vencimiento = Duration(milliseconds: 500);

  final Map<Stick, (LecturaStick, DateTime)> _ultima = {};
  late final bool _ninoSimulado = fuente is FuenteSticksBle && (fuente as FuenteSticksBle).unStick;
  final Map<Stick, JugadorRobot> _robots = {
    Stick.grande: JugadorRobot(adulto: true),
    Stick.pequeno: JugadorRobot(adulto: false),
  };
  bool _esRobot(Stick s) => robots || (s == Stick.pequeno && _ninoSimulado);
  StreamSubscription<LecturaStick>? _sub;
  Timer? _reloj;
  final Stopwatch _t = Stopwatch();
  int _n = 0;

  @override
  void iniciar() {
    unawaited(WakelockPlus.enable().catchError((_) {}));
    _sub = fuente.lecturas.listen((l) => _ultima[l.stick] = (l, _reloj2()));
    _inicio = _reloj2();
    _t.start();
    _arrancarReloj();
  }

  void _arrancarReloj() => _reloj = Timer.periodic(const Duration(milliseconds: 20), (_) => _tick());

  bool _enPausa = false;

  @override
  void pausar() {
    if (_enPausa || _perdido || _reloj == null) return;
    _enPausa = true;
    _reloj?.cancel();
    _t.stop(); // el tiempo del motor también se detiene
  }

  @override
  void reanudar() {
    if (!_enPausa) return;
    _enPausa = false;
    // La pausa no cuenta como un stick sin datos.
    _ultima.clear();
    _inicio = _reloj2();
    _t.start();
    _arrancarReloj();
  }

  Vuelco? _vuelco(Stick s) {
    if (_esRobot(s)) return _robots[s]!.vuelco(motor, _t.elapsedMilliseconds.toDouble());
    final u = _ultima[s];
    if (u == null || _reloj2().difference(u.$2) > vencimiento) return null;
    return (lateral: u.$1.lateral, frontal: u.$1.frontal);
  }

  void _tick() {
    if (_perdido) return;
    final perdido = _stickPerdido();
    if (perdido != null) {
      _perdido = true;
      _reloj?.cancel();
      unawaited(EpuSonidos.instancia.detener());
      alPerderStick?.call(perdido);
      return;
    }
    motor.tick(_t.elapsedMilliseconds.toDouble(), adulto: _vuelco(Stick.grande), nino: _vuelco(Stick.pequeno));
    _luces();
    if (FuenteSticksBle.registrar && ++_n % 50 == 0) {
      // ignore: avoid_print
      print('[EPU] juego paso ${motor.paso} · elegido ${motor.elegido?.name} · objetivo ${motor.objetivo?.name}'
          ' · sentido ${motor.sentido} · adulto ${motor.bordeAdulto?.name} · niño ${motor.bordeNino?.name}');
    }
    if (motor.terminado) _reloj?.cancel();
  }

  /// Un paso del juego, como el que corre 50 veces por segundo (para pruebas).
  @visibleForTesting
  void pasoParaPruebas() => _tick();

  /// El primer stick real que lleva [perdidaTras] sin datos (o sin ninguno desde
  /// que empezó el juego), o null.
  Stick? _stickPerdido() {
    if (motor.terminado) return null;
    final ahora = _reloj2();
    for (final s in Stick.values) {
      if (_esRobot(s)) continue;
      // Reconexión a propósito por retraso (EPU-29): se espera a que vuelva.
      if (fuente is FuenteSticksBle && (fuente as FuenteSticksBle).reconectandoPorRetraso(s)) {
        _ultima.remove(s);
        _inicio = ahora;
        continue;
      }
      final ultimo = _ultima[s]?.$2 ?? _inicio;
      if (ahora.difference(ultimo) > perdidaTras) return s;
    }
    return null;
  }

  @override
  List<String> get pasosJugados => motor.pasosJugados;

  Guia? _parpadeaba;
  bool _lucesPuestas = false;

  /// EPU-17: la luz del stick que guía parpadea mientras elige, como en la
  /// pantalla; la del otro queda fija.
  void _luces() {
    final p = motor.estado.parpadea;
    if (_lucesPuestas && p == _parpadeaba) return;
    _lucesPuestas = true;
    _parpadeaba = p;
    fuente.luz(Stick.grande, p == Guia.adulto ? LuzStick.parpadeo : LuzStick.fija);
    fuente.luz(Stick.pequeno, p == Guia.nino ? LuzStick.parpadeo : LuzStick.fija);
  }

  @override
  void detener() {
    _reloj?.cancel();
    for (final s in Stick.values) {
      fuente.luz(s, LuzStick.normal);
    }
    unawaited(_sub?.cancel());
    unawaited(WakelockPlus.disable().catchError((_) {}));
    unawaited(EpuSonidos.instancia.detener());
  }
}
