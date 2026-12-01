import 'package:esp32_ble_telemetry/balancin/platform/vigia_retraso.dart';
import 'package:flutter_test/flutter_test.dart';

/// Simula [ms] de muestras a 100 Hz que llegan con [retraso] ms de cola,
/// revisando cada 500 ms como el enlace. Devuelve las acciones pedidas.
List<AccionRetraso> correr(VigiaRetraso v, {required double desde, required int ms, required double retraso}) {
  final acciones = <AccionRetraso>[];
  for (var t = 0; t < ms; t += 10) {
    final ahora = desde + t;
    v.muestra(ahora.round() - 1000, ahora + 20 + retraso);
    if (t % 500 == 0) {
      final a = v.revisar(ahora);
      if (a != AccionRetraso.nada) acciones.add(a);
    }
  }
  return acciones;
}

void main() {
  test('sin cola no hace nada', () {
    final v = VigiaRetraso();
    expect(correr(v, desde: 0, ms: 30000, retraso: 0), isEmpty);
    expect(v.retrasoMs, lessThan(5));
  });

  test('un tirón suelto no cuenta', () {
    final v = VigiaRetraso();
    correr(v, desde: 0, ms: 3000, retraso: 0);
    expect(correr(v, desde: 3000, ms: 300, retraso: 400), isEmpty);
    expect(correr(v, desde: 3300, ms: 5000, retraso: 0), isEmpty);
  });

  test('con la cola llena pide conexión rápida y, si no baja, reconecta', () {
    final v = VigiaRetraso();
    correr(v, desde: 0, ms: 3000, retraso: 0);
    final a = correr(v, desde: 3000, ms: 9000, retraso: 400);
    expect(a.first, AccionRetraso.pedirRapida);
    expect(a, contains(AccionRetraso.reconectar));
    expect(a.where((x) => x == AccionRetraso.reconectar), hasLength(1));
  });

  test('si la conexión rápida lo arregla, no reconecta', () {
    final v = VigiaRetraso();
    correr(v, desde: 0, ms: 3000, retraso: 0);
    final a = correr(v, desde: 3000, ms: 2500, retraso: 400);
    expect(a, [AccionRetraso.pedirRapida]);
    expect(correr(v, desde: 5500, ms: 10000, retraso: 0), isEmpty);
  });

  test('no reconecta más de una vez cada 20 s', () {
    final v = VigiaRetraso();
    correr(v, desde: 0, ms: 3000, retraso: 0);
    final a = correr(v, desde: 3000, ms: 15000, retraso: 400);
    expect(a.where((x) => x == AccionRetraso.reconectar), hasLength(1));
  });
}
