import 'dart:math' as math;

import '../epu/datos/niveles.dart';
import '../epu/juego/estado_juego.dart';
import 'motor_eco.dart';

/// Jugador de mentira que mueve un stick según el estado del [MotorEco]: sirve
/// para probar con un solo stick (`EPU_UN_STICK`: el robot es el niño) o sin
/// ninguno (`EPU_ROBOTS`: los dos). Juega con las reglas reales, no con la
/// animación del prototipo.
///
/// Si guía, elige 2 s después de empezar el trozo; si sigue, responde 1,2 s
/// después de que le toca (con 0,6 s se sentía que imitaba al instante).
class JugadorRobot {
  JugadorRobot({required this.adulto, this.enfrente = true});

  final bool adulto;

  /// El niño está enfrente: su adelante y su derecha van al revés.
  final bool enfrente;

  static const double seguirMs = 1200, elegirMs = 2000;

  /// Eco: cuánto se queda el guía en el borde antes de volver al centro.
  static const double ecoIdaMs = 700;

  /// Giro: 45° cada 230 ms, como la animación del prototipo.
  static const double gradosPorMs = 45 / 230;

  static const double _vuelco = 30;

  int _paso = -1;
  double _desdePaso = 0;
  Object? _turnoVisto;
  double _desdeTurno = 0;

  /// Vuelco del stick en el marco de quien lo sostiene.
  Vuelco vuelco(MotorEco m, double ahora) {
    if (m.paso != _paso) {
      _paso = m.paso;
      _desdePaso = ahora;
      _turnoVisto = null;
    }
    // Lo que le avisa que ya puede responder (o que su elección quedó tomada).
    final guia = m.guiaAdultoAhora == adulto;
    final giro = m.tipoPaso == TipoPaso.giro;
    final Object? turno = giro ? m.sentido : (guia ? m.elegido : m.objetivo);
    if (turno != _turnoVisto) {
      _turnoVisto = turno;
      _desdeTurno = ahora;
    }

    if (giro) {
      final espera = guia ? ahora - _desdePaso - elegirMs : ahora - _desdeTurno - seguirMs;
      if (espera < 0 || (!guia && turno == null)) return _quieto;
      final s = m.sentido ?? (m.paso.isEven ? 1 : -1);
      return _haciaAngulo(-90 + s * gradosPorMs * espera);
    }

    Borde? b;
    if (guia) {
      final opciones = m.permitidos.toList();
      if (m.elegido == null) {
        if (ahora - _desdePaso >= elegirMs) b = opciones[m.paso % opciones.length];
      } else if (m.tipoPaso != TipoPaso.eco || ahora - _desdeTurno < ecoIdaMs) {
        b = m.elegido;
      }
    } else if (turno != null && ahora - _desdeTurno >= seguirMs) {
      b = m.objetivo;
    }
    return switch (b) {
      Borde.frente => _haciaAngulo(-90),
      Borde.atras => _haciaAngulo(90),
      Borde.derecha => _haciaAngulo(0),
      Borde.izquierda => _haciaAngulo(180),
      null => _quieto,
    };
  }

  static const Vuelco _quieto = (lateral: 0, frontal: 0);

  /// [grados] de la pantalla (0 = derecha, −90 = arriba) → vuelco de este jugador.
  Vuelco _haciaAngulo(double grados) {
    final q = grados * math.pi / 180;
    final s = !adulto && enfrente ? -_vuelco : _vuelco;
    return (lateral: s * math.cos(q), frontal: s * math.sin(q));
  }
}
