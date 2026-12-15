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
  int iniciado = 0, detenido = 0, pausado = 0, reanudado = 0;
  @override
  void iniciar() => iniciado++;
  @override
  void detener() => detenido++;
  @override
  void pausar() => pausado++;
  @override
  void reanudar() => reanudado++;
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

  Future<void> tocar(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
  }

  final pregunta = find.text('¿Salir del nivel?');
  final boton = find.byWidgetPredicate((w) => '${w.runtimeType}' == '_BotonSalir');

  testWidgets('la X pregunta con el juego en pausa; «Salir» vuelve al selector', (t) async {
    await abrirJuego(t);
    await t.pump(const Duration(seconds: 6)); // pasan «Quién va en cada lado»
    await t.pump();
    expect(juego.iniciado, 1);
    await tocar(t, x());
    expect(pregunta, findsOneWidget);
    expect(boton, findsNothing); // la X se esconde con la pregunta abierta
    expect(juego.pausado, 1);
    expect(find.byType(PantallaEcoJuego), findsOneWidget);
    await tocar(t, find.text('Salir'));
    enElSelectorSinGuardarNada();
  });

  testWidgets('«Seguir jugando» cierra la pregunta y reanuda', (t) async {
    await abrirJuego(t);
    await t.pump(const Duration(seconds: 6));
    await tocar(t, x());
    await tocar(t, find.text('Seguir jugando'));
    expect(pregunta, findsNothing);
    expect(boton, findsOneWidget);
    expect(juego.reanudado, 1);
    expect(juego.detenido, 0);
  });

  testWidgets('durante «Quién va en cada lado» el juego espera la respuesta para partir', (t) async {
    await abrirJuego(t);
    await t.pump(const Duration(seconds: 2));
    await tocar(t, x());
    await t.pump(const Duration(seconds: 6)); // terminan los lados con la pregunta abierta
    await t.pump();
    expect(juego.iniciado, 0);
    await tocar(t, find.text('Seguir jugando'));
    expect(juego.iniciado, 1);
  });

  testWidgets('salir durante «Quién va en cada lado»: el juego no parte nunca', (t) async {
    await abrirJuego(t);
    await t.pump(const Duration(seconds: 2));
    await tocar(t, x());
    await tocar(t, find.text('Salir'));
    await t.pump(const Duration(seconds: 6));
    expect(juego.iniciado, 0);
    enElSelectorSinGuardarNada();
  });

  testWidgets('«volver» de Android abre la pregunta y, abierta, la cierra', (t) async {
    await abrirJuego(t);
    await t.pump(const Duration(seconds: 6));
    await t.binding.handlePopRoute();
    await t.pump();
    expect(pregunta, findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(pregunta, findsNothing);
    expect(find.byType(PantallaEcoJuego), findsOneWidget);
  });

  testWidgets('la simulación (nivel 7) también queda en pausa y después termina', (t) async {
    EpuSticks.crearJuego = (nivel, EstadoJuegoEco e, alTerminar) => null;
    estado = EstadoEco(nivel: 7);
    await abrirJuego(t);
    await t.pump(const Duration(seconds: 8));
    await tocar(t, x());
    for (var i = 0; i < 120; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(pregunta, findsOneWidget); // no pasó al recuerdo por detrás
    expect(estado.sesiones, isEmpty);
    await tocar(t, find.text('Seguir jugando'));
    for (var i = 0; i < 120; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(estado.sesiones.single.nivel, 7);
    expect(estado.completado(7), isTrue);
  });
}
