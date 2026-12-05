<div align="center">

[English](README.md) · [한국어](README.ko.md) · [日本語](README.ja.md) · [简体中文](README.zh-CN.md) · [Español](README.es.md) · **Deutsch** · [Français](README.fr.md)

<img src="docs/images/icon.png" width="128" alt="Icon von Explorer for Mac">

# Explorer for Mac

**Der Datei-Explorer aus Windows 11, den du schon kennst, nativ für macOS neu gebaut.**

Enter öffnet. F2 benennt um. Ausschneiden und Einfügen funktioniert einfach. Pfade tippst du direkt in die Adressleiste.<br>
Und das alles in einem aufgeräumten, nativen Mac-Fenster.

[![Neueste Version](https://img.shields.io/github/v/release/vp-k/explorer-for-mac?label=release&color=2f6fde)](https://github.com/vp-k/explorer-for-mac/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](#voraussetzungen)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Notarisiert](https://img.shields.io/badge/Apple-notarized-34c759)](#installation)
[![Lizenz: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**Download**](https://github.com/vp-k/explorer-for-mac/releases/latest) ·
[Funktionen](#funktionen) ·
[Tastenkürzel](#tastenkürzel) ·
[Aus dem Quellcode bauen](#aus-dem-quellcode-bauen)

<br>

<img src="docs/images/demo-en.gif" width="820" alt="Demo: Enter öffnet, F2 benennt um, Ausschneiden und Einfügen, Pfad eingeben, Dieser Mac, Tabs">

</div>

## Warum Explorer for Mac?

Wer von Windows umsteigt, muss die Dateiverwaltung neu lernen.
Der Finder benennt um, wenn du Return drückst, kennt kein richtiges Ausschneiden und Einfügen, ignoriert die Rücktaste und versteckt den Pfad.

Explorer for Mac bewahrt deine Windows-Gewohnheiten in einer nativen Mac-App.
Es ist keine Portierung und kein Web-Wrapper. Die App ist in Swift mit AppKit geschrieben, startet sofort und folgt dem Design und der Sprache deines Systems.

| Du willst … | Explorer for Mac | Finder |
|---|---|---|
| Das ausgewählte Objekt öffnen | <kbd>Enter</kbd> | <kbd>⌘</kbd> <kbd>↓</kbd> (Return benennt um) |
| Umbenennen | <kbd>F2</kbd> | <kbd>Return</kbd> |
| Ausschneiden und einfügen | <kbd>⌘</kbd> <kbd>X</kbd>, dann <kbd>⌘</kbd> <kbd>V</kbd> | Nur kopieren, dann <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| Zurück | <kbd>Backspace</kbd> | <kbd>⌘</kbd> <kbd>[</kbd> |
| Eine Ebene nach oben | <kbd>⌥</kbd> <kbd>↑</kbd> | <kbd>⌘</kbd> <kbd>↑</kbd> |
| Einen Pfad eintippen | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd> oder <kbd>F4</kbd>, direkt in der Adressleiste | Ein separater Dialog „Gehe zum Ordner“ |
| Ordner zuerst sehen | Immer, mit natürlicher Zahlensortierung | Erfordert eine Einstellung |
| Eine Textdatei erstellen | New ▸ Text Document | Nicht möglich |
| Den Pfad einer Datei kopieren | Rechtsklick ▸ Copy as path | <kbd>⌥</kbd> halten und rechtsklicken |
| In denselben Ordner einfügen | `Bericht - Kopie.txt` | `Bericht Kopie.txt` |
| Einen Ordner über einen anderen kopieren | Führt die Inhalte zusammen, wie unter Windows | Ersetzt den ganzen Ordner |

> [!TIP]
> Die meisten <kbd>Ctrl</kbd>-Kürzel aus Windows funktionieren ebenfalls. <kbd>Ctrl</kbd> <kbd>C</kbd> kopiert und <kbd>Ctrl</kbd> <kbd>V</kbd> fügt ein, selbst mit einer nicht-lateinischen Eingabequelle.

## Funktionen

### Navigation
- **Breadcrumb-Adressleiste.** Klicke auf einen Teil des Pfads, um dorthin zu springen, oder auf das `›` daneben, um einen Unterordner auszuwählen.
- **Beliebige Pfade eintippen.** Versteht `~`, Backslashes im Windows-Stil und `%USERPROFILE%`.
- **Tabs.** Öffne Ordner in neuen Tabs, sortiere sie per Drag-and-drop um und wechsle mit <kbd>Ctrl</kbd> <kbd>Tab</kbd>.
- **Navigationsbereich** mit Home, Schnellzugriff, Dieser Mac samt Laufwerksbelegung und Papierkorb.
- **Schnellzugriff.** Hefte einen Ordner an, indem du ihn hineinziehst, über das Kontextmenü, oder hefte den Ordner an, in dem du gerade bist. Ziehe angeheftete Ordner, um ihre Reihenfolge zu ändern.
- **Ansicht „Dieser Mac“.** Standardordner und alle Laufwerke mit ihrem freien Speicher, wie „Dieser PC“ unter Windows.

### Dateien
- **Ausschneiden, Kopieren und Einfügen** zwischen Ordnern, Tabs und Fenstern. Ausgeschnittene Objekte bleiben abgeblendet, bis sie eingefügt werden.
- **Rückgängig und Wiederholen** für Verschieben, Kopieren, Umbenennen, neue Objekte und den Papierkorb.
- **Konfliktdialog** zum Ersetzen, Überspringen oder Behalten beider Dateien, mit der Option, die Wahl auf alle anzuwenden.
- **Fortschrittsfenster** mit Geschwindigkeit, Restzeit und Abbrechen. Beim Abbrechen wird das bereits Kopierte zurückgenommen.
- **Neuer Ordner und neues Textdokument** mit einem Klick, direkt bereit zum Umbenennen.
- **ZIP.** Als ZIP komprimieren und alles extrahieren. Nicht-englische Dateinamen werden als UTF-8 markiert.
- **Suche** im aktuellen Ordner und darunter, mit Platzhaltern wie `*.pdf`.

### Ansichten
- **Details, Liste, mittelgroße Symbole und große Symbole**, umschaltbar mit <kbd>⌘</kbd> <kbd>1</kbd> bis <kbd>⌘</kbd> <kbd>4</kbd>.
- **Sortieren** nach Name, Änderungsdatum, Typ, Größe oder Erstellungsdatum. Ordner kommen immer zuerst.
- **Vorschaufenster** für Bilder, Text und alles, was Quick Look anzeigen kann.
- **Eigenschaftenfenster** mit Größe, Inhalt, Datumsangaben und Speicherort.
- Schalter für **ausgeblendete Elemente** und **Dateinamenerweiterungen**.

### Eine echte Mac-App
- Helles, dunkles oder System-Design.
- Deutsch, Englisch, Koreanisch, Japanisch, vereinfachtes Chinesisch, Spanisch und Französisch, passend zu deiner Systemsprache.
- Universal Binary für Apple Silicon und Intel.
- Mit einer Developer ID signiert und von Apple notarisiert.
- Meldet sich, wenn eine neue Version erscheint. Keine Telemetrie, kein Konto.

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/images/this-mac.png" alt="Ansicht „Dieser Mac“ mit Ordnern und Laufwerken"></td>
    <td width="50%"><img src="docs/images/icons-dark.png" alt="Ansicht mit großen Symbolen im Dunkelmodus"></td>
  </tr>
  <tr>
    <td align="center"><b>Dieser Mac</b> mit Standardordnern und Laufwerksbelegung</td>
    <td align="center"><b>Große Symbole</b> im Dunkelmodus</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/tabs.png" alt="Viele geöffnete Tabs mit Scrollpfeilen"></td>
    <td width="50%"><img src="docs/images/german.png" alt="Deutsche Oberfläche in der Detailansicht"></td>
  </tr>
  <tr>
    <td align="center"><b>Tabs</b>, die scrollen, wenn du viele öffnest</td>
    <td align="center"><b>Deutsche</b> Oberfläche, passend zur Systemsprache</td>
  </tr>
</table>

## Installation

Mit [Homebrew](https://brew.sh):

```sh
brew install --cask vp-k/tap/explorer-for-mac
```

Später aktualisierst du mit `brew upgrade --cask explorer-for-mac`.

Oder manuell installieren:

1. Lade `Explorer-x.y.z.zip` von der [neuesten Version](https://github.com/vp-k/explorer-for-mac/releases/latest) herunter.
2. Entpacke die Datei und ziehe **Explorer.app** in deinen Ordner **Programme**.
3. Öffne die App.

Die App ist von Apple notarisiert und öffnet sich daher ohne Sicherheitswarnungen.

### Voraussetzungen

- macOS 14 Sonoma oder neuer
- Mac mit Apple Silicon oder Intel

### Berechtigungen

macOS fragt eventuell nach Zugriff, wenn du zum ersten Mal Ordner wie Schreibtisch, Dokumente oder Downloads öffnest.
Klicke auf **Erlauben**, damit Explorer sie anzeigen kann.
Um alles ohne Nachfragen zu durchsuchen, aktiviere Explorer unter **Systemeinstellungen ▸ Datenschutz & Sicherheit ▸ Festplattenvollzugriff**.

## Tastenkürzel

<details open>
<summary><b>Navigation</b></summary>

| Aktion | Kürzel |
|---|---|
| Öffnen | <kbd>Enter</kbd> oder <kbd>⌘</kbd> <kbd>↓</kbd> |
| Zurück / Vorwärts | <kbd>Backspace</kbd> oder <kbd>⌘</kbd> <kbd>[</kbd> / <kbd>⌘</kbd> <kbd>]</kbd> |
| Eine Ebene nach oben | <kbd>⌥</kbd> <kbd>↑</kbd> oder <kbd>⌘</kbd> <kbd>↑</kbd> |
| Adresse bearbeiten | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd>, <kbd>F4</kbd> oder <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd> |
| Suchen | <kbd>⌘</kbd> <kbd>F</kbd>, <kbd>F3</kbd> oder <kbd>Ctrl</kbd> <kbd>E</kbd> |
| Aktualisieren | <kbd>⌘</kbd> <kbd>R</kbd> oder <kbd>F5</kbd> |
| Dieser Mac / Home | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>H</kbd> |
| Programme | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>Dateien</b></summary>

| Aktion | Kürzel |
|---|---|
| Umbenennen | <kbd>F2</kbd> |
| Ausschneiden / Kopieren / Einfügen | <kbd>⌘</kbd> <kbd>X</kbd> / <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>V</kbd> |
| Hierher verschieben | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| Als Pfad kopieren | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> |
| Duplizieren | <kbd>⌘</kbd> <kbd>D</kbd> |
| In den Papierkorb legen | <kbd>Delete</kbd>, <kbd>⌘</kbd> <kbd>Backspace</kbd> oder <kbd>Ctrl</kbd> <kbd>D</kbd> |
| Endgültig löschen | <kbd>⇧</kbd> <kbd>Delete</kbd> oder <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Backspace</kbd> |
| Neuer Ordner | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> |
| Rückgängig / Wiederholen | <kbd>⌘</kbd> <kbd>Z</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Z</kbd> oder <kbd>Ctrl</kbd> <kbd>Y</kbd> |
| Eigenschaften | <kbd>⌘</kbd> <kbd>I</kbd> |
| Alles auswählen | <kbd>⌘</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>Fenster, Tabs und Ansichten</b></summary>

| Aktion | Kürzel |
|---|---|
| Neues Fenster / Neuer Tab | <kbd>⌘</kbd> <kbd>N</kbd> / <kbd>⌘</kbd> <kbd>T</kbd> |
| Tab schließen | <kbd>⌘</kbd> <kbd>W</kbd> |
| Nächster / Vorheriger Tab | <kbd>Ctrl</kbd> <kbd>Tab</kbd> / <kbd>Ctrl</kbd> <kbd>⇧</kbd> <kbd>Tab</kbd> |
| Details / Liste / Mittelgroße / Große Symbole | <kbd>⌘</kbd> <kbd>1</kbd> bis <kbd>⌘</kbd> <kbd>4</kbd> |
| Vorschaufenster | <kbd>⌥</kbd> <kbd>P</kbd> |
| Ausgeblendete Elemente anzeigen | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>.</kbd> |

</details>

`Delete` meint hier die Entfernen-Taste (vorwärts löschen), auf einem MacBook <kbd>Fn</kbd> <kbd>Backspace</kbd>.

## FAQ

<details>
<summary><b>Ersetzt die App den Finder?</b></summary>

Nein. Der Finder läuft weiter, weil macOS ihn für den Schreibtisch braucht.
Explorer ist eine eigenständige App, die du anstelle von Finder-Fenstern verwendest.
Wähle im Kontextmenü **Reveal in Finder**, wann immer du den Finder brauchst.
</details>

<details>
<summary><b>Kann ich einen Ordner aus dem Terminal in Explorer öffnen?</b></summary>

Ja.

```sh
open -a Explorer ~/Projects
```
</details>

<details>
<summary><b>Welche Sprachen werden unterstützt?</b></summary>

Die Oberfläche der App gibt es auf Deutsch, Englisch, Koreanisch, Japanisch, vereinfachtem Chinesisch, Spanisch und Französisch. Sie folgt deiner Systemsprache; bei anderen Systemsprachen wird sie auf Englisch angezeigt.
Die Übersetzungen liegen in `Resources/*.lproj`, und neue Sprachen sind willkommen.
</details>

<details>
<summary><b>Sammelt die App irgendwelche Daten?</b></summary>

Nein. Die App enthält keine Analysefunktionen.
Ihre einzige Netzwerkanfrage ist eine tägliche Prüfung der neuesten Version auf GitHub, bei der nur die App-Version übermittelt wird.
Du kannst sie unter **Explorer ▸ Automatisch nach Updates suchen** ausschalten.
</details>

## Aus dem Quellcode bauen

Erfordert Xcode 16 oder neuer mit der Swift-6-Toolchain.

```sh
git clone https://github.com/vp-k/explorer-for-mac.git
cd explorer-for-mac
scripts/build-app.sh
open build/Explorer.app
```

| Befehl | Was er tut |
|---|---|
| `scripts/build-app.sh` | Universal-Release-Build, ad-hoc signiert |
| `CONFIG=debug scripts/build-app.sh` | Schnellerer Debug-Build nur für diesen Mac |
| `swift test` | Führt die Unit-Tests des Kerns aus |
| `python3 scripts/check-strings.py` | Findet fehlende oder nicht übereinstimmende Übersetzungen |
| `scripts/package.sh` | Baut ein Release und packt es als ZIP |

So signierst und notarisierst du mit deinem eigenen Apple-Entwicklerkonto:

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=your-notarytool-profile \
scripts/package.sh
```

### Projektstruktur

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

Das Kernmodul hängt nur von Foundation ab und ist durch Unit-Tests abgedeckt.
Die App hat keine Abhängigkeiten von Drittanbietern.

## Mitwirken

Fehlerberichte, Ideen und Pull Requests sind willkommen.
Bitte lies vorher [CONTRIBUTING.md](CONTRIBUTING.md).
Fragen und Ideen sind in den [Discussions](https://github.com/vp-k/explorer-for-mac/discussions) willkommen.

Wenn dir Explorer Tastendrücke spart, hilft ein ⭐ auf GitHub anderen, die von Windows kommen, die App zu finden.

## Lizenz

Explorer for Mac wird unter der [MIT-Lizenz](LICENSE) veröffentlicht.

Windows und Datei-Explorer sind Marken der Microsoft Corporation.
Dieses Projekt steht in keiner Verbindung zu Microsoft oder Apple und wird von ihnen weder unterstützt noch empfohlen.
