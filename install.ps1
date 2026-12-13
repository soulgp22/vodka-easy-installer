param(
    [string]$GameDir,
    [string]$InstallDir,
    [string]$ShortcutName = 'GTA VI (VODKA)',
    [switch]$SkipRuntimes
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Host.UI.RawUI.WindowTitle = 'VODKA Easy Installer'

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
Write-Host '        VODKA Easy Installer (Windows NVIDIA)    ' -ForegroundColor Magenta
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
# 2. Demander le dossier d'installation de VODKA
# ---------------------------------------------------------------------------
$defaultInstall = Join-Path (Split-Path -Parent $GameDir) 'VODKA'
if (-not $defaultInstall -or ($defaultInstall -eq $GameDir)) {
    $defaultInstall = 'C:\VODKA'
}

if (-not $InstallDir) {
    Write-Host ''
    $chosen = (Read-Host "Dossier d'installation de VODKA [Entree = $defaultInstall]").Trim().Trim('"')
    $InstallDir = if ($chosen) { $chosen } else { $defaultInstall }
}

if ($InstallDir.TrimEnd('\') -ieq $GameDir.TrimEnd('\')) {
    Write-Err "Le dossier d'installation de VODKA doit etre separe du dossier du jeu."
    exit 1
}

New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
$InstallDir = (Resolve-Path $InstallDir).Path
Write-Ok "Dossier d'installation : $InstallDir"

# ---------------------------------------------------------------------------
# 3. Telecharger la derniere release de VODKA (GitHub + miroir git.gtahub.st)
# ---------------------------------------------------------------------------
Write-Host ''
Write-Step 'Recherche de la derniere version de VODKA (skuza-oss/vodka)...'
$RepoApis = @(
    'https://api.github.com/repos/skuza-oss/vodka/releases/latest',
    'https://git.gtahub.st/api/v1/repos/skuza/vodka/releases/latest'
)

$release = $null
foreach ($api in $RepoApis) {
    try {
        $release = Invoke-RestMethod -Uri $api -Headers @{ 'User-Agent' = 'VODKA-Easy-Installer' } -TimeoutSec 15
        if ($release -and $release.tag_name) { break }
    } catch { }
}

if (-not $release -or -not $release.tag_name) {
    Write-Err 'Impossible de recuperer la derniere release VODKA (GitHub et miroir injoignables).'
    exit 1
}

$version  = $release.tag_name.Trim()
$zipAsset = $release.assets | Where-Object { $_.name -eq 'vodka-win64.zip' } | Select-Object -First 1
$shaAsset = $release.assets | Where-Object { $_.name -eq 'SHA256SUMS.txt' } | Select-Object -First 1

if (-not $zipAsset) {
    Write-Err "Archive vodka-win64.zip introuvable dans la release $version."
    exit 1
}

$sizeMB  = [math]::Round($zipAsset.size / 1MB, 1)
$tmpZip  = Join-Path $env:TEMP "vodka-win64-$version.zip"
$tmpSha  = Join-Path $env:TEMP "vodka-sha256-$version.txt"
if (Test-Path $tmpZip) { Remove-Item $tmpZip -Force }
if (Test-Path $tmpSha) { Remove-Item $tmpSha -Force }

Write-Step "Telechargement de VODKA $version ($sizeMB Mo)..."
& curl.exe -L --fail --progress-bar -o $tmpZip $zipAsset.browser_download_url
if ($LASTEXITCODE -ne 0) { throw "Echec du telechargement ($LASTEXITCODE)" }

if ($shaAsset) {
    & curl.exe -L --fail -s -o $tmpSha $shaAsset.browser_download_url
    if ($LASTEXITCODE -eq 0 -and (Test-Path $tmpSha)) {
        $actualHash = (Get-FileHash $tmpZip -Algorithm SHA256).Hash.ToLowerInvariant()
        $shaText    = (Get-Content $tmpSha -Raw).ToLowerInvariant()
        if ($shaText -notmatch $actualHash) {
            throw "Verification SHA-256 echouee pour vodka-win64.zip !"
        }
        Write-Ok "Integrite SHA-256 verifiee ($version)."
    }
}

Write-Step "Extraction dans $InstallDir..."
Expand-Archive -Path $tmpZip -DestinationPath $InstallDir -Force
Remove-Item $tmpZip, $tmpSha -Force -ErrorAction SilentlyContinue
Set-Content -Path (Join-Path $InstallDir '.installed-version') -Value $version -Encoding utf8
Set-Content -Path (Join-Path $InstallDir 'game-dir.txt') -Value $GameDir -Encoding utf8
Write-Ok "VODKA $version extrait et lie au jeu."

# ---------------------------------------------------------------------------
# 4. Installer les runtimes (D3D12, DLSS, Streamline, SDL3)
# ---------------------------------------------------------------------------
$runtimesScript = Join-Path $InstallDir 'scripts\get-runtimes.ps1'
if (-not $SkipRuntimes -and (Test-Path $runtimesScript)) {
    Write-Host ''
    Write-Step 'Telechargement et verification des runtimes (D3D12, DLSS, Streamline, SDL3)...'
    & $runtimesScript -Components D3D12,DLSS,Streamline,SDL3
    Write-Ok 'Runtimes installes.'
}

# ---------------------------------------------------------------------------
# 5. Installer le launcher auto-update (vodka-auto-launcher.ps1)
# ---------------------------------------------------------------------------
Write-Step 'Installation du launcher auto-update...'
$launcherDest = Join-Path $InstallDir 'vodka-auto-launcher.ps1'
$localLauncher = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'vodka-auto-launcher.ps1' } else { $null }

if ($localLauncher -and (Test-Path $localLauncher)) {
    Copy-Item -Path $localLauncher -Destination $launcherDest -Force
} else {
    $launcherUrl = 'https://raw.githubusercontent.com/soulgp22/vodka-easy-installer/main/vodka-auto-launcher.ps1'
    & curl.exe -L --fail -s -o $launcherDest $launcherUrl
    if ($LASTEXITCODE -ne 0) { throw "Impossible de telecharger vodka-auto-launcher.ps1 ($LASTEXITCODE)" }
}
try {
    $cInfo = Invoke-RestMethod -Uri 'https://api.github.com/repos/soulgp22/vodka-easy-installer/commits/main' -Headers @{ 'User-Agent' = 'VODKA-Easy-Installer' } -TimeoutSec 10
    if ($cInfo -and $cInfo.sha) {
        Set-Content -Path (Join-Path $InstallDir '.launcher-version') -Value $cInfo.sha.Trim() -Encoding utf8
    }
} catch { }
Write-Ok "Launcher installe : $launcherDest"

# ---------------------------------------------------------------------------
# 6. Preference GPU Hautes Performances + profil NVIDIA
# ---------------------------------------------------------------------------
$vodkaExe = Join-Path $InstallDir 'vodka.exe'
try {
    $regPath = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }
    Set-ItemProperty -Path $regPath -Name $vodkaExe -Value 'GpuPreference=2;'
    Write-Ok 'GPU Hautes Performances force pour vodka.exe dans Windows.'
} catch {
    Write-Warn "Impossible de definir la preference GPU : $($_.Exception.Message)"
}

try {
    $nvProc = Start-Process -FilePath $vodkaExe -ArgumentList 'nvprofile' -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput "$env:TEMP\vodka-nv.out" -RedirectStandardError "$env:TEMP\vodka-nv.err"
    $nvCode = $nvProc.ExitCode
    Remove-Item "$env:TEMP\vodka-nv.out","$env:TEMP\vodka-nv.err" -Force -ErrorAction SilentlyContinue
    if ($nvCode -eq 2) {
        Write-Step 'Application du profil NVIDIA shader heap (demande Admin UAC)...'
        Start-Process -Verb RunAs -Wait powershell -ArgumentList '-NoProfile','-Command',"& `"$vodkaExe`" nvprofile"
        Write-Ok 'Profil NVIDIA configure.'
    } elseif ($nvCode -eq 0 -or $nvCode -eq 3) {
        Write-Ok 'Profil NVIDIA deja configure.'
    }
} catch {
    Write-Warn 'Configuration nvprofile ignoree (sera proposee au lancement).'
}

# ---------------------------------------------------------------------------
# 7. Creation du raccourci sur le Bureau
# ---------------------------------------------------------------------------
Write-Step "Creation du raccourci Bureau '$ShortcutName'..."
$desktop  = [Environment]::GetFolderPath('Desktop')
$lnkPath  = Join-Path $desktop "$ShortcutName.lnk"
$wsh      = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($lnkPath)
$shortcut.TargetPath       = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$shortcut.Arguments        = "-NoProfile -ExecutionPolicy Bypass -File `"$launcherDest`""
$shortcut.WorkingDirectory = $InstallDir
$shortcut.Description      = 'GTA VI - VODKA Auto-Update Launcher'
$vodkaGui = Join-Path $InstallDir 'vodka-launcher.exe'
if (Test-Path $vodkaGui) {
    $shortcut.IconLocation = "$vodkaGui,0"
}
$shortcut.Save()
Write-Ok "Raccourci cree sur le Bureau : $lnkPath"

Write-Host ''
Write-Host '=================================================' -ForegroundColor Green
Write-Host '   Installation terminee avec succes !           ' -ForegroundColor Green
Write-Host "   Lancez '$ShortcutName' depuis votre Bureau.   " -ForegroundColor Green
Write-Host '=================================================' -ForegroundColor Green
