# Notas de desarrollo — Vantablack Hub / Vantablack Hub

Documento vivo con lo que se construyó, cómo funciona y cómo probarlo. Última actualización: 15-dic-2026.

## 1. Versiones publicadas

| Versión | Qué trae |
|---|---|
| 3.4.1 | Iconos Lucide, paneles con relieve, voz Sharvard, filtro de eco de fuentes, motor Z (ChatML), arreglo de etiquetas de emoción |
| 3.5.0 | Motor Z portable (zia): Llama 3 y DeepSeek corren en Z; autoverificación; temperaturas más bajas |
| 3.5.1 | Debate entre voces (código/razonamiento); actualización automática operativa; web de la app; cachés de CI |
| 3.6.0 | Z Imagen (imágenes locales), Estudio de imágenes, sprites de Vantablack Hub con IA, Modo Live rápido |
| 3.6.1 | Arreglo urgente: autoverificación y debate pasan a ser opcionales (desactivados por defecto): duplicaban o triplicaban el tiempo y ocultaban la respuesta mientras se generaba |
| 3.6.2 | **Arreglo del texto incoherente**: bug en el muestreo del motor Z (el mayor logit se sobrescribía y la distribución salía inf); con temperatura > 0 el modelo elegía tokens casi al azar. Verificado: respuestas coherentes con los parámetros reales de la app |
| 3.7.0 | Compatibilidad con tarjetas de memoria externas (SD / USB) para modelos de texto e imágenes |
| 3.8.0 | Widget del zorrito animado para la pantalla de inicio y GIF de la mascota |
| 3.8.1 | Botón para fijar el widget del zorrito desde la app (Android `requestPinAppWidget`) y diagnóstico de widgets |
| 3.9.0 | Wikipedia sin conexión (paquete compacto de 2,8 GB, búsqueda por título e índice de texto, descarga reanudable) |
| 3.9.1 | Rendimiento del motor Z: caché de prefijo (primer token de 23 s a 1,6 s en preguntas siguientes), núcleos más rápidos, SDOT en arm64 y reparto dinámico de hilos (ver 5f) |
| 3.10.0 | PC: motor con la tarjeta gráfica (llama-server + Vulkan) y firma de código del zip de Windows (CI) |

La próxima versión (rama `claude/revisar-app-loqmst`) incluye **Z Imagen** y el **Modo Live rápido** (secciones 4 y 5).

## 2. Motor Z (privado, NDA)

El código del motor vive en el repo privado `gustavo45a/Z-proyect` y **nunca** se sube a este repo público. El CI lo clona con el secreto `Z_PROYECT_TOKEN`, compila y borra las fuentes (`Remove Z engine sources`).

* `zia_kernel/zia_engine.c` — motor de texto portable (libc + OpenMP, NEON/SSE2): llama/qwen2/qwen3, GGUF Q2_K–Q8_0/F16/BF16/F32, BPE completo, `rope_freqs` de Llama 3.x. API `z_for_ia_*`. Verificado con Qwen 0.5B, Llama 3.2 1B y DeepSeek-R1 1.5B.
* `zia_kernel/zia_image.c` — generación de imágenes (sección 4).
* Puente: `android/app/src/main/cpp/zbridge.c` (JNI, sin código del motor) → `ZEngine.kt` → canales `hub/zengine`, `hub/zimage` → `ZEngineService` / `ZImageService`.
* `CMakeLists.txt` compila la librería real solo si existe `z-engine/zia_kernel/zia_engine.c` y la ABI es arm64; si no, una librería vacía que se declara "no disponible" y la app usa llama.cpp.
* `HybridBackend`: con el motor tipo 2 envía a Z los modelos ChatML, Llama 3 y DeepSeek con su plantilla; si Z falla o no soporta el modelo, cae a llama.cpp.

Ramas en Z-proyect: `claude/zia-motor-portable` (PR #4, texto) y `claude/zia-imagen` (texto + imágenes). El CI prueba primero `claude/zia-imagen`.

## 3. Respuestas más precisas

* **Autoverificación**: borrador oculto → revisión → respuesta final (`Orchestrator.verificationPrompt`). Ajuste en el panel del orquestador. No aplica a saludos (rol *quick*).
* **Debate** (código y razonamiento): borrador → crítico (objeciones o `SIN FALLOS`) → síntesis que acepta o rechaza cada objeción. Si el crítico no objeta, se entrega el borrador.
* Temperaturas por rol: general 0.35, código 0.2, razonamiento 0.4, rápido 0.5.

## 4. Z Imagen (imágenes 100 % locales)

Pipeline completo de difusión **SD-Turbo** escrito en C dentro del motor Z (no usa otros motores):

1. Tokenizador CLIP (BPE, `vocab.json` + `merges.txt`).
2. Codificador de texto OpenCLIP-H (23 capas, 1024 dim).
3. UNet de SD 2.1 (conv, GroupNorm, atención propia + cruzada con GEGLU) con scheduler Euler "trailing" de 1 paso (SD-Turbo no usa guidance).
4. Decodificador VAE.

Detalles de implementación: lee los `.safetensors` fp16 por `mmap` sin convertir; convierte a f32 capa por capa; GEMM con bloques y OpenMP; convolución por im2col en bandas (≤ ~64 MB); atención por bloques de consultas.

**Medidas en x86 (4 hilos)**: 256 px ≈ 18 s, 384 px ≈ 35 s, 512 px ≈ 73 s, 1 paso; memoria máxima ≈ 2,9 GB a 384 px (incluye los pesos mapeados). En la tablet será más lento: por eso hay tamaños 256/384/512 y cancelación.

**Prompts**: el modelo de imágenes entiende mejor inglés. El *Estudio de imágenes* traduce y enriquece la descripción con el modelo de texto que ya está cargado (opción "Mejorar con IA").

**Archivos del modelo** (`stabilityai/sd-turbo`, ~2,6 GB, descarga reanudable por archivo a `Documentos/zimage/sd-turbo`): `tokenizer/vocab.json`, `tokenizer/merges.txt`, `text_encoder/model.fp16.safetensors` (681 MB), `vae/diffusion_pytorch_model.fp16.safetensors` (167 MB), `unet/diffusion_pytorch_model.fp16.safetensors` (1,73 GB).

Probar en Linux: `gcc -O3 -fopenmp zia_image.c test.c -lm` (ver `zia_image.h`).

Pendiente / ideas: kernels NEON a mano para el GEMM, pesos fp16 sin conversión, más pasos (2–4) para más calidad, img2img.

## 5. Modo Live

Problemas encontrados en `live_mode_screen.dart`:

| Problema | Efecto | Arreglo |
|---|---|---|
| Silencio de fin de frase 1,6 s + `pauseFor` 2 s | La mayor parte de la espera | 0,9 s (0,55 s si la frase parece completa) y `pauseFor` 1,5 s |
| Llamaba **directo a llama.cpp** | Con el motor Z activo en el chat, el Live no encontraba el modelo cargado o cargaba otro | Usa el mismo `Orchestrator` (Z/llama.cpp, selección y carga de modelo) que el chat |
| Sin historial | No recordaba de qué se hablaba | Historial de los últimos 8 mensajes |
| Respuestas largas | Tarda en generar y en hablar | Se pide 1–3 frases por voz |
| Voz frase a frase | Pausa de síntesis entre frases | `speakStream`: la voz neuronal sintetiza la siguiente frase mientras suena la actual |
| Primera frase esperaba el punto | Retraso hasta la primera voz | La primera frase sale en la primera coma si ya hay ≥ 18 caracteres |
| STT sin idioma fijo | Menos precisión | Se fija el idioma español (`es_*`) |

Sin orquestador (pruebas o uso aislado) el Live conserva el camino anterior.

## 5b. Sprites de Vantablack Hub

`HubSpriteService.generateAllSprites` ahora dibuja los 5 sprites con **Z Imagen** (usa `visualPrompts`, misma semilla en todos para que Vantablack Hub se parezca entre emociones) cuando el motor y el modelo de imágenes están instalados; si no, o si falla una emoción, usa el dibujo procedural de siempre (instantáneo). Al terminar libera el modelo de imágenes. Botón: ☰ → ajustes de Vantablack Hub → *Sprites locales*.

## 5c. Tarjetas de memoria externas (SD / USB)

`StorageService` detecta los volúmenes extraíbles con `getExternalStorageDirectories()` y usa la carpeta propia de la app en cada uno (`Android/data/<app>/files`): **no necesita permisos**. Ajuste: panel del orquestador → *Almacenamiento de modelos* (interno o tarjeta). Los modelos nuevos (texto e imágenes) se guardan en el destino elegido; los ya descargados se encuentran donde estén (se busca en todas las ubicaciones). Si la tarjeta elegida se quita, se vuelve al almacenamiento interno. Los motores (Z y llama.cpp) abren el archivo por ruta, así que cargan desde la tarjeta sin cambios (algo más lento según la tarjeta). Pendiente: mover modelos entre ubicaciones desde la app y mostrar espacio libre.

## 5d. Widget del zorrito (pantalla de inicio)

**Limitación**: los widgets de Android (`RemoteViews`) no pueden reproducir GIF. Solución: los 28 cuadros van como imágenes dentro de un `ViewFlipper` (`res/layout/fox_widget.xml`, `autoStart`, `flipInterval` 2000 ms; `fox_widget_fast.xml` a 450 ms) que anima el propio lanzador: arranca al agregar el widget, se pausa con la pantalla apagada y se reanuda al volver, y no hay servicio, alarma ni `updatePeriodMillis` (batería ≈ 0). `FoxWidgetProvider.kt` solo asigna el toque que abre la app.

* Dos widgets en el selector: **Zorrito** (1 cuadro cada 2 s) y **Zorrito (rápido)** (0,45 s).
* Cuadros de 320×320 en `res/drawable-nodpi/fox_frame_01..28.png` (~22 KB cada uno, ≈ 11,5 MB decodificados en el lanzador). Fondo `#5B2A86` y esquinas del sistema (`system_app_widget_background_radius` en Android 12+, 16 dp antes); la imagen se ajusta (`fitCenter`) sin deformarse ni cortarse; 2×2 y redimensionable.
* Los GIF (480×480, 28 cuadros, bucle infinito, paleta global): `docs/mascota/zorrito_2s.gif` y `docs/mascota/zorrito_rapido_0.45s.gif`.
* Los cuadros y los GIF se generan con `scripts/zorrito/generar_zorrito.py` (Pillow, dibujo vectorial a 4× y reducción): `python3 scripts/zorrito/generar_zorrito.py salida/`.

**Fijar el widget desde la app** (3.8.1): menú ☰ → *Widget Zorrito*. Usa `AppWidgetManager.requestPinAppWidget` (canal `hub/widget`, `WidgetChannel.kt`) para que el lanzador muestre el cuadro "Agregar widget" sin pasar por la lista de widgets (en One UI la lista a veces no lo muestra). Antes consulta al sistema (`getInstalledProvidersForPackage`): si Android no registra el widget, o el lanzador no admite fijar, la app lo explica en vez de fallar en silencio.

## 5e. Wikipedia sin conexión

Idea: dar datos reales al modelo (RAG). No lo hace más listo razonando, pero sí mucho más exacto con los datos y las alucinaciones bajan.

* **Paquete propio y compacto** (no el ZIM de Kiwix, 13 GB): `scripts/wikipack/build_wikipack.py` lee el texto limpio de `wikimedia/wikipedia` (Hugging Face, volcado 2023-11-01) y genera una base SQLite (formato 2): `a` (título/bloque), `blocks` (32 artículos comprimidos juntos con zlib: ~38 % del texto; comprimir por bloques ahorra ~20 % frente a artículo por artículo), `f` (índice FTS5 sin contenido: título + primeros 900 caracteres), `meta`. Se quitan secciones finales (Referencias, Enlaces externos…), esbozos de menos de 180 caracteres y se conservan como máximo 12 000 caracteres por artículo. Sin librerías nativas: la app descomprime con `dart:io` (zlib) y consulta con `sqlite3` + `sqlite3_flutter_libs` (FTS5).
* **Búsqueda** (`lib/services/wiki/wiki_search.dart`): palabras clave sin acentos ni palabras vacías → FTS5 con `bm25` (título pesa 10×) en AND y, si faltan resultados, en OR → se descomprime solo el bloque del resultado → se eligen los 2 párrafos con más palabras clave. Se ejecuta en un isolate (2–12 ms en pruebas).
* **Orquestador**: en preguntas de datos (`WikiSearch.looksFactual`) del rol general, los pasajes entran como fuentes numeradas (con cita) junto a las de internet. Ajuste "Usar en las respuestas" y descarga/borrado en el panel del orquestador (`wiki_pack_picker.dart`).
* **Descarga** (`WikiPackService`): partes de < 1,9 GB desde la release `wikipack-es` (pre-release, para no ser la "última" que usa la actualización), verificación de tamaño y SHA-256 por parte, reanudable, a la ubicación elegida (tarjeta SD incluida).
* **Construcción**: workflow `Build Wikipedia pack` (manual). Publica `wikipack_es.json` y `wikipack_es.db.001…`.
* **Medido** (construcción local completa, volcado 2023-11-01): **1 712 915 artículos**, 4,4 GB de texto → **2,84 GB** (bloques 1,74 GB + índice de texto 0,94 GB + títulos). Construcción ≈ 14 min. Consultas de 16 a 170 ms en x86 (la primera en frío ~130 ms).
* **Calidad**: además del índice de texto, se buscan los **títulos exactos** que aparecen en la pregunta (grupos de 1–6 palabras, columna `norm` con índice): "capital de Mongolia" → *Mongolia*, "Don Quijote de la Mancha" → ese artículo. Sin esto salían artículos tangenciales ("Pena capital en Mongolia"). En 8 preguntas de prueba el artículo correcto salió primero en las 8.
* Límites: solo español; datos de una fecha concreta; no mejora el razonamiento; hasta 2 fuentes por pregunta.

## 5f. Rendimiento del motor Z (sin tocar memoria ni calidad)

Medido con Llama 3.2 1B Q4_K_M (el formato de los modelos del catálogo), prompt de ~270 tokens, 4 hilos en x86:

| | Antes | Ahora |
|---|---|---|
| Primer token, 1.ª llamada | 48–62 s | **23 s** (2,1×) |
| Primer token, llamadas siguientes (mismo prefijo) | 48–62 s | **1,6 s** (~35×) |
| Generación | 2,5–3,4 tok/s | 3,6–4,1 tok/s |
| 1 hilo: procesar el prompt | 2,8 tok/s | 6,7 tok/s (2,4×) |
| 1 hilo: generar | 0,9 tok/s | 1,5 tok/s (1,7×) |

Qué se cambió (`zia_kernel/zia_engine.c`, repo privado):

1. **Caché de prefijo**: el K/V del prompt anterior se conserva y solo se procesa lo que cambia (texto del sistema, historial, contexto). El resultado es idéntico a recalcularlo todo. Ahorra memoria: ninguna (el K/V ya estaba reservado); la lista de tokens ocupa `contexto × 4 B`.
2. **Producto punto de los pesos K-quant**: acumulación vectorial (sin suma horizontal por cada 16 valores) y 4 vectores de activación a la vez.
3. **arm64: instrucción SDOT** (producto punto int8 en una instrucción), elegida *en ejecución* (HWCAP) y solo si pasa una autoprueba contra el núcleo base; si la CPU no la tiene, se usa el núcleo base. `z_for_ia_kernel()` dice cuál se está usando.
4. **Reparto dinámico entre hilos** (`schedule(dynamic, 8)`): en CPU con núcleos grandes y pequeños (casi todos los móviles) el reparto fijo hacía esperar a todos al más lento.

Verificación: salida idéntica a la del motor anterior en 4 prompts (incluidos los de caché reutilizada); el código arm64 se probó con un emulador (qemu): con SDOT (`arm64-sdot`) y sin SDOT (`base`) responde igual que x86. **No hay medidas de velocidad en la tablet**: el emulador no mide rendimiento. La ganancia de SDOT es teórica (menos instrucciones por producto punto) hasta medirla en el dispositivo.

Pendiente (ideas, aún sin hacer): fusionar el desempaquetado con el producto punto en generación, instrucción I8MM (`smmla`) para procesar el prompt, reordenar los pesos por bloques (como el reempaquetado de llama.cpp), ajustar hilos/afinidad a los núcleos grandes tras medir en la tablet.

## 5g. Motor de PC con la tarjeta gráfica (Windows / Linux)

**Problema**: la versión de PC no usaba la VRAM porque no tenía ningún motor de inferencia. Los modelos los corre el plugin `llama_flutter_android` (solo Android/iOS) y el motor Z solo se compila para Android arm64; el zip de Windows no podía ejecutar modelos.

**Solución**: `llama-server` (servidor oficial de llama.cpp) con la build **Vulkan**, que carga el modelo en la VRAM de NVIDIA, AMD o Intel sin depender de CUDA.

* `LlamaServerManager` (`lib/services/desktop/`): localiza `llama-server` (junto a la app, dentro del zip, o en la carpeta de datos), lo descarga de la última release de llama.cpp si falta, lo arranca en `127.0.0.1` con un puerto libre (`-ngl auto`: tantas capas a la VRAM como quepan; `-np 1` para no repartir el contexto) y espera a `/health`. Si con GPU falla, **reintenta en CPU** y lo dice. Lee de la salida del servidor qué GPU usa y cuántas capas están en la VRAM (`status`).
* `DesktopLlamaBackend`: mismo contrato que el motor de Android. Construye el prompt con la misma plantilla del modelo, lo convierte en tokens con `/tokenize` (sin BOS automático: Llama 3 ya lo trae) y llama a `/completion` en streaming. Cancelar cierra la conexión. Descargar el modelo libera la VRAM.
* Panel del orquestador → *Motor de PC*: interruptor "Usar la tarjeta gráfica (VRAM)", estado (`GPU: 17/17 capas en la VRAM — NVIDIA…`) y botón para descargar/actualizar el motor.
* El workflow de Windows incluye `llama-server` (Vulkan) en el zip (`llama-server/`); si esa descarga falla, la app lo descarga al primer uso.
* Probado con un `llama-server` real compilado en CPU en Linux (`LLAMA_SERVER_BIN` + `LLAMA_TEST_MODEL` en `test/desktop`): arranque, streaming, cancelación y descarga. **La parte de GPU/Vulkan no se pudo probar aquí (no hay GPU)**: depende de `-ngl auto` y del controlador Vulkan del PC.

## 5h. Firma de código del zip de Windows

La advertencia de "descarga peligrosa / editor desconocido" (SmartScreen) sale porque el programa **no está firmado** y porque Windows aún no lo conoce (reputación). El CI (`build_windows.yml`, paso *Sign Windows binaries*) firma el `.exe` y las `.dll` propias con `signtool` cuando existen los secretos `WINDOWS_PFX_BASE64` y `WINDOWS_PFX_PASSWORD`; sin ellos avisa y sigue.

Opciones para obtener el certificado:

1. **Autofirmado (gratis, solo para tu PC)**: `scripts/windows/crear_certificado_local.ps1` crea el certificado y lo instala como de confianza en *ese* PC. Quita el aviso de "editor desconocido" ahí, pero **no en otros equipos**.
2. **Azure Trusted Signing (~10 USD/mes)**: firma real con reputación inmediata; requiere verificar la identidad (persona u organización). Se integra con una acción de GitHub.
3. **Microsoft Store (19 USD una vez)**: empaquetar en MSIX; Microsoft lo firma y no hay aviso de SmartScreen. Pasa por la revisión de la tienda.
4. Certificado OV/EV de una autoridad (≈ 200–500 USD/año): con OV el aviso persiste hasta que la descarga gana reputación; con EV desaparece de inmediato.

Mientras tanto, para abrir el zip sin firmar: clic derecho en el `.zip` → Propiedades → **Desbloquear** antes de extraerlo (o "Conservar" en el navegador y "Más información → Ejecutar de todas formas" en SmartScreen).

## 5i. Nombre e identidad: Vantablack Hub, de Zynoox

El asistente y la app se llaman **Vantablack Hub** y el autor/firmante es **Zynoox**.

**Renombrado** (3.10.0): clases y archivos `Kai*`/`kai_*` → `Hub*`/`hub_*` (`HubPersona`, `HubEmotion`, `HubIcons`, `HubTtsService`, `HubSpriteService`, `HubAvatarView`, `HubSetupScreen`, `HubMarkdown`), textos de la interfaz y el prompt del asistente ("Eres Vantablack Hub…"), canales Flutter↔Android `kai/*` → `hub/*`, biblioteca nativa `libkai_z.so` → `libzynoox_z.so`, propiedad de Gradle `kai.abis` → `hub.abis`, widget "Zorrito", web y README. En Windows el ejecutable pasa de `kai_app.exe` a `vantablack_hub.exe` y la ficha del archivo dice *Empresa: Zynoox*, *Producto: Vantablack Hub*.

**No se renombró, a propósito**:
* `applicationId` / paquete `com.tuproyecto.kai.kai_app` (y los nombres JNI que derivan de él): Android lo trata como la identidad de la app. Cambiarlo la convierte en *otra* app: no se actualizaría encima de la instalada y se perderían los datos.
* La **clave de firma de Android** (y el alias/secretos): la firma debe ser idéntica para que las actualizaciones se instalen. El DN del certificado actual (`O=Kai Assistant`) no se puede cambiar sin una clave nueva; los scripts de generación ya usan `O=Zynoox` para claves futuras.
* Claves guardadas en el dispositivo (p. ej. `kai_voice_profile`): renombrarlas borraría las preferencias. Los sprites antiguos (`kai_*.png`) se siguen leyendo; los nuevos se guardan como `hub_*`.
* El repositorio `kai-assistant` y las URLs de la actualización automática. Renombrar el repositorio lo hace el dueño en GitHub (Settings → Rename; GitHub redirige las URLs viejas) y después se actualizan las URLs.

**Firma de Windows**: el certificado debe tener como sujeto `CN=Zynoox` (`scripts/windows/crear_certificado_local.ps1` ya lo usa) para que Windows muestre "Zynoox" como editor. Ver la sección 5h.

## 6. Actualización automática (OTA)

* La app lee `https://gustavo45a.github.io/kai-assistant/version.json`. **GitHub Pages publica la carpeta `docs/`**, no la raíz: hay que editar `docs/version.json` (y mantener `version.json` de la raíz igual).
* Anunciar una versión: subir `buildNumber` en `docs/version.json` **después** de que la release tenga los APK.
* Necesita el permiso `REQUEST_INSTALL_PACKAGES` (agregado en 3.5.1): la 3.5.0 no puede actualizarse sola, hay que instalar la 3.5.1 a mano una vez.
* Cambios solo en `version.json` o `docs/**` no disparan la compilación.

## 7. CI y cachés

`.github/workflows/build_android.yml`: Flutter 3.47.8 (principal, publica) y 3.50.2 (aviso temprano, puede fallar). Cachés: Gradle, Flutter/pub y ccache (`CMAKE_*_COMPILER_LAUNCHER`). Los APK quedan 30 días como artefacto además de la release. Firma: clave PKCS12 propia (secretos `ANDROID_KEYSTORE_*`); sin clave el CI se niega a publicar en `main`.

## 8. Web de la app

`docs/index.html` (GitHub Pages): descargas, funciones e instalación. Muestra la versión leyendo `docs/version.json`.

## 9. Cómo probar en la tablet (lista rápida)

1. Instalar la versión nueva sobre la anterior (misma firma).
2. **Z Imagen**: menú ☰ → *Imágenes* → descargar el modelo (Wi-Fi) → probar 256 px primero y anotar el tiempo.
3. **Live**: abrir *Modo Live*, hacer 3 preguntas seguidas (¿recuerda el contexto?), medir desde que dejas de hablar hasta que Vantablack Hub empieza a responder.
4. Reportar: tiempos, si hay cierres por memoria en 512 px, y si Llama 3 responde bien por Z.
