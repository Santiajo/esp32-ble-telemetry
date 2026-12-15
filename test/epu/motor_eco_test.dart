import 'dart:math' as math;

import 'package:esp32_ble_telemetry/epu/datos/niveles.dart';
import 'package:esp32_ble_telemetry/epu/juego/estado_juego.dart';
import 'package:esp32_ble_telemetry/epu_app/jugador_robot.dart';
import 'package:esp32_ble_telemetry/epu_app/motor_eco.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lecturas en el marco de cada persona: lateral + = su derecha, frontal − = su adelante.
const centro = (lateral: 0.0, frontal: 0.0);
const adelante = (lateral: 0.0, frontal: -30.0);
const atras = (lateral: 0.0, frontal: 30.0);
const derecha = (lateral: 30.0, frontal: 0.0);
const izquierda = (lateral: -30.0, frontal: 0.0);

class Juego {
  Juego(int nivel, {AjustesEco ajustes = const AjustesEco()}) {
    motor = MotorEco(
      nivel: NivelEco.de(nivel),
      estado: estado,
      ajustes: ajustes,
      tocarTrozo: trozos.add,
      tocarMelodia: () => melodias++,
      alTerminar: () => terminado = true,
    );
  }

  final estado = EstadoJuegoEco();
  late final MotorEco motor;
  final List<int> trozos = [];
  int melodias = 0;
  bool terminado = false;
  double t = 0;

  /// Avanza [ms] en pasos de 20 ms con las mismas lecturas.
  void durante(int ms, {Vuelco? adulto = centro, Vuelco? nino = centro}) {
    for (var x = 0; x < ms; x += 20) {
      t += 20;
      motor.tick(t, adulto: adulto, nino: nino);
    }
  }

  double _angA = -90, _angN = -90;

  /// Giran [ms] a [gradosPorSegundo]: sentido +1 como el reloj visto en la
  /// pantalla, −1 al revés, null = quieto en el centro.
  void girar(int ms, {int? adulto, int? nino, double gradosPorSegundo = 180}) {
    Vuelco v(double ang, double signo) {
      final q = ang * math.pi / 180;
      return (lateral: signo * 30 * math.cos(q), frontal: signo * 30 * math.sin(q));
    }

    for (var x = 0; x < ms; x += 20) {
      _angA += (adulto ?? 0) * gradosPorSegundo / 50;
      _angN += (nino ?? 0) * gradosPorSegundo / 50;
      durante(20, adulto: adulto == null ? centro : v(_angA, 1), nino: nino == null ? centro : v(_angN, -1));
    }
  }

  /// Un paso completo: el guía va, el que sigue responde, se sostienen y vuelven.
  void paso({required Vuelco adulto, required Vuelco nino, bool guiaAdulto = true, int sostener = 400}) {
    durante(200);
    if (guiaAdulto) {
      durante(300, adulto: adulto);
    } else {
      durante(300, nino: nino);
    }
    durante(sostener, adulto: adulto, nino: nino);
    durante(1600); // luz verde y vuelven al centro
  }
}

void main() {
  group('DetectorBorde', () {
    test('entra a 25°, se queda hasta bajar de 18°', () {
      final d = DetectorBorde(const AjustesEco());
      expect(d.actualizar(0, -22), isNull);
      expect(d.actualizar(0, -25), Borde.frente);
      expect(d.actualizar(0, -19), Borde.frente);
      expect(d.actualizar(0, -17), isNull);
      expect(d.actualizar(28, 3), Borde.derecha);
      expect(d.actualizar(-26, 0), Borde.izquierda);
      expect(d.actualizar(0, 30), Borde.atras);
    });

    test('no salta de borde por un poco del otro eje', () {
      final d = DetectorBorde(const AjustesEco());
      expect(d.actualizar(0, -25), Borde.frente);
      expect(d.actualizar(27, -25), Borde.frente);
      expect(d.actualizar(32, -25), Borde.derecha);
    });
  });

  test('bordes que puede elegir el guía en cada nivel', () {
    Set<Borde> p(int n) => Juego(n).motor.permitidos;
    expect(p(1), {Borde.frente, Borde.atras});
    expect(p(2), Borde.values.toSet());
    expect(p(3), {Borde.izquierda, Borde.derecha});
    expect(p(4), {Borde.frente, Borde.atras});
  });

  group('nivel 1 · Juntos (guía el adulto, frente a frente)', () {
    test('se completa con direcciones libres y toca los trozos en orden', () {
      final j = Juego(1);
      // Mismo borde de la pantalla: para el niño, que está enfrente, es su atrás.
      j.paso(adulto: adelante, nino: atras);
      j.paso(adulto: adelante, nino: atras);
      j.paso(adulto: atras, nino: adelante);
      j.paso(adulto: atras, nino: adelante);
      expect(j.trozos, [0, 1, 2, 3]);
      // El recuerdo se dibuja con lo que eligieron (la partitura dice F, B, B, F).
      expect(j.motor.pasosJugados, ['S:F', 'S:F', 'S:B', 'S:B']);
      // Como el prototipo: 0,9 s + 4 destellos de 2 s (el último de 1,6 s) + 0,7 s = 9,2 s.
      j.durante(9000);
      expect(j.melodias, 1);
      expect(j.terminado, isFalse);
      j.durante(300);
      expect(j.terminado, isTrue);
    });

    test('la franja del que sigue es el borde que eligió el guía', () {
      final j = Juego(1);
      j.durante(200);
      expect(j.estado.parpadea, Guia.adulto);
      j.durante(300, adulto: atras);
      expect(j.motor.elegido, Borde.atras);
      expect(j.estado.pistas, {Borde.atras: ColorPista.nino});
      expect(j.estado.parpadea, isNull);
    });

    test('si el niño va al borde equivocado no suena nada', () {
      final j = Juego(1);
      j.durante(200);
      j.durante(300, adulto: adelante);
      j.durante(2000, adulto: adelante, nino: adelante); // su adelante = borde de abajo
      expect(j.trozos, isEmpty);
      j.durante(400, adulto: adelante, nino: atras);
      expect(j.trozos, [0]);
    });

    test('tocar el borde un instante no alcanza: se sostienen 0,3 s juntos', () {
      final j = Juego(1);
      j.durante(200);
      j.durante(300, adulto: adelante);
      j.durante(200, adulto: adelante, nino: atras);
      j.durante(200, adulto: adelante);
      expect(j.trozos, isEmpty);
      j.durante(320, adulto: adelante, nino: atras);
      expect(j.trozos, [0]);
    });

    test('izquierda o derecha no cuentan como elección en «Juntos»', () {
      final j = Juego(1);
      j.durante(200);
      j.durante(600, adulto: derecha);
      expect(j.motor.elegido, isNull);
      expect(j.estado.parpadea, Guia.adulto);
    });

    test('entre trozos el guía tiene que volver al centro', () {
      final j = Juego(1);
      j.durante(200);
      j.durante(300, adulto: adelante);
      j.durante(400, adulto: adelante, nino: atras);
      expect(j.trozos, [0]);
      j.durante(1600, adulto: adelante, nino: atras); // se quedan en el borde
      j.durante(600, adulto: adelante, nino: atras);
      expect(j.trozos, [0]);
      expect(j.motor.elegido, isNull); // quedarse en el borde no elige el trozo siguiente
      j.paso(adulto: adelante, nino: atras);
      expect(j.trozos, [0, 1]);
    });

    test('un tambaleo del guía no borra la elección; irse más de 1 s sí', () {
      final j = Juego(1);
      j.durante(200);
      j.durante(300, adulto: adelante);
      j.durante(500); // vuelve al centro medio segundo
      expect(j.motor.elegido, Borde.frente);
      j.durante(400, adulto: adelante, nino: atras);
      expect(j.trozos, [0]);

      j.durante(1600);
      j.durante(200);
      j.durante(300, adulto: atras);
      j.durante(1200); // se fue más de 1 s
      expect(j.motor.elegido, isNull);
      expect(j.estado.parpadea, Guia.adulto);
    });
  });

  test('nivel 2 · Quietos (guía el niño): hay que sostener 1,4 s', () {
    final j = Juego(2);
    j.durante(200);
    j.durante(300, nino: izquierda); // izquierda del niño = derecha de la pantalla
    expect(j.motor.elegido, Borde.derecha);
    expect(j.estado.pistas, {Borde.derecha: ColorPista.adulto});
    j.durante(600, adulto: derecha, nino: izquierda);
    expect(j.estado.sostener, Borde.derecha);
    expect(j.trozos, isEmpty);
    j.durante(900, adulto: derecha, nino: izquierda);
    expect(j.trozos, [0]);
  });

  test('nivel 3 · Lados contrarios: el adulto va al borde opuesto al del niño', () {
    final j = Juego(3);
    j.durante(200);
    j.durante(300, nino: derecha); // derecha del niño = izquierda de la pantalla
    expect(j.motor.elegido, Borde.izquierda);
    expect(j.motor.objetivo, Borde.derecha);
    j.durante(400, adulto: derecha, nino: derecha);
    expect(j.trozos, [0]);
    expect(j.motor.pasosJugados.single, matches(RegExp(r'^[A-Z]:L$')));
  });

  test('nivel 4 · Sube y baja: completo, con el niño al revés del adulto', () {
    final j = Juego(4);
    // Borde contrario de la pantalla: el niño, que está enfrente, va a su adelante.
    for (var i = 0; i < 5; i++) {
      final arriba = i.isEven;
      j.paso(adulto: arriba ? adelante : atras, nino: arriba ? adelante : atras);
    }
    expect(j.trozos, [0, 1, 2, 3, 4]);
    j.durante(12000);
    expect(j.terminado, isTrue);
  });

  test('lado a lado (ninoEnfrente: false), «Juntos» es el mismo adelante', () {
    final j = Juego(1, ajustes: const AjustesEco(ninoEnfrente: false));
    j.paso(adulto: adelante, nino: adelante);
    expect(j.trozos, [0]);
  });

  test('las luces van al borde de cada stick y se apagan al acertar', () {
    final j = Juego(1);
    j.durante(200);
    j.durante(300, adulto: adelante);
    expect(j.estado.adulto, EstadoJuegoEco.enBorde(Borde.frente, true));
    j.durante(400, adulto: adelante, nino: atras);
    expect(j.estado.acierto, isTrue);
    expect(j.estado.lucesVisibles, isFalse);
    j.durante(1600);
    expect(j.estado.acierto, isFalse);
    expect(j.estado.lucesVisibles, isTrue);
  });

  group('nivel 5 · Giro (guía el niño)', () {
    test('media vuelta del niño elige el sentido; una vuelta juntos acierta', () {
      final j = Juego(5);
      j.durante(200);
      expect(j.estado.parpadea, Guia.nino);
      j.girar(900, nino: 1); // 162°: todavía no
      expect(j.motor.sentido, isNull);
      j.girar(300, nino: 1);
      expect(j.motor.sentido, 1);
      expect(j.estado.parpadea, isNull);
      // El niño solo puede seguir girando todo lo que quiera: falta el adulto.
      j.girar(3000, nino: 1);
      expect(j.trozos, isEmpty);
      j.girar(1800, nino: 1, adulto: 1); // se suma: 324° juntos como mucho
      expect(j.trozos, isEmpty);
      j.girar(800, nino: 1, adulto: 1);
      expect(j.trozos, [0]);
      expect(j.motor.pasosJugados, ['G:+']);
    });

    test('girar al revés del niño no cuenta', () {
      final j = Juego(5);
      j.girar(1200, nino: -1);
      expect(j.motor.sentido, -1);
      j.girar(5000, nino: -1, adulto: 1);
      expect(j.trozos, isEmpty);
      j.girar(2800, nino: -1, adulto: -1);
      expect(j.trozos, [0]);
      expect(j.motor.pasosJugados, ['G:-']);
    });

    test('si para el que sigue, la vuelta queda en pausa y se retoma', () {
      final j = Juego(5);
      j.girar(1200, nino: 1);
      j.girar(1500, nino: 1, adulto: 1);
      j.girar(3000, nino: 1); // el adulto descansa
      expect(j.trozos, isEmpty);
      expect(j.motor.sentido, 1);
      j.girar(1500, nino: 1, adulto: 1);
      expect(j.trozos, [0]);
    });

    test('si para el guía 1,5 s, vuelve a elegir', () {
      final j = Juego(5);
      j.girar(1200, nino: 1);
      expect(j.motor.sentido, 1);
      j.girar(2500, adulto: 1);
      expect(j.motor.sentido, isNull);
      expect(j.estado.parpadea, Guia.nino);
      j.girar(1200, nino: -1);
      expect(j.motor.sentido, -1);
    });

    test('ir y volver de un borde a otro no es girar', () {
      final j = Juego(5);
      for (var i = 0; i < 10; i++) {
        j.durante(300, nino: adelante);
        j.durante(300, nino: derecha);
      }
      for (var i = 0; i < 10; i++) {
        j.durante(300, nino: adelante);
        j.durante(300, nino: atras);
      }
      expect(j.motor.sentido, isNull);
    });

    test('un círculo lento (8 s por vuelta) y otro rápido (1 s) también sirven', () {
      for (final v in [45.0, 360.0]) {
        final j = Juego(5);
        j.girar((360000 / v).round(), nino: 1, gradosPorSegundo: v);
        j.girar((540000 / v).round(), nino: 1, adulto: 1, gradosPorSegundo: v);
        expect(j.trozos, isNotEmpty, reason: '$v °/s');
      }
    });

    test('las luces van por el círculo, hacia donde apunta cada stick', () {
      final j = Juego(5);
      j.durante(200, adulto: derecha, nino: adelante);
      expect(j.estado.giro, isTrue);
      expect(j.estado.adulto, EstadoJuegoEco.enCirculo(0, true));
      // Adelante del niño, que está enfrente = abajo en la pantalla.
      expect((j.estado.nino - EstadoJuegoEco.enCirculo(90, false)).distance, lessThan(.01));
    });
  });

  group('nivel 6 · Eco por turnos (guía el adulto)', () {
    test('la franja se enciende cuando el adulto volvió al centro, y el niño repite', () {
      final j = Juego(6);
      j.durante(200);
      j.durante(600, adulto: izquierda);
      expect(j.motor.elegido, Borde.izquierda);
      expect(j.estado.pistas, isEmpty);
      expect(j.estado.parpadea, isNull);
      j.durante(200);
      expect(j.estado.pistas, {Borde.izquierda: ColorPista.nino});
      j.durante(400, nino: derecha); // derecha del niño = izquierda de la pantalla
      expect(j.trozos, [0]);
      expect(j.motor.pasosJugados, ['E:L']);
    });

    test('moverse junto con el adulto no cuenta: hay que salir y repetir', () {
      final j = Juego(6);
      j.durante(200);
      j.durante(600, adulto: adelante, nino: atras);
      j.durante(2000, nino: atras); // el adulto volvió y el niño sigue ahí
      expect(j.trozos, isEmpty);
      j.durante(300);
      j.durante(400, nino: atras);
      expect(j.trozos, [0]);
    });

    test('otro borde no suena y puede corregir', () {
      final j = Juego(6);
      j.durante(200);
      j.durante(600, adulto: adelante);
      j.durante(200);
      j.durante(1000, nino: adelante);
      expect(j.trozos, isEmpty);
      j.durante(400, nino: atras);
      expect(j.trozos, [0]);
    });

    test('se puede elegir cualquiera de los 4 bordes', () {
      expect(Juego(6).motor.permitidos, Borde.values.toSet());
    });
  });

  group('nivel 7 · Mezcla', () {
    test('cada trozo con su movimiento; el último lo guía el niño', () {
      final j = Juego(7);
      j.paso(adulto: adelante, nino: atras); // juntos: mismo borde de la pantalla
      expect(j.trozos, [0]);
      j.paso(adulto: derecha, nino: derecha); // contrarios
      expect(j.trozos, [0, 1]);
      expect(j.estado.parpadea, Guia.adulto);
      j.girar(1200, adulto: -1); // giro
      j.girar(2800, adulto: -1, nino: -1);
      expect(j.trozos, [0, 1, 2]);
      j.durante(1600);
      expect(j.estado.giro, isFalse);
      j.paso(adulto: atras, nino: atras); // contrarios
      expect(j.trozos, [0, 1, 2, 3]);
      j.durante(200); // eco
      j.durante(400, adulto: izquierda);
      j.durante(300);
      j.durante(400, nino: derecha);
      expect(j.trozos, [0, 1, 2, 3, 4]);
      j.durante(1600);
      expect(j.estado.parpadea, Guia.nino);
      j.durante(300, nino: adelante);
      expect(j.motor.elegido, Borde.atras);
      expect(j.estado.pistas, {Borde.atras: ColorPista.adulto});
      j.durante(400, nino: adelante, adulto: atras);
      expect(j.trozos, [0, 1, 2, 3, 4, 5]);
      expect(j.motor.pasosJugados, ['S:F', 'O:R', 'G:-', 'O:B', 'E:L', 'Q:B']);
      j.durante(15000);
      expect(j.terminado, isTrue);
    });

    test('si toca girar y el adulto no gira, a los 4 s su luz da vueltas sola', () {
      final j = Juego(7);
      j.paso(adulto: adelante, nino: atras);
      j.paso(adulto: derecha, nino: derecha);
      j.durante(2000, adulto: adelante); // prueba con un borde, como en los otros
      expect(j.estado.adulto, EstadoJuegoEco.enCirculo(-90, true));
      j.durante(2500, adulto: adelante);
      final vistas = <Object>{};
      for (var i = 0; i < 10; i++) {
        j.durante(230, adulto: adelante);
        vistas.add(j.estado.adulto);
      }
      expect(vistas.length, greaterThanOrEqualTo(8));
      expect(j.motor.sentido, isNull);
      // Cuando empieza a girar, la luz vuelve a ser la suya y el giro cuenta.
      j.girar(1300, adulto: 1);
      expect(j.motor.sentido, 1);
    });
  });

  test('dos robots terminan los 7 niveles con las reglas reales', () {
    for (var n = 1; n <= 7; n++) {
      final j = Juego(n);
      final a = JugadorRobot(adulto: true), c = JugadorRobot(adulto: false);
      while (!j.terminado && j.t < 180000) {
        j.durante(20, adulto: a.vuelco(j.motor, j.t), nino: c.vuelco(j.motor, j.t));
      }
      expect(j.terminado, isTrue, reason: 'nivel $n');
      expect(j.trozos, [for (var i = 0; i < NivelEco.de(n).trozos; i++) i], reason: 'nivel $n');
      expect([for (final p in j.motor.pasosJugados) p[0]], [for (final p in NivelEco.de(n).pasos) p[0]]);
    }
  });
}
