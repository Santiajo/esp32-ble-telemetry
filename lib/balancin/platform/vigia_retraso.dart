/// Vigila que las muestras de un stick no lleguen cada vez más tarde (EPU-29).
///
/// Si el teléfono le da a la conexión un ritmo lento, los paquetes se acumulan en
/// la cola del stick: llegan **todos** (el ritmo sigue en ~100 Hz), pero cada vez
/// más tarde, y el atraso dura lo que dura la conexión. Así se veía el «delay»
/// del Samsung S24 Ultra, que se arreglaba a mano reiniciando el Bluetooth.
///
/// Retraso = cuánto más tarde que la muestra más rápida llega cada una
/// (`llegada − t_ms del stick`, menos el mínimo visto en esta conexión), suavizado.
/// Si pasa de [umbralMs] durante [sostenidoMs], pide la conexión rápida; si
/// después de [esperaRapidaMs] sigue alto, reconecta el stick (una conexión
/// nueva parte con la cola vacía).
///
/// Dart puro: quien lo usa le pasa cada muestra con [muestra] y llama a
/// [revisar] cada cierto tiempo con la hora actual.
library;

enum AccionRetraso { nada, pedirRapida, reconectar }

class VigiaRetraso {
  VigiaRetraso({
    this.umbralMs = 150,
    this.sostenidoMs = 1500,
    this.esperaRapidaMs = 4000,
    this.entreReconexionesMs = 20000,
  });

  /// Retraso a partir del cual el punto se ve claramente detrás del gesto.
  final double umbralMs;

  /// Tiempo con el retraso alto antes de actuar (un tirón suelto no cuenta).
  final double sostenidoMs;

  /// Tiempo que se le da a la conexión rápida antes de reconectar.
  final double esperaRapidaMs;

  /// Mínimo entre dos reconexiones del mismo stick.
  final double entreReconexionesMs;

  double? _offMin;
  double _retraso = 0;
  double? _altoDesde;
  double? _rapidaPedida;
  double? _ultimaReconexion;

  /// Retraso estimado (ms) en esta conexión.
  double get retrasoMs => _retraso;

  /// Una muestra con su `t_ms` del stick y la hora de llegada en el teléfono (ms).
  void muestra(int tMs, double llegadaMs) {
    final off = llegadaMs - tMs;
    final min = _offMin;
    // Lo último: el reloj del stick se reinició (o dio la vuelta).
    if (min == null || off < min || off - min > 60000) {
      _offMin = off;
      _retraso = 0;
      return;
    }
    // Suavizado de ~0,5 s a 100 Hz: el retraso de verdad es persistente.
    _retraso += (off - min - _retraso) * 0.02;
  }

  /// Conexión nueva: el retraso se vuelve a medir desde cero (también corrige la
  /// deriva lenta entre el reloj del stick y el del teléfono).
  void nuevaConexion() {
    _offMin = null;
    _retraso = 0;
    _altoDesde = null;
    _rapidaPedida = null;
  }

  /// Qué hacer ahora (llamar cada ~0,5–1 s mientras el stick está conectado).
  AccionRetraso revisar(double ahoraMs) {
    if (_retraso < umbralMs) {
      _altoDesde = null;
      _rapidaPedida = null;
      return AccionRetraso.nada;
    }
    final desde = _altoDesde ??= ahoraMs;
    if (ahoraMs - desde < sostenidoMs) return AccionRetraso.nada;
    final pedida = _rapidaPedida;
    if (pedida == null) {
      _rapidaPedida = ahoraMs;
      return AccionRetraso.pedirRapida;
    }
    if (ahoraMs - pedida < esperaRapidaMs) return AccionRetraso.nada;
    final ultima = _ultimaReconexion;
    if (ultima != null && ahoraMs - ultima < entreReconexionesMs) return AccionRetraso.nada;
    _ultimaReconexion = ahoraMs;
    nuevaConexion();
    return AccionRetraso.reconectar;
  }
}
