# VODKA Easy Installer

Installeur et launcher automatique pour **[VODKA](https://github.com/skuza-oss/vodka)** (couche de compatibilité Windows D3D12 / NVIDIA RTX).

> **Ce dépôt ne contient aucun fichier de jeu, binaire propriétaire ou asset.** Vous devez fournir votre propre dossier de jeu (`game_scarlett_master.exe`).

## Installation en 1 ligne (PowerShell)

Ouvrez PowerShell et collez :

```powershell
irm https://raw.githubusercontent.com/soulgp22/vodka-easy-installer/main/install.ps1 | iex
```

Ou téléchargez le dépôt et double-cliquez sur **`Install-VODKA.cmd`**.

## Ce que fait l'installeur

1. **Demande le chemin du jeu** (collage direct ou sélecteur de dossier Windows) et vérifie la présence de `game_scarlett_master.exe`.
2. **Télécharge la dernière release de VODKA** depuis `skuza-oss/vodka` (avec miroir automatique `git.gtahub.st/skuza/vodka`) et vérifie le hash **SHA-256**.
3. **Installe les runtimes requis** (`D3D12 Agility SDK`, `DLSS`, `Streamline`, `SDL3`).
4. **Configure Windows & NVIDIA** : GPU Hautes Performances (`GpuPreference=2`) + profil NVIDIA shader heap (`vodka.exe nvprofile`).
5. **Crée le raccourci sur le Bureau** (`GTA VI (VODKA)`), relié au launcher auto-update.

## Fonctionnalités du launcher (`vodka-auto-launcher.ps1`)

- **Auto-mise à jour du launcher** depuis ce dépôt GitHub (`soulgp22/vodka-easy-installer`) : si une nouvelle version du script est dispo, un message propose de la mettre à jour puis relance automatiquement le launcher.
- **Mise à jour de VODKA avec confirmation** à chaque démarrage depuis `skuza-oss/vodka` (avec miroir auto `git.gtahub.st/skuza/vodka`) : propose de mettre à jour (`[O/n]`) tout en conservant vos sauvegardes, votre cache et vos runtimes.
- **Menu rapide avant lancement** :
  - Choix **Xbox Series X / Series S**
  - **DLSS** (`Quality`, `Balanced`, `Performance`, `Ultra Quality`, `Native`, `Off`)
  - **DLSS Frame Generation** (`2x`, `3x`, `4x`) + **NVIDIA Reflex Boost**
  - **Ray Tracing** (`OFF` via `LARP_RT=off`, `Default`, `Low`, `Medium`, `High`, `Ultra` — garde `rt_local_shadows = default` pour éviter le bug d'ombres en blocs 16×16)
  - **Résolution** (`4K`, `1440p`, `1080p`, `Default`)
  - **Preset RTX en 1 touche** ou accès direct au launcher graphique `vodka-launcher.exe`.
