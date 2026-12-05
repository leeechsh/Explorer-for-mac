<div align="center">

[English](README.md) · [한국어](README.ko.md) · [日本語](README.ja.md) · [简体中文](README.zh-CN.md) · [Español](README.es.md) · [Deutsch](README.de.md) · **Français**

<img src="docs/images/icon.png" width="128" alt="Icône d'Explorer for Mac">

# Explorer for Mac

**L'Explorateur de fichiers de Windows 11 que vous connaissez déjà, reconstruit nativement pour macOS.**

Entrée ouvre. F2 renomme. Couper-coller fonctionne, tout simplement. Tapez un chemin dans la barre d'adresse.<br>
Le tout dans une fenêtre Mac native et épurée.

[![Dernière version](https://img.shields.io/github/v/release/vp-k/explorer-for-mac?label=release&color=2f6fde)](https://github.com/vp-k/explorer-for-mac/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](#configuration-requise)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Notarisée](https://img.shields.io/badge/Apple-notarized-34c759)](#installation)
[![Licence : MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**Télécharger**](https://github.com/vp-k/explorer-for-mac/releases/latest) ·
[Fonctionnalités](#fonctionnalités) ·
[Raccourcis](#raccourcis-clavier) ·
[Compiler depuis les sources](#compiler-depuis-les-sources)

<br>

<img src="docs/images/demo-en.gif" width="820" alt="Démo : Entrée ouvre, F2 renomme, couper-coller, saisie d’un chemin, Ce Mac, onglets">

</div>

## Pourquoi Explorer for Mac ?

Passer de Windows au Mac, c'est réapprendre à gérer ses fichiers.
Le Finder renomme quand vous appuyez sur Retour, n'a pas de vrai couper-coller, ignore la touche Retour arrière et cache le chemin.

Explorer for Mac conserve vos habitudes Windows dans une app Mac native.
Ce n'est ni un portage ni une surcouche web. Elle est écrite en Swift avec AppKit, se lance instantanément et suit le thème et la langue de votre système.

| Vous voulez… | Explorer for Mac | Finder |
|---|---|---|
| Ouvrir l'élément sélectionné | <kbd>Enter</kbd> | <kbd>⌘</kbd> <kbd>↓</kbd> (Retour renomme) |
| Renommer | <kbd>F2</kbd> | <kbd>Return</kbd> |
| Couper et coller | <kbd>⌘</kbd> <kbd>X</kbd>, puis <kbd>⌘</kbd> <kbd>V</kbd> | Copier, puis <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> uniquement |
| Revenir en arrière | <kbd>Backspace</kbd> | <kbd>⌘</kbd> <kbd>[</kbd> |
| Remonter d'un niveau | <kbd>⌥</kbd> <kbd>↑</kbd> | <kbd>⌘</kbd> <kbd>↑</kbd> |
| Saisir un chemin | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd> ou <kbd>F4</kbd>, directement dans la barre d'adresse | Une fenêtre « Aller au dossier » séparée |
| Voir les dossiers en premier | Toujours, avec un tri numérique naturel | Nécessite un réglage |
| Créer un fichier texte | Nouveau ▸ Document texte | Impossible |
| Copier le chemin d'un fichier | Clic droit ▸ Copier en tant que chemin d'accès | Maintenir <kbd>⌥</kbd> et faire un clic droit |
| Coller dans le même dossier | `Rapport - Copie.txt` | `Rapport copie.txt` |
| Copier un dossier sur un autre | Fusionne le contenu, comme sous Windows | Remplace le dossier entier |

> [!TIP]
> La plupart des raccourcis <kbd>Ctrl</kbd> de Windows fonctionnent aussi. <kbd>Ctrl</kbd> <kbd>C</kbd> copie et <kbd>Ctrl</kbd> <kbd>V</kbd> colle, même avec une source de saisie non latine.

## Fonctionnalités

### Navigation
- **Barre d'adresse en fil d'Ariane.** Cliquez sur une partie du chemin pour y aller, ou sur le `›` à côté pour choisir un sous-dossier.
- **Saisissez n'importe quel chemin.** Accepte `~`, les barres obliques inverses à la Windows et `%USERPROFILE%`.
- **Onglets.** Ouvrez des dossiers dans de nouveaux onglets, faites-les glisser pour les réorganiser et passez de l'un à l'autre avec <kbd>Ctrl</kbd> <kbd>Tab</kbd>.
- **Volet de navigation** avec Accueil, Accès rapide, Ce Mac avec l'occupation des disques, et la Corbeille.
- **Accès rapide.** Épinglez un dossier en le faisant glisser, depuis le menu contextuel, ou épinglez le dossier dans lequel vous êtes. Faites glisser les dossiers épinglés pour les réorganiser.
- **Vue Ce Mac.** Les dossiers standard et chaque disque avec son espace libre, comme Ce PC sous Windows.

### Fichiers
- **Couper, copier et coller** entre dossiers, onglets et fenêtres. Les éléments coupés restent estompés jusqu'au collage.
- **Annuler et rétablir** pour les déplacements, copies, renommages, nouveaux éléments et mises à la corbeille.
- **Fenêtre de conflit** pour remplacer, ignorer ou conserver les deux, avec une option pour l'appliquer à tous.
- **Fenêtre de progression** avec la vitesse, le temps restant et un bouton Annuler. L'annulation revient sur ce qui a déjà été copié.
- **Nouveau dossier et nouveau document texte** en un clic, prêts à être renommés.
- **ZIP.** Compresser en ZIP et Extraire tout. Les noms de fichiers non anglais sont marqués en UTF-8.
- **Recherche** dans le dossier actuel et ses sous-dossiers, avec des caractères génériques comme `*.pdf`.

### Vues
- **Détails, Liste, Icônes moyennes et Grandes icônes**, à basculer avec <kbd>⌘</kbd> <kbd>1</kbd> à <kbd>⌘</kbd> <kbd>4</kbd>.
- **Tri** par nom, date de modification, type, taille ou date de création. Les dossiers viennent toujours en premier.
- **Volet de visualisation** pour les images, le texte et tout ce que Coup d'œil peut afficher.
- **Fenêtre Propriétés** avec la taille, le contenu, les dates et l'emplacement.
- Options pour afficher les **éléments masqués** et les **extensions de noms de fichiers**.

### Une vraie app Mac
- Thème clair, sombre ou celui du système.
- Français, anglais, coréen, japonais, chinois simplifié, espagnol et allemand, selon la langue du système.
- Binaire universel pour Apple silicon et Intel.
- Signée avec un Developer ID et notarisée par Apple.
- Vous prévient quand une nouvelle version sort. Aucune télémétrie, aucun compte.

## Captures d'écran

<table>
  <tr>
    <td width="50%"><img src="docs/images/this-mac.png" alt="Vue Ce Mac avec les dossiers et les disques"></td>
    <td width="50%"><img src="docs/images/icons-dark.png" alt="Vue Grandes icônes en mode sombre"></td>
  </tr>
  <tr>
    <td align="center"><b>Ce Mac</b> avec les dossiers standard et l'occupation des disques</td>
    <td align="center"><b>Grandes icônes</b> en mode sombre</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/tabs.png" alt="De nombreux onglets ouverts avec des flèches de défilement"></td>
    <td width="50%"><img src="docs/images/french.png" alt="Vue Ce Mac en français"></td>
  </tr>
  <tr>
    <td align="center"><b>Des onglets</b> qui défilent quand vous en ouvrez beaucoup</td>
    <td align="center">Interface en <b>français</b>, selon la langue du système</td>
  </tr>
</table>

## Installation

Avec [Homebrew](https://brew.sh) :

```sh
brew install --cask vp-k/tap/explorer-for-mac
```

Pour mettre à jour plus tard : `brew upgrade --cask explorer-for-mac`.

Ou installez-la manuellement :

1. Téléchargez `Explorer-x.y.z.zip` depuis la [dernière version](https://github.com/vp-k/explorer-for-mac/releases/latest).
2. Décompressez-le et faites glisser **Explorer.app** dans votre dossier **Applications**.
3. Ouvrez-la.

L'app est notarisée par Apple, elle s'ouvre donc sans avertissement de sécurité.

### Configuration requise

- macOS 14 Sonoma ou ultérieur
- Mac avec Apple silicon ou Intel

### Autorisations

macOS peut demander l'accès la première fois que vous ouvrez des dossiers comme Bureau, Documents ou Téléchargements.
Cliquez sur **Autoriser** pour qu'Explorer puisse en afficher le contenu.
Pour tout parcourir sans demandes, activez Explorer dans **Réglages Système ▸ Confidentialité et sécurité ▸ Accès complet au disque**.

## Raccourcis clavier

<details open>
<summary><b>Navigation</b></summary>

| Action | Raccourci |
|---|---|
| Ouvrir | <kbd>Enter</kbd> ou <kbd>⌘</kbd> <kbd>↓</kbd> |
| Précédent / Suivant | <kbd>Backspace</kbd> ou <kbd>⌘</kbd> <kbd>[</kbd> / <kbd>⌘</kbd> <kbd>]</kbd> |
| Remonter d'un niveau | <kbd>⌥</kbd> <kbd>↑</kbd> ou <kbd>⌘</kbd> <kbd>↑</kbd> |
| Modifier l'adresse | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd>, <kbd>F4</kbd> ou <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd> |
| Rechercher | <kbd>⌘</kbd> <kbd>F</kbd>, <kbd>F3</kbd> ou <kbd>Ctrl</kbd> <kbd>E</kbd> |
| Actualiser | <kbd>⌘</kbd> <kbd>R</kbd> ou <kbd>F5</kbd> |
| Ce Mac / Accueil | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>H</kbd> |
| Applications | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>Fichiers</b></summary>

| Action | Raccourci |
|---|---|
| Renommer | <kbd>F2</kbd> |
| Couper / Copier / Coller | <kbd>⌘</kbd> <kbd>X</kbd> / <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>V</kbd> |
| Déplacer ici | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| Copier en tant que chemin d'accès | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> |
| Dupliquer | <kbd>⌘</kbd> <kbd>D</kbd> |
| Placer dans la Corbeille | <kbd>Delete</kbd>, <kbd>⌘</kbd> <kbd>Backspace</kbd> ou <kbd>Ctrl</kbd> <kbd>D</kbd> |
| Supprimer définitivement | <kbd>⇧</kbd> <kbd>Delete</kbd> ou <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Backspace</kbd> |
| Nouveau dossier | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> |
| Annuler / Rétablir | <kbd>⌘</kbd> <kbd>Z</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Z</kbd> ou <kbd>Ctrl</kbd> <kbd>Y</kbd> |
| Propriétés | <kbd>⌘</kbd> <kbd>I</kbd> |
| Tout sélectionner | <kbd>⌘</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>Fenêtres, onglets et vues</b></summary>

| Action | Raccourci |
|---|---|
| Nouvelle fenêtre / Nouvel onglet | <kbd>⌘</kbd> <kbd>N</kbd> / <kbd>⌘</kbd> <kbd>T</kbd> |
| Fermer l'onglet | <kbd>⌘</kbd> <kbd>W</kbd> |
| Onglet suivant / précédent | <kbd>Ctrl</kbd> <kbd>Tab</kbd> / <kbd>Ctrl</kbd> <kbd>⇧</kbd> <kbd>Tab</kbd> |
| Détails / Liste / Icônes moyennes / Grandes icônes | <kbd>⌘</kbd> <kbd>1</kbd> à <kbd>⌘</kbd> <kbd>4</kbd> |
| Volet de visualisation | <kbd>⌥</kbd> <kbd>P</kbd> |
| Afficher les éléments masqués | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>.</kbd> |

</details>

Ici, `Delete` désigne la touche d'effacement vers l'avant, <kbd>Fn</kbd> <kbd>Backspace</kbd> sur un MacBook.

## FAQ

<details>
<summary><b>Remplace-t-elle le Finder ?</b></summary>

Non. Le Finder continue de tourner, car macOS l'utilise pour le bureau.
Explorer est une app distincte que vous utilisez à la place des fenêtres du Finder.
Choisissez **Afficher dans le Finder** dans le menu contextuel chaque fois que vous avez besoin du Finder.
</details>

<details>
<summary><b>Puis-je ouvrir un dossier dans Explorer depuis le Terminal ?</b></summary>

Oui.

```sh
open -a Explorer ~/Projects
```
</details>

<details>
<summary><b>Quelles langues sont prises en charge ?</b></summary>

L'interface de l'app est disponible en français, anglais, coréen, japonais, chinois simplifié, espagnol et allemand, et suit la langue de votre système. Si votre système est réglé sur une autre langue, l'app s'affiche en anglais.
Les traductions se trouvent dans `Resources/*.lproj`, et les nouvelles langues sont les bienvenues.
</details>

<details>
<summary><b>Collecte-t-elle des données ?</b></summary>

Non. L'app ne contient aucun outil d'analyse.
Sa seule requête réseau est une vérification quotidienne de la dernière version sur GitHub, qui n'envoie que la version de l'app.
Vous pouvez la désactiver dans **Explorateur ▸ Rechercher automatiquement les mises à jour**.
</details>

## Compiler depuis les sources

Nécessite Xcode 16 ou ultérieur avec la chaîne d'outils Swift 6.

```sh
git clone https://github.com/vp-k/explorer-for-mac.git
cd explorer-for-mac
scripts/build-app.sh
open build/Explorer.app
```

| Commande | Ce qu'elle fait |
|---|---|
| `scripts/build-app.sh` | Build de release universel, signé ad hoc |
| `CONFIG=debug scripts/build-app.sh` | Build de débogage plus rapide, pour ce Mac uniquement |
| `swift test` | Lance les tests unitaires du cœur |
| `python3 scripts/check-strings.py` | Repère les traductions manquantes ou incohérentes |
| `scripts/package.sh` | Compile et crée l'archive zip d'une release |

Pour signer et notariser avec votre propre compte développeur Apple :

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=your-notarytool-profile \
scripts/package.sh
```

### Structure du projet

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

Le module cœur ne dépend que de Foundation et est couvert par des tests unitaires.
L'app n'a aucune dépendance tierce.

## Contribuer

Les rapports de bugs, les idées et les pull requests sont les bienvenus.
Merci de lire d'abord [CONTRIBUTING.md](CONTRIBUTING.md).
Les questions et les idées sont les bienvenues dans les [Discussions](https://github.com/vp-k/explorer-for-mac/discussions).

Si Explorateur vous fait gagner du temps, une ⭐ sur GitHub aide d'autres personnes venues de Windows à le trouver.

## Licence

Explorer for Mac est distribué sous [licence MIT](LICENSE).

Windows et Explorateur de fichiers sont des marques de Microsoft Corporation.
Ce projet n'est ni affilié à Microsoft ou Apple, ni approuvé par eux.
