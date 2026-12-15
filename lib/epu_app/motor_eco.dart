import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../epu/datos/niveles.dart';
import '../epu/juego/estado_juego.dart';

/// Ajustes del juego real (se afinan en la prueba del sábado).
class AjustesEco {
  const AjustesEco({
    this.umbral = 25,
    this.salida = 18,
    this.cambioLado = 5,
    this.elegirMs = 150,
    this.sostenerMs = 300,
    this.quietosMs = 1400,
    this.graciaMs = 1000,
    this.pausaAciertoMs = 1500,
    this.ninoEnfrente = true,
    this.giroMin = 15,
    this.giroElegirGrados = 180,
    this.giroJuntosGrados = 360,
    this.giroGraciaMs = 1500,
    this.giroPistaMs = 4000,
  });

  /// Grados de vuelco para que cuente como «en un borde». 25° desde el 18-11: con
  /// 20° volver al centro bajando el brazo se pasaba al borde de abajo.
  final double umbral;

  /// Por debajo de estos grados vuelve al centro (margen para que no salte).
  final double salida;

  /// Para pasar de un borde a otro sin volver al centro, el otro eje tiene que
  /// ganarle al actual por estos grados.
  final double cambioLado;

  /// El guía tiene que quedarse este tiempo en un borde para que cuente como
  /// elegido (evita que pasar por un borde lo elija).
  final int elegirMs;

  /// Los dos en su borde a la vez durante este tiempo = acierto.
  final int sostenerMs;

  /// En «quietos» (nivel 2) hay que sostener más: lo que tarda en llenarse la
  /// franja amarilla del prototipo.
  final int quietosMs;

  /// Si el guía sale de su borde, se espera este tiempo antes de volver a
  /// pedirle que elija (un tambaleo no borra la elección).
  final int graciaMs;

  /// Luz verde y luces apagadas tras un acierto, como en el prototipo.
  final int pausaAciertoMs;

  /// Adulto y niño frente a frente con el teléfono al medio: la pantalla se ve
  /// desde el adulto; el adelante y la derecha del niño quedan al revés.
  final bool ninoEnfrente;

  /// Giro: vuelco mínimo para saber hacia dónde apunta el stick. Es menor que
  /// [umbral] porque un círculo hecho con la muñeca se achica en algunos lados.
  final double giroMin;

  /// Giro: cuánto gira el guía para que quede elegido el sentido (media vuelta).
  final double giroElegirGrados;

  /// Giro: cuánto giran los dos a la vez para acertar (una vuelta).
  final double giroJuntosGrados;

  /// Giro: si el guía deja de girar este tiempo, vuelve a elegir.
  final int giroGraciaMs;

  /// Mezcla (nivel 7): si toca girar y el guía no gira en este tiempo, su luz da
  /// vueltas sola como pista (nada más en pantalla dice qué movimiento toca).
  final int giroPistaMs;
}

/// Vuelco a borde con histéresis.
class DetectorBorde {
  DetectorBorde(this.ajustes);
  final AjustesEco ajustes;
  Borde? borde;

  /// [lateral] + = derecha, [frontal] − = adelante (borde superior), en grados.
  Borde? actualizar(double lateral, double frontal) {
    final mag = math.sqrt(lateral * lateral + frontal * frontal);
    final b = borde;
    if (b == null) {
      if (mag >= ajustes.umbral) borde = _dominante(lateral, frontal);
    } else if (mag < ajustes.salida) {
      borde = null;
    } else {
      final lateralManda = b == Borde.izquierda || b == Borde.derecha;
      final otro = lateralManda ? frontal.abs() : lateral.abs();
      final actual = lateralManda ? lateral.abs() : frontal.abs();
      final enOtro = _dominante(lateral, frontal);
      if (otro > actual + ajustes.cambioLado) {
        borde = enOtro;
      } else if (lateralManda) {
        borde = lateral > 0 ? Borde.derecha : Borde.izquierda;
      } else {
        borde = frontal < 0 ? Borde.frente : Borde.atras;
      }
    }
    return borde;
  }

  static Borde _dominante(double lateral, double frontal) => lateral.abs() > frontal.abs()
      ? (lateral > 0 ? Borde.derecha : Borde.izquierda)
      : (frontal < 0 ? Borde.frente : Borde.atras);
}

/// Cuánto ha girado la punta de un stick alrededor del centro.
///
/// Ángulos de la pantalla, como [EstadoJuegoEco.enCirculo]: 0 = derecha,
/// −90 = arriba; girar «+» es hacia donde giran los punteros del reloj.
class DetectorGiro {
  DetectorGiro(this.ajustes);
  final AjustesEco ajustes;

  /// Ventana en la que se mira si está girando, y cuánto tiene que avanzar en ella.
  static const double ventanaMs = 600, minimoEnVentana = 20;

  /// Un salto mayor en una sola lectura es un cruce por el centro, no un giro.
  static const double saltoMax = 90;

  double? angulo;
  double _total = 0;
  final Queue<(double, double)> _historia = Queue();

  /// Devuelve lo que giró desde la lectura anterior, en grados (+ / −).
  double actualizar(double lateral, double frontal, double ahora) {
    var delta = 0.0;
    if (math.sqrt(lateral * lateral + frontal * frontal) < ajustes.giroMin) {
      angulo = null;
    } else {
      final a = math.atan2(frontal, lateral) * 180 / math.pi;
      final antes = angulo;
      if (antes != null) {
        delta = (a - antes + 540) % 360 - 180;
        if (delta.abs() > saltoMax) delta = 0;
      }
      angulo = a;
    }
    _total += delta;
    _historia.add((ahora, _total));
    while (ahora - _historia.first.$1 > ventanaMs) {
      _historia.removeFirst();
    }
    return delta;
  }

  /// ¿Viene girando hacia [sentido] (+1 / −1)?
  bool girando(int sentido) =>
      _historia.isNotEmpty && (_total - _historia.first.$2) * sentido >= minimoEnVentana;
}

/// Vuelco de un stick en el marco de quien lo sostiene (`null` = sin datos).
typedef Vuelco = ({double lateral, double frontal});

enum _Fase {
  eligiendo,

  /// Eco: el guía ya fue a un borde y falta que vuelva al centro.
  volviendo,
  siguiendo,
  acierto,
  melodia,
  terminado,
}

/// El juego Eco con los sticks reales, los 7 niveles. Reemplaza a la
/// `SimulacionEco` de Joaquín y mueve el mismo [EstadoJuegoEco], así que la
/// pantalla no cambia.
///
/// Regla (confirmada el 18-11): **el guía elige libre** cualquiera de los bordes
/// que usa la partitura del nivel; el que sigue va al mismo borde (`S`, `H`, `Q`)
/// o al contrario (`O`). Cada acierto toca el **siguiente** trozo. Sin sonido de
/// error.
///
/// Niveles 5 a 7 (confirmados con Joaquín el 15-12-2026):
/// * Giro (`G`): el guía elige el sentido con media vuelta; el otro se suma y dan
///   una vuelta completa los dos a la vez.
/// * Eco (`E`): el guía va a un borde y vuelve al centro; recién ahí se enciende la
///   franja y el otro repite. Moverse junto con el guía no cuenta.
/// * Mezcla: el tipo de cada trozo es el de la partitura, en orden fijo; en el
///   último (`Q`) guía el niño.
///
/// Dart puro y sin relojes propios: quien lo usa llama a [tick] con la hora en ms.
class MotorEco {
  MotorEco({
    required this.nivel,
    required this.estado,
    required this.tocarTrozo,
    required this.tocarMelodia,
    required this.alTerminar,
    this.ajustes = const AjustesEco(),
  })  : _detAdulto = DetectorBorde(ajustes),
        _detNino = DetectorBorde(ajustes),
        _giroAdulto = DetectorGiro(ajustes),
        _giroNino = DetectorGiro(ajustes),
        pasos = nivel.pasosEco,
        permitidos = {
          for (final p in nivel.pasosEco)
            if (p.tipo != TipoPaso.giro) Borde.desdeLetra(p.direccion)!,
        };

  final NivelEco nivel;
  final EstadoJuegoEco estado;
  final void Function(int indice) tocarTrozo;
  final void Function() tocarMelodia;
  final void Function() alTerminar;
  final AjustesEco ajustes;

  final List<PasoEco> pasos;

  /// Bordes que el guía puede elegir en este nivel.
  final Set<Borde> permitidos;

  final DetectorBorde _detAdulto, _detNino;
  final DetectorGiro _giroAdulto, _giroNino;
  _Fase _fase = _Fase.eligiendo;
  int _paso = 0;
  bool _guiaCentrado = false;
  Borde? _candidato;
  double _candidatoDesde = 0;
  Borde? _elegido;
  Borde? _objetivo;
  double? _guiaFueraDesde;
  double? _juntosDesde;
  double _faseDesde = 0;
  int _destellos = 0;
  bool _iniciado = false;

  // Eco: el que sigue tiene que ir al borde después de que se enciende la franja.
  bool _sigueSalio = false;

  // Giro.
  int? _sentido;
  double _acumulado = 0, _vueltaGuia = 0, _vueltaSigue = 0;
  double _ultimoGiroGuia = 0;

  final List<String> _jugados = [];

  /// Lo que jugaron, en la notación de la partitura (`S:B`: tipo del paso y
  /// borde que eligió el guía). Con esto se dibuja el recuerdo (EPU-18).
  List<String> get pasosJugados => List.unmodifiable(_jugados);

  /// Paso actual (0 = primer trozo). Para pruebas y el registro.
  int get paso => _paso;
  bool get terminado => _fase == _Fase.terminado;
  Borde? get elegido => _elegido;
  Borde? get objetivo => _objetivo;
  Borde? get bordeAdulto => _detAdulto.borde;
  Borde? get bordeNino => _detNino.borde;

  /// Giro: sentido que eligió el guía (+1 como el reloj, −1 al revés).
  int? get sentido => _sentido;

  PasoEco get _actual => pasos[math.min(_paso, pasos.length - 1)];
  bool get _esGiro => _actual.tipo == TipoPaso.giro;

  /// Tipo del trozo actual.
  TipoPaso get tipoPaso => _actual.tipo;

  /// Quién guía el trozo actual (el último de la mezcla lo guía el niño).
  bool get guiaAdultoAhora => _guiaAdulto;
  bool get _guiaAdulto => _actual.tipo == TipoPaso.igualesGuiaNino ? false : nivel.guiaAdulto;
  Guia get _quienGuia => _guiaAdulto ? Guia.adulto : Guia.nino;
  ColorPista get _colorSigue => _guiaAdulto ? ColorPista.nino : ColorPista.adulto;

  /// Avanza el juego. [adulto] y [nino] en el marco de cada persona.
  void tick(double ahora, {Vuelco? adulto, Vuelco? nino}) {
    if (!_iniciado) {
      _iniciado = true;
      estado.reiniciar();
      _faseDesde = ahora;
      _empezarGiro(ahora);
      estado.cambiar(parpadea: _quienGuia);
    }
    final bA = adulto == null ? null : _detAdulto.actualizar(adulto.lateral, adulto.frontal);
    final bN = nino == null
        ? null
        : ajustes.ninoEnfrente
            ? _detNino.actualizar(-nino.lateral, -nino.frontal)
            : _detNino.actualizar(nino.lateral, nino.frontal);
    final gA = adulto == null ? 0.0 : _giroAdulto.actualizar(adulto.lateral, adulto.frontal, ahora);
    final gN = nino == null
        ? 0.0
        : ajustes.ninoEnfrente
            ? _giroNino.actualizar(-nino.lateral, -nino.frontal, ahora)
            : _giroNino.actualizar(nino.lateral, nino.frontal, ahora);
    if (_esGiro && (_fase == _Fase.eligiendo || _fase == _Fase.siguiendo)) {
      _girar(_guiaAdulto ? gA : gN, _guiaAdulto ? gN : gA, ahora);
      return;
    }
    final bGuia = _guiaAdulto ? bA : bN;
    final bSigue = _guiaAdulto ? bN : bA;

    switch (_fase) {
      case _Fase.eligiendo:
        _luces(bA, bN);
        if (bGuia == null) _guiaCentrado = true;
        if (!_guiaCentrado || bGuia == null || !permitidos.contains(bGuia)) {
          _candidato = null;
          return;
        }
        if (_candidato != bGuia) {
          _candidato = bGuia;
          _candidatoDesde = ahora;
        }
        if (ahora - _candidatoDesde >= ajustes.elegirMs) _elegir(bGuia, ahora);
      case _Fase.volviendo:
        _luces(bA, bN);
        _volver(bGuia, ahora);
      case _Fase.siguiendo:
        _luces(bA, bN);
        if (_actual.tipo == TipoPaso.eco) {
          _repetir(bSigue, ahora);
        } else {
          _seguir(bGuia, bSigue, ahora);
        }
      case _Fase.acierto:
        if (ahora - _faseDesde < ajustes.pausaAciertoMs) return;
        _paso++;
        final quedan = _paso < pasos.length;
        estado.cambiar(acierto: false, lucesVisibles: quedan, giro: false);
        if (quedan) {
          _fase = _Fase.eligiendo;
          _guiaCentrado = false; // para el siguiente trozo el guía vuelve al centro
          _candidato = null;
          _elegido = _objetivo = null;
          _empezarGiro(ahora);
          estado.cambiar(parpadea: _quienGuia);
          if (!_esGiro) _luces(bA, bN);
        } else {
          _fase = _Fase.melodia;
          _faseDesde = ahora;
          _destellos = 0;
        }
      case _Fase.melodia:
        _melodia(ahora);
      case _Fase.terminado:
        return;
    }
  }

  void _elegir(Borde b, double ahora) {
    _elegido = b;
    if (_actual.tipo == TipoPaso.eco) {
      // Todavía sin franja: primero el guía vuelve al centro.
      _candidato = null;
      _fase = _Fase.volviendo;
      estado.cambiar(quitarParpadeo: true, pistas: const {}, quitarSostener: true);
      return;
    }
    _objetivo = _actual.tipo == TipoPaso.opuestos ? b.opuesto : b;
    _guiaFueraDesde = null;
    _juntosDesde = null;
    _fase = _Fase.siguiendo;
    estado.cambiar(quitarParpadeo: true, pistas: {_objetivo!: _colorSigue}, quitarSostener: true);
  }

  void _seguir(Borde? bGuia, Borde? bSigue, double ahora) {
    final quietos = pasos[_paso].tipo == TipoPaso.quietos;
    if (bGuia != _elegido) {
      _guiaFueraDesde ??= ahora;
      _juntosDesde = null;
      if (quietos) estado.cambiar(quitarSostener: true, pistas: {_objetivo!: _colorSigue});
      if (ahora - _guiaFueraDesde! >= ajustes.graciaMs) {
        // El guía se fue: vuelve a elegir (puede ser otro borde).
        _fase = _Fase.eligiendo;
        _elegido = _objetivo = null;
        _candidato = null;
        _guiaCentrado = bGuia == null;
        estado.cambiar(pistas: const {}, quitarSostener: true, parpadea: _quienGuia);
      }
      return;
    }
    _guiaFueraDesde = null;
    if (bSigue != _objetivo) {
      if (_juntosDesde != null && quietos) {
        estado.cambiar(quitarSostener: true, pistas: {_objetivo!: _colorSigue});
      }
      _juntosDesde = null;
      return;
    }
    if (_juntosDesde == null) {
      _juntosDesde = ahora;
      if (quietos) estado.cambiar(pistas: const {}, sostener: _objetivo);
    }
    if (ahora - _juntosDesde! >= (quietos ? ajustes.quietosMs : ajustes.sostenerMs)) {
      _acertar(_elegido!.letra, ahora);
    }
  }

  void _acertar(String direccion, double ahora) {
    _fase = _Fase.acierto;
    _faseDesde = ahora;
    _jugados.add('${nivel.pasos[_paso][0]}:$direccion');
    estado.cambiar(
      acierto: true,
      pistas: const {},
      quitarSostener: true,
      lucesVisibles: false,
      quitarParpadeo: true,
      adulto: EstadoJuegoEco.reposoAdulto,
      nino: EstadoJuegoEco.reposoNino,
    );
    tocarTrozo(_paso);
  }

  /// Eco: espera a que el guía vuelva al centro y enciende la franja del otro.
  void _volver(Borde? bGuia, double ahora) {
    if (bGuia == null) {
      _objetivo = _elegido;
      _juntosDesde = null;
      _sigueSalio = false;
      _fase = _Fase.siguiendo;
      estado.cambiar(pistas: {_objetivo!: _colorSigue});
      return;
    }
    // Se arrepintió y fue a otro borde sin pasar por el centro: vale el último.
    if (bGuia == _elegido || !permitidos.contains(bGuia)) {
      _candidato = null;
    } else if (_candidato != bGuia) {
      _candidato = bGuia;
      _candidatoDesde = ahora;
    } else if (ahora - _candidatoDesde >= ajustes.elegirMs) {
      _elegido = bGuia;
      _candidato = null;
    }
  }

  /// Eco: el que sigue repite. Si ya estaba en el borde (se movió junto con el
  /// guía) no cuenta: tiene que salir y volver a ir.
  void _repetir(Borde? bSigue, double ahora) {
    if (bSigue != _objetivo) {
      _sigueSalio = true;
      _juntosDesde = null;
      return;
    }
    if (!_sigueSalio) return;
    _juntosDesde ??= ahora;
    if (ahora - _juntosDesde! >= ajustes.sostenerMs) _acertar(_elegido!.letra, ahora);
  }

  void _empezarGiro(double ahora) {
    _sentido = null;
    _acumulado = _vueltaGuia = _vueltaSigue = 0;
    _ultimoGiroGuia = ahora;
  }

  /// Giro: primero el guía elige el sentido con media vuelta; después cuentan los
  /// grados que avanzan mientras los dos giran hacia ese lado. Si el que sigue
  /// para, la vuelta queda en pausa; si para el guía, vuelve a elegir.
  void _girar(double dGuia, double dSigue, double ahora) {
    final detGuia = _guiaAdulto ? _giroAdulto : _giroNino;
    final detSigue = _guiaAdulto ? _giroNino : _giroAdulto;
    final s = _sentido;
    if (s == null) {
      if (detGuia.girando(1) || detGuia.girando(-1)) _ultimoGiroGuia = ahora;
      _acumulado += dGuia;
      if (ahora - _ultimoGiroGuia > ajustes.giroGraciaMs) _acumulado = 0;
      if (_acumulado.abs() >= ajustes.giroElegirGrados) {
        _sentido = _acumulado > 0 ? 1 : -1;
        _vueltaGuia = _vueltaSigue = 0;
        _ultimoGiroGuia = ahora;
        _fase = _Fase.siguiendo;
        estado.cambiar(quitarParpadeo: true);
      }
    } else {
      final giraGuia = detGuia.girando(s);
      if (giraGuia) _ultimoGiroGuia = ahora;
      if (ahora - _ultimoGiroGuia > ajustes.giroGraciaMs) {
        _empezarGiro(ahora);
        _fase = _Fase.eligiendo;
        estado.cambiar(parpadea: _quienGuia);
      } else if (giraGuia && detSigue.girando(s)) {
        _vueltaGuia = math.max(0, _vueltaGuia + dGuia * s);
        _vueltaSigue = math.max(0, _vueltaSigue + dSigue * s);
        if (math.min(_vueltaGuia, _vueltaSigue) >= ajustes.giroJuntosGrados) {
          _acertar(s > 0 ? '+' : '-', ahora);
          return;
        }
      }
    }
    _lucesGiro(ahora);
  }

  /// En el giro las luces van por el círculo, hacia donde apunta cada stick.
  void _lucesGiro(double ahora) {
    Offset luz(bool adulto) {
      final quieto = ahora - _ultimoGiroGuia - ajustes.giroPistaMs;
      final esMezcla = pasos.any((p) => p.tipo != TipoPaso.giro);
      if (esMezcla && _sentido == null && adulto == _guiaAdulto && quieto >= 0) {
        // Pista: la luz del guía da vueltas sola, en los tramos del prototipo.
        return EstadoJuegoEco.enCirculo(-90.0 + 45 * (quieto ~/ 230), adulto);
      }
      final a = (adulto ? _giroAdulto : _giroNino).angulo;
      // De a 5°: más fino no se nota y repinta de más.
      return a == null ? EstadoJuegoEco.reposo(adulto) : EstadoJuegoEco.enCirculo((a / 5).round() * 5.0, adulto);
    }

    final a = luz(true), n = luz(false);
    if (a != estado.adulto || n != estado.nino || !estado.giro) {
      estado.cambiar(adulto: a, nino: n, giro: true);
    }
  }

  /// Final del prototipo: a los 0,9 s suena la melodía y la luz verde destella
  /// una vez por trozo (cada 2 s, 1,6 s encendida); 0,7 s después, el recuerdo.
  void _melodia(double ahora) {
    final t = ahora - _faseDesde;
    if (t < 900) return;
    if (_destellos == 0) {
      tocarMelodia();
      _destellos = 1;
    }
    final n = pasos.length;
    final enMelodia = t - 900;
    final i = (enMelodia / 2000).floor();
    final encendida = i < n && (enMelodia - i * 2000) < 1600;
    if (estado.acierto != encendida) estado.cambiar(acierto: encendida);
    if (enMelodia >= (n - 1) * 2000 + 1600 + 700) {
      _fase = _Fase.terminado;
      alTerminar();
    }
  }

  void _luces(Borde? bA, Borde? bN) {
    final a = EstadoJuegoEco.enBorde(bA, true), c = EstadoJuegoEco.enBorde(bN, false);
    if (a != estado.adulto || c != estado.nino) estado.cambiar(adulto: a, nino: c);
  }
}
