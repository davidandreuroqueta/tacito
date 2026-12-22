# Tácito

Una app para macOS, Linux, Windows y tu móvil que graba tus reuniones, las transcribe en tu ordenador y las convierte en notas, tareas y seguimientos.

[English](README.md)

[![CI](https://github.com/davidandreuroqueta/tacito/actions/workflows/ci.yml/badge.svg)](https://github.com/davidandreuroqueta/tacito/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/davidandreuroqueta/tacito)](https://github.com/davidandreuroqueta/tacito/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 14.4+](https://img.shields.io/badge/macOS-14.4%2B-lightgrey)
![Linux](https://img.shields.io/badge/Linux-PipeWire-lightgrey)
![Windows 10 y 11](https://img.shields.io/badge/Windows-10%20%7C%2011-lightgrey)

<img src="docs/images/tour.gif" alt="Recorrido por Tácito: panel en directo, Inicio, Pregunta a Tácito, transcripción, ajustes de IA, plugins y Conecta tu IA" width="800">

Mira [las novedades](https://github.com/davidandreuroqueta/tacito/releases/latest) de la última versión (en inglés).

Tácito detecta cuándo empieza una reunión, pregunta antes de grabar y guarda todo en ficheros normales dentro de una
carpeta tuya. La transcripción se hace en tu ordenador. Lo único que tiene que salir de él es el texto que envías a un
modelo de lenguaje para los resúmenes, y tú eliges qué modelo (o usas uno local).

La documentación de referencia (`docs/`) está en inglés.

## Funciones

- Detecta reuniones en Teams, Meet, Zoom y Slack y pregunta antes de grabar; nunca graba si no se lo dices.
- Graba dos pistas, tu micrófono y el audio de la app de la reunión, sin cambiar tus dispositivos de audio.
- Transcribe en local con whisper.cpp (o MLX Whisper, Parakeet) y distingue a los hablantes con pyannote.
- Te deja escribir notas con marcas de tiempo y pegar capturas de pantalla mientras dura la reunión.
- Muestra un panel en directo con decisiones, tareas y preguntas, y responde a "¿dónde estamos?" con lo transcrito hasta ese momento.
- Escribe un resumen, tareas y un borrador de correo de seguimiento al terminar, a partir de tus notas y la transcripción.
- Se abre en un espacio de trabajo a pantalla completa: Inicio con tus próximas y últimas reuniones, cada reunión con las pestañas Mis notas, Resumen y Transcripción (con hablantes y un reproductor que marca la intervención que suena) y búsqueda con ⌘K.
- Responde preguntas sobre tus reuniones en el panel Pregunta a Tácito ("¿Qué acordamos en mi última 1:1?", "¿Qué tareas siguen abiertas?"), sobre una reunión o sobre todas, citando las reuniones que ha usado.
- Guarda un Diccionario de nombres, productos y siglas que la transcripción debe escribir bien.
- Te deja elegir en Ajustes dónde se ejecuta la IA: tu suscripción de Claude con Claude Code, las API de Anthropic, OpenAI u OpenRouter, o un modelo local con Ollama o LM Studio, con un modelo por tarea, una prueba de conexión y el consumo de los últimos 30 días. Una conversación con Pregunta a Tácito es una sola sesión, así que las repreguntas solo envían lo nuevo.
- Tiene una galería de plugins: los que vienen con Tácito se instalan con un clic y explican qué pueden ver y cuándo actúan, junto a los tuyos.
- Copia un aviso de grabación corto para pegarlo en el chat de la reunión.
- Busca en todas las reuniones y personas con un índice local (SQLite).
- Se amplía con plugins que hablan MCP, como el plugin de Linear incluido, que crea incidencias a partir de las tareas.
- Ofrece tus reuniones a otras herramientas como servidor MCP de solo lectura (`python -m tacito mcp`).

<img src="docs/images/main-window.png" alt="Ventana de Tácito: barra lateral, una reunión con su resumen y el asistente Pregunta a Tácito" width="720">

<img src="docs/images/notes-panel.png" alt="Panel de notas con marcas de tiempo en el margen durante la grabación" width="300">
<img src="docs/images/live-panel.png" alt="Panel en directo con decisiones, tareas, preguntas y accesos rápidos" width="300">
<img src="docs/images/after-summary.png" alt="Resumen posterior a la reunión hecho con las notas y la transcripción" width="300">
<img src="docs/images/settings-ai.png" alt="Ajustes de IA: dónde se ejecuta el modelo, conexión, modelos y consumo" width="460">
<img src="docs/images/plugins.png" alt="Galería de plugins con los incluidos y los personalizados" width="460">

## Linux y Windows

La misma app, con los mismos paneles y los mismos ficheros, vive en la bandeja de Linux y Windows. Tiene sus propios
instaladores: un `.deb` y un AppImage para Linux y un `.exe` para Windows, en la
[última versión](https://github.com/davidandreuroqueta/tacito/releases/latest).

- [Instalarla en Linux](docs/install-linux.md)
- [Instalarla en Windows](docs/install-windows.md)
- [Cómo está hecha, qué consume y qué cambia respecto al Mac](docs/desktop.md)

Espera en la bandeja con menos de 20 MB de memoria y sin gastar CPU. El resto de esta página trata de la app de Mac;
las funciones, la privacidad, la configuración y los plugins son iguales en los tres sistemas.

<img src="docs/images/desktop/dark.webp" alt="Tácito en Linux en modo oscuro: Inicio, una reunión, los ajustes de IA y los paneles" width="720">

## En tu móvil

Las reuniones alrededor de una mesa tienen su propia app, para iPhone y Android. Pulsas Grabar, dejas el móvil en la
mesa y escribes notas; la transcripción se hace en el móvil, sin internet y sin cuenta. Después envías la reunión a tu
ordenador en un solo fichero, y allí es una reunión como las demás, con sus voces y su resumen.

- [Cómo funciona, cómo se instala y qué no hace](docs/mobile.md)

<img src="docs/images/mobile-es.webp" alt="Tácito en un iPhone: grabación con notas, resumen, transcripción con su reproductor y lista de reuniones" width="720">

## Privacidad

La grabación, la transcripción, las voces, las notas y la búsqueda ocurren en tu Mac, y Tácito no envía nada por sí
mismo: no hay telemetría, ni analítica, ni comprobación de actualizaciones. Lo que puede salir de tu Mac depende de las
opciones que elijas:

| Pieza | Qué sale del Mac |
|---|---|
| Grabación, notas, capturas, búsqueda | Nada |
| Transcripción con `whisper_cpp`, `mlx_whisper` o `parakeet` | Nada (las primeras ejecuciones descargan modelos y paquetes) |
| Transcripción con `elevenlabs` | El audio, solo si activas ese motor a propósito |
| Resumen, respuestas en directo, Pregunta a Tácito, borrador de correo | Solo texto, al proveedor de modelo que elijas (Claude Code, API de Anthropic o un servidor compatible con OpenAI; con Ollama en tu Mac no sale nada) |
| Plugins | Los datos de los ámbitos que apruebes; los plugins se ejecutan como tu usuario y sin aislamiento |

Avisa a las personas de tus reuniones de que estás grabando. La explicación completa, fila por fila, está en
[docs/privacy.md](docs/privacy.md) (en inglés).

## Requisitos en un Mac

- macOS 14.4 o posterior. Apple Silicon es la plataforma de referencia; Intel no está probado.
- Xcode 27.2 o posterior (Swift 6.4), la app completa de la App Store, seleccionada con `sudo xcode-select -s
  /Applications/Xcode.app`. Es la versión que usa la CI y puede pedir un macOS más reciente que la app. Las Command
  Line Tools solas no bastan: compilan el binario, pero no compilan los textos de la interfaz ni ejecutan los tests, y
  `scripts/build-app.sh` se niega a instalar esa compilación.
- Paquetes de Homebrew: `brew install whisper-cpp ffmpeg uv`.
- Un modelo de whisper para whisper.cpp (unos 1,6 GB). La configuración por defecto lo busca aquí:

  ```
  mkdir -p ~/.local/share/whisper-models
  curl -fL -o ~/.local/share/whisper-models/ggml-large-v3-turbo.bin \
    https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin
  echo "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69  $HOME/.local/share/whisper-models/ggml-large-v3-turbo.bin" | shasum -a 256 -c
  ```

- Un proveedor de modelo para los resúmenes: Claude Code (el predeterminado, con tu propio inicio de sesión), la API
  de Anthropic o cualquier servidor compatible con OpenAI, Ollama incluido. Mira
  [docs/model-providers.md](docs/model-providers.md).
- Opcional, para distinguir a los hablantes: pyannote. Acepta la licencia de
  [pyannote/speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1) en
  Hugging Face, crea un token de acceso y descarga el modelo una vez:

  ```
  HF_TOKEN=<tu token> uvx --from huggingface_hub hf download pyannote/speaker-diarization-community-1
  ```

  Después funciona sin conexión. Sin el modelo, las voces simplemente no se separan.

## Instalación desde el código en un Mac

No hay binario ya compilado para macOS: compilas la app tú mismo, y tarda unos minutos.

### Con un agente de IA

Pega esto en Claude Code, Codex o cualquier agente de programación, y instalará Tácito paso a paso, parando en las
contraseñas y permisos que solo puedes dar tú:

```
Read https://raw.githubusercontent.com/davidandreuroqueta/tacito/main/docs/install.md and follow it to install Tácito on this Mac.
```

Los pasos que sigue están en [docs/install.md](docs/install.md) (en inglés; el agente te contestará en tu idioma).
Para hacerlo a mano:

### A mano

1. Clona el repositorio:

   ```
   git clone https://github.com/davidandreuroqueta/tacito.git
   ```

2. Entra en la carpeta:

   ```
   cd tacito
   ```

3. Compila e instala:

   ```
   scripts/build-app.sh
   ```

   El script crea un certificado local autofirmado llamado "Tacito Local" (macOS te pide la contraseña de inicio de
   sesión una vez), compila en modo release, firma la app con ese certificado, la instala en
   `~/Applications/Tacito.app`, prepara el entorno de Python en `pipeline/.venv` con `uv` y escribe
   `~/.config/tacito/config.json` si no tienes ninguno. La firma estable es lo que permite a macOS conservar los
   permisos que concedes. Si hay menos de un 25 % de memoria libre, el script se detiene con un mensaje (vuelve a
   lanzarlo más tarde); si otra compilación tiene el turno, espera a que lo libere.

4. Abre la app: `open ~/Applications/Tacito.app`. Vive en la barra de menús; desde su menú puedes abrirla al iniciar
   sesión.

5. Concede los permisos cuando macOS los pida: micrófono, audio del sistema (el sonido de la app de la reunión) y
   calendario. La grabación de pantalla solo hace falta si eliges grabar con pantalla.

6. Comprueba la instalación:

   ```
   pipeline/.venv/bin/python -I -m tacito doctor
   ```

   Revisa las herramientas, el modelo de whisper, el proveedor de modelo y el modelo de voces, y no transcribe nada.
   Corrige cualquier línea marcada con una cruz.

Para actualizar, ejecuta `git pull` y lanza de nuevo `scripts/build-app.sh`. No muevas ni borres la carpeta clonada:
la app ejecuta el pipeline desde ahí.

### Primer uso

Entra en una llamada de Teams, Meet, Zoom o Slack. Tras unos segundos con tu micrófono abierto, Tácito pregunta si
quieres grabar. Pulsa Grabar, toma notas si quieres y, cuando termine la llamada, el pipeline la transcribe y escribe
el resumen en la carpeta de la reunión (`~/Documents/Tacito` por defecto).

## Configuración

Los ajustes viven en `~/.config/tacito/config.json`; todas las claves son opcionales y tienen un valor por defecto.
Idioma, motores, voces, roles de modelo, panel en directo y estilo del correo se explican en
[docs/configuration.md](docs/configuration.md). Un punto de partida es [config.example.json](config.example.json).

## Plugins

Los plugins añaden acciones (enviar tareas a Linear, enviar la transcripción de una reunión a una biblioteca
compartida de SharePoint, guardar el resumen diario en un fichero) y tarjetas en directo mediante servidores MCP o
comandos. Nada se ejecuta hasta que lo revisas y lo apruebas. El formato, los ámbitos y el modelo de seguridad están
en [docs/plugins.md](docs/plugins.md); los incluidos están en [plugins/](plugins/README.md).

## Usa tus reuniones desde tu IA

Tácito también es un servidor MCP de solo lectura: Claude, Codex, Cursor, VS Code o cualquier app que hable MCP puede
buscar en tus reuniones, leer transcripciones, ver tareas abiertas y consultar a una persona. En la app, abre
**Conecta tu IA** en la barra lateral, elige tu IA y copia la orden o el bloque de configuración, ya con la ruta de tu
instalación. Esa misma página muestra qué herramientas están configuradas y cuándo usó cada una tus reuniones. Para Claude Code, desde la carpeta clonada:

```
claude mcp add --scope user tacito -- "$PWD/pipeline/.venv/bin/python" -I -m tacito mcp
```

<img src="docs/images/connect-ai.png" alt="Página Conecta tu IA con el estado de cada herramienta" width="720">

El servidor funciona en tu Mac y solo lee; lo que lee tu IA va a su proveedor, como en cualquier chat.

## Arquitectura

Una app de barra de menús en Swift (en Linux y Windows, una app de bandeja en Rust) detecta y graba; un pipeline en Python (`python -m tacito`) transcribe, resume,
indexa y sirve la búsqueda. Se comunican por la carpeta de la reunión y JSON de una línea, sin servidor ni puerto
abierto. Mira [docs/architecture.md](docs/architecture.md) y [docs/data-format.md](docs/data-format.md).

## Contribuir

Lee [CONTRIBUTING.md](CONTRIBUTING.md) antes de abrir una pull
request, respeta el [Código de conducta](CODE_OF_CONDUCT.md) y
comunica los problemas de seguridad como indica [SECURITY.md](SECURITY.md).

## Licencia

MIT. Mira [LICENSE](LICENSE). Los logos de las apps de IA en Ajustes son marcas de sus dueños y no entran en
ella: mira [TRADEMARKS.md](TRADEMARKS.md).
