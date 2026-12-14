<p align="center">
  <img src=".github/dopamine.png" width="160" alt="Dopamine icon">
</p>

<h1 align="center">Dopamine</h1>

<p align="center">Native macOS sticky notes docked to your screen edge, with Apple Notes and Apple Reminders sync.</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5.9-orange" alt="Swift 5.9">
</p>

<p align="center"><a href="#english">English</a> | <a href="#francais">Français</a></p>

<a id="english"></a>
## English

Dopamine is a menu bar application built with SwiftUI and AppKit. Notes live in a slim rail attached to any screen edge, stay available on every Space and full-screen app, and open in a floating drawer when needed. Data stays on the Mac, encrypted with AES-256-GCM using a key stored in the macOS Keychain.

### Features

- Edge rail on the left, right, top, or bottom of the screen, draggable to another edge. The panel is non-activating and follows the active Space.
- Tabs attached to the screen edge show one color per note at rest. Hovering the rail reveals their labels, and holding on a tab pulls it open progressively before the note appears. Clicking a tab opens the note directly.
- Multiple notes with rich text (bold, italic, underline, clickable links), tasks with due dates, archive, and search.
- Optional sync with Apple Notes (dedicated `Dopamine` folder) using SHA-256 change detection and conflict resolution (Mac, Notes, or both).
- Optional sync with Apple Reminders (dedicated `Dopamine` list), event-driven through `EKEventStoreChanged` with a single timer set to the next due date.
- Local voice dictation through the Speech framework, on-device when available.
- English and French interface with runtime language switching.

<p align="center">
  <img src="docs/screenshots/drawer.png" width="320" alt="Dopamine note drawer on the right screen edge">
</p>

### Shortcuts

| Action | Shortcut |
| --- | --- |
| Open / close the drawer | `Option + A` |
| Start / stop local dictation | `Ctrl + Option + Space` |
| New note | `Option + N` |
| Bold / italic / underline | `Cmd + B` / `I` / `U` |
| Move the rail | Drag the handle on the rail |
| Reveal tabs and pull a note | Hover the rail, then hold on a tab |

Global shortcuts use Carbon hot keys and do not require Accessibility permission.

### Installation

Download the latest DMG or ZIP release, copy `Dopamine.app` to `/Applications`, then clear the quarantine attribute because the build is signed ad-hoc:

```bash
xattr -cr /Applications/Dopamine.app
open /Applications/Dopamine.app
```

Dopamine appears in the menu bar. Click the icon to open the menu, or press `Option + A` to show the note drawer.

System permissions (Reminders, Automation for Apple Notes, Speech Recognition, Microphone) are requested only when the matching feature is enabled. After reinstalling with a new signature, reset them if macOS keeps a stale decision:

```bash
tccutil reset Reminders com.infinition.Dopamine
tccutil reset AppleEvents com.infinition.Dopamine
tccutil reset SpeechRecognition com.infinition.Dopamine
tccutil reset Microphone com.infinition.Dopamine
```

### Build from source

Requirements: macOS 14 or later, Xcode command line tools with Swift 5.9 or later.

```bash
swift test
./scripts/build_app.sh
```

The script builds the release binary, generates the icon when missing, assembles `dist/Dopamine.app`, copies localization resources, signs ad-hoc with `--identifier com.infinition.Dopamine`, and launches the app. Options:

```bash
./scripts/build_app.sh --install        # copy to /Applications, clear quarantine, launch
./scripts/build_app.sh --dmg            # also create dist/Dopamine-2.0.0.dmg
./scripts/build_app.sh --no-launch      # build only
```

`build_app.sh` at the repository root forwards to `scripts/build_app.sh`.

### Architecture

```
Sources/Dopamine/
  App/DopamineApp.swift          Menu bar item, main menu, app delegate
  App/DopamineStore.swift        Observable state, notes, sync orchestration, tasks
  Models/StickyNote.swift        Note, task, settings models
  Services/VaultStorage.swift    AES-256-GCM vault and Keychain key
  Services/AppleNotesSync.swift  AppleScript bridge to Apple Notes
  Services/RemindersSync.swift   EventKit reminders sync
  Services/VoiceDictationService.swift  Speech + AVAudioEngine dictation
  Services/GlobalHotKeyManager.swift    Carbon global hot keys
  Views/EdgeTabsView.swift       Edge rail and labels
  Views/StickyDrawerView.swift   Note drawer, tasks, conflict banner
  Views/RichTextEditor.swift     NSTextView rich text editor
  Views/SearchWindowView.swift   Search and settings window
  Views/VisualEffectBlur.swift   Vibrancy wrapper
  Windows/EdgePanelController.swift     Floating panel and screen edge layout
  Localization/L10n.swift        Runtime localization, plurals, dates
locales/en.json, locales/fr.json  Interface strings, parity checked by tests
Resources/*.lproj/InfoPlist.strings  Localized usage descriptions
scripts/generate_icon.swift      Squircle icon generator (.icns via iconutil)
scripts/build_app.sh             App bundle, signing, DMG, install
Tests/DopamineTests/             Localization parity and formatting tests
```

The vault is stored at `~/Library/Application Support/Dopamine/vault.enc`. The encryption key is kept in the login Keychain under service `com.infinition.dopamine.vault`.

### Legal notice

Dopamine is an independent open source project. It is not affiliated with, endorsed by, or sponsored by Apple Inc. Apple, macOS, Apple Notes, and Apple Reminders are trademarks of Apple Inc. Other names are the property of their respective owners.

### License

MIT, see [LICENSE](LICENSE). Copyright (c) 2026 infinition.

<a id="francais"></a>
## Français

Dopamine est une application de barre des menus construite avec SwiftUI et AppKit. Les notes vivent dans un rail discret accroché au bord de l'écran, restent disponibles sur tous les Spaces et apps en plein écran, et s'ouvrent dans un tiroir flottant. Les données restent sur le Mac, chiffrées en AES-256-GCM avec une clé stockée dans le Trousseau macOS.

### Fonctionnalités

- Rail sur le bord gauche, droit, haut ou bas de l'écran, déplaçable vers un autre bord. Le panneau est non activant et suit le Space actif.
- Des languettes accrochées au bord de l'écran affichent une couleur par note au repos. Survoler le rail révèle leurs libellés, et maintenir sur une languette la tire progressivement avant d'afficher la note. Cliquer sur une languette ouvre la note directement.
- Plusieurs notes avec texte riche (gras, italique, souligné, liens cliquables), tâches avec échéances, archive et recherche.
- Synchronisation optionnelle avec Apple Notes (dossier dédié `Dopamine`) avec détection des changements par SHA-256 et résolution des conflits (Mac, Notes ou les deux).
- Synchronisation optionnelle avec Apple Rappels (liste dédiée `Dopamine`), événementielle via `EKEventStoreChanged` avec un seul timer réglé sur la prochaine échéance.
- Dictée vocale locale via le framework Speech, sur l'appareil quand c'est disponible.
- Interface anglaise et française avec changement de langue à chaud.

<p align="center">
  <img src="docs/screenshots/drawer.png" width="320" alt="Tiroir de note Dopamine sur le bord droit de l'écran">
</p>

### Raccourcis

| Action | Raccourci |
| --- | --- |
| Ouvrir / fermer le tiroir | `Option + A` |
| Démarrer / arrêter la dictée locale | `Ctrl + Option + Espace` |
| Nouvelle note | `Option + N` |
| Gras / italique / souligné | `Cmd + B` / `I` / `U` |
| Déplacer le rail | Glisser la poignée du rail |
| Afficher les languettes et tirer une note | Survoler le rail, puis maintenir sur une languette |

Les raccourcis globaux utilisent les hot keys Carbon et ne demandent pas la permission Accessibilité.

### Installation

Télécharger le dernier DMG ou ZIP de la release, copier `Dopamine.app` dans `/Applications`, puis retirer l'attribut de quarantaine car la signature est ad-hoc :

```bash
xattr -cr /Applications/Dopamine.app
open /Applications/Dopamine.app
```

Dopamine apparaît dans la barre des menus. Cliquer sur l'icône pour ouvrir le menu, ou appuyer sur `Option + A` pour afficher le tiroir de notes.

Les permissions système (Rappels, Automatisation pour Apple Notes, Reconnaissance vocale, Microphone) sont demandées uniquement quand la fonction correspondante est activée. Après une réinstallation avec une nouvelle signature, les réinitialiser si macOS conserve une décision obsolète :

```bash
tccutil reset Reminders com.infinition.Dopamine
tccutil reset AppleEvents com.infinition.Dopamine
tccutil reset SpeechRecognition com.infinition.Dopamine
tccutil reset Microphone com.infinition.Dopamine
```

### Compilation depuis les sources

Prérequis : macOS 14 ou plus récent, outils en ligne de commande Xcode avec Swift 5.9 ou plus récent.

```bash
swift test
./scripts/build_app.sh
```

Le script compile le binaire release, génère l'icône si elle manque, assemble `dist/Dopamine.app`, copie les ressources de localisation, signe en ad-hoc avec `--identifier com.infinition.Dopamine` et lance l'application. Options :

```bash
./scripts/build_app.sh --install        # copie dans /Applications, retire la quarantaine, lance
./scripts/build_app.sh --dmg            # crée aussi dist/Dopamine-2.0.0.dmg
./scripts/build_app.sh --no-launch      # compilation seule
```

`build_app.sh` à la racine du dépôt redirige vers `scripts/build_app.sh`.

### Architecture

```
Sources/Dopamine/
  App/DopamineApp.swift          Icône de barre des menus, menu principal, délégué
  App/DopamineStore.swift        État observable, notes, orchestration de synchro, tâches
  Models/StickyNote.swift        Modèles note, tâche, réglages
  Services/VaultStorage.swift    Coffre AES-256-GCM et clé Trousseau
  Services/AppleNotesSync.swift  Pont AppleScript vers Apple Notes
  Services/RemindersSync.swift   Synchro Rappels via EventKit
  Services/VoiceDictationService.swift  Dictée Speech + AVAudioEngine
  Services/GlobalHotKeyManager.swift    Hot keys globaux Carbon
  Views/EdgeTabsView.swift       Rail et libellés
  Views/StickyDrawerView.swift   Tiroir de note, tâches, bannière de conflit
  Views/RichTextEditor.swift     Éditeur riche NSTextView
  Views/SearchWindowView.swift   Fenêtre recherche et réglages
  Views/VisualEffectBlur.swift   Enveloppe vibrancy
  Windows/EdgePanelController.swift     Panneau flottant et disposition en bord d'écran
  Localization/L10n.swift        Localisation à chaud, pluriels, dates
locales/en.json, locales/fr.json  Chaînes d'interface, parité vérifiée par tests
Resources/*.lproj/InfoPlist.strings  Descriptions d'usage localisées
scripts/generate_icon.swift      Générateur d'icône squircle (.icns via iconutil)
scripts/build_app.sh             Bundle app, signature, DMG, installation
Tests/DopamineTests/             Tests de parité de localisation et de formatage
```

Le coffre est stocké dans `~/Library/Application Support/Dopamine/vault.enc`. La clé de chiffrement reste dans le Trousseau de session sous le service `com.infinition.dopamine.vault`.

### Mention légale

Dopamine est un projet open source indépendant. Il n'est ni affilié, ni approuvé, ni sponsorisé par Apple Inc. Apple, macOS, Apple Notes et Apple Rappels sont des marques d'Apple Inc. Les autres noms appartiennent à leurs propriétaires respectifs.

### Licence

MIT, voir [LICENSE](LICENSE). Copyright (c) 2026 infinition.
