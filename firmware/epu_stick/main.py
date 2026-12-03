# Epu · firmware del stick (MicroPython, Seeed XIAO ESP32-C3 + ICM-42688-P)
#
# Igual que firmware/balancin_stick/main.py (ESP32 DevKit + MPU6050), con otra placa y otro sensor:
#   - Lee el ICM-42688-P (acelerómetro ±8 g, giroscopio ±1000 °/s) a 100 Hz.
#   - Manda la misma línea por BLE (Nordic UART Service), así la app no cambia:
#         v2,<t_ms>,<ax>,<ay>,<az>,<gx>,<gy>,<gz>\n
#     Con ±8 g y ±1000 °/s el ICM-42688-P usa la misma escala que el MPU6050
#     (4096 LSB por g y 32,8 LSB por °/s).
#   - Se anuncia como «Epu - adulto» o «Epu - niño» (nombres definitivos de EPU-5).
#   - Sin teléfono conectado, imprime 5 veces por segundo la inclinación en grados
#     (adelante/atrás e izquierda/derecha) y los valores crudos, para la prueba en Thonny.
#   - Con teléfono conectado, imprime un resumen [STATS] cada 2 s.
#   - La app maneja la luz con líneas «LED,<modo>» por el RX del UART (EPU-17):
#     auto (lo de siempre), fija, apagada, parpadeo (cada 0,7 s), saludo (3 destellos).
#     Al conectarse saluda; al desconectarse vuelve a «auto».
#   - Manda «rol,A» o «rol,B» al conectarse y cada 2 s: la app suelta al stick si lo tenía
#     guardado en el otro rol (stick rearmado).
#   - Al arrancar hace un autodiagnóstico de 3 s con el stick quieto ([DIAG]): tiempo de
#     lectura del sensor, ritmo real y ruido en reposo. Sirve para comparar con el MPU6050
#     (docs/PLAN_EPU.md §7) y con tools/trace_stats.py.
#
# El mismo archivo sirve para los dos sticks: cada placa se reconoce por su
# identificador (PLACAS) y el cableado del sensor se detecta solo (SPI_PINES).
# Protocolo: docs/PLAN_BALANCIN.md §3. Plan: docs/PLAN_EPU.md.

import time
import math
import struct
import binascii
import bluetooth
import machine
from machine import I2C, SPI, Pin
from micropython import const

# ---------------- Configuración ----------------
# Ejes del stick. La app espera: stick derecho → gravedad en +Z; punta a la derecha →
# la gravedad se corre a +X; punta adelante → a +Y (docs/PLAN_BALANCIN.md §3, axis_map.dart).
# Cada salida es (signo, eje del sensor 0=X 1=Y 2=Z). Tiene que ser una rotación
# (determinante +1) para que valga igual para el giroscopio.
EJES_DE_CANTO = ((-1, 0), (1, 2), (1, 1))  # X' = −X, Y' = +Z, Z' = +Y (sensor de canto)

# Cada placa por su identificador (= MAC de Bluetooth). Rol 'A' = adulto, 'B' = niño.
PLACAS = {
    # P2: medido en la mano el 18-11-2026: derecho = +Y, derecha = −X, adelante = +Z.
    '146393bdd92c': {'nombre': 'P2', 'rol': 'A', 'ejes': EJES_DE_CANTO},
    # P1: llegó el 18-11-2026, cableado distinto (SCK 6, MISO 7) pero sensor montado igual:
    # medido en la mano el 18-11-2026 con EJES_DE_CANTO: derecho Z' +1,0, adelante Y' +1,05, derecha X' +0,95.
    'ac276e8148fc': {'nombre': 'P1', 'rol': 'B', 'ejes': EJES_DE_CANTO},
    # Sticks finales (30-11 y 01-12-2026): cableado como la P1 (CS 5, SCK 6, MISO 7, MOSI 10).
    # Reemplazan a la P1 y la P2: no usar un final y uno viejo del mismo rol a la vez.
    # 02-12: Simón rearmó los sticks; la placa ac276e834208 pasó a ser la del niño.
    # 'switch': pin del interruptor de encendido (solo los finales lo tienen).
    'ac276e834208': {'nombre': 'Final niño', 'rol': 'B', 'ejes': EJES_DE_CANTO, 'switch': 3},
    'e072a11c9aa8': {'nombre': 'Final adulto', 'rol': 'A', 'ejes': EJES_DE_CANTO, 'switch': 3},
}
ROL_POR_DEFECTO = 'A'            # placa nueva que no está en PLACAS

PLACA_ID = binascii.hexlify(machine.unique_id()).decode()
PLACA = PLACAS.get(PLACA_ID, {'nombre': '¿?', 'rol': ROL_POR_DEFECTO, 'ejes': EJES_DE_CANTO})
STICK_ROLE = PLACA['rol']
DEVICE_NAME = 'Epu - adulto' if STICK_ROLE == 'A' else 'Epu - niño'
AXES = PLACA['ejes']
SWITCH_PIN = PLACA.get('switch')
LINEA_ROL = ('rol,%s\n' % STICK_ROLE).encode()

BUS = 'spi'                      # 'spi' (así están cableados los sticks) o 'i2c'
# SPI · cableados conocidos (CS, SCK, MISO, MOSI); se usa el primero donde responde el sensor.
SPI_PINES = (
    (5, 4, 6, 10),               # P2: CS D3, SCK D2, MISO D4, MOSI D10 (respaldo_p2/main.py)
    (5, 6, 7, 10),               # P1: CS D3, SCK D4, MISO D5, MOSI D10 (respaldo_p1/main.py)
)
SPI_HZ = 1_000_000               # a 8 MHz también funciona, pero solo ahorra 0,1 ms por lectura
# I2C (otra forma de cablear el sensor): SDA = D4 (GPIO6), SCL = D5 (GPIO7)
SDA_PIN = 6
SCL_PIN = 7
LED_PIN = 21                     # D6: LED del stick (igual en P1 y P2)
# Interruptor de encendido (EPU-28, sticks finales): en GPIO3 (D1). Cerrado a tierra =
# encendido; abierto = apagado (medido el 02-12-2026). Apagado, la placa duerme (deep
# sleep, gasta muy poco) y despierta al encenderlo. None si el stick no tiene interruptor.
# SWITCH_PIN se toma de PLACAS (clave 'switch'); las placas viejas no tienen interruptor.
SWITCH_APAGADO_MS = 300          # el interruptor tiene que quedar apagado este tiempo (rebotes)
LED_ACTIVE_LOW = False
CPU_HZ = 80_000_000              # arranque suave: a 80 MHz (no 160) el pico al encender la radio es menor
SELFTEST_MS = 3000               # autodiagnóstico al arrancar; 0 lo salta
RATE_HZ = 100
BATCH_SAMPLES = 3                # muestras por paquete BLE (3 líneas caben con MTU 185)
CONGESTED_MS = 2000              # tiempo con la mitad de las muestras tras una congestión
SLOW_SEND_MS = 50                # enviar un paquete no debería tardar más que esto
STATS_MS = 2000                  # resumen por la consola cada 2 s, con teléfono conectado
DEBUG_PRINT_HZ = 5               # impresión en consola cuando no hay teléfono conectado
ACC_LSB_PER_G = 4096
ROL_CADA_MS = 2000               # cada cuánto se repite «rol,A|B» a la app

# ---------------- Consola ----------------
# Sin un computador leyendo el USB, print() se queda esperando para siempre cuando se llena
# el buffer: a batería el stick quedaba trabado al arrancar (30-11-2026). Por eso la consola
# no usa print: escribe directo en el FIFO del USB Serial/JTAG del ESP32-C3 y, si nadie lo
# vacía en 2 ms, descarta el resto. Nunca bloquea.
_USB_EP1 = const(0x60043000)       # USB_SERIAL_JTAG_EP1_REG: un byte al FIFO de salida
_USB_EP1_CONF = const(0x60043004)  # bit 0 WR_DONE (enviar), bit 1 hay espacio en el FIFO


def _usb_libre():
    if machine.mem32[_USB_EP1_CONF] & 2:
        return True
    machine.mem32[_USB_EP1_CONF] = 1   # FIFO lleno: se envía lo que hay y se espera al host
    t = time.ticks_us()
    while time.ticks_diff(time.ticks_us(), t) < 2000:
        if machine.mem32[_USB_EP1_CONF] & 2:
            return True
    return False


def log(*args, sep=' ', end='\n'):
    try:
        datos = (sep.join(str(a) for a in args) + end).encode()
        for b in datos:
            if not _usb_libre():
                break
            machine.mem32[_USB_EP1] = b
        machine.mem32[_USB_EP1_CONF] = 1
    except Exception:
        pass


# ---------------- ICM-42688-P (banco 0) ----------------
_DEVICE_CONFIG = const(0x11)
_INT_STATUS = const(0x2D)
_REG_BANK_SEL = const(0x76)
_ACCEL_DATA_X1 = const(0x1F)     # 0x1F..0x24 acelerómetro, 0x25..0x2A giroscopio (big-endian)
_PWR_MGMT0 = const(0x4E)
_GYRO_CONFIG0 = const(0x4F)
_ACCEL_CONFIG0 = const(0x50)
_WHO_AM_I = const(0x75)
_ICM_ID = const(0x47)


class BusI2C:
    def __init__(self, i2c, addr):
        self.i2c = i2c
        self.addr = addr
        self._buf = bytearray(12)

    def write(self, reg, val):
        self.i2c.writeto_mem(self.addr, reg, bytes([val]))

    def read1(self, reg):
        return self.i2c.readfrom_mem(self.addr, reg, 1)[0]

    def read12(self, reg):
        self.i2c.readfrom_mem_into(self.addr, reg, self._buf)
        return self._buf

    def name(self):
        return 'I2C 0x%02X' % self.addr


class BusSPI:
    def __init__(self, spi, cs):
        self.spi = spi
        self.cs = cs
        self.cs.value(1)
        self._tx = bytearray(13)     # byte de registro + 12 de relleno
        self._rx = bytearray(13)
        self._mv = memoryview(self._rx)[1:]

    def write(self, reg, val):
        self.cs.value(0)
        self.spi.write(bytes([reg & 0x7F, val]))
        self.cs.value(1)

    def read1(self, reg):
        rx = bytearray(2)
        self.cs.value(0)
        self.spi.write_readinto(bytes([reg | 0x80, 0]), rx)
        self.cs.value(1)
        return rx[1]

    def read12(self, reg):
        self._tx[0] = reg | 0x80
        self.cs.value(0)
        self.spi.write_readinto(self._tx, self._rx)
        self.cs.value(1)
        return self._mv

    def name(self):
        return 'SPI %d MHz' % (SPI_HZ // 1_000_000)


class ICM42688:
    def __init__(self, bus):
        self.bus = bus
        w = bus.write
        w(_DEVICE_CONFIG, 0x01)  # reinicio por software
        time.sleep_ms(20)
        w(_REG_BANK_SEL, 0x00)
        w(_GYRO_CONFIG0, 0x28)   # ±1000 °/s, 100 Hz
        w(_ACCEL_CONFIG0, 0x28)  # ±8 g, 100 Hz
        w(_PWR_MGMT0, 0x0F)      # acelerómetro y giroscopio en bajo ruido
        time.sleep_ms(200)       # el giroscopio necesita ~45 ms para arrancar
        r = bus.read1
        self.ok = r(_GYRO_CONFIG0) == 0x28 and r(_ACCEL_CONFIG0) == 0x28 and r(_PWR_MGMT0) == 0x0F
        self.ready()             # limpia un aviso de dato listo anterior

    def ready(self):
        """El sensor avisa cuando hay una muestra nueva (100 por segundo, con su propio reloj)."""
        return self.bus.read1(_INT_STATUS) & 0x08

    def read(self):
        """Acelerómetro y giroscopio ya en los ejes del stick (ver AXES)."""
        ax, ay, az, gx, gy, gz = struct.unpack('>hhhhhh', self.bus.read12(_ACCEL_DATA_X1))
        a = (ax, ay, az)
        g = (gx, gy, gz)
        (s0, i0), (s1, i1), (s2, i2) = AXES
        return s0 * a[i0], s1 * a[i1], s2 * a[i2], s0 * g[i0], s1 * g[i1], s2 * g[i2]


def open_bus():
    """Abre el bus configurado y comprueba que responda un ICM-42688-P. Devuelve el bus o None."""
    if BUS == 'spi':
        for cs, sck, miso, mosi in SPI_PINES:
            spi = SPI(1, baudrate=SPI_HZ, polarity=0, phase=0, sck=Pin(sck), mosi=Pin(mosi), miso=Pin(miso))
            bus = BusSPI(spi, Pin(cs, Pin.OUT, value=1))
            who = 0
            for _ in range(3):   # la primera transacción pasa el sensor a modo SPI
                bus.write(_REG_BANK_SEL, 0x00)
                time.sleep_ms(10)
                who = bus.read1(_WHO_AM_I)
                if who == _ICM_ID:
                    break
                time.sleep_ms(50)
            log('[SPI] WHO_AM_I = 0x%02X (CS %d, SCK %d, MISO %d, MOSI %d)' % (who, cs, sck, miso, mosi))
            if who == _ICM_ID:
                return bus
            spi.deinit()
        return None
    i2c = I2C(0, scl=Pin(SCL_PIN), sda=Pin(SDA_PIN), freq=400_000)
    found = i2c.scan()
    log('[I2C] detectado:', [hex(d) for d in found])
    for addr in (0x68, 0x69):   # 0x69 si AP_AD0 está a 3V3
        if addr in found:
            bus = BusI2C(i2c, addr)
            who = bus.read1(_WHO_AM_I)
            log('[I2C] 0x%02X WHO_AM_I = 0x%02X' % (addr, who))
            if who == _ICM_ID:
                return bus
    return None


def selftest(imu, ms):
    """Con el stick quieto: tiempo de lectura, ritmo y ruido. Mismas métricas que tools/trace_stats.py.
    Suma en marcha (sin guardar las muestras) para no quedarse sin memoria."""
    log('[DIAG] Dejen el stick quieto %d s...' % (ms // 1000))
    n = 0
    s = [0.0] * 6
    s2 = [0.0] * 6
    gsum = 0.0
    worst_us = 0
    total_us = 0
    imu.ready()
    t_end = time.ticks_add(time.ticks_ms(), ms)
    while time.ticks_diff(t_end, time.ticks_ms()) > 0:
        if not imu.ready():
            time.sleep_us(500)
            continue
        t0 = time.ticks_us()
        try:
            r = imu.read()
        except OSError:
            continue
        dt = time.ticks_diff(time.ticks_us(), t0)
        total_us += dt
        worst_us = max(worst_us, dt)
        n += 1
        for k in range(6):
            s[k] += r[k]
            s2[k] += r[k] * r[k]
        gsum += math.sqrt(r[0] * r[0] + r[1] * r[1] + r[2] * r[2])
    if n < 10:
        log('[DIAG] ERROR: solo %d lecturas' % n)
        return
    sd = [math.sqrt(max(0, s2[k] / n - (s[k] / n) ** 2)) for k in range(6)]
    log('[DIAG] bus %s · lectura media %d us, peor %d us · %.1f lecturas/s'
          % (imu.bus.name(), total_us // n, worst_us, n * 1000 / ms))
    log('[DIAG] ruido acel %s mg · ruido giro %s °/s · sesgo giro %s °/s · |g| %.3f'
          % ('/'.join('%.2f' % (sd[k] / ACC_LSB_PER_G * 1000) for k in (0, 1, 2)),
             '/'.join('%.3f' % (sd[k] / 32.8) for k in (3, 4, 5)),
             '/'.join('%+.2f' % (s[k] / n / 32.8) for k in (3, 4, 5)), gsum / n / ACC_LSB_PER_G))


# ---------------- BLE: Nordic UART Service ----------------
_IRQ_CENTRAL_CONNECT = const(1)
_IRQ_CENTRAL_DISCONNECT = const(2)
_IRQ_GATTS_WRITE = const(3)
_IRQ_MTU_EXCHANGED = const(21)

_NUS_UUID = bluetooth.UUID('6E400001-B5A3-F393-E0A9-E50E24DCCA9E')
_NUS_TX = (bluetooth.UUID('6E400003-B5A3-F393-E0A9-E50E24DCCA9E'), bluetooth.FLAG_READ | bluetooth.FLAG_NOTIFY)
_NUS_RX = (bluetooth.UUID('6E400002-B5A3-F393-E0A9-E50E24DCCA9E'), bluetooth.FLAG_WRITE | bluetooth.FLAG_WRITE_NO_RESPONSE)
_NUS_SERVICE = (_NUS_UUID, (_NUS_TX, _NUS_RX))


def _adv_field(adv_type, value):
    return bytes((len(value) + 1, adv_type)) + value


class StickBLE:
    def __init__(self, name):
        self.name = name
        self.conn = None
        self.mtu = 23
        self.dropped = 0
        self.slow_sends = 0
        self.packets = 0
        self.bytes_sent = 0
        self.max_send_ms = 0
        self.on_line = None      # recibe cada línea que manda la app por el RX
        self.on_connect = None
        self._rxbuf = b''
        self._ble = bluetooth.BLE()
        self._ble.active(True)
        bitacora('radio encendida')
        self._ble.config(gap_name=name)
        try:
            self._ble.config(mtu=185)  # tamaño preferido; el teléfono decide el final
        except Exception:
            pass
        self._ble.irq(self._irq)
        ((self._tx, self._rx),) = self._ble.gatts_register_services((_NUS_SERVICE,))
        # El nombre va en el anuncio; el UUID de 128 bits en la respuesta de escaneo (no caben juntos en 31 bytes).
        self._adv = _adv_field(0x01, b'\x06') + _adv_field(0x09, name.encode())
        self._resp = _adv_field(0x07, bytes(_NUS_UUID))
        self._advertise()

    def _advertise(self):
        self._ble.gap_advertise(100_000, adv_data=self._adv, resp_data=self._resp)
        log('[BLE] Anunciando como', self.name)

    def _irq(self, event, data):
        if event == _IRQ_CENTRAL_CONNECT:
            self.conn = data[0]
            self.mtu = 23
            self._rxbuf = b''
            log('[BLE] Teléfono conectado')
            if self.on_connect:
                self.on_connect(True)
        elif event == _IRQ_GATTS_WRITE:
            if data[1] == self._rx:
                self._rxbuf += self._ble.gatts_read(self._rx)
                while b'\n' in self._rxbuf:
                    linea, self._rxbuf = self._rxbuf.split(b'\n', 1)
                    if self.on_line:
                        self.on_line(linea.decode().strip())
                if len(self._rxbuf) > 64:
                    self._rxbuf = b''
        elif event == _IRQ_CENTRAL_DISCONNECT:
            self.conn = None
            if self.on_connect:
                self.on_connect(False)
            log('[BLE] Teléfono desconectado. Re-anunciando...')
            self._advertise()   # si no, tras una caída el stick queda invisible hasta reiniciarlo
        elif event == _IRQ_MTU_EXCHANGED:
            self.mtu = data[1]
            log('[BLE] MTU negociado:', self.mtu)

    @property
    def connected(self):
        return self.conn is not None

    def fits(self, nbytes):
        return nbytes <= self.mtu - 3

    def send(self, data):
        chunk = self.mtu - 3
        conn = self.conn
        if conn is None:
            return False
        try:
            for i in range(0, len(data), chunk):
                self._ble.gatts_notify(conn, self._tx, data[i:i + chunk])
                self.packets += 1
            self.bytes_sent += len(data)
            return True
        except OSError:
            self.dropped += 1
            return False


class Batcher:
    """Junta muestras en un paquete y aligera el envío si el enlace se congestiona."""

    def __init__(self, ble):
        self.ble = ble
        self.buf = b''
        self.count = 0
        self.slow_until = None
        self.skip = False

    def clear(self):
        self.buf = b''
        self.count = 0

    def add(self, data):
        if self.slow_until is not None:
            if time.ticks_diff(time.ticks_ms(), self.slow_until) >= 0:
                self.slow_until = None
            else:
                self.skip = not self.skip
                if self.skip:
                    return
        if self.count and not self.ble.fits(len(self.buf) + len(data)):
            self.flush()
        self.buf += data
        self.count += 1
        if self.count >= BATCH_SAMPLES:
            self.flush()

    def flush(self):
        t0 = time.ticks_ms()
        ok = self.ble.send(self.buf)
        self.clear()
        took = time.ticks_diff(time.ticks_ms(), t0)
        if took > self.ble.max_send_ms:
            self.ble.max_send_ms = took
        if took > SLOW_SEND_MS:
            self.ble.slow_sends += 1
        if not ok or took > SLOW_SEND_MS:
            self.slow_until = time.ticks_add(time.ticks_ms(), CONGESTED_MS)


# ---------------- Bucle principal ----------------
class Led:
    def __init__(self, pin):
        self.pin = Pin(pin, Pin.OUT) if pin is not None else None

    def set(self, on):
        if self.pin is not None:
            self.pin.value((not on) if LED_ACTIVE_LOW else on)


class Luz:
    """Lo que muestra la luz del stick. La app elige el modo (EPU-17); «auto» es lo de
    siempre: fija con teléfono, parpadeo lento (1 por segundo) esperándolo."""
    MODOS = ('auto', 'fija', 'apagada', 'parpadeo')

    def __init__(self, led):
        self.led = led
        self.modo = 'auto'
        self.saludo_hasta = None

    def orden(self, linea):
        partes = linea.split(',')
        if len(partes) < 2 or partes[0].upper() != 'LED':
            return
        modo = partes[1].strip().lower()
        if modo == 'saludo':
            self.saludar()
        elif modo in self.MODOS:
            self.modo = modo
        log('[LED]', modo)

    def saludar(self):
        self.saludo_hasta = time.ticks_add(time.ticks_ms(), 720)   # 3 destellos de 120 ms

    def conexion(self, conectado):
        self.modo = 'auto'
        if conectado:
            self.saludar()

    def actualizar(self, conectado):
        ahora = time.ticks_ms()
        if self.saludo_hasta is not None:
            quedan = time.ticks_diff(self.saludo_hasta, ahora)
            if quedan > 0:
                self.led.set((quedan // 120) % 2 == 1)
                return
            self.saludo_hasta = None
        m = self.modo
        if m == 'auto':
            m = 'fija' if conectado else 'lento'
        if m == 'fija':
            self.led.set(1)
        elif m == 'apagada':
            self.led.set(0)
        elif m == 'parpadeo':
            self.led.set(ahora // 350 % 2 == 0)      # 0,7 s por ciclo, como la pantalla
        else:
            self.led.set(ahora // 500 % 2 == 0)


def tilt_deg(ax, ay, az):
    """Inclinación con el stick derecho (ejes ya remapeados): adelante + y derecha +, como la app."""
    fwd = math.degrees(math.atan2(ay, az))
    side = math.degrees(math.atan2(ax, az))
    return fwd, side


def fail_forever(led, msg):
    while True:
        log(msg)
        for _ in range(10):
            led.set(1); time.sleep_ms(100)
            led.set(0); time.sleep_ms(100)


BITACORA = 'bitacora.txt'


def bitacora(msg):
    """Anota en la placa hasta dónde llega el programa (sirve a batería, sin consola).
    Se lee después por USB. Pasados ~6 KB, la anterior queda en bitacora_vieja.txt."""
    try:
        import os
        try:
            if os.stat(BITACORA)[6] > 6000:
                os.rename(BITACORA, 'bitacora_vieja.txt')
        except OSError:
            pass
        with open(BITACORA, 'a') as f:
            f.write('%d %s\n' % (time.ticks_ms(), msg))
    except Exception:
        pass


class Interruptor:
    """Interruptor de encendido en SWITCH_PIN, cerrado a tierra = encendido."""

    def __init__(self, pin):
        self.pin = Pin(pin, Pin.IN, Pin.PULL_UP) if pin is not None else None
        self._apagado_desde = None

    def encendido(self):
        return self.pin is None or self.pin.value() == 0

    def pide_apagar(self):
        """True cuando lleva SWITCH_APAGADO_MS seguidos en apagado."""
        if self.encendido():
            self._apagado_desde = None
            return False
        if self._apagado_desde is None:
            self._apagado_desde = time.ticks_ms()
        return time.ticks_diff(time.ticks_ms(), self._apagado_desde) >= SWITCH_APAGADO_MS


def dormir(led, stick=None):
    """Apaga todo y duerme hasta que el interruptor vuelva a encendido (pin a tierra)."""
    bitacora('interruptor apagado · a dormir')
    log('[SWITCH] Apagado: a dormir. Enciéndelo para despertar.')
    led.set(0)
    if stick is not None:
        try:
            stick._ble.active(False)
        except Exception:
            pass
    import esp32
    p = Pin(SWITCH_PIN, Pin.IN, Pin.PULL_UP, hold=True)   # que el pull-up siga en el sueño
    esp32.wake_on_gpio((p,), esp32.WAKEUP_ALL_LOW)
    time.sleep_ms(50)
    machine.deepsleep()


def main():
    # Lo primero: anotar el arranque (antes de cualquier salida por la consola).
    # Motivo del reinicio según el chip (RTC_CNTL_RESET_STATE_REG, bits 5:0):
    # 1 = encendido, 3 = por software, 12 = por software (CPU), 15 = caída de voltaje (brownout),
    # 21 = USB. machine.reset_cause() junta encendido y brownout en un mismo número.
    try:
        motivo = machine.mem32[0x60008038] & 0x3F
    except Exception:
        motivo = -1
    bitacora('---- arranque · causa %d · motivo chip %d' % (machine.reset_cause(), motivo))
    led = Led(LED_PIN)
    if SWITCH_PIN is not None:
        try:
            Pin(SWITCH_PIN, Pin.IN, Pin.PULL_UP, hold=False)   # suelta lo retenido para el sueño
        except Exception:
            pass
    interruptor = Interruptor(SWITCH_PIN)
    if not interruptor.encendido():
        dormir(led)
    try:
        with open(BITACORA) as f:
            log('[BITACORA] anterior:')
            for linea in f.read().split(chr(10))[-60:]:
                log('[BITACORA]', linea)
    except OSError:
        pass
    bitacora('consola ok')
    log('[PLACA] %s (%s) · rol %s · %s' % (PLACA['nombre'], PLACA_ID, STICK_ROLE, DEVICE_NAME))
    bus = open_bus()
    # Si el sensor no responde (contacto flojo: el P1 lo tuvo el 18-11), reintenta cada
    # 2 s con la luz parpadeando rápido, en vez de quedarse trabado hasta reiniciar.
    while bus is None:
        log('ERROR: ICM-42688-P no responde por %s. Revisar pines (arriba en Configuración), VCC->3V3, GND->GND.'
              ' Reintento en 2 s.' % BUS.upper())
        for _ in range(10):
            led.set(1); time.sleep_ms(100)
            led.set(0); time.sleep_ms(100)
        bus = open_bus()
    bitacora('sensor ok')
    imu = ICM42688(bus)
    bitacora('icm configurado')
    if not imu.ok:
        fail_forever(led, 'ERROR: el ICM-42688-P no guardó la configuración. Revisar cables (MISO/MOSI) y alimentación.')
    log('[ICM] OK por', bus.name())
    if SELFTEST_MS:
        selftest(imu, SELFTEST_MS)
    bitacora('autodiagnostico ok · antes de encender la radio')
    # Arranque suave (30-11-2026): a batería la placa se quedaba sin alimentación justo al
    # encender la radio. Se baja la velocidad del procesador y se espera a que todo esté
    # quieto antes, para achicar el pico de corriente.
    try:
        machine.freq(CPU_HZ)
    except Exception:
        pass
    time.sleep_ms(300)
    bitacora('cpu %d MHz' % (machine.freq() // 1_000_000))
    stick = StickBLE(DEVICE_NAME)
    bitacora('ble anunciando')
    luz = Luz(led)
    stick.on_line = luz.orden
    stick.on_connect = luz.conexion
    batch = Batcher(stick)

    debug_every = max(1, RATE_HZ // DEBUG_PRINT_HZ)
    n = 0
    i2c_errors_seq = 0
    t_stats = time.ticks_ms()
    max_loop_ms = 0
    reads = 0
    i2c_errors = 0
    t_vivo = time.ticks_ms()
    vivos = 0
    era_conectado = False
    primer_print = True
    t_rol = time.ticks_ms()
    bitacora('bucle')

    while True:
        if interruptor.pide_apagar():
            dormir(led, stick)
        if stick.connected != era_conectado:
            era_conectado = stick.connected
            bitacora('telefono conectado' if era_conectado else 'telefono desconectado')
            t_rol = time.ticks_add(time.ticks_ms(), -ROL_CADA_MS + 500)   # el rol, al medio segundo
        # El rol, cada 2 s, para que la app no lo deduzca de una MAC guardada (02-12-2026).
        if stick.connected and time.ticks_diff(time.ticks_ms(), t_rol) >= ROL_CADA_MS:
            t_rol = time.ticks_ms()
            if stick.fits(len(LINEA_ROL)):
                batch.add(LINEA_ROL)
            else:
                stick.send(LINEA_ROL)
        if time.ticks_diff(time.ticks_ms(), t_vivo) >= (10000 if vivos < 12 else 60000):
            t_vivo = time.ticks_ms()
            vivos += 1
            bitacora('vivo · conectado %d · lecturas ok' % era_conectado)
        # Se lee solo cuando el sensor avisa una muestra nueva: el ritmo lo marca su reloj (100 Hz),
        # sin muestras repetidas ni saltadas por el temporizador del ESP32.
        try:
            if not imu.ready():
                time.sleep_us(500)
                continue
        except OSError:
            i2c_errors += 1
            continue
        t_loop = time.ticks_ms()
        try:
            ax, ay, az, gx, gy, gz = imu.read()
            i2c_errors_seq = 0
            reads += 1
            line = 'v2,%d,%d,%d,%d,%d,%d,%d\n' % (time.ticks_ms(), ax, ay, az, gx, gy, gz)

            luz.actualizar(stick.connected)
            if stick.connected:
                data = line.encode()
                if stick.fits(len(data)):
                    batch.add(data)
                elif n % 2 == 0:
                    stick.send(data)   # MTU chico: 50 Hz, una línea por paquete
            else:
                batch.clear()
                if n % debug_every == 0:
                    fwd, side = tilt_deg(ax, ay, az)
                    g = math.sqrt(ax * ax + ay * ay + az * az) / ACC_LSB_PER_G
                    if primer_print:
                        bitacora('antes del primer print sin telefono')
                    log('adelante %+6.1f°  lado %+6.1f°  |g| %.2f  ·  %s' % (fwd, side, g, line), end='')
                    if primer_print:
                        bitacora('despues del primer print')
                        primer_print = False
        except OSError:
            i2c_errors_seq += 1
            i2c_errors += 1
            if i2c_errors_seq == 10:
                log('AVISO: 10 errores I2C seguidos - revisar cables del ICM-42688-P')

        n += 1
        took = time.ticks_diff(time.ticks_ms(), t_loop)
        if took > max_loop_ms:
            max_loop_ms = took
        if time.ticks_diff(time.ticks_ms(), t_stats) >= STATS_MS:
            if stick.connected:
                log('[STATS] lecturas', reads, 'paquetes', stick.packets, 'bytes', stick.bytes_sent, 'rechazados', stick.dropped,
                      'lentos', stick.slow_sends, 'envio_max_ms', stick.max_send_ms, 'vuelta_max_ms', max_loop_ms,
                      'i2c', i2c_errors, 'mtu', stick.mtu, 'mitad', batch.slow_until is not None)
            t_stats = time.ticks_ms()
            max_loop_ms = 0
            reads = 0
            i2c_errors = 0
            stick.packets = 0
            stick.bytes_sent = 0
            stick.max_send_ms = 0
            stick.dropped = 0
            stick.slow_sends = 0


main()
