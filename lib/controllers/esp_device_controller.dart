import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:esp32_ble_telemetry/balancin/core/ble/imu_frame_parser.dart';
import 'package:esp32_ble_telemetry/core/ble/ble_constants.dart';
import 'package:esp32_ble_telemetry/core/physics/physics_engine.dart';
import 'package:esp32_ble_telemetry/services/storage_service.dart';

enum EstadoConexion {
  sinVincular,
  buscando,
  conectado,
}

/// Controlador independiente para una placa ESP32 (A o B).
///
/// Gestiona la conexión BLE, reconexión activa resiliente con backoff exponencial,
/// el stream de datos con buffer UTF-8, el motor de física y los buffers de telemetría.
class EspDeviceController extends ChangeNotifier {
  final String etiqueta; // "A" o "B"
  final Color color; // Turquesa para A, Naranja para B
  final String nombreEsperado;

  EstadoConexion _estado = EstadoConexion.sinVincular;
  EstadoConexion get estado => _estado;
  bool get conectado => _estado == EstadoConexion.conectado;

  BluetoothDevice? _dispositivo;
  BluetoothDevice? get dispositivo => _dispositivo;

  final PhysicsEngine fisica = PhysicsEngine();

  // Posición visual suavizada para renderizado a 60 FPS
  double visualX = 0.0;
  double visualY = 0.0;
  static const double suavizadoVisual = 0.18;

  int ultimoRawX = 0;
  int ultimoRawY = 0;
  String ultimaLineaRaw = '';

  // Buffers circulares para osciloscopio (180 muestras de histórico)
  static const int maxMuestras = 180;
  final List<double> bufferVelocidad = List.filled(maxMuestras, 0.0, growable: true);
  final List<double> bufferAceleracion = List.filled(maxMuestras, 0.0, growable: true);
  final List<double> bufferEnergia = List.filled(maxMuestras, 0.0, growable: true);

  bool _desconexionManual = false;
  bool _enBucleReconexion = false;
  String? _macGuardada;
  String? get macGuardada => _macGuardada;

  StreamSubscription<BluetoothConnectionState>? _subConexion;
  StreamSubscription<List<int>>? _subNotificaciones;
  String _bufferStream = '';

  // Callback opcional para escribir líneas en la consola telemétrica
  void Function(String mensaje)? onLog;

  /// Balancín (protocolo v2): se llama con cada muestra IMU válida recibida.
  /// Se invoca desde el stream BLE, fuera del ciclo de repintado.
  void Function(ImuSample muestra)? onImuSample;

  /// Muestras v2 válidas recibidas desde la última conexión.
  int muestrasV2 = 0;

  /// Líneas v2 descartadas (mezcladas o incompletas).
  int lineasV2Invalidas = 0;

  EspDeviceController({
    required this.etiqueta,
    required this.color,
    required this.nombreEsperado,
    this.onLog,
  });

  /// Inicializa cargando la dirección MAC previa e inicia auto-reconexión si existe.
  Future<void> inicializarAutoConexion() async {
    _macGuardada = await StorageService.obtenerMac(etiqueta);
    if (_macGuardada != null && _macGuardada!.isNotEmpty) {
      _log('MAC recordada: $_macGuardada. Conectando automáticamente...');
      _dispositivo = BluetoothDevice.fromId(_macGuardada!);
      await conectarPersistente();
    } else {
      _log('Sin vincular. Toca el indicador para emparejar la placa $etiqueta.');
    }
  }

  /// Vincula un nuevo dispositivo seleccionado y guarda su MAC.
  Future<void> adoptarDispositivo(BluetoothDevice dev) async {
    _dispositivo = dev;
    _macGuardada = dev.remoteId.str;
    await StorageService.guardarMac(etiqueta, _macGuardada!);
    _log('Dispositivo vinculado: ${dev.platformName.isNotEmpty ? dev.platformName : _macGuardada}');
    await conectarPersistente();
  }

  /// Bucle de conexión persistente con retroceso exponencial (2s a 10s).
  Future<bool> conectarPersistente() async {
    if (_enBucleReconexion || _dispositivo == null) return false;
    _enBucleReconexion = true;
    _desconexionManual = false;
    _actualizarEstado(EstadoConexion.buscando);

    double esperaSegundos = 2.0;
    bool primerCiclo = true;

    while (!_desconexionManual) {
      final bool exito = await _intentarConexionGatt();
      if (exito) {
        _enBucleReconexion = false;
        return true;
      }

      if (primerCiclo) {
        _log('ESP $etiqueta no responde aún. Reintentando en segundo plano...');
        primerCiclo = false;
      }

      await Future.delayed(Duration(milliseconds: (esperaSegundos * 1000).toInt()));
      if (_desconexionManual) break;

      esperaSegundos = math.min(esperaSegundos * 1.5, 10.0);
    }

    _enBucleReconexion = false;
    return false;
  }

  static const bool _provocarRetraso = bool.fromEnvironment('EPU_PROVOCAR_RETRASO');
  static final Set<String> _provocadas = {};

  BluetoothCharacteristic? _charRx;

  /// Manda una línea al stick por el RX del UART (p. ej. `LED,parpadeo`, EPU-17).
  /// Devuelve `false` si no está conectado o el stick no la aceptó.
  Future<bool> enviarLinea(String linea) async {
    final rx = _charRx;
    if (rx == null || !conectado) return false;
    try {
      await rx.write(utf8.encode('$linea\n'), withoutResponse: rx.properties.writeWithoutResponse);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Intento atómico de conexión GATT, descubrimiento de servicios NUS y subscripción a TX.
  Future<bool> _intentarConexionGatt() async {
    if (_dispositivo == null || _desconexionManual) return false;

    try {
      // 10 s: con 3,5 s algunos Samsung (A55) no alcanzaban a conectar y quedaba
      // intermitente (20-11-2026). Si el ESP está apagado, el bucle sigue de fondo.
      await _dispositivo!.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 10),
        autoConnect: false,
      );

      // Suscribirse a cambios en el estado de conexión
      await _subConexion?.cancel();
      _subConexion = _dispositivo!.connectionState.listen((connectionState) {
        if (connectionState == BluetoothConnectionState.disconnected) {
          _manejarDesconexionInvoluntaria();
        }
      });

      // Descubrir servicios GATT
      final services = await _dispositivo!.discoverServices();
      BluetoothCharacteristic? charTx;
      _charRx = null;

      for (final service in services) {
        if (service.uuid == BleConstants.serviceUuid) {
          for (final char in service.characteristics) {
            if (char.uuid == BleConstants.txCharUuid) {
              charTx = char;
            } else if (char.uuid == BleConstants.rxCharUuid) {
              _charRx = char;
            }
          }
        }
      }

      if (charTx == null) {
        _log('Error: Servicio NUS o Característica TX no encontrada en ESP $etiqueta.');
        await _dispositivo!.disconnect();
        return false;
      }

      // Habilitar notificaciones en TX
      await charTx.setNotifyValue(true);
      await _subNotificaciones?.cancel();
      _subNotificaciones = charTx.onValueReceived.listen(_procesarChunkBytes);

      _bufferStream = '';
      muestrasV2 = 0;
      lineasV2Invalidas = 0;

      // Balancín: intervalo de conexión BLE mínimo para bajar la latencia gesto → sonido.
      if (Platform.isAndroid) {
        try {
          await _dispositivo!.requestConnectionPriority(
            connectionPriorityRequest: ConnectionPriority.high,
          );
        } catch (_) {}
      }

      // Solo para probar EPU-29 (`--dart-define=EPU_PROVOCAR_RETRASO=true`): la primera
      // conexión de cada stick pide un intervalo lento, para que la cola se llene.
      if (_provocarRetraso && Platform.isAndroid && _provocadas.add(etiqueta)) {
        try {
          await _dispositivo!.requestConnectionPriority(connectionPriorityRequest: ConnectionPriority.lowPower);
          _log('Prueba: conexión lenta pedida para ESP $etiqueta');
        } catch (_) {}
      }

      _actualizarEstado(EstadoConexion.conectado);
      _log('¡Conexión establecida con ESP $etiqueta!');
      return true;
    } catch (_) {
      try {
        await _dispositivo?.disconnect();
      } catch (_) {}
      return false;
    }
  }

  /// Vuelve a pedir el intervalo de conexión corto: el teléfono puede no haberlo
  /// dado al conectar, o quitarlo después (prueba del 05-11-2026: un stick quedó en
  /// un paquete cada 30 ms toda la sesión).
  Future<void> pedirConexionRapida() async {
    if (!Platform.isAndroid || !conectado) return;
    try {
      await _dispositivo?.requestConnectionPriority(connectionPriorityRequest: ConnectionPriority.high);
    } catch (_) {}
  }

  /// Corta y vuelve a conectar, para salir de una conexión lenta.
  Future<void> reconectar() async {
    await desconectar();
    await conectarPersistente();
  }

  void _manejarDesconexionInvoluntaria() {
    _actualizarEstado(EstadoConexion.buscando);
    if (_desconexionManual) return;
    _log('Conexión perdida con ESP $etiqueta. Reconectando automáticamente...');
    conectarPersistente();
  }

  /// Desconexión manual iniciada por el usuario al tocar el chip.
  Future<void> desconectar() async {
    _desconexionManual = true;
    _enBucleReconexion = false;
    await _subNotificaciones?.cancel();
    _subNotificaciones = null;
    await _subConexion?.cancel();
    _subConexion = null;

    try {
      await _dispositivo?.disconnect();
    } catch (_) {}

    _actualizarEstado(
      _macGuardada != null ? EstadoConexion.sinVincular : EstadoConexion.sinVincular,
    );
    _log('Desconectado de ESP $etiqueta manualmente.');
  }

  /// Se llama cuando un stick conectado aquí dice que su rol es otro ([rol]): este
  /// controlador lo suelta y olvida su MAC; quien escuche puede tomarlo para su rol.
  void Function(BluetoothDevice dispositivo, String rol)? onRolEquivocado;
  bool _soltando = false;

  Future<void> _soltarPorRol(String rol) async {
    _soltando = true;
    final dev = _dispositivo;
    _log('ESP $etiqueta: el stick conectado es del rol $rol. Se suelta y se olvida su MAC.');
    try {
      await desconectar();
      await StorageService.borrarMac(etiqueta);
      _macGuardada = null;
      _dispositivo = null;
      _actualizarEstado(EstadoConexion.sinVincular);
      if (dev != null) onRolEquivocado?.call(dev, rol);
    } finally {
      _soltando = false;
    }
  }

  /// Procesa fragmentos de bytes BLE recibidos por notificación UART.
  void _procesarChunkBytes(List<int> bytes) {
    if (bytes.isEmpty) return;

    final String texto = utf8.decode(bytes, allowMalformed: true);
    _bufferStream += texto;

    if (_bufferStream.length > 2048) {
      _bufferStream = _bufferStream.substring(_bufferStream.length - 256);
    }

    int salto;
    while ((salto = _bufferStream.indexOf('\n')) != -1) {
      final String linea = _bufferStream.substring(0, salto).trim();
      _bufferStream = _bufferStream.substring(salto + 1);

      if (linea.isEmpty) continue;

      // El stick dice su rol (firmware Epu desde el 02-12-2026): `rol,A` o `rol,B`.
      // La MAC guardada no basta: si una placa cambia de rol (se rearmó el stick), la
      // app la reconectaba en el lugar equivocado sin enterarse.
      if (linea.startsWith('rol,')) {
        final rol = linea.substring(4).trim();
        if (rol.isNotEmpty && rol != etiqueta && !_soltando) unawaited(_soltarPorRol(rol));
        continue;
      }

      // Balancín: protocolo v2 "v2,t_ms,ax,ay,az,gx,gy,gz" (ver docs/PLAN_BALANCIN.md §3).
      if (ImuFrameParser.isV2(linea)) {
        final muestra = ImuFrameParser.parse(linea);
        if (muestra == null) {
          lineasV2Invalidas++;
          continue;
        }
        muestrasV2++;
        ultimaLineaRaw = linea;
        onImuSample?.call(muestra);
        // Diagnóstico: el plano sigue funcionando con v2 (±8 g → escala ±2 g del motor físico).
        ultimoRawX = muestra.ax * 4;
        ultimoRawY = muestra.ay * 4;
        fisica.procesarLectura(ultimoRawX, ultimoRawY);
        // A 100 Hz no se registra cada línea: una por segundo en la consola.
        if (muestrasV2 % 100 == 1) _log('[$etiqueta] $linea');
        continue;
      }

      final partes = linea.split(',');
      if (partes.length >= 2) {
        final int? rx = int.tryParse(partes[0].trim());
        final int? ry = int.tryParse(partes[1].trim());

        if (rx != null && ry != null) {
          ultimoRawX = rx;
          ultimoRawY = ry;
          ultimaLineaRaw = linea;

          // Procesar física en memoria sin disparar setState/repintado
          fisica.procesarLectura(rx, ry);
          _log('[$etiqueta] $linea');
        }
      }
    }
  }

  /// Calibra el centro estático con las lecturas actuales.
  void calibrarCentro() {
    fisica.calibrar(ultimoRawX, ultimoRawY);
    _log('[$etiqueta] Centro recalibrado y tara aplicada.');
  }

  /// Restablece velocidad y posición a (0, 0).
  void reiniciarPosicion() {
    fisica.resetPosicion();
    visualX = 0.0;
    visualY = 0.0;
    _log('[$etiqueta] Posición reiniciada a (0, 0).');
  }

  /// Avanza la interpolación visual suave (invocado por el Ticker vsync a 60 FPS).
  void tickInterpolacion() {
    visualX += (fisica.posX - visualX) * suavizadoVisual;
    visualY += (fisica.posY - visualY) * suavizadoVisual;

    if ((fisica.posX - visualX).abs() < 0.05) visualX = fisica.posX;
    if ((fisica.posY - visualY).abs() < 0.05) visualY = fisica.posY;

    // Calcular métricas actuales
    final double velTotal = math.sqrt(fisica.velX * fisica.velX + fisica.velY * fisica.velY);
    final double accMag = math.sqrt(fisica.accX * fisica.accX + fisica.accY * fisica.accY);
    final double energia = velTotal * velTotal * 2.0;

    // Agregar al buffer del osciloscopio
    bufferVelocidad.removeAt(0);
    bufferVelocidad.add(velTotal);

    bufferAceleracion.removeAt(0);
    bufferAceleracion.add(accMag);

    bufferEnergia.removeAt(0);
    bufferEnergia.add(energia);
  }

  void _actualizarEstado(EstadoConexion nuevo) {
    if (_estado != nuevo) {
      _estado = nuevo;
      notifyListeners();
    }
  }

  void _log(String mensaje) {
    onLog?.call(mensaje);
  }

  @override
  void dispose() {
    _desconexionManual = true;
    _subNotificaciones?.cancel();
    _subConexion?.cancel();
    _dispositivo?.disconnect();
    super.dispose();
  }
}
