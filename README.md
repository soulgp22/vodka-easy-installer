# GTA VI — Multi-Version Launcher & Easy Installer

Installeur et launcher multi-versions pour Windows permettant de choisir et lancer facilement la version souhaitée tout en **partageant les mêmes sauvegardes** entre toutes les versions :

- **[1] VODKA** (`skuza-oss/vodka` + miroir `git.gtahub.st`) — NVIDIA RTX optimisé
- **[2] VIctory-Bogdy** (`git.gtahub.st/ByBogdy/victory-bogdy`) — AMD & NVIDIA, téléchargement multi-parties + vérification SHA-256
- **[3] LarpCity** (`git.larpcity.xyz/larpcity/larp`) — fork communautaire NVIDIA / AMD
- **[4] Darner** (`tyr0nsur/Darner`) — alternative NVIDIA DLSS / Multi-Frame Gen

> **Ce dépôt ne contient aucun fichier de jeu, binaire propriétaire ou asset.** Vous devez fournir votre propre dossier de jeu (`game_scarlett_master.exe`).

## Installation en 1 ligne (PowerShell)

```powershell
irm https://raw.githubusercontent.com/soulgp22/vodka-easy-installer/main/install.ps1 | iex
```

Ou téléchargez le dépôt et double-cliquez sur **`Install-VODKA.cmd`**.

## Comment ça fonctionne

1. **Installation rapide** : demande le chemin de votre jeu (`game_scarlett_master.exe`), crée le dossier du launcher et le raccourci Bureau **`GTA VI Launcher`**.
2. **Sauvegardes 100 % communes (`shared-data\7952987A\`)** :
   - Au premier démarrage, récupère automatiquement vos sauvegardes les plus récentes (depuis VODKA, LarpCity, VIctory-Bogdy ou Darner).
   - **Toutes les versions lisent et écrivent dans ce même dossier commun** (`LARP_DATA_DIR`, `-DataDirectory` / `BOGDY_DATA_DIR`, et jonctions NTFS pour Darner), tandis que chaque version conserve son propre cache de shaders isolé.
3. **Mises à jour contrôlées** :
   - Vérifie les mises à jour du launcher depuis ce dépôt (`soulgp22/vodka-easy-installer`) et demande confirmation `[O/n]`.
   - Vérifie les mises à jour de la version choisie (téléchargement auto si pas encore installée, confirmation `[O/n]` si une mise à jour est dispo).
4. **Menu de configuration unifié avant lancement** :
   - Console (`Xbox Series X` / `Series S`), **DLSS**, **DLSS Frame Gen** (`2x`–`4x` + Reflex Boost), **Ray Tracing** (`OFF` / `Default` / `Low`–`Ultra` avec `rt_local_shadows = default`), **Résolution**, **Preset RTX** et changement de version à tout moment.
