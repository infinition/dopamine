# Dopamine V2 (macOS)

Notes collantes laterales natives pour macOS (Swift 5.9 / SwiftUI / AppKit), concues pour une empreinte energetique minimale, le support multi-Spaces / plein ecran, et la synchronisation native Apple Notes et Apple Rappels.

## Compilation et lancement

```bash
chmod +x build_app.sh
./build_app.sh
```

## Raccourcis globaux (actifs sur tous les Spaces, sans permission Accessibilite)

- `Option + A` : Ouvrir / fermer le tiroir de note
- `Control + Option + Espace` : Demarrer / arreter la dictee vocale locale
- `Option + N` : Creer une nouvelle note

## Raccourcis dans l'editeur riche

- `Cmd + B` : Gras
- `Cmd + I` : Italique
- `Cmd + U` : Souligne
- Liens URL automatiquement cliquables

## Optimisations energetiques

- Aucun polling permanent pour les rappels : un unique timer macOS (avec tolerance pour Timer Coalescing / App Nap) est programme exactement sur la prochaine echeance.
- Synchronisation Apple Rappels 100% evenementielle via `EKEventStoreChanged`.
- Synchronisation Apple Notes mise en pause automatiquement lors de la mise en veille du Mac (`willSleepNotification`).
- L'animation lumineuse (glow) ne tourne que lorsqu'une echeance est reellement atteinte.
- Chiffrement local AES-256-GCM avec cle stockee dans le Trousseau macOS.
