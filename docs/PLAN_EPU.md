# Epu · plan de integración (semana del 16 al 21-11-2026)

Fuentes: `docs/Epu · Plan de la semana.xlsx` (calendario de Joaquín), **`reference/epu_eco_flutter/`** (paquete Flutter de Joaquín, 18-11), `reference/epu_prototipo/` (canvas «Epu · 11a Flujo completo», flujo **Eco**), `reference/epu_sonidos/`, Figma «Epu · Vistas + Kit» (`ZWBOXljxDWPIIAdmi8ANHD`, página `701:9413`) y Jira EPU.

**Meta:** el sábado 21-11 una díada juega los niveles 1 a 4 de Eco con los dos sticks nuevos, sin ayuda.

## 1. Qué cambia respecto de la app actual (v2 «Balancín»)

| Tema | Hoy en `lib/balancin_v2` | Epu · Eco |
|---|---|---|
| Placa | ESP32 DevKit + MPU6050, `ESP32-BAL-A/B` | **XIAO ESP32-C3 + ICM-42688-P**, `Epu-Adulto` / `Epu-Niño` |
| Mecánica | Sincronía continua (punto, zonas, trazo) y audio en tres capas | **Por pasos**: el guía vuelca su stick, se enciende el borde del que sigue, el que sigue responde; si aciertan **suena un trozo** de la melodía. Sin sonido de error. Al final suena la melodía completa |
| Lectura | Inclinación continua en el plano | **Dirección discreta**: adelante, atrás, izquierda, derecha o centro (umbral ~20° con margen) |
| Acierto | % de tiempo en sincronía | Llegan con **< 1 s** de diferencia y se quedan **0,3 s** |
| Sonido | Síntesis en vivo (SoLoud) | **WAV precargados**, uno por trozo y la melodía completa |
| Flujo | Inicio → niveles → antes → inserción → juego → final | Inicio → preparación (4 pasos) → Bienvenida → Home → Elegir nivel → Antes → Quién guía → Calibrar → Juego → Recuerdo (+ Pérdida de stick) |

### Los 7 niveles

| N | Nombre · instrumento | Regla | Guía | Partitura (`NivelEco.pasos`) | Para el sábado |
|---|---|---|---|---|---|
| 1 | Madera · marimba | **Juntos**: mismo borde, arriba o abajo | adulto | `S:F S:B S:B S:F` | sí |
| 2 | Viento · flauta | **Quietos**: mismo borde y se quedan hasta que suene | niño | `H:F H:R H:L H:B` | sí |
| 3 | Cuerda · guitarra | **Lados contrarios**: izquierda ↔ derecha | niño | `O:L O:R O:R O:L` | sí |
| 4 | Caña · clarinete | **Sube y baja**: uno arriba, el otro abajo, y cambian | adulto | `O:F O:B O:F O:B O:F` | sí |
| 5 | Metal · handpan | **Giro**: círculo hacia el mismo lado | niño | `G:+ G:+ G:- G:+ G:-` | después |
| 6 | Voces · coro | **Eco por turnos**: va al borde, vuelve; el otro repite | adulto | `E:F E:L E:B E:R E:L E:F` | después |
| 7 | Teclas · piano | **Mezcla**; el último trozo lo elige el niño | adulto | `S:F O:R G:+ O:B E:L Q:L` | después |

Tipos: `S` iguales, `O` opuestos, `H` quietos, `G` giro, `E` eco por turnos, `Q` iguales guiando el niño.

### Regla del guía: libre (confirmado por el equipo, 18-11)

**No hay un orden escondido: el guía elige libremente.** Lo escondido es la melodía, que se destapa trozo a trozo. El motor:
- toma de la partitura solo el **tipo** de paso (`S`, `O`, `H`…) y **qué bordes valen** en el nivel: nivel 1 arriba/abajo, nivel 2 los cuatro, nivel 3 izquierda/derecha, nivel 4 arriba/abajo. Coincide con lo que dicen los textos;
- deja que el guía elija cualquiera de esos bordes;
- enciende para el que sigue el borde que le toca según la regla (el mismo, o el contrario);
- con cada acierto toca el **siguiente** trozo, en orden;
- usa la dirección escrita en `NivelEco.pasos` solo en la simulación de Joaquín.

## 2. Arquitectura: las pantallas de Joaquín sobre nuestros sticks

El calendario dice «crear el proyecto Flutter» desde cero. **Se decide no hacerlo** (18-11). **Los usuarios no notan la diferencia**: ven lo de Figma, y lo reutilizado está por debajo.

El paquete `reference/epu_eco_flutter` (5 986 líneas, 14 pantallas) trae **toda la parte visible ya hecha**:
- las 14 pantallas con sus animaciones, copiadas valor por valor del prototipo;
- colores, textos y la fuente Nunito;
- los 7 niveles como datos;
- los 42 WAV (el mismo audio que `epu_sonidos/por_nivel`) con precarga.

Está pensado para enchufarle los sticks en **dos puntos**, y eso es lo que nos toca:

| Pieza | Qué hace | De dónde sale |
|---|---|---|
| `FuenteSticksBle` implementa `FuenteSticks` | `conectar()` (un evento por stick), `calibrar()` (cero con el stick derecho y quieto), `reconectar()`, `lecturas` (vuelco lateral/frontal en grados) | `StickHub` y `BleStickLink` (BLE con dos sticks, permisos, reconexión) + el lector de inclinación de `lib/balancin_v2/core/tilt/`, ya probados con sticks reales |
| `MotorEco` reemplaza a `SimulacionEco` | Lee `lecturas`, pasa el vuelco a borde (umbral y margen), aplica la regla del paso y mueve `EstadoJuegoEco`: luz del guía late → su luz va al borde → franja para el que sigue → acierto: trozo, verde y luces apagadas. Al final, la melodía y `alTerminar` | Nuevo, en Dart puro con pruebas. La simulación sirve de guion de orden y tiempos |

Además:
- **Entrada:** `main()` abre `EpuEcoApp` con `EpuSticks.fuente = FuenteSticksBle(...)`. El banco de pruebas y la app v2 quedan detrás de un gesto escondido (por ejemplo, mantener pulsado el logo del Home).
- **Permisos:** en «Conceder permisos» se usa nuestro `ble_permissions.dart`. No Molestar (`ACCESS_NOTIFICATION_POLICY`) puede esperar.
- **Pantalla encendida:** `wakelock_plus` ya está en el proyecto.
- **Sonido:** el paquete usa `audioplayers`; lo dejamos tal cual (toca un solo archivo) y medimos el retraso al acertar en el teléfono. Si se nota, se cambia `sonidos.dart` a `flutter_soloud`, que ya tenemos.
- **Calibración:** Joaquín pide un cero «derechos y quietos» de 3 s, más simple que nuestra calibración de rango. Para Eco basta: los ejes de montaje se fijan una vez por stick (en el P2, los de fábrica: vertical = Z), sin el asistente en el flujo de usuarios.
- **Datos de ejemplo:** el paquete arranca en modo demo (niveles 1 y 2 completados, dos sesiones inventadas). Para la prueba se arranca vacío.
- **Ajuste en vivo** del umbral, la ventana de 1 s y los 0,3 s: desde el banco o un panel escondido, para afinar el sábado sin recompilar.

## 3. Plan por día

Cada tarea dice cuándo está lista. Marca `[x]` al verificar.

### Miércoles 18 · placa nueva ✔
- [x] **Respaldo:** commit y push de `niveles-2-3` (`5315a9f` dev.21 con EPU-7 y EPU-8, `c61c643` Epu dev.22).
- [x] **Firmware 1** (`firmware/epu_stick/main.py`, por **SPI**): en el stick P2, `WHO_AM_I = 0x47`, 100 lecturas por segundo y `|g|` 1,016 en reposo. (EPU-11, §7)
- [x] La app acepta `Epu-Adulto`, `Epu-Niño` y `Epu-Nino` (`lib/core/ble/ble_constants.dart`). (EPU-5)
- [x] **Firmware 2:** el banco encuentra `Epu-Adulto`, conecta y recibe 100 líneas `v2` por segundo sin cortes (§7). (EPU-5, EPU-6)
- [x] Banco usable en el teléfono y copia local de cada traza.
- [x] Paquete Flutter de Joaquín recibido y revisado (este plan).

### Jueves 19 · las pantallas de Joaquín andando en el teléfono (adelantado al 18-11)
- [x] `lib/epu` = paquete de Joaquín con el arreglo de recorte; sonidos y Nunito en `assets/`; `audioplayers`. 313/313 pruebas (las 12 de Joaquín incluidas).
- [x] La app abre en Epu (`lib/epu_app/epu_root.dart`): la primera vez en «Inicio», después en el Home. Sin datos de ejemplo. **Mantener pulsado el logo del Home abre el banco** con la misma conexión; «Atrás» vuelve a Epu. Nombre de la app: «Epu». 2.1.0-dev.1+26.
- [x] **`FuenteSticksBle`** (`lib/epu_app/fuente_sticks_ble.dart`): «Conceder permisos» pide los de Bluetooth; «Conectar sticks» vincula `Epu-Adulto` con el P2 real; «Calibrar» toma la postura como cero (3 s); `lecturas` da `lateral`/`frontal` 50 veces por segundo. Probado en el moto g34 con el P2.
  - Pruebas con un stick: `--dart-define=EPU_UN_STICK=true` deja al niño conectado y quieto. El APK instalado hoy está compilado así.
  - Registro en `adb logcat`: `--dart-define=EPU_REGISTRO=true` imprime `[EPU]` con las lecturas cada 1 s y el cero.
- [x] **Ejes del stick en la mano** (18-11): el sensor del P2 va de canto (derecho = +Y, derecha = −X, adelante = +Z del sensor). El firmware los rota (`AXES` en `firmware/epu_stick/main.py`) para mandar lo que espera la app: derecho = +Z, derecha = +X, adelante = +Y. Comprobado con la secuencia grabada en la mano (adelante hasta +76°, derecha hasta +84°) y con el stick cargado (derecho: Z ≈ 1 g). El segundo stick, si viene armado igual, usa el mismo `AXES`; si no, el diagnóstico al arrancar lo muestra.
- [x] **Vuelco a borde** (`DetectorBorde` en `lib/epu_app/motor_eco.dart`): entra a 20°, sale bajo 14°, y para cambiar de borde sin pasar por el centro el otro eje tiene que ganar por 5°. En el teléfono, inclinar el P2 adelante marcó el borde de arriba (−26°).

### Viernes 20 · el juego de verdad
- [x] **`MotorEco`** (`lib/epu_app/motor_eco.dart`, adelantado al 18-11), niveles 1 a 4. Mueve el `EstadoJuegoEco` de Joaquín en lugar de su simulación (niveles 5 a 7 siguen simulados). 16 pruebas (`test/epu/motor_eco_test.dart`) juegan los niveles completos y los casos de error.
  1. La luz del guía late.
  2. El guía elige libre entre los bordes de su nivel: tiene que quedarse 0,15 s en el borde.
  3. Se enciende la franja del que sigue: el mismo borde o el contrario.
  4. Si los dos se sostienen juntos 0,3 s (1,4 s en «Quietos»), hay acierto: suena el trozo siguiente, se ve el verde y las luces se apagan 1,5 s.
  5. Para el siguiente trozo, el guía vuelve al centro.
  6. Al final: la melodía completa con un destello por trozo, y pasa al recuerdo.
  - **La ventana de 1 s se usa como gracia:** si el guía se sale de su borde menos de 1 s, no pierde la elección; si se sale más, vuelve a elegir.
  - **Frente a frente** (confirmado el 18-11): la pantalla se lee desde el adulto, así que el adelante y la derecha del niño van al revés. Es un ajuste (`AjustesEco.ninoEnfrente`).
  - La pantalla queda encendida durante el juego (`wakelock_plus`).
- [x] Con un stick, el niño simulado juega solo: si sigue, va a su borde 0,6 s después; si guía, elige uno. Se activa con `EPU_UN_STICK`, igual que en el APK 2.1.0-dev.2 instalado.
- [ ] Juego con el stick P2 y el niño simulado.
  - **Primera prueba (18-11, dev.2), falló:** la luz solo iba arriba, a la derecha o en diagonal; inclinar hacia uno mismo contaba como adelante. **Causa:** el lector deducía la vertical con el signo de la *primera* lectura; si el stick se conectó acostado o boca abajo, quedaba dada vuelta y todo salía cerca de 180° (el registro mostraba «lateral 215°»). **Arreglo (dev.3):** los sticks Epu usan ejes fijos (`FuenteSticksBle.ejesEpu`: derecho = +Z, derecha = +X, adelante = +Y, que es lo que manda el firmware), sin ejes ni sesgo guardados de antes. Probado en `test/epu/ejes_epu_test.dart`, y el error reproducido sin ejes fijos (180°).
  - El niño simulado era demasiado rápido: ahora sigue 1,2 s después y elige 2 s después.
  - **Segunda prueba (dev.3), bien.** Dos observaciones:
    - La luz va en diagonal al borde derecho: es el diseño (borde derecho del adulto en (312, 320) y reposo en (150, 398), para que las luces no se tapen). El registro muestra el giro limpio (+55° de lado, −2° adelante). Para Joaquín si la quiere recta.
    - Al volver al centro bajando el brazo, la punta se iba >20° atrás y contaba como el borde de abajo. **Umbral subido a 25° (sale bajo 18°)** en dev.4. Para la prueba: «para volver al centro, pongan el stick derecho». *Listo cuando* el nivel 1 se completa de punta a punta en el teléfono y el trozo suena sin retraso notorio.
- [x] Niveles completados y sesiones pasadas guardados en el teléfono (`lib/epu_app/progreso_epu.dart`, clave `epu_progreso`): los checks de «Elegir nivel» y las tarjetas del Home sobreviven al cerrar la app. Una sesión junta los niveles terminados mientras la app está abierta y en pantalla: al cerrarla o mandarla al fondo, el siguiente nivel abre otra (antes eran 30 min de pausa, demasiado). Títulos «Hoy», «Ayer» o «Viernes, 30 oct», como el prototipo. 7 pruebas. 2.1.0-dev.7.
- [ ] APK 2.1.0 instalado en el teléfono de la prueba.

### Sábado 21 · prueba
- [x] **Segundo stick (P1, niño)** listo el 18-11:
  - Cableado distinto (SCK GPIO6, MISO GPIO7); su programa de prueba bloqueaba la escritura por USB, así que se regrabó con MicroPython 1.29.0 oficial (esptool de Thonny).
  - El firmware ahora sirve para los dos: reconoce cada placa por su identificador (`PLACAS`) y detecta el cableado (`SPI_PINES`).
  - Diagnóstico: 100 lecturas/s, ruido 1–2 mg, sesgo < 0,3 °/s, \|g\| 1,002.
  - Ejes iguales a los del P2, medidos en la mano.
- [ ] Dos sticks conectados y calibrados a la vez en la app; medir el enlace con los dos en movimiento (§7).
- [ ] Prueba con una díada, niveles 1 a 4; ajustar umbral, 1 s y 0,3 s.
- [ ] Colchón: arreglos e instalar la versión de la entrega.

**Si algo se atrasa** (del calendario): un stick y botones en pantalla para el segundo; solo niveles 1 y 2; la simulación de Joaquín como respaldo visual de la pantalla de juego.

## 4. Después de la entrega

Las pantallas ya existen en el paquete; lo que queda es lógica:
- niveles 5 a 7 en `MotorEco` (giro, eco por turnos, mezcla);
- pérdida de stick en medio del juego (`EpuNavegacion.mostrarPerdida` desde `FuenteSticksBle`);
- sesiones pasadas reales en el Home;
- permiso de No Molestar;
- LED del stick como luz del guía (la app le manda órdenes al stick);
- batería en la app;
- icono y nombre «Epu» (EPU-15). Es barato: el logo ya está en `reference/epu_prototipo/assets/logo-epu.svg` y en `ilustraciones/logo_epu.dart`, y se puede adelantar si sobra tiempo.

## 5. Jira

| Ticket | Qué lo cierra |
|---|---|
| EPU-11 Probar nueva placa | Hecho el 18-11 con un stick (§7); falta repetirlo con los dos sticks |
| EPU-5 Nombres BLE | Hecho: firmware `Epu-Adulto` / `Epu-Niño` y la app los acepta |
| EPU-6 No aparecen en Bluetooth | Los sticks usan BLE y la app conecta directo: no aparecen en Ajustes → Bluetooth para vincular, y no hace falta. La app los encuentra y conecta (18-11). Confirmar con el equipo y cerrar |
| EPU-14 Nuevo flujo | Las pantallas vienen en el paquete; se cierra con `FuenteSticksBle` + `MotorEco` (jueves y viernes) |
| EPU-15 Icono | Después de la entrega, o antes si sobra tiempo |
| EPU-7, EPU-8 | Hechos y en GitHub (`5315a9f`) |

## 6. Dudas abiertas

1. ~~Partitura obligatoria o guía libre~~: **libre**, confirmado el 18-11 (§1).
2. **«Quietos» (nivel 2):** se prueba con **1,4 s** (lo que tarda en llenarse la franja amarilla), en vez de los 0,3 s generales. Ajustable el sábado.
3. **Sonido:** se prueba con `audioplayers`, como viene; si el trozo se oye tarde, se pasa a `flutter_soloud`.
4. **Calibración en cada nivel:** con el ICM-42688-P **no hace falta por el sensor** (ver §8). Se deja la pantalla «Calibren los sticks» porque toma la postura de cada persona como centro; si en la prueba molesta, se acorta a 1 s.
5. **«Stick del padre» / «adulto»:** el diseño usa las dos palabras en la misma pantalla (Preparación 4). Para Joaquín.
6. **Nombre con «ñ»:** `Epu-Niño` funciona en BLE; si algún teléfono lo muestra mal, el firmware usa `Epu-Nino` (la app ya acepta los dos).
7. **Segundo stick:** cargarle el mismo firmware con `STICK_ROLE = 'B'` y repetir el diagnóstico.

## 8. El paquete de Joaquín frente a Figma (18-11-2026)

Se corrió el paquete solo (app aparte `cl.epu.epu_eco`) en el moto g34 y se comparó cada pantalla con su marco de Figma, lado a lado.

- **Textos:** los 90 de las vistas de Figma están en el paquete; 34 se arman con variables («Nivel N de 7 · …», «Marimba · 8 segundos · 4 trozos») y también coinciden.
- **Colores:** los 20 del kit de Figma, idénticos.
- **Pantallas iguales:**
  - Inicio, Permisos, Conecta los sticks (conectando y conectados), Quién usa cada stick;
  - Home, Calibrar;
  - Juego (borde del que sigue, posiciones y desenfoque casi al píxel) y El recuerdo.
- **Error encontrado y corregido** (en la copia de prueba; se aplica al integrar): las manos se salían de su dibujo y los brazos cruzaban el texto en **Elegir nivel**, **Antes del nivel** y **Quién guía**. Un `<svg>` recorta lo que sale de su caja y el `CustomPaint` de Flutter no. Arreglo: `ClipRect` en `LienzoSvg` (`ilustraciones/preparacion.dart`) y en `MiniaturaNivel` (`pantallas/eco_niveles.dart`). Verificado en el teléfono; las 12 pruebas del paquete siguen pasando.
- **Diferencia de Figma, no del paquete:** en «Sin interrupciones» el anillo es punteado en el prototipo y en el paquete (`stroke-dasharray="0 13"`) y continuo en Figma, que no dibuja ese punteado. Se deja punteado.
- **Diferencias esperables:**
  - la barra de estado del teléfono, que Figma no tiene;
  - el teléfono mide 360 dp de ancho y Figma 390, así que todo se ve un poco más chico en proporción.

**Calibración y el ICM-42688-P:**
- Con el MPU6050 la calibración era necesaria: el giroscopio del stick B marcaba 41 °/s quieto y el acelerómetro medía un 15 % de más.
- El ICM marca < 0,7 °/s y \|g\| 1,016, y la inclinación se mide contra la gravedad, así que el sensor no necesita calibración.
- Lo que sí aporta el cero es la **postura**: si alguien sostiene el stick 10° inclinado, sin cero quedaría a mitad de camino del umbral de 20°.

## 7. Placa nueva frente al MPU6050 (18-11-2026)

**Stick P2** (XIAO ESP32-C3 + ICM-42688-P por SPI: CS GPIO5, SCK GPIO4, MISO GPIO6, MOSI GPIO10, LED GPIO21; MicroPython 1.29). Su firmware de prueba («P2 - Adulto», Bluefruit) quedó respaldado en `firmware/epu_stick/respaldo_p2/`.

**MPU6050 (sticks A y B):** sale de las trazas de `test/balancin_v2/golden/` con `tools/trace_stats.py`, tomando su segundo más quieto.

| Medida | MPU6050 (A / B) | ICM-42688-P (P2) | Qué significa |
|---|---|---|---|
| \|g\| quieto (debe ser 1,000) | 1,14 / 1,16 | **1,016** | El MPU6050 medía ~15 % de más; afecta los grados de inclinación |
| Sesgo del giroscopio quieto | hasta 6 °/s / **41 °/s** en un eje | **< 0,7 °/s** | El stick B «giraba» solo a 41 °/s; la app lo compensaba calibrando |
| Ruido del acelerómetro | 8–14 mg (en la mano) | **0,6–1,3 mg** (en la mesa) | 10 veces menos, aunque la condición no es la misma |
| Ruido del giroscopio | 0,6–1,3 °/s (en la mano) | **0,02–0,03 °/s** (en la mesa) | ídem |
| Ritmo del sensor | 100/s marcado por el ESP32 | **100,0/s** marcado por el propio sensor (aviso de dato listo) | Sin muestras repetidas ni saltadas |
| Lectura | I2C | SPI: 0,5 ms (1 MHz), 0,34 ms (8 MHz) | 1 MHz alcanza: lo demás es el intérprete |

**Enlace Bluetooth** (moto g34, app 2.0.0-dev.22, stick quieto en la mesa, 60 s: `test/balancin_v2/golden/epu_p2_reposo_ble.trace`):

| Medida | MPU6050 A, chequeo bueno (05-11) | MPU6050 A, con cortes (05-11) | P2 (18-11) |
|---|---|---|---|
| Datos por segundo | 100,0 | 76,6 | **100,2** |
| Huecos > 30 ms | 0 | 16 (hasta 1 s) | **0** |
| Retraso relativo mediano / p95 | 8 / 16 ms | 7 / 18 ms | 22 / 40 ms |
| Cortes > 150 ms al llegar | 0 | 16 | **0** |

Se conecta a la primera (MTU 185, intervalo 15 ms). El retraso un poco mayor es esperable: llegan 3 muestras por paquete, o sea uno cada 30 ms. Sigue muy por debajo de lo que se nota.

**Falta:** repetir con el stick **en movimiento y en la mano**, y con **los dos sticks a la vez**, que es cuando aparecían los cortes. Para eso hace falta el segundo stick.

**Cómo sacar una traza sin compartirla:** desde la dev.22, el banco guarda una copia de cada traza en `Android/data/cl.balancin.prototipo/files/registros/`. Se baja con `adb pull` (en Git Bash, con `MSYS_NO_PATHCONV=1`) y se mide con `python tools/trace_stats.py <traza>`.

**Compilar el APK en este PC:** si Gradle falla con «Unable to establish loopback connection», definir `JAVA_TOOL_OPTIONS=-Djdk.net.unixdomain.tmpdir=C:\tmpj`.

## 9. Nombres definitivos y APK para otros teléfonos (18-11-2026)

- **Nombres de los sticks (EPU-5):** **«Epu - adulto»** y **«Epu - niño»**, con espacios. La app acepta también los del primer firmware («Epu-Adulto» / «Epu-Niño»). P2 cargado y reconectado; P1 cargado.
- **P1 sin sensor tras la recarga: contacto físico intermitente.**
  - Diagnóstico sin Bluetooth (18-11): en una pasada el sensor respondió bien a veces (0x47, más a 100 kHz que a 1 MHz) y a veces con basura (0x00, 0x03, 0x07).
  - En la pasada siguiente, con el mismo programa, respondió **0 %** a todas las velocidades (50 kHz a 1 MHz) y en los dos modos SPI.
  - Desconectarlo no lo arregló.
  - Conclusión: un cable de alimentación, CS o datos hace mal contacto en el P1. **Para Simón.**
  - El firmware ahora reintenta cada 2 s (luz parpadeando rápido) en vez de trabarse, así que el P1 se recupera solo cuando el contacto vuelve. Además, el P1 no acepta escritura por USB mientras corre un programa: para cargarle firmware hay que borrarlo con esptool y subir `main.py` antes de que arranque.
- **APK para probar en otros celulares y mandarle a Joaquín:** `entregas/Epu-2.1.0-dev.7.apk` (sin niño simulado ni registro). Las APK no van al repo (`.gitignore`). EPU-5 y EPU-6 vuelven a «En curso» para probar en otros teléfonos.
- **Otros teléfonos (18-11, APK dev.7):**
  - Xiaomi: «Conceder permisos» no encendía el Bluetooth y la búsqueda fallaba sin aviso.
  - Tablet Samsung (Android 16): la primera vez no conectó y el stick quedó parpadeando. Después conectó sin problemas, también con la Ubicación apagada y el stick a batería: **no era ni la Ubicación ni la batería**, y no se repitió. Sospecha: otro teléfono con la app abierta tenía tomado el stick (cada stick acepta un solo teléfono). Para el sábado: la app abierta en un solo teléfono cerca de los sticks.
  - **Arreglo en dev.8** (`FuenteSticksBle.prepararBluetooth`, canal `epu/sistema` en `MainActivity.kt`): pide encender el Bluetooth con el aviso del sistema y, en Android 11 o anterior, si la Ubicación está apagada abre su ajuste. Se revisa al tocar «Conectar sticks» y cada dos búsquedas fallidas.
  - **Probado (18-11):** en el Xiaomi, la tablet Samsung y el moto g34 el stick se detecta y conecta de inmediato. La revisión de Ubicación solo aplica en Android 11 o anterior; en Android 12 o más nuevo no hace falta (probado en la tablet con Android 16). EPU-5 y EPU-6 cerrados. APK en `entregas/Epu-2.1.0-dev.8.apk`.
- **Samsung A55 de Simón (20-11, dev.8):** la app decía «Bluetooth apagado» estando encendido y conectaba a ratos, con cable y a batería. Dos causas en el código:
  1. `flutter_blue_plus` guarda el primer estado del Bluetooth que lee; si fue antes de tener el permiso, queda en «no listo» para siempre. La app pedía encenderlo y se negaba a buscar. **Arreglo:** el estado se pregunta a Android (`bluetoothEncendido` en el canal `epu/sistema`); lo usan la búsqueda (`StickHub.bluetoothEncendido`) y el aviso de encender.
  2. Cada intento de conexión tenía 3,5 s; los Samsung suelen tardar más la primera vez. **Ahora 10 s** (`EspDeviceController`).
  - dev.9 en `entregas/Epu-2.1.0-dev.9.apk`. **Sin probar en el A55 todavía.**

## 10. Tickets del 21-11 (EPU-17 a EPU-28)

Joaquín cargó 12 tickets nuevos y rehízo la página de Figma (ahora `745:1064`). **EPU-22 manda sobre las sesiones** (cada nivel terminado es una sesión); EPU-23 (Home solo con «Jugar») queda en espera hasta hablarlo con Joaquín, porque quita «Repasar la preparación», la única forma de vincular un stick nuevo.

**Hechos el 23-11 (2.1.0-dev.10), comprobados en el teléfono contra Figma:**
- **EPU-26:** «Comenzar» bloqueado 4 s.
- **EPU-25:** franja de pista (lila, coral y amarilla) con los valores exactos de Figma: opacidad .6 → .34 → .14 → .05 → 0 en 0 / 0,8 / 2 / 3,2 / 4,4 % del alto (arriba y abajo) y en 0 / 1,8 / 4,4 / 7 / 9,6 % del ancho (lados). La franja ancha de «sostener» no cambia.
- **EPU-19:** «juntos» con degradado lila → naranjo → lila que avanza en ciclos de 10 s; quieto con «Quitar animaciones».
- **EPU-24:** calibrar con las manos de «Quién guía», flechas punteadas y anillos (viewBox 120 × 110, medidas tomadas de la captura de Figma). Texto nuevo: «con la luz al frente tuyo».

**Límite de Figma:** el plan gratuito agotó las consultas de la herramienta; para «Tu archivo» y el recuerdo nuevo hará falta más acceso, capturas o el paquete Flutter actualizado de Joaquín.

- **EPU-15 (23-11, dev.11):** icono de la app = isotipo de Joaquín tal cual (`reference/epu_branding/epu-isotipo-color.svg`), renderizado con Edge sobre Lino #EFECE5 (icono adaptable con margen para que ningún recorte lo corte). Visto en el moto g34.
- **EPU-27 (orientación del niño):** queda como está. Frente a frente, el adelante del niño es el borde de abajo de la pantalla; Joaquín no lo había considerado.
- **EPU-24 queda en curso:** las flechas y anillos se ubicaron midiendo la captura de Figma (sin coordenadas exactas por el límite); lo revisa Joaquín.

**Siguen:** EPU-22 → EPU-20 → EPU-21 → EPU-18 («Tu archivo» y la huella), EPU-17 (LED desde la app), EPU-28 (interruptor).


**23-11 (2.1.0-dev.12):**
- **EPU-23 cerrado:** el Home ya no muestra «Sesiones pasadas» (las sesiones van a «Tu archivo», EPU-20). **Se deja «Repasar la preparación»**, acordado con Joaquín: permite repetir el onboarding y vincular sticks.
- **Alerta de desconexión (reporte de Simón):** si un stick pasa **2 s sin mandar datos** en medio del juego (apagado, sin batería o fuera de alcance), se detienen los sonidos y se abre la pantalla «Se perdió un stick» de Joaquín (`JuegoEcoReal.alPerderStick` → `EpuNavegacion.mostrarPerdida`). Antes nadie la llamaba. Pruebas en `test/epu/juego_eco_real_test.dart`. **Falta probarla con los sticks** (apagar uno en medio de un nivel).
- **Retraso del P1 (niño):** pendiente de los datos de Simón (banco de pruebas: Hz, retraso y cortes; líneas `[STATS]` en Thonny). Hipótesis: el SPI del P1 a 1 MHz pierde lecturas; el arreglo sería bajarle la velocidad.

## 11. Paquete 0.3 de Joaquín integrado (26-11-2026, 2.1.0-dev.13)

Joaquín entregó la versión 0.3 de su paquete (`reference/epu_eco_flutter`, con `CAMBIOS.md`; la 0.1 quedó en `reference/epu_eco_flutter_legacy`). Se copió sobre `lib/epu` y se volvieron a poner los ganchos de integración.

- **EPU-18 · recuerdo «huella»:** su dibujo, tal cual. **Se dibuja con lo que jugaron:** `MotorEco.pasosJugados` (tipo del paso + borde que eligió el guía, p. ej. `S:F`) entra a `DatosHuella.de` en vez de `NivelEco.pasos`. Con la simulación, la partitura.
- **EPU-20 · marcador:** el suyo; el recuerdo guarda nivel, fecha y pasos.
- **EPU-21 · «Tu archivo»:** el suyo; cada recuerdo/sesión abre su propio dibujo (`EstadoEco.pasosVista`).
- **EPU-22 · sesiones:** una por nivel terminado, con minutos reales, trozos y pasos. Reemplaza a `ProgresoEpu` (borrado).
- **Guardado:** `EstadoEco.archivoJson()` en `shared_preferences` (`epu_archivo`); del guardado antiguo (`epu_progreso`) se rescatan los niveles completados.
- **«Quién va en cada lado» (0.3):** 5 s al empezar; el juego real y el aviso de stick perdido parten en `_empezar()`.
- **«Repasar la preparación»** se mantiene como enlace bajo «Jugar» (Joaquín lo había quitado).
- **Modos para revisar sin sticks:** `--dart-define=EPU_SIMULADO=true` (tiempos de `SimulacionEco`, guarda aparte en `epu_archivo_simulado`) y `EPU_DEMO=true` (archivo lleno de ejemplo, no guarda).
- Capturas para Joaquín en `entregas/capturas_joaquin/` (con `LEEME.md`). **Falta probar con los sticks** un nivel completo (pasos jugados reales, aviso de pérdida después de los 5 s).

## 12. Retraso del stick (EPU-29) y stick final (30-11-2026, 2.1.0-dev.14)

- **El retraso no era de la placa.** Joaquín vio que en el Samsung S24 Ultra se arreglaba borrando los datos de la app y reiniciando el Bluetooth, y que «saltaba» de stick. Causa probable: con un intervalo de conexión lento, los paquetes se acumulan en la cola del stick; llegan todos (~100 Hz) pero cada vez más tarde. La app solo reaccionaba si llegaban pocos por segundo (< 70 Hz).
- **Arreglo:** `VigiaRetraso` (`lib/balancin/platform/vigia_retraso.dart`) mide el retraso de cada stick (llegada − `t_ms`, sobre el mínimo de la conexión). Con > 150 ms durante 1,5 s pide la conexión rápida; si a los 4 s sigue, reconecta ese stick (máx. una vez cada 20 s). Mientras reconecta por retraso, el juego no muestra «Se perdió un stick» (`FuenteSticksBle.reconectandoPorRetraso`).
- **Probado en el moto g34** con `--dart-define=EPU_PROVOCAR_RETRASO=true` (cola artificial que crece hasta 600 ms en la primera conexión; `EPU_PROVOCAR_DESDE_MS` para que empiece en medio de un nivel): detectó 400–460 ms, pidió conexión rápida, reconectó en ~0,5 s y el nivel siguió. **Falta confirmarlo en el S24 Ultra** con el retraso real.
- **Stick final** (placa `ac276e834208`): mismo cableado que la P1, MicroPython 1.29, firmware del repo (el que usaba el compañero era idéntico). Registrado como **adulto** en `PLACAS`. Autodiagnóstico: 100,7 lecturas/s, ruido 0,8 mg, |g| 1,005. Falta comprobar los ejes con el stick en la mano y los pines del LED y del interruptor (EPU-17, EPU-28).

## 13. Stick final: ejes, luz (EPU-17) e interruptor (EPU-28) (30-11-2026, 2.1.0-dev.15)

- **Ejes:** medidos en la mano: derecho = +Y del sensor, adelante = +Z, derecha = −X → `EJES_DE_CANTO`, como la P2. Sin cambios.
- **Luz (EPU-17):** GPIO21 confirmado. El firmware acepta por el RX del UART `LED,auto|fija|apagada|parpadeo|saludo` (parpadeo cada 0,7 s, como la pantalla); saluda con 3 destellos al conectarse y vuelve a `auto` al desconectarse. La app (`FuenteSticks.luz`, `BleStickLink.luz`) pone a parpadear al que guía en «Quién guía», a los dos mientras calibran, y al guía mientras elige en el juego; al salir, `auto`. Probado en el moto g34: el stick recibió `parpadeo` en «Quién guía», `auto` al terminar de calibrar y `parpadeo`/`fija` en el juego.
- **Interruptor (EPU-28):** no cambia ningún GPIO libre (2, 3, 4, 8, 9, 20) al moverlo con USB conectado: está en la línea de la batería. Falta probarlo a batería.
- **A batería (30-11):** primera prueba: el stick se trababa tras «sensor ok» (la consola USB se llena sin un host leyendo y el `print` bloquea). Arreglo: `log()` solo imprime si hay un host USB (contador SOF `0x60043024` del USB Serial/JTAG); y `bitacora.txt` en la placa anota cada arranque y hasta dónde llega (se imprime al arrancar con USB). Segunda prueba: **la placa no arrancó ni una vez a batería** (ningún arranque con «usb 0») → revisar carga de la batería y cableado (BAT+/BAT− y el interruptor) con tester. El interruptor no llega a ningún GPIO libre.
- **Tercera prueba a batería (30-11, firmware sin `print`):** la bitácora muestra dos arranques seguidos que llegan a «autodiagnóstico ok · antes de encender la radio» y se cortan; el siguiente arranque dice **motivo chip 1 (encendido)**, no 15 (caída de voltaje) ni un reinicio por error de programa. Es decir: al encender la radio Bluetooth la placa **se queda sin alimentación** del todo. El mismo código con USB pasa ese punto siempre. Apunta a la alimentación desde la batería (cableado, protección de la batería o interruptor), no al código. Pruebas sugeridas: el stick con una batería externa USB (power bank) por el USB-C; medir con tester el voltaje en 3V3 al encender.
- **Cuarta prueba a batería (arranque suave a 80 MHz):** pasa el encendido de la radio, se anuncia y conecta (4,7 s), pero ~5 s después se corta (el celular ve el MTU sin respuesta) y no vuelve a arrancar hasta conectar el USB. Patrón de las cuatro pruebas: cada baja de consumo lleva más lejos y siempre se corta al subir el consumo de la radio; el chip registra pérdida total de alimentación. Con USB el mismo código funciona minutos. **Conclusión con pruebas: la alimentación desde la batería no entrega la corriente de la radio** (cableado, interruptor o protección). Siguiente: power bank por USB-C y tester en BAT/3V3; comparar con el cableado de la P2.
- **Prueba de control (01-12):** segundo stick final (placa `e072a11c9aa8`, mismo cableado que el adulto), registrado como **niño**. Con el mismo firmware funcionó a batería: conectado y mandando datos ~30 s sin cortes. El problema es propio del stick adulto. Resumen para Simón: https://claude.ai/artifact/UxuSieVL4v8kD2nqKu7tTo

## 14. Interruptor (EPU-28) y rol del stick (02-12-2026, 2.1.0-dev.16)

- **Interruptor:** Simón lo conectó a **GPIO3**: cerrado a tierra = encendido, abierto = apagado. No se había visto porque las sondas anteriores solo usaban pull-up (y una mezcló lectura analógica); con pull-up + pull-down y la luz como indicador se vio al tiro. El firmware lo lee: apagado 0,3 s → luz apagada, radio apagada y deep sleep con `esp32.wake_on_gpio(WAKEUP_ALL_LOW)`; al encender despierta y reconecta. Solo en las placas finales (`'switch': 3` en `PLACAS`).
- **Rol:** el stick manda `rol,A|B` al conectarse y cada 2 s; la app (`EspDeviceController._soltarPorRol` + `StickHub`) suelta al stick guardado en el rol equivocado, olvida esa MAC y lo adopta en el rol correcto. Antes, una placa que cambiaba de rol se reconectaba por MAC en el lugar equivocado.
- **Roles actuales:** `ac276e834208` = niño, `e072a11c9aa8` = adulto (rearmado de Simón).
- Probado: el niño partió dormido (interruptor apagado), al encender se conectó y la app lo tomó como niño. Falta probar el adulto con el firmware nuevo.

## 15. X para salir del nivel (15-12-2026, 2.1.0-dev.17)

- Pedida por Joaquín: antes había que cerrar la app para volver al selector. X translúcida de 44 px arriba a la derecha en la pantalla de juego, también durante «Quién va en cada lado»; «volver» de Android hace lo mismo. **Pregunta antes de salir** («¿Salir del nivel?», dev.18), con el juego en pausa y la X escondida mientras pregunta (dev.19); no registra sesión ni nivel completado. Pruebas en `test/epu/salir_nivel_test.dart`. **Falta verla en el teléfono.**
- **Niveles 5 a 7:** hechos en dev.18 (§16).

## 16. Niveles 5, 6 y 7 con los sticks (15-12-2026, 2.1.0-dev.18)

Reglas confirmadas por Joaquín el 15-12. **El 5 y el 6 se juegan con los sticks; el 7 se queda con la simulación** (Joaquín, mismo día: su dificultad se escapa de lo contemplado). `MotorEco` sabe jugar los 7; para activar el 7 basta sacarlo de `JuegoEcoReal.simulados`. La simulación ahora se puede pausar (¿Salir del nivel?).

- **5 · Giro (guía el niño):** media vuelta (180°) elige el sentido; después cuentan los grados que avanzan mientras **los dos** giran hacia ese lado, hasta una vuelta (360°). Si para el que sigue, la vuelta queda en pausa; si para el guía 1,5 s, vuelve a elegir. `DetectorGiro` mide el ángulo del vuelco (mínimo 15°) y las luces van por el círculo.
- **6 · Eco (guía el adulto):** va a un borde y vuelve al centro; recién ahí se enciende la franja y el niño repite. Si se movió junto con el adulto no cuenta: tiene que salir del borde y volver a ir.
- **7 · Mezcla (programado, desactivado):** orden fijo de la partitura; en el último trozo guía el niño.
- **Propuesta sin confirmar (nivel 7):** si toca girar y el adulto no gira en 4 s, su luz da vueltas sola como pista. Joaquín no respondió esa duda.
- **Ajustes** en `AjustesEco` (`giroMin`, `giroElegirGrados`, `giroJuntosGrados`, `giroGraciaMs`, `giroPistaMs`).
- **Para probar sin sticks:** `--dart-define=EPU_ROBOTS=true` (dos `JugadorRobot` juegan con el motor real).
- **Falta probar con los sticks:** los valores del giro salen de la animación, no de manos reales.
- **Probado en el emulador (15-12, dev.20 con `EPU_ROBOTS`):** niveles 5 y 6 completos hasta el recuerdo; en el 6 la franja se enciende recién cuando el adulto vuelve al centro; nivel 7 con la simulación. «¿Salir del nivel?» congela el juego y la simulación (1 min abierta), esconde la X, «volver» la cierra y «Salir» no marca el nivel.

### Emulador de Android (para trabajar sin el celular)

AVD `epu`: Android 15, 720 × 1600 a 280 dpi, como el moto g34. No tiene los sticks: usar la versión con robots.

1. Encender: `& "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -avd epu`
2. Instalar: `adb -s emulator-5554 install -r <apk>`
3. Apagar: cerrar la ventana o `adb -s emulator-5554 emu kill`

La X queda en (657, 171) en las capturas del emulador (la cámara simulada baja la barra de estado).
