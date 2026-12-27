<!-- README.md -->
# py-installer

**Convierte cualquier programa de Python en una app que se instala con un clic en Windows, Linux y macOS.**

Es el sistema de instalación de [widget-arena](https://github.com/enderHugin/widget-arena) y [cam-ui](https://github.com/enderHugin/cam-ui), sacado a un repo propio para mantenerlo en un solo sitio. Cada programa solo tiene que describirse en un `py-installer.toml`. py-installer genera:

- **Instaladores** para cada sistema, con el nombre del proyecto: `<id>-instalar.cmd` (Windows), `<id>-instalar.sh` (Linux) y `<id>-instalar-macos.zip` (macOS).
  - No piden administrador ni Python instalado: consiguen su propio Python con [uv](https://github.com/astral-sh/uv) y no tocan el que tengas.
  - Todo se instala solo para tu usuario, con accesos directos e icono. En Windows además aparece en *Aplicaciones instaladas*.
  - Traen desinstalador, guardan un registro de la instalación y comprueban al final que las librerías cargan.
  - Volver a ejecutar un instalador actualiza el programa sin pisar tus datos.
  - En Windows, una ventana sencilla, sin consola ni mensajes técnicos (ver abajo).
  - Antes de empezar comprueban que el ordenador puede (requisitos), y si una instalación anterior se quedó a medias, la reparan.
- **Instaladores con código** (variantes): «Instalar Tim» pide el código de compra, instala el programa y se lo pasa al abrirlo.
- **Una página de descarga** que detecta tu sistema, o tu propia página con los enlaces ya rellenos.
- **`update.json`** con la versión, las huellas sha256 y las novedades, para que el programa pueda actualizarse solo.
- **Solo los sistemas que elijas.** Si un programa aún no funciona en macOS, no se genera su instalador y la página dice «aún no disponible».

## Usarlo en un programa

1. En la carpeta del programa:
   ```bash
   python3 path/to/py-installer/pyi.py init .
   ```
   Crea `py-installer.toml`, `VERSION` y `.github/workflows/pages.yml`. Revisa el manifiesto: lo mínimo es `id`, `name` y `entry`.
2. En GitHub: **Settings → Pages → Source: GitHub Actions**.
3. Haz push a `main`. La página queda en `https://<usuario>.github.io/<repo>/` y los instaladores en `…/dl/`.

El workflow del programa se reduce a esto (el resto es la publicación estándar de Pages):

```yaml
- uses: actions/checkout@v4
- uses: enderHugin/py-installer@v1
- uses: actions/upload-pages-artifact@v3
  with: { path: _site }
```

`@v1` es una etiqueta que avanza con cada arreglo compatible. Al publicar un arreglo del instalador, todos los programas lo recogen en su siguiente publicación. Un cambio incompatible sería `@v2` y cada programa decide cuándo pasarse.

## El manifiesto

Ejemplo comentado con todas las opciones: [`templates/py-installer.toml`](templates/py-installer.toml). Un programa de tkinter sencillo:

```toml
[app]
id = "md-reader"
name = "MD Reader"
entry = "md_reader.py"
description = "Lee y edita Markdown"
# os = ["windows", "linux"]      # por defecto, los tres

[icon]
png = "assets/icon.png"          # el .ico y el .icns se generan solos

[deps]
required = ["markdown"]
```

| Sección | Para qué |
|---|---|
| `[app]` | id, nombre, archivo principal, otros archivos (`files`), `gui`, versión de Python, sistemas (`os`), carpeta, nombre de la carpeta del entorno (`venv`), acceso en el escritorio, `updater`, espacio libre necesario (`min_free_mb`), cerrar también otras copias abiertas (`close_any`), un lanzador propio que dejan los accesos directos (`launcher`), y en Linux qué Python usar (`linux_python`: `"managed"`, el que descarga uv, o `"system"`, el del sistema; para programas de tkinter, `"system"` evita las fuentes sin suavizar del Tk de uv) |
| `[icon]` | `png` (basta con este), `ico`, `icns` |
| `[deps]` | `required` (si fallan, se para), `requirements` (un requirements.txt), `optional` (si fallan, solo avisa y dice por qué) |
| `[check]` | código que debe funcionar al final (`import numpy, PIL, tkinter`…) y su entorno (`QT_QPA_PLATFORM`…) |
| `[data]` | carpeta de datos iniciales (se copian sin pisar lo existente), en qué subcarpeta del programa (`dest`), si se sustituyen al reinstalar porque son archivos del programa (`replace`) y qué conservar al desinstalar |
| `[[extra]]` | descargas aparte por sistema, como ffmpeg en Windows (zip o tar.gz; solo se baja si falta) |
| `[hooks]` | `post_install`: un .py propio que se ejecuta tras instalar (p. ej. librerías del sistema que necesita Qt) |
| `[[associate]]` | tipos de archivo que abre el programa (ver abajo) |
| `[site]` | carpeta de tu propia página y nombres de los instaladores publicados |
| `[[variant]]` | instaladores de Windows aparte: con un código que se pasa al programa, o sin él (ver abajo) |

La versión sale del archivo `VERSION`, o de `APP_VERSION = "x.y.z"` en el programa. Si existen los dos, tienen que coincidir. Si el programa define `APP_PACK = N`, se incluye en `update.json`.

## Tipos de archivo

```toml
[[associate]]
ext = [".md", ".markdown"]
description = "Documento Markdown"
# role = "viewer"            # por defecto "editor"
# mime = "text/markdown"     # Linux; por defecto, el conocido o uno propio del programa
```

El instalador hace que el programa los abra. El programa recibe la ruta del archivo como primer argumento. En macOS la recibe con `::tk::mac::OpenDocument`, si es de tkinter.

- **Windows**:
  - El programa aparece en «Abrir con», con su nombre y su icono.
  - Si ningún otro programa abre ese tipo (por ejemplo, un `.wapack` propio), queda como el de siempre y el doble clic lo abre.
  - Si ya hay otro elegido (un `.md` con el Bloc de notas), Windows no deja cambiarlo sin el usuario. El instalador explica al final cómo hacerlo: clic derecho ▸ Abrir con ▸ Elegir otra aplicación ▸ «Usar siempre».
- **Linux**: los tipos propios se registran (`~/.local/share/mime`) y el doble clic los abre. Los conocidos, como `text/markdown`, solo se añaden a «Abrir con».
- **macOS**: la `.app` declara los tipos (`CFBundleDocumentTypes`) y se registra en LaunchServices.
- **Desinstalar** lo deja todo como estaba.

## El instalador de Windows

Pensado para que lo use cualquiera, sin saber nada de ordenadores:

- **Una ventana** con el icono, un texto corto, una barra de progreso y dos botones. La consola no se ve. Los detalles técnicos solo aparecen si se pulsa «Ver detalles», y todo queda en el registro.
- **Requisitos, antes de tocar nada:** Windows de 64 bits, Windows 10 (de 2018) o posterior, que no haya otro instalador del mismo programa en marcha, espacio libre en el disco (`min_free_mb`, 800 MB por defecto; la mitad si solo actualiza o repara) y conexión con todo lo que hay que descargar.
- **Los problemas, en palabras normales:** «No hay espacio suficiente en el disco C: hacen falta unos 1,6 GB y quedan 900 MB. Libera espacio… y pulsa Reintentar». Si se puede arreglar, hay botón **Reintentar**; si no (Windows antiguo), lo dice y ya.
- **Cierra el programa** si está abierto (también lo que haya lanzado, como los procesos de páginas web de Qt). Con `close_any = true`, también el mismo programa abierto desde otra carpeta.
- **Retoma y repara:** lo descargado a medias se vuelve a bajar, y comprueba que cada librería instalada tiene todos sus archivos (los `RECORD` de pip). Si falta alguno (por ejemplo, porque el disco se llenó a mitad), la reinstala.
- **Cancelar** se puede en cualquier momento; pregunta antes.

Sin ventana (en consola, como antes): `PYI_CONSOLE=1`, o `<PREFIJO>_NO_LAUNCH=1`. Para pruebas, `PYI_AUTO=1` muestra la ventana pero pulsa los botones solo. `PYI_SHOT=ventana.png` guarda cómo se ve la ventana al empezar (la prueba de Windows la sube como `ventana-variante`).

## Instaladores con código (variantes)

Para vender algo que funciona dentro del programa (un widget, un pack…): un instalador aparte que pide el código de compra, instala el programa si falta y lo abre con el código.

```toml
[[variant]]
id = "tim"
name = "Tim"                         # «Vamos a poner a Tim en tu escritorio»
file = "instalar-tim.cmd"            # por defecto, <id>-<variante>-instalar.cmd
image = "site/tienda/tim.png"        # imagen de la ventana (por defecto, el icono)
logo = "site/tienda/valivan.png"     # el logo de quien lo vende, bajo la imagen (opcional; .png, .jpg o .gif)
code_prefix = "TIM"                  # los códigos empiezan por TIM-
code_check = "crockford16"           # comprueba que está bien escrito antes de instalar ("" = no comprobar)
args = ["--canjear", "{code}"]       # cómo se abre el programa al terminar
```

- `crockford16`: 16 caracteres en base 32 de Crockford, el último de control. Da igual mayúsculas, espacios y guiones, y la O vale como cero. Un código mal escrito se rechaza al momento, sin esperar a que termine la instalación.
- El código no queda en el registro (sale como `TIM-...`).
- `<PREFIJO>_CODIGO` rellena el código. Una tienda puede entregar el instalador con el código ya dentro: el mismo `.cmd` con una línea `set "<PREFIJO>_CODIGO=..."` justo después de `@echo off` (el cliente solo pulsa Instalar).
- El logo se ve bajo la imagen, en un hueco de 150 x 48 (se ajusta sin deformarse). Si no se puede bajar, la ventana sigue sin él.
- `app.json` lista las variantes en `"variants"`.
- **Sin código** (un regalo): si no pones `code_prefix`, `code_check` ni `{code}` en `args`, la ventana no pide nada. Se instala, y el programa se abre con `args`. Estas salen también para Linux (`<archivo>.sh`) y macOS (`<archivo>-macos.zip`).
- `head`, `info` y `done` (opcionales): tus textos para el título, la explicación y el final de la ventana.
- Las que piden código, de momento, solo para Windows.

## Qué deja instalado

| | Programa | Datos del instalador (uv, Python, registro, desinstalador) |
|---|---|---|
| Windows | `%LOCALAPPDATA%\Programs\<folder>` | `%LOCALAPPDATA%\<folder>` |
| Linux | `~/.local/share/<folder>/app` | `~/.local/share/<folder>` |
| macOS | `~/Library/Application Support/<folder>/app` | `~/Library/Application Support/<folder>` |

Junto al programa queda `.venv` (su entorno de Python) e `install_info.json`, con la versión, la URL de origen y las rutas, por si el programa lo necesita para actualizarse.

**Variables opcionales** (`<PREFIJO>` = `id` en mayúsculas con `_`, o `env_prefix`):

- `<PREFIJO>_INSTALL_DIR`: otra carpeta u otra unidad (solo Windows).
- `<PREFIJO>_NO_LAUNCH=1`: no abrir el programa al terminar ni mostrar ventanas.
- `<PREFIJO>_MIN_FREE_MB`: cambiar el espacio libre que se exige (para probar el aviso; solo Windows).
- `<PREFIJO>_CODIGO`: el código de una variante (solo Windows).
- `<PREFIJO>_ARGS`: opciones para el programa al abrirlo al terminar (solo Linux y macOS).
- `PYI_CONSOLE=1`: instalar en la consola, sin ventana. `PYI_AUTO=1`: con ventana, sin esperar clics (pruebas). (Solo Windows.)
- `<PREFIJO>_BASE_URL`: descargar de otro sitio (para pruebas).
- `<PREFIJO>_UV` y `<PREFIJO>_PYTHON`: usar un uv o un Python ya existentes (solo Linux y macOS).

**Desinstalar sin preguntas:**

- Windows: `uninstall.ps1 -Si [-BorrarDatos]`, o el instalador con `desinstalar -Si`.
- Linux y macOS: `uninstall.sh --si [--borrar-datos]`.

## Actualizaciones dentro del programa

py-installer instala `pyi_update.py` junto a cada programa y lo publica en `update.json`, así que se actualiza solo como el resto de archivos. Si un programa no lo quiere, basta con poner `updater = false` en `[app]`.

**Qué hace:**
- Compara la versión instalada con la publicada, por pack o por versión.
- Descarga solo de la web del programa: no sigue redirecciones a otros sitios.
- Comprueba el tamaño y la huella sha256 de cada archivo, y que los .py compilan, antes de tocar nada.
- Antes de actualizar, guarda una copia de lo que cambia (se conservan las 5 últimas). Desde ahí se puede volver atrás, incluso desde las copias del actualizador antiguo de cam-ui y widget-arena.
- Actualiza también los archivos nuevos que se añadan, y reinicia el programa.

**Su propia versión.** El instalador y el actualizador comparten un número de versión, el de py-installer (`VERSION`, ahora 1.7.1; en el código, `pyi_update.PYI_VERSION`). Va aparte de la versión de cada programa. Sale abajo en la ventana de Actualizaciones («Actualizador py-installer 1.7.1»), en `update.json` (`"updater"`) y en `install_info.json`. El actualizador llega a cada programa cuando ese programa publica una versión nueva.

**La misma ventana y el mismo comportamiento en todos los programas**, en tkinter (`tk_install`) y en Qt (`qt_install`):
- Al abrir, mira si hay versión nueva y pregunta. Si se marcó «sin preguntar», la instala sola.
- Con «vigilar sola», mira cada rato mientras el programa está abierto, instala y reinicia sin decir nada.
- Instalar sola se intenta una vez por versión publicada, así que no puede quedarse en un bucle de reinicios. Al volver a abrir, avisa de a qué versión se actualizó.
- No reinicia mientras el programa está ocupado (`busy`, por ejemplo grabando), ni en mitad de un arrastre o con un menú o diálogo abierto.
- El **atajo secreto Ctrl+Shift+Alt+F12** (con o sin Win) lo recibe el actualizador, desde cualquier ventana del programa. Abre Actualizaciones con la casilla oculta «Vigilar sola, sin avisos» a la vista.

**Preferencias**, guardadas en `actualizacion.json`:

| | |
|---|---|
| `auto` | avisar al abrir si hay versión nueva (por defecto, sí) |
| `auto_apply` | actualizar al abrir **sin preguntar** y reiniciar |
| `silent_watch` | **«vigilar sola, sin avisos»**: la casilla oculta del atajo secreto |

También se entienden los nombres antiguos de widget-arena (`watch` y `auto_install`).

**tkinter:**

```python
try:
    import pyi_update
    upd = pyi_update.tk_install(root, pyi_update.Updater(__file__, version=APP_VERSION), 'Mi App',
                                on_close=guardar_y_salir, busy=lambda: grabando, notify=barra_de_estado)
    menu.add_command(label='Buscar actualizaciones…', command=upd.show)
except ImportError:
    pass          # ejecutado desde el código fuente: sin actualizador
```

**Qt** (PySide6, PyQt6 o PyQt5), con la `QApplication` ya creada:

```python
upd = pyi_update.qt_install('Mi App', pyi_update.Updater(__file__, pack=APP_PACK), on_close=salir,
                            parent=ventana, busy=lambda: grabando, notify=aviso)
accion.triggered.connect(lambda: upd.show())
```

**Con otra interfaz** se usa solo el motor: `Updater.check()`, `apply(info)`, `rollback()`, `spawn_restart()` y las preferencias.

**Desde una terminal:** `python pyi_update.py programa.py [check|apply|rollback]`.

## Probar en local

```bash
python3 pyi.py build --app example --base http://127.0.0.1:8765 --out _site
(cd _site && python3 -m http.server 8765) &
HOLA_PYI_NO_LAUNCH=1 bash _site/dl/hola-pyi-instalar.sh
```

En cada push, [`test.yml`](.github/workflows/test.yml) instala de verdad el programa de [`example/`](example) en Windows, Linux y macOS. Después lo reinstala, comprueba que los datos siguen ahí y lo desinstala. En Windows además prueba:

- que sin espacio avisa antes de empezar, sin tocar nada;
- la variante con código, con la ventana: un código bien escrito llega al programa y uno mal escrito se rechaza;
- que repara una librería a la que le falta un archivo;
- que cierra el programa si está abierto.

## Pasar widget-arena y cam-ui a py-installer

Queda pendiente; se hará programa por programa:

- **cam-ui**:
  - `os = ["windows"]` hasta que haya Linux y macOS.
  - `optional` para pystray, pyvirtualcam, cryptography y qrcode.
  - `[[extra]]` para ffmpeg y `keep` con `config.json` y `Capturas`.
  - `folder = "cam-ui"` y `env_prefix = "CAMUI"` para conservar rutas y variables.
- **widget-arena**:
  - `files = ["herramientas.py"]` y `[data] zip = "defaults"`.
  - `[check]` con PySide6 y `QT_QPA_PLATFORM = "offscreen"`.
  - `post_install` con su comprobación de librerías del sistema para Qt.
  - `folder = "WidgetArena"`.
  - Su página propia sigue funcionando: `__BASE_URL__`, `__VERSION__`, `__PACK__` y `__REPO_URL__` se sustituyen igual que ahora.

Los dos ya leen `dl/update.json` con el mismo formato, así que su actualizador no cambia.

## Licencia

MIT
