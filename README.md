<div align="center">

<img src=".github/dopamine.png" alt="Dopamine" width="160">

# Dopamine

**Native macOS sticky notes and reminders that stay hidden at the screen edge until you reach for them. Pull attached note tabs progressively, switch between the left and right side, format rich text with lists and spelling checks, and sync with Apple Notes and Apple Reminders.**

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
[![CI](https://github.com/infinition/dopamine/actions/workflows/ci.yml/badge.svg)](https://github.com/infinition/dopamine/actions/workflows/ci.yml)
[![Release](https://github.com/infinition/dopamine/releases/latest)](https://github.com/infinition/dopamine/releases)

[English](#english) | [Français](#francais)

</div>

---

<a name="english"></a>

## English

Sticky notes on macOS usually mean a permanent window in the way. Dopamine keeps notes and tasks in a hidden transparent panel attached to the left or right screen edge. Nothing is visible at rest: reaching the screen edge reveals the note tabs, holding on a tab pulls the drawer open progressively, and moving away tucks everything back out of sight.

Data stays on the Mac in an AES-256-GCM vault whose key lives in the macOS Keychain. Apple Notes sync is optional and writes new notes to the iCloud `Notes` folder while keeping imported notes in their original folder. Apple Reminders sync uses a dedicated `Dopamine` list.

<div align="center">
<img src="docs/screenshots/drawer.png" alt="Dopamine note drawer with rich text toolbar and tasks" width="360">
</div>

<p align="center"><i>Drawer with rich text formatting bar, tasks, priority flags, and reminders sync.</i></p>

### Features

- **Hidden edge tabs**: the panel is a transparent non-activating window at rest, with no visible tab or rail. Moving the cursor to the chosen screen edge reveals the note tabs; moving away hides them again. The panel follows every Space and full-screen app.
- **Configurable edge reveal delay**: a settings slider adjusts the delay between touching the screen edge and showing the tabs from 0 to 5 seconds (`0` reveals immediately). Leaving the edge before the delay cancels the reveal.
- **Configurable close delay**: a second slider adjusts how long the tabs or open note stay visible after the cursor leaves, from 0 to 5 seconds (`0` keeps the immediate close).
- **Progressive pull interaction**: hovering the edge shows the labels without opening the note. Tabs zoom, brighten, and lift slightly on hover. Holding on a selected tab pulls the drawer open smoothly until the note appears; clicking a tab opens it directly, and an exit cancels the pull.
- **Pinned note tuck**: pinning keeps the note open while you work in it. When you switch to another app or leave the note, it slides into a compact colored handle at the edge with its title and pin icon, saving your exact scroll offset and cursor line. Hovering the handle brings the note straight back to the same line and scroll position without holding or clicking. If the handle stays untouched for 60 seconds (adjustable from 5 to 300 seconds in Settings), it hides completely and the note returns to the normal edge-tab behavior while still remembering where you left off.
- **Left or right side and drawer size**: choose the screen edge from Settings or the status menu, pick Compact, Standard, or Large drawer dimensions, and choose how Dopamine behaves on multi-monitor setups (outer edges only by default so crossing between adjacent displays never triggers the rail).
- **Rich text editor**: bold, italic, underline, strikethrough, bulleted, numbered, and checklist lists with Markdown line-start shortcuts (`- `, `1. `, `[] `, `[x] `) and automatic numbered list renumbering, paragraph alignment, clickable links, live text size scaling, and RTF persistence. Keyboard shortcuts cover `Cmd + B`, `I`, `U`, and `Shift + X`.
- **Spelling and grammar**: continuous spell checking, grammar checking, automatic spelling correction, and automatic language identification for mixed English and French notes.
- **Tasks and Apple Reminders**: due dates, low/medium/high priority flags, inline task creation and editing, completion sync, and a dedicated `Dopamine` list through EventKit with event-driven updates and priority mapping. A quick reminder button opens a calendar with date and time fields, one-click presets for in one hour, tonight, and tomorrow morning, and creates a linked Apple Reminder with an alert.
- **New note picker**: the new note button opens a picker to create a blank note or search, preview, and pin an existing Apple Note to Dopamine without duplicating already linked notes.
- **Apple Notes sync**: new notes are created in the iCloud `Notes` folder (with automatic fallback to the default account), notes imported from any iCloud or local folder update in place, title and body changes stay in sync, notes deleted in Notes are removed from Dopamine, and sync uses SHA-256 change detection with conflict resolution (Mac, Notes, or both).
- **Multiple notes, drag-and-drop reorder, remove, delete undo, and search**: create, drag tabs to reorder, scroll through many notes, remove notes from Dopamine while keeping them in Apple Notes, confirm permanent deletion with instant undo, and search active or removed notes with rich preview.
- **Export and encrypted backup**: export individual notes or all notes to Markdown, and create or restore passphrase-encrypted AES-256-GCM backups.
- **Voice dictation**: local dictation through the Speech framework, on-device when available, with live transcript banner, RTF preservation, and recognition language aligned with the app language.
- **Customizable global shortcuts**: change global shortcuts directly in Settings with automatic keyboard-layout resolution (AZERTY, QWERTY, and other layouts).
- **Launch at login**: optional `SMAppService` login item toggle in Settings, reflecting the live system status.
- **Encrypted local vault**: AES-256-GCM at `~/Library/Application Support/Dopamine/vault.enc`, key stored under `com.infinition.dopamine.vault` in the login Keychain.
- **Apple Glass style**: an option in Settings applies native Liquid Glass to notes, tabs, and the pinned note handle on macOS 26 and later, with a frosted fallback on older versions.
- **Bilingual interface**: English and French with runtime switching, localized plurals and dates, and a parity test on `locales/en.json` and `locales/fr.json`.

<div align="center">
<img src="docs/screenshots/settings.png" alt="Dopamine general settings with edge selection, reveal delay slider and launch at login" width="560">
</div>

<p align="center"><i>General settings: screen edge, edge reveal delay (0 to 5 seconds), launch at login, text size, and language.</i></p>

### Shortcuts

| Action | Shortcut |
| --- | --- |
| Open / close the drawer | `Option + A` |
| Start / stop local dictation | `Ctrl + Option + Space` |
| New note | `Ctrl + Option + N` |
| Bold / italic / underline | `Cmd + B` / `I` / `U` |
| Strikethrough | `Cmd + Shift + X` |
| Reveal tabs and pull a note | Move to the screen edge, then hold on a tab |

Global shortcuts use Carbon hot keys and do not require Accessibility permission.

### Installation (macOS 14+)

1. Download the latest `Dopamine-x.y.z-macos-arm64.dmg` (or `.zip`) from the [Releases](https://github.com/infinition/dopamine/releases) page.
2. Drag `Dopamine.app` into `/Applications`.
3. Because open-source release builds are ad-hoc signed without a paid Apple Developer certificate, clear the macOS quarantine attribute once in Terminal:
   ```bash
   xattr -cr /Applications/Dopamine.app
   ```
4. Launch `Dopamine.app`. It stays in the menu bar; move the cursor to the left or right screen edge to reveal the tabs, or press `Option + A` to open the drawer.
5. Enable Apple Notes or Apple Reminders sync in Settings when needed. macOS requests the matching permissions only when the feature is turned on. After updating an ad-hoc build, reset stale permission decisions if macOS keeps an old one:
   ```bash
   tccutil reset Reminders com.infinition.Dopamine
   tccutil reset AppleEvents com.infinition.Dopamine
   tccutil reset SpeechRecognition com.infinition.Dopamine
   tccutil reset Microphone com.infinition.Dopamine
   ```

### Build from source

Requires macOS 14+ and Xcode Command Line Tools (`swift` 5.9+).

```bash
git clone https://github.com/infinition/dopamine.git
cd dopamine
swift test
./scripts/build_app.sh --launch
```

The script builds the release binary, copies resources and localizations, assembles `dist/Dopamine.app`, and signs ad-hoc with `--identifier com.infinition.Dopamine`. Options:

```bash
./scripts/build_app.sh --install        # copy to /Applications and clear quarantine
./scripts/build_app.sh --launch         # launch dist/Dopamine.app
./scripts/build_app.sh --dmg            # package DMG, ZIP, and checksums-sha256.txt
VERSION=2.3.1 ./scripts/build_app.sh --dmg
```

`build_app.sh` at the repository root forwards to `scripts/build_app.sh`. Release builds produce:

- `dist/Dopamine-<version>-macos-arm64.dmg`
- `dist/Dopamine-<version>-macos-arm64.zip`
- `dist/checksums-sha256.txt`

### Architecture

- `Sources/Dopamine/App`: `DopamineApp` (menu bar item, status menu, side submenu, app delegate) and `DopamineStore` (observable state, persistence, sync orchestration, login item).
- `Sources/Dopamine/Models`: `StickyNote`, `TaskItem` with due date and priority, `TaskPriority`, `ScreenEdge` with vertical side normalization, and backward-compatible `AppSettings`.
- `Sources/Dopamine/Services`: `VaultStorage` (AES-256-GCM and Keychain key), `AppleNotesSync` (AppleScript bridge), `RemindersSync` (EventKit with priority mapping), `VoiceDictationService` (Speech and AVAudioEngine), and `GlobalHotKeyManager`.
- `Sources/Dopamine/Views`: `EdgeTabsView` (hidden rail and attached tabs), `StickyDrawerView` (editor, formatting bar, tasks, priority controls), `QuickReminderPopover` (calendar and time picker with presets), `RichTextEditor` (`NSTextView` with lists, alignment, and spell checking), `SearchWindowView` (search and settings), and `VisualEffectBlur`.
- `Sources/Dopamine/Windows`: `EdgePanelController` (hidden resting panel, full-edge 4 px trigger strips, configurable reveal delay, hover hysteresis, progressive pull geometry).
- `Sources/Dopamine/Localization` and `locales/`: externalized `en.json` and `fr.json` tables with unit-tested parity.
- `Tests/DopamineTests`: localization parity, rich text formatting, priority mapping, and backward-compatible decoding tests.
- `.github/workflows`: CI (tests and release build) and Release (tag-driven DMG, ZIP, and checksums).

### Legal Notice

Dopamine is an independent open-source project licensed under the [MIT License](LICENSE). It is not affiliated with, endorsed by, or sponsored by Apple Inc. Apple, macOS, Apple Notes, and Apple Reminders are trademarks of Apple Inc. Other names belong to their respective owners.

---

<a name="francais"></a>

## Français

Les post-it sur macOS occupent en général une fenêtre permanente qui gêne. Dopamine garde les notes et les tâches dans un panneau transparent masqué accroché au bord gauche ou droit de l'écran. Rien n'est visible au repos : approcher le bord révèle les languettes, maintenir sur une languette tire le tiroir progressivement, et s'éloigner range tout hors de vue.

Les données restent sur le Mac dans un coffre AES-256-GCM dont la clé est stockée dans le Trousseau macOS. La synchronisation Apple Notes est optionnelle et crée les nouvelles notes dans le dossier iCloud `Notes` tout en laissant les notes importées dans leur dossier d'origine. La synchronisation Apple Rappels utilise une liste dédiée `Dopamine`.

<div align="center">
<img src="docs/screenshots/drawer.png" alt="Tiroir de note Dopamine avec barre de mise en forme et tâches" width="360">
</div>

<p align="center"><i>Tiroir avec barre de mise en forme, tâches, drapeaux de priorité et synchronisation Rappels.</i></p>

### Fonctionnalités

- **Languettes masquées au repos** : le panneau est une fenêtre transparente non activante au repos, sans languette ni rail visible. Approcher le curseur du bord choisi révèle les languettes ; s'éloigner les masque à nouveau. Le panneau suit tous les Spaces et les apps en plein écran.
- **Délai d'apparition réglable** : un curseur dans les Réglages ajuste le délai entre le contact avec le bord de l'écran et l'affichage des languettes, de 0 à 5 secondes (`0` affiche immédiatement). Quitter le bord avant la fin du délai annule l'apparition.
- **Délai de fermeture réglable** : un second curseur ajuste le temps pendant lequel les languettes ou la note ouverte restent visibles après la sortie du curseur, de 0 à 5 secondes (`0` conserve la fermeture immédiate).
- **Tirage progressif** : survoler le bord affiche les libellés sans ouvrir la note. Les languettes zooment, s'éclairent et se soulèvent légèrement au survol. Maintenir sur une languette tire le tiroir progressivement jusqu'à révéler la note ; cliquer sur une languette l'ouvre directement, et sortir annule le tirage.
- **Note épinglée rangée** : épingler garde la note ouverte pendant que vous travaillez dedans. Quand vous passez à une autre app ou quittez la note, elle glisse dans une poignée compacte colorée au bord, avec son titre et l'icône d'épingle, en mémorisant le niveau de défilement et la ligne du curseur. Survoler la poignée ramène directement la note exactement au même endroit, sans maintenir ni cliquer. Si la poignée reste sans interaction pendant 60 secondes (réglable de 5 à 300 secondes dans les Réglages), elle se masque complètement et retrouve le comportement normal des languettes au bord tout en conservant votre position de lecture.
- **Côté gauche ou droit et taille du tiroir** : choisissez le côté dans les Réglages ou le menu de la barre des menus, sélectionnez un tiroir Compact, Standard ou Grand, et réglez le comportement multi-écran (bords extérieurs par défaut pour ne pas déclencher le rail en passant entre deux moniteurs).
- **Éditeur de texte riche** : gras, italique, souligné, barré, listes à puces, numérotées et à cocher avec raccourcis Markdown en début de ligne (`- `, `1. `, `[] `, `[x] `) et renumérotation automatique, alignement des paragraphes, liens cliquables, mise à l'échelle de la police sur le RTF existant et persistance RTF. Raccourcis `Cmd + B`, `I`, `U` et `Shift + X`.
- **Orthographe et grammaire** : vérification continue de l'orthographe et de la grammaire, correction orthographique automatique et identification automatique de la langue pour les notes mêlant français et anglais.
- **Tâches et Apple Rappels** : échéances, priorité faible, moyenne ou haute, ajout et édition en ligne des tâches, synchronisation de l'état terminé et liste dédiée `Dopamine` via EventKit avec mises à jour événementielles et correspondance des priorités. Un bouton de rappel rapide ouvre un calendrier avec date et heure, des raccourcis en un clic pour dans une heure, ce soir et demain matin, et crée un rappel Apple lié avec une alerte.
- **Sélecteur de nouvelle note** : le bouton nouvelle note ouvre un sélecteur pour créer une note vide ou rechercher, prévisualiser et épingler une note Apple Notes existante sans doublon.
- **Synchronisation Apple Notes** : les nouvelles notes sont créées dans le dossier iCloud `Notes` (avec repli automatique sur le compte par défaut), les notes importées depuis n'importe quel dossier iCloud ou local sont mises à jour sur place (titre et contenu), les notes supprimées dans Notes sont retirées de Dopamine, avec détection des changements par SHA-256 et résolution des conflits (Mac, Notes ou les deux).
- **Plusieurs notes, réorganisation, retrait, annulation de suppression et recherche** : créer, réordonner les languettes par glisser-déposer, faire défiler de nombreuses notes, retirer des notes de Dopamine tout en les conservant dans Apple Notes, confirmer la suppression définitive avec annulation immédiate, et rechercher dans les notes actives ou retirées avec aperçu riche.
- **Export et sauvegarde chiffrée** : exportez une note ou toutes les notes en Markdown, et créez ou restaurez des sauvegardes chiffrées en AES-256-GCM protégées par phrase secrète.
- **Dictée vocale** : dictée locale via le framework Speech, sur l'appareil quand c'est disponible, avec bandeau de transcription en direct, conservation du formatage RTF et langue alignée sur celle de l'application.
- **Raccourcis globaux personnalisables** : modifiez vos raccourcis globaux directement dans les Réglages avec résolution automatique selon la disposition du clavier (AZERTY, QWERTY et autres).
- **Lancement au démarrage** : option `SMAppService` dans les Réglages, reflétant l'état système réel.
- **Coffre local chiffré** : AES-256-GCM dans `~/Library/Application Support/Dopamine/vault.enc`, clé stockée sous `com.infinition.dopamine.vault` dans le Trousseau de session.
- **Style Apple Glass** : une option dans les Réglages applique Liquid Glass natif aux notes, aux languettes et à la poignée de note épinglée sur macOS 26 et ultérieur, avec un rendu givré sur les versions plus anciennes.
- **Interface bilingue** : français et anglais avec changement à chaud, pluriels et dates localisés, et test de parité sur `locales/en.json` et `locales/fr.json`.

<div align="center">
<img src="docs/screenshots/settings.png" alt="Réglages généraux Dopamine avec choix du bord, curseur de délai d'apparition et lancement à l'ouverture de session" width="560">
</div>

<p align="center"><i>Réglages généraux : bord de l'écran, délai d'apparition (0 à 5 secondes), lancement à l'ouverture de session, taille du texte et langue.</i></p>

### Raccourcis

| Action | Raccourci |
| --- | --- |
| Ouvrir / fermer le tiroir | `Option + A` |
| Démarrer / arrêter la dictée locale | `Ctrl + Option + Espace` |
| Nouvelle note | `Ctrl + Option + N` |
| Gras / italique / souligné | `Cmd + B` / `I` / `U` |
| Barré | `Cmd + Shift + X` |
| Afficher les languettes et tirer une note | Approcher le bord de l'écran, puis maintenir sur une languette |

Les raccourcis globaux utilisent les hot keys Carbon et ne demandent pas la permission Accessibilité.

### Installation (macOS 14+)

1. Téléchargez `Dopamine-x.y.z-macos-arm64.dmg` (ou `.zip`) depuis la page [Releases](https://github.com/infinition/dopamine/releases).
2. Glissez `Dopamine.app` dans `/Applications`.
3. L'application open source étant signée en ad-hoc sans certificat Apple Developer payant, retirez l'attribut de quarantaine macOS une seule fois dans le Terminal :
   ```bash
   xattr -cr /Applications/Dopamine.app
   ```
4. Lancez `Dopamine.app`. Elle reste dans la barre des menus ; approchez le curseur du bord gauche ou droit de l'écran pour révéler les languettes, ou appuyez sur `Option + A` pour ouvrir le tiroir.
5. Activez la synchronisation Apple Notes ou Apple Rappels dans les Réglages si besoin. macOS demande les permissions correspondantes uniquement lorsque la fonction est activée. Après une mise à jour ad-hoc, réinitialisez les permissions obsolètes si macOS conserve une ancienne décision :
   ```bash
   tccutil reset Reminders com.infinition.Dopamine
   tccutil reset AppleEvents com.infinition.Dopamine
   tccutil reset SpeechRecognition com.infinition.Dopamine
   tccutil reset Microphone com.infinition.Dopamine
   ```

### Compiler depuis les sources

Prérequis : macOS 14+ et les outils en ligne de commande Xcode (`swift` 5.9+).

```bash
git clone https://github.com/infinition/dopamine.git
cd dopamine
swift test
./scripts/build_app.sh --launch
```

Le script compile le binaire release, copie les ressources et les localisations, assemble `dist/Dopamine.app` et signe en ad-hoc avec `--identifier com.infinition.Dopamine`. Options :

```bash
./scripts/build_app.sh --install        # copie dans /Applications et retire la quarantaine
./scripts/build_app.sh --launch         # lance dist/Dopamine.app
./scripts/build_app.sh --dmg            # génère le DMG, le ZIP et checksums-sha256.txt
VERSION=2.3.1 ./scripts/build_app.sh --dmg
```

`build_app.sh` à la racine du dépôt redirige vers `scripts/build_app.sh`. Les builds de release produisent :

- `dist/Dopamine-<version>-macos-arm64.dmg`
- `dist/Dopamine-<version>-macos-arm64.zip`
- `dist/checksums-sha256.txt`

### Architecture

- `Sources/Dopamine/App` : `DopamineApp` (icône de barre des menus, menu de statut, sous-menu de côté, délégué) et `DopamineStore` (état observable, persistance, orchestration des synchros, login item).
- `Sources/Dopamine/Models` : `StickyNote`, `TaskItem` avec échéance et priorité, `TaskPriority`, `ScreenEdge` avec normalisation sur un bord vertical, et `AppSettings` rétrocompatible.
- `Sources/Dopamine/Services` : `VaultStorage` (AES-256-GCM et clé Trousseau), `AppleNotesSync` (pont AppleScript), `RemindersSync` (EventKit et priorité), `VoiceDictationService` (Speech et AVAudioEngine) et `GlobalHotKeyManager`.
- `Sources/Dopamine/Views` : `EdgeTabsView` (rail masqué et languettes accrochées), `StickyDrawerView` (éditeur, barre de mise en forme, tâches, priorités), `QuickReminderPopover` (calendrier et sélecteur d'heure avec raccourcis), `RichTextEditor` (`NSTextView` avec listes, alignement et vérification orthographique), `SearchWindowView` (recherche et réglages) et `VisualEffectBlur`.
- `Sources/Dopamine/Windows` : `EdgePanelController` (panneau masqué au repos, bandes de déclenchement de 4 px sur tout le bord, délai d'apparition réglable, hystérésis de survol, géométrie de tirage progressif).
- `Sources/Dopamine/Localization` et `locales/` : tables externalisées `en.json` et `fr.json` avec parité vérifiée par tests.
- `Tests/DopamineTests` : parité de localisation, mise en forme riche, correspondance des priorités et décodage rétrocompatible.
- `.github/workflows` : CI (tests et build release) et Release (DMG, ZIP et checksums sur tag).

### Mention légale

Dopamine est un projet open source indépendant sous [licence MIT](LICENSE). Il n'est ni affilié, ni approuvé, ni sponsorisé par Apple Inc. Apple, macOS, Apple Notes et Apple Rappels sont des marques d'Apple Inc. Les autres noms appartiennent à leurs propriétaires respectifs.
