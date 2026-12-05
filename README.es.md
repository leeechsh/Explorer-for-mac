<div align="center">

[English](README.md) · [한국어](README.ko.md) · [日本語](README.ja.md) · [简体中文](README.zh-CN.md) · **Español** · [Deutsch](README.de.md) · [Français](README.fr.md)

<img src="docs/images/icon.png" width="128" alt="Icono de Explorer for Mac">

# Explorer for Mac

**El Explorador de archivos de Windows 11 que ya conoces, reconstruido de forma nativa para macOS.**

Enter abre. F2 cambia el nombre. Cortar y pegar simplemente funciona. Escribe una ruta en la barra de direcciones.<br>
Todo ello en una ventana de Mac limpia y nativa.

[![Última versión](https://img.shields.io/github/v/release/vp-k/explorer-for-mac?label=release&color=2f6fde)](https://github.com/vp-k/explorer-for-mac/releases/latest)
[![macOS 14 o posterior](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](#requisitos)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Notarizada por Apple](https://img.shields.io/badge/Apple-notarized-34c759)](#instalación)
[![Licencia: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**Descargar**](https://github.com/vp-k/explorer-for-mac/releases/latest) ·
[Funciones](#funciones) ·
[Atajos](#atajos-de-teclado) ·
[Compilar desde el código fuente](#compilar-desde-el-código-fuente)

<br>

<img src="docs/images/demo-en.gif" width="820" alt="Demostración: Enter abre, F2 cambia el nombre, cortar y pegar, escribir una ruta, Este Mac, pestañas">

</div>

## ¿Por qué Explorer for Mac?

Pasarse desde Windows significa volver a aprender a gestionar archivos.
Finder cambia el nombre al pulsar Return, no tiene un cortar y pegar de verdad, ignora la tecla Retroceso y oculta la ruta.

Explorer for Mac conserva tus costumbres de Windows en una app nativa de Mac.
No es un port ni un envoltorio web. Está escrita en Swift con AppKit, se abre al instante y sigue el tema y el idioma del sistema.

| Quieres… | Explorer for Mac | Finder |
|---|---|---|
| Abrir el elemento seleccionado | <kbd>Enter</kbd> | <kbd>⌘</kbd> <kbd>↓</kbd> (Return cambia el nombre) |
| Cambiar el nombre | <kbd>F2</kbd> | <kbd>Return</kbd> |
| Cortar y pegar | <kbd>⌘</kbd> <kbd>X</kbd> y luego <kbd>⌘</kbd> <kbd>V</kbd> | Solo copiar y luego <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| Volver atrás | <kbd>Backspace</kbd> | <kbd>⌘</kbd> <kbd>[</kbd> |
| Subir un nivel | <kbd>⌥</kbd> <kbd>↑</kbd> | <kbd>⌘</kbd> <kbd>↑</kbd> |
| Escribir una ruta | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd> o <kbd>F4</kbd>, directamente en la barra de direcciones | Un cuadro de diálogo aparte, Ir a la carpeta |
| Ver las carpetas primero | Siempre, con orden numérico natural | Requiere un ajuste |
| Crear un archivo de texto | Nuevo ▸ Documento de texto | No disponible |
| Copiar la ruta de un archivo | Clic derecho ▸ Copiar como ruta | Mantener <kbd>⌥</kbd> y hacer clic derecho |
| Pegar en la misma carpeta | `Informe - copia.txt` | `Informe copia.txt` |
| Copiar una carpeta sobre otra | Combina el contenido, como en Windows | Reemplaza la carpeta entera |

> [!TIP]
> La mayoría de los atajos con <kbd>Ctrl</kbd> de Windows también funcionan. <kbd>Ctrl</kbd> <kbd>C</kbd> copia y <kbd>Ctrl</kbd> <kbd>V</kbd> pega, incluso con una fuente de entrada no latina.

## Funciones

### Navegación
- **Barra de direcciones con ruta de navegación.** Haz clic en una parte de la ruta para ir allí, o en el `›` que hay a su lado para elegir una subcarpeta.
- **Escribe cualquier ruta.** Acepta `~`, barras invertidas al estilo de Windows y `%USERPROFILE%`.
- **Pestañas.** Abre carpetas en pestañas nuevas, arrástralas para reordenarlas y cambia entre ellas con <kbd>Ctrl</kbd> <kbd>Tab</kbd>.
- **Panel de navegación** con Inicio, Acceso rápido, Este Mac con el uso de cada unidad y Papelera.
- **Acceso rápido.** Ancla una carpeta arrastrándola, desde el menú contextual, o ancla la carpeta en la que estás. Arrastra las carpetas ancladas para reordenarlas.
- **Vista Este Mac.** Las carpetas estándar y todas las unidades con su espacio libre, como Este equipo en Windows.

### Archivos
- **Cortar, copiar y pegar** entre carpetas, pestañas y ventanas. Los elementos cortados se muestran atenuados hasta que se pegan.
- **Deshacer y rehacer** para movimientos, copias, cambios de nombre, elementos nuevos y envíos a la Papelera.
- **Cuadro de diálogo de conflictos** para reemplazar, omitir o conservar ambos, con la opción de aplicarlo a todos.
- **Ventana de progreso** con velocidad, tiempo restante y Cancelar. Al cancelar se deshace lo que ya se había copiado.
- **Nueva carpeta y nuevo documento de texto** con un clic, listos para cambiarles el nombre.
- **ZIP.** Comprimir en ZIP y Extraer todo. Los nombres de archivo que no están en inglés se marcan como UTF-8.
- **Buscar** en la carpeta actual y sus subcarpetas, con comodines como `*.pdf`.

### Vistas
- **Detalles, Lista, Iconos medianos e Iconos grandes**, intercambiables con <kbd>⌘</kbd> <kbd>1</kbd> a <kbd>⌘</kbd> <kbd>4</kbd>.
- **Ordenar** por nombre, fecha de modificación, tipo, tamaño o fecha de creación. Las carpetas siempre van primero.
- **Panel de vista previa** para imágenes, texto y todo lo que pueda mostrar Vista rápida.
- **Ventana de propiedades** con tamaño, contenido, fechas y ubicación.
- Opciones para mostrar los **elementos ocultos** y las **extensiones de nombre de archivo**.

### Una app de Mac de verdad
- Tema claro, oscuro o del sistema.
- Español, inglés, coreano, japonés, chino simplificado, alemán y francés, según el idioma del sistema.
- Binario universal para Apple silicon e Intel.
- Firmada con un Developer ID y notarizada por Apple.
- Te avisa cuando hay una nueva versión. Sin telemetría, sin cuenta.

## Capturas de pantalla

<table>
  <tr>
    <td width="50%"><img src="docs/images/this-mac.png" alt="Vista Este Mac con carpetas y unidades"></td>
    <td width="50%"><img src="docs/images/icons-dark.png" alt="Vista Iconos grandes en modo oscuro"></td>
  </tr>
  <tr>
    <td align="center"><b>Este Mac</b> con las carpetas estándar y el uso de las unidades</td>
    <td align="center"><b>Iconos grandes</b> en modo oscuro</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/tabs.png" alt="Muchas pestañas abiertas con flechas de desplazamiento"></td>
    <td width="50%"><img src="docs/images/spanish.png" alt="Vista Este Mac en español"></td>
  </tr>
  <tr>
    <td align="center"><b>Pestañas</b> que se desplazan cuando abres muchas</td>
    <td align="center">Interfaz en <b>español</b>, según el idioma del sistema</td>
  </tr>
</table>

## Instalación

Con [Homebrew](https://brew.sh):

```sh
brew install --cask vp-k/tap/explorer-for-mac
```

Para actualizar más adelante: `brew upgrade --cask explorer-for-mac`.

O instálala manualmente:

1. Descarga `Explorer-x.y.z.zip` desde la [última versión](https://github.com/vp-k/explorer-for-mac/releases/latest).
2. Descomprímelo y arrastra **Explorer.app** a tu carpeta **Aplicaciones**.
3. Ábrela.

La app está notarizada por Apple, así que se abre sin avisos de seguridad.

### Requisitos

- macOS 14 Sonoma o posterior
- Mac con Apple silicon o Intel

### Permisos

Es posible que macOS te pida acceso la primera vez que abras carpetas como Escritorio, Documentos o Descargas.
Haz clic en **Permitir** para que Explorer pueda mostrar su contenido.
Para navegar por todo sin avisos, activa Explorer en **Ajustes del Sistema ▸ Privacidad y seguridad ▸ Acceso total al disco**.

## Atajos de teclado

<details open>
<summary><b>Navegación</b></summary>

| Acción | Atajo |
|---|---|
| Abrir | <kbd>Enter</kbd> o <kbd>⌘</kbd> <kbd>↓</kbd> |
| Atrás / Adelante | <kbd>Backspace</kbd> o <kbd>⌘</kbd> <kbd>[</kbd> / <kbd>⌘</kbd> <kbd>]</kbd> |
| Subir un nivel | <kbd>⌥</kbd> <kbd>↑</kbd> o <kbd>⌘</kbd> <kbd>↑</kbd> |
| Editar la dirección | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd>, <kbd>F4</kbd> o <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd> |
| Buscar | <kbd>⌘</kbd> <kbd>F</kbd>, <kbd>F3</kbd> o <kbd>Ctrl</kbd> <kbd>E</kbd> |
| Actualizar | <kbd>⌘</kbd> <kbd>R</kbd> o <kbd>F5</kbd> |
| Este Mac / Inicio | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>H</kbd> |
| Aplicaciones | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>Archivos</b></summary>

| Acción | Atajo |
|---|---|
| Cambiar el nombre | <kbd>F2</kbd> |
| Cortar / Copiar / Pegar | <kbd>⌘</kbd> <kbd>X</kbd> / <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>V</kbd> |
| Mover aquí | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| Copiar como ruta | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> |
| Duplicar | <kbd>⌘</kbd> <kbd>D</kbd> |
| Mover a la Papelera | <kbd>Delete</kbd>, <kbd>⌘</kbd> <kbd>Backspace</kbd> o <kbd>Ctrl</kbd> <kbd>D</kbd> |
| Eliminar permanentemente | <kbd>⇧</kbd> <kbd>Delete</kbd> o <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Backspace</kbd> |
| Nueva carpeta | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> |
| Deshacer / Rehacer | <kbd>⌘</kbd> <kbd>Z</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Z</kbd> o <kbd>Ctrl</kbd> <kbd>Y</kbd> |
| Propiedades | <kbd>⌘</kbd> <kbd>I</kbd> |
| Seleccionar todo | <kbd>⌘</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>Ventanas, pestañas y vistas</b></summary>

| Acción | Atajo |
|---|---|
| Nueva ventana / Nueva pestaña | <kbd>⌘</kbd> <kbd>N</kbd> / <kbd>⌘</kbd> <kbd>T</kbd> |
| Cerrar pestaña | <kbd>⌘</kbd> <kbd>W</kbd> |
| Pestaña siguiente / anterior | <kbd>Ctrl</kbd> <kbd>Tab</kbd> / <kbd>Ctrl</kbd> <kbd>⇧</kbd> <kbd>Tab</kbd> |
| Detalles / Lista / Iconos medianos / Iconos grandes | <kbd>⌘</kbd> <kbd>1</kbd> a <kbd>⌘</kbd> <kbd>4</kbd> |
| Panel de vista previa | <kbd>⌥</kbd> <kbd>P</kbd> |
| Mostrar elementos ocultos | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>.</kbd> |

</details>

Aquí `Delete` se refiere a la tecla de suprimir hacia delante, <kbd>Fn</kbd> <kbd>Backspace</kbd> en un MacBook.

## Preguntas frecuentes

<details>
<summary><b>¿Sustituye a Finder?</b></summary>

No. Finder sigue funcionando porque macOS lo usa para el escritorio.
Explorer es una app independiente que usas en lugar de las ventanas de Finder.
Elige **Mostrar en Finder** en el menú contextual siempre que necesites Finder.
</details>

<details>
<summary><b>¿Puedo abrir una carpeta en Explorer desde Terminal?</b></summary>

Sí.

```sh
open -a Explorer ~/Projects
```
</details>

<details>
<summary><b>¿Qué idiomas admite?</b></summary>

La interfaz de la app está disponible en español, inglés, coreano, japonés, chino simplificado, alemán y francés, y sigue el idioma del sistema. Con cualquier otro idioma del sistema, se muestra en inglés.
Las traducciones están en `Resources/*.lproj`, y los nuevos idiomas son bienvenidos.
</details>

<details>
<summary><b>¿Recopila algún dato?</b></summary>

No. La app no tiene analíticas.
Su única solicitud de red es comprobar una vez al día la última versión en GitHub, y solo envía la versión de la app.
Puedes desactivarlo en **Explorador ▸ Buscar actualizaciones automáticamente**.
</details>

## Compilar desde el código fuente

Requiere Xcode 16 o posterior con la cadena de herramientas de Swift 6.

```sh
git clone https://github.com/vp-k/explorer-for-mac.git
cd explorer-for-mac
scripts/build-app.sh
open build/Explorer.app
```

| Comando | Qué hace |
|---|---|
| `scripts/build-app.sh` | Compilación universal de release, con firma ad hoc |
| `CONFIG=debug scripts/build-app.sh` | Compilación de depuración más rápida, solo para este Mac |
| `swift test` | Ejecuta las pruebas unitarias del núcleo |
| `python3 scripts/check-strings.py` | Encuentra traducciones que faltan o no coinciden |
| `scripts/package.sh` | Compila y empaqueta una versión en ZIP |

Para firmar y notarizar con tu propia cuenta de desarrollador de Apple:

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=your-notarytool-profile \
scripts/package.sh
```

### Estructura del proyecto

```
Sources/
  ExplorerCore/   File operations, sorting, history, path parsing, search, folder watching
  Explorer/       AppKit user interface, built in code without storyboards
Tests/
  ExplorerCoreTests/
Resources/
  en.lproj/       English strings
  ko.lproj/       Korean strings (Korean source text is the key)
  ja, zh-Hans, es, de, fr.lproj/   Japanese, Simplified Chinese, Spanish, German and French strings
scripts/          Build, packaging and translation checks
```

El módulo del núcleo depende solo de Foundation y está cubierto por pruebas unitarias.
La app no tiene dependencias de terceros.

## Contribuir

Los informes de errores, las ideas y las pull requests son bienvenidos.
Lee primero [CONTRIBUTING.md](CONTRIBUTING.md).
Las preguntas y las ideas son bienvenidas en [Discussions](https://github.com/vp-k/explorer-for-mac/discussions).

Si Explorador te ahorra pulsaciones, una ⭐ en GitHub ayuda a que otras personas que vienen de Windows lo encuentren.

## Licencia

Explorer for Mac se publica bajo la [licencia MIT](LICENSE).

Windows y Explorador de archivos son marcas comerciales de Microsoft Corporation.
Este proyecto no está afiliado a Microsoft ni a Apple, ni cuenta con su respaldo.
