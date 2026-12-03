# Firmware Epu · sticks Epu (XIAO ESP32-C3 + ICM-42688-P)

Un solo archivo, `main.py`, sirve para todos los sticks. Al arrancar, cada placa se reconoce sola:

| Stick | Se anuncia como | Pines del sensor (GPIO) | LED |
|---|---|---|---|
| **P2** (grande, adulto) | Epu - adulto | CS 5 · SCK 4 · MISO 6 · MOSI 10 | GPIO21 (D6) |
| **P1** (chico, niño) | Epu - niño | CS 5 · SCK 6 · MISO 7 · MOSI 10 | GPIO21 (D6) |
| **Final adulto** (placa `e072a11c9aa8`) | Epu - adulto | CS 5 · SCK 6 · MISO 7 · MOSI 10 | GPIO21 (D6) |
| **Final niño** (placa `ac276e834208`) | Epu - niño | CS 5 · SCK 6 · MISO 7 · MOSI 10 | GPIO21 (D6) |

Roles desde el 02-12, cuando Simón rearmó los sticks (antes estaban al revés).

Los sticks finales reemplazan a la P1 y la P2: no usar un final y uno viejo del mismo rol a la vez, porque se anunciarían con el mismo nombre. Con el programa corriendo, los finales (igual que la P1) no dejan que el PC les escriba: hay que reinstalar MicroPython (ver más abajo).

No hay que editar nada: el firmware detecta cuál de los dos cableados responde. El sensor va con **3V3** y **GND** de la placa.

## Cargarlo

1. Conecta el stick por USB (con un cable de datos, no solo de carga) y abre **Thonny**.
2. Ve a **Herramientas → Opciones → Intérprete**, elige **MicroPython (ESP32)** y el puerto del stick.
3. Detén el programa que esté corriendo con el botón **Stop** (o Ctrl+C).
4. Abre `main.py` y guárdalo **en la placa** con el nombre `main.py` (Archivo → Guardar como → Dispositivo MicroPython).
5. Reinicia con **Ctrl+D**.

**La P1 y los sticks finales son distintos:** mientras corre un programa, no deja que el PC le escriba, así que Thonny no logra detenerlo ni guardar. En ese caso hay que reinstalar MicroPython y guardar `main.py` enseguida:

1. En **Herramientas → Opciones → Intérprete**, haz clic en **«Instalar o actualizar MicroPython (esptool)»**.
2. Elige familia **ESP32-C3** y variante **Seeed • XIAO ESP32C3**, versión **1.29.0**, y haz clic en **Instalar**. Si no encuentra la placa, mantén apretado **BOOT** mientras la enchufas.
3. Guarda `main.py` en la placa (paso 4 de arriba) **antes** de reiniciarla.

## Revisar que funciona

Al reiniciar, la consola de Thonny debería mostrar:

```
[PLACA] Final niño (ac276e834208) · rol B · Epu - niño
[SPI] WHO_AM_I = 0xFF (CS 5, SCK 4, MISO 6, MOSI 10)     ← cableado de la P2: en las otras da 0x00 o 0xFF, es normal
[SPI] WHO_AM_I = 0x47 (CS 5, SCK 6, MISO 7, MOSI 10)     ← 0x47 = el sensor responde
[ICM] OK por SPI 1 MHz
[DIAG] … ruido acel … mg · … |g| 1.00x
[BLE] Anunciando como Epu - niño
```

- **`WHO_AM_I = 0x47`** en la línea de su cableado indica que el sensor responde bien.
- **0x00 o 0xFF en las dos líneas** indica que el sensor no responde: hay un cable o una soldadura con mal contacto. Es lo que tuvo el **P1 (EPU-16)**. El firmware reintenta cada 2 s, así que al arreglar el contacto se recupera solo, sin recargar nada.
- **`|g|`** debería quedar cerca de 1,00 con el stick quieto. El ruido del acelerómetro, cerca de 1–2 mg.

Una forma rápida de encontrar el falso contacto: con el stick conectado y la consola abierta, mueve un poco cada cable. Si al tocar uno aparece `0x47` y el stick empieza a anunciarse, ese es el cable.

## Qué significa la luz

| Luz | Qué pasa |
|---|---|
| Parpadeo rápido (5 por segundo) | No encuentra el sensor; reintenta cada 2 s |
| Parpadeo lento (1 por segundo) | Sensor OK; espera que el teléfono se conecte |
| 3 destellos cortos | Se acaba de conectar al teléfono |
| Fija | Conectado al teléfono y mandando datos |
| Parpadeo cada 0,7 s, conectado | La app lo pide (EPU-17): es el que guía en «Quién guía» y mientras elige en el juego, o los dos mientras calibran |
| Encendida fija sin que arranque el programa | El chip está encendido pero no corre `main.py` (al arrancar, GPIO21 es la salida de mensajes del chip) |

## Para comprobarlo con la app

Con el stick a batería, abre la app Epu en **un solo teléfono** y entra a **«Repasar la preparación» → «Conectar sticks»**. Cada stick acepta un solo teléfono a la vez; si otro teléfono tiene la app abierta, puede tenerlo tomado.

## Bitácora (para pruebas a batería)

A batería no hay consola, así que el firmware anota en la placa (`bitacora.txt`) cada paso del arranque y el motivo de reinicio que da el chip. Para leerla: deja el stick a batería el tiempo de la prueba, después conéctalo al computador y reinícialo con Thonny abierto. Al arrancar imprime la bitácora anterior en líneas `[BITACORA]`:

```
---- arranque · causa 1 · motivo chip 1
consola ok · sensor ok · icm configurado
autodiagnostico ok · antes de encender la radio
cpu 80 MHz · radio encendida · ble anunciando · bucle
telefono conectado · vivo · conectado 1 (cada 10 s)
```

**Motivo chip:** 1 = encendido (se quedó sin alimentación y volvió), 15 = caída de voltaje (brownout), 3 o 12 = reinicio por software o error del programa, 21 = reinicio por USB.

Si la bitácora se corta en un paso y el siguiente arranque dice motivo 1, la placa se quedó sin corriente en ese paso.

## Interruptor de encendido (sticks finales, EPU-28)

El interruptor está en **GPIO3 (D1)**: cerrado a tierra = encendido, abierto = apagado. Lo maneja el firmware:

- **Apagado:** la luz se apaga, se corta el Bluetooth y la placa se duerme (*deep sleep*, gasta muy poco). Dormida **no aparece por USB**.
- **Encendido:** la placa despierta, arranca y se conecta sola.
- Al arrancar con el interruptor en apagado, se duerme de inmediato. Para cargarle algo por USB, ponlo en **encendido**.

La bitácora anota «interruptor apagado · a dormir» cada vez que se duerme. Solo las placas finales tienen interruptor (clave `'switch'` en `PLACAS`); la P1 y la P2 no.

## Rol del stick

Al conectarse, y cada 2 s, el stick le manda a la app `rol,A` (adulto) o `rol,B` (niño). Si la app lo tenía guardado en el otro rol (por ejemplo, porque se rearmó el stick), lo suelta y lo pasa al rol correcto sola, sin volver a vincular.
