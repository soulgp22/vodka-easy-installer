param(
    [string]$GameDir,
    [string]$InstallDir,
    [string]$ShortcutName = 'GTA VI Launcher',
    [switch]$SkipRuntimes
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Host.UI.RawUI.WindowTitle = 'GTA VI Multi-Version Launcher Installer'

function Write-Step([string]$msg) { Write-Host "[*] $msg" -ForegroundColor Cyan }
function Write-Ok([string]$msg)   { Write-Host "[OK] $msg" -ForegroundColor Green }
function Write-Warn([string]$msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }
function Write-Err([string]$msg)  { Write-Host "[ERREUR] $msg" -ForegroundColor Red }

function Select-FolderDialog([string]$description) {
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.Description = $description
        $dialog.ShowNewFolderButton = $false
        $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
        $result = $dialog.ShowDialog($owner)
        $owner.Dispose()
        if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dialog.SelectedPath
        }
    } catch { }
    return $null
}

Write-Host '=================================================' -ForegroundColor Magenta
Write-Host '      GTA VI - Multi-Version Launcher Setup      ' -ForegroundColor Magenta
Write-Host '   (VODKA / VIctory-Bogdy / LarpCity / Darner)   ' -ForegroundColor Magenta
Write-Host '=================================================' -ForegroundColor Magenta
Write-Host ''

# ---------------------------------------------------------------------------
# 1. Demander le chemin du jeu a emuler
# ---------------------------------------------------------------------------
while (-not $GameDir) {
    Write-Host 'Indiquez le dossier (ou le chemin vers game_scarlett_master.exe) du jeu a emuler :' -ForegroundColor White
    Write-Host '  - Collez le chemin directement, OU' -ForegroundColor Gray
    Write-Host '  - Appuyez sur Entree pour ouvrir l''explorateur de dossiers Windows' -ForegroundColor Gray
    $inputPath = (Read-Host 'Chemin du jeu').Trim().Trim('"')

    if (-not $inputPath) {
        $inputPath = Select-FolderDialog 'Selectionnez le dossier du jeu (contenant game_scarlett_master.exe)'
        if (-not $inputPath) {
            Write-Warn 'Selection annulee. Reessayez ou fermez la fenetre pour quitter.'
            continue
        }
    }

    if (Test-Path $inputPath -PathType Leaf) {
        $inputPath = Split-Path -Parent $inputPath
    }

    if (-not (Test-Path (Join-Path $inputPath 'game_scarlett_master.exe'))) {
        Write-Err "game_scarlett_master.exe introuvable dans : $inputPath"
        Write-Host ''
        continue
    }

    $GameDir = (Resolve-Path $inputPath).Path
}
Write-Ok "Dossier du jeu valide : $GameDir"

# ---------------------------------------------------------------------------
# 2. Demander le dossier d'installation du Hub Launcher
# ---------------------------------------------------------------------------
$defaultInstall = Join-Path (Split-Path -Parent $GameDir) 'GTAVI-Launcher'
if (-not $defaultInstall -or ($defaultInstall -eq $GameDir)) {
    $defaultInstall = 'C:\GTAVI-Launcher'
}

if (-not $InstallDir) {
    Write-Host ''
    $chosen = (Read-Host "Dossier d'installation du launcher [Entree = $defaultInstall]").Trim().Trim('"')
    $InstallDir = if ($chosen) { $chosen } else { $defaultInstall }
}

if ($InstallDir.TrimEnd('\') -ieq $GameDir.TrimEnd('\')) {
    Write-Err "Le dossier d'installation doit etre separe du dossier du jeu."
    exit 1
}

New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
$InstallDir = (Resolve-Path $InstallDir).Path
Set-Content -Path (Join-Path $InstallDir 'game-dir.txt') -Value $GameDir -Encoding utf8
Write-Ok "Dossier d'installation : $InstallDir"

# ---------------------------------------------------------------------------
# 3. Installer le launcher multi-versions (vodka-auto-launcher.ps1)
# ---------------------------------------------------------------------------
Write-Step 'Installation du launcher multi-versions...'
$launcherDest  = Join-Path $InstallDir 'vodka-auto-launcher.ps1'
$localLauncher = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'vodka-auto-launcher.ps1' } else { $null }

if ($localLauncher -and (Test-Path $localLauncher)) {
    Copy-Item -Path $localLauncher -Destination $launcherDest -Force
} else {
    $launcherUrl = 'https://raw.githubusercontent.com/soulgp22/vodka-easy-installer/main/vodka-auto-launcher.ps1'
    & curl.exe -L --fail -s -o $launcherDest $launcherUrl
    if ($LASTEXITCODE -ne 0) { throw "Impossible de telecharger vodka-auto-launcher.ps1 ($LASTEXITCODE)" }
}
try {
    $cInfo = Invoke-RestMethod -Uri 'https://api.github.com/repos/soulgp22/vodka-easy-installer/commits/main' -Headers @{ 'User-Agent' = 'GTAVI-Multi-Installer' } -TimeoutSec 10
    if ($cInfo -and $cInfo.sha) {
        Set-Content -Path (Join-Path $InstallDir '.launcher-version') -Value $cInfo.sha.Trim() -Encoding utf8
    }
} catch { }
Write-Ok "Launcher installe : $launcherDest"

# ---------------------------------------------------------------------------
# 4. Creation du raccourci sur le Bureau
# ---------------------------------------------------------------------------
Write-Step "Creation du raccourci Bureau '$ShortcutName'..."
$desktop  = [Environment]::GetFolderPath('Desktop')
$lnkPath  = Join-Path $desktop "$ShortcutName.lnk"
$wsh      = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($lnkPath)
$shortcut.TargetPath       = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$shortcut.Arguments        = "-NoProfile -ExecutionPolicy Bypass -File `"$launcherDest`""
$shortcut.WorkingDirectory = $InstallDir
$shortcut.Description      = 'GTA VI - Multi-Version Launcher (VODKA, VIctory-Bogdy, LarpCity, Darner)'
$shortcut.IconLocation     = "$env:SystemRoot\System32\shell32.dll,137"
$shortcut.Save()
Write-Ok "Raccourci cree sur le Bureau : $lnkPath"

Write-Host ''
Write-Host '=================================================' -ForegroundColor Green
Write-Host '   Installation terminee avec succes !           ' -ForegroundColor Green
Write-Host "   Lancez '$ShortcutName' depuis votre Bureau.   " -ForegroundColor Green
Write-Host '   Vos sauvegardes seront partagees entre toutes ' -ForegroundColor Green
Write-Host '   les versions (shared-data\7952987A).          ' -ForegroundColor Green
Write-Host '=================================================' -ForegroundColor Green
Write-Host ''

$launchNow = (Read-Host 'Voulez-vous ouvrir le launcher maintenant pour choisir une version ? [O/n] (Entree = Oui)').Trim().ToUpperInvariant()
if ($launchNow -ne 'N' -and $launchNow -ne 'NON') {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $launcherDest -SkipSelfUpdate
}
