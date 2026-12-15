import 'package:esp32_ble_telemetry/epu/app.dart';
import 'package:esp32_ble_telemetry/epu/estado/estado_eco.dart';
import 'package:esp32_ble_telemetry/epu/juego/estado_juego.dart';
import 'package:esp32_ble_telemetry/epu/juego/fuente_sticks.dart';
import 'package:esp32_ble_telemetry/epu/navegacion/rutas.dart';
import 'package:esp32_ble_telemetry/epu/pantallas/eco_juego.dart';
import 'package:esp32_ble_telemetry/epu/pantallas/eco_niveles.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _JuegoFalso implements JuegoEco {
  int iniciado = 0, detenido = 0;
  @override
  void iniciar() => iniciado++;
  @override
  void detener() => detenido++;
  @override
  List<String>? get pasosJugados => null;
}

void main() {
  late _JuegoFalso juego;
  late EstadoEco estado;
  Finder x() => find.bySemanticsLabel('Salir del nivel');

  setUp(() {
    juego = _JuegoFalso();
    estado = EstadoEco(nivel: 1);
    EpuSticks.crearJuego = (nivel, EstadoJuegoEco e, alTerminar) => juego;
  });
  tearDown(() => EpuSticks.crearJuego = null);

  /// Abre el selector y encima el juego, como en el flujo real.
  Future<void> abrirJuego(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(EpuEcoApp(estado: estado, inicio: Pantalla.elegirNivel));
    await t.pump();
    EpuNavegacion.ir(t.element(find.byType(PantallaEcoNiveles)), Pantalla.juego);
    await t.pump();
    await t.pump();
  }

  void enElSelectorSinGuardarNada() {
    expect(find.byType(PantallaEcoJuego), findsNothing);
    expect(find.byType(PantallaEcoNiveles), findsOneWidget);
    expect(juego.detenido, 1);
    expect(estado.sesiones, isEmpty);
    expect(estado.completado(1), isFalse);
  }

  testWidgets('la X sale en medio del nivel y vuelve al selector', (t) async {
    await abrirJuego(t);
    await t.pump(const Duration(seconds: 6)); // pasan «Quién va en cada lado»
    await t.pump();
    expect(juego.iniciado, 1);
    await t.tap(x());
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    enElSelectorSinGuardarNada();
  });

  testWidgets('la X también sirve durante «Quién va en cada lado»: el juego no arranca', (t) async {
    await abrirJuego(t);
    await t.pump(const Duration(seconds: 2));
    await t.tap(x());
    await t.pump();
    await t.pump(const Duration(seconds: 6));
    expect(juego.iniciado, 0);
    enElSelectorSinGuardarNada();
  });

  testWidgets('«volver» de Android hace lo mismo que la X', (t) async {
    await abrirJuego(t);
    await t.pump(const Duration(seconds: 6));
    await t.binding.handlePopRoute();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    enElSelectorSinGuardarNada();
  });
}
