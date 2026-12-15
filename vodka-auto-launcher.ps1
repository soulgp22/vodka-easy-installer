param(
    [switch]$SeriesS,
    [switch]$SeriesX,
    [switch]$CheckOnly,
    [switch]$SkipSelfUpdate
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$VodkaDir           = Split-Path -Parent $MyInvocation.MyCommand.Path
$VodkaExe           = Join-Path $VodkaDir 'vodka.exe'
$VodkaGui           = Join-Path $VodkaDir 'vodka-launcher.exe'
$VersionFile        = Join-Path $VodkaDir '.installed-version'
$LauncherVerFile    = Join-Path $VodkaDir '.launcher-version'
$RtModeFile         = Join-Path $VodkaDir '.rt-mode'
$GameDirFile        = Join-Path $VodkaDir 'game-dir.txt'
$DataDir            = Join-Path $env:LOCALAPPDATA 'larp\data'
$CacheDir           = Join-Path $env:LOCALAPPDATA 'larp\cache'
$LogsDir            = Join-Path $VodkaDir 'logs'
$SettingsFile       = Join-Path $DataDir '7952987A\settings.ini'
$LauncherCommitApi  = 'https://api.github.com/repos/soulgp22/vodka-easy-installer/commits/main'
$LauncherRawUrl     = 'https://raw.githubusercontent.com/soulgp22/vodka-easy-installer/main/vodka-auto-launcher.ps1'
$RepoApis           = @(
    'https://api.github.com/repos/skuza-oss/vodka/releases/latest',
    'https://git.gtahub.st/api/v1/repos/skuza/vodka/releases/latest'
)

$Host.UI.RawUI.WindowTitle = 'GTA VI Launcher (VODKA)'

function Write-Step([string]$msg) { Write-Host "[*] $msg" -ForegroundColor Cyan }
function Write-Ok([string]$msg)   { Write-Host "[OK] $msg" -ForegroundColor Green }
function Write-Warn([string]$msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }
function Write-Err([string]$msg)  { Write-Host "[ERREUR] $msg" -ForegroundColor Red }

function Get-IniValue([string]$path, [string]$key, [string]$fallback = 'default') {
    if (-not (Test-Path $path)) { return $fallback }
    $m = Select-String -Path $path -Pattern "^\s*$([regex]::Escape($key))\s*=\s*(.+?)\s*$" | Select-Object -First 1
    if ($m) { return $m.Matches[0].Groups[1].Value.Trim() }
    return $fallback
}

function Set-IniValue([string]$path, [string]$key, [string]$value) {
    $dir = Split-Path -Parent $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (-not (Test-Path $path)) {
        Set-Content -Path $path -Value "[picture]`r`n$key = $value`r`n" -Encoding utf8
        return
    }
    $content = Get-Content -Path $path -Raw
    $pattern = "(?m)^(\s*$([regex]::Escape($key))\s*=\s*).*$"
    if ($content -match $pattern) {
        $content = [regex]::Replace($content, $pattern, "`${1}$value")
    } else {
        $content = $content.TrimEnd() + "`r`n$key = $value`r`n"
    }
    Set-Content -Path $path -Value $content -Encoding utf8 -NoNewline
}

function Get-RtPreset([string]$path) {
    if ((Test-Path $RtModeFile) -and ((Get-Content $RtModeFile -TotalCount 1).Trim() -eq 'off')) {
        return 'OFF (desactive via LARP_RT=off)'
    }
    $bvh = Get-IniValue $path 'bvh_quality'
    $dir = Get-IniValue $path 'rt_directional_shadows'
    if ($bvh -eq 'default' -and $dir -eq 'default') { return 'default (RT actif)' }
    if ($bvh -eq $dir) { return $bvh }
    return "perso (bvh=$bvh, ombres=$dir)"
}

function Set-RtPreset([string]$path, [string]$level) {
    if ($level -eq 'off') {
        Set-Content -Path $RtModeFile -Value 'off' -Encoding utf8
        return
    }
    if (Test-Path $RtModeFile) { Remove-Item $RtModeFile -Force }
    $onOff = if ($level -eq 'default') { 'default' } elseif ($level -eq 'low') { 'off' } else { 'on' }
    foreach ($k in @('bvh_quality', 'rt_directional_shadows', 'global_illumination_quality', 'reflection_quality')) {
        Set-IniValue $path $k $level
    }
    Set-IniValue $path 'rt_local_shadows' 'default'
    foreach ($k in @('rt_lod_light_shadows', 'rt_dynamic_shadows')) {
        Set-IniValue $path $k $onOff
    }
}

Write-Host '=========================================' -ForegroundColor Magenta
Write-Host '     GTA VI - VODKA Auto-Update Launcher ' -ForegroundColor Magenta
Write-Host '=========================================' -ForegroundColor Magenta
Write-Host ''

# ---------------------------------------------------------------------------
# 0. Verification de mise a jour du launcher (soulgp22/vodka-easy-installer)
# ---------------------------------------------------------------------------
if (-not $SkipSelfUpdate) {
    Write-Step 'Verification des mises a jour du launcher (soulgp22/vodka-easy-installer)...'
    $curLauncherSha = if (Test-Path $LauncherVerFile) { (Get-Content $LauncherVerFile -TotalCount 1).Trim() } else { '' }
    try {
        $commitInfo = Invoke-RestMethod -Uri $LauncherCommitApi -Headers @{ 'User-Agent' = 'GTAVI-VODKA-Launcher' } -TimeoutSec 10
        $remoteSha  = $commitInfo.sha.Trim()
        $shortSha   = $remoteSha.Substring(0, [Math]::Min(7, $remoteSha.Length))
        $commitMsg  = (($commitInfo.commit.message -split "`n")[0]).Trim()

        if ($remoteSha -and ($remoteSha -ne $curLauncherSha)) {
            Write-Host "    Nouvelle mise a jour du launcher disponible ($shortSha) : $commitMsg" -ForegroundColor Yellow
            $doUpdate = $true
            if (-not $CheckOnly) {
                $ans = (Read-Host '    Voulez-vous mettre a jour le launcher maintenant ? [O/n] (Entree = Oui)').Trim().ToUpperInvariant()
                if ($ans -eq 'N' -or $ans -eq 'NON') { $doUpdate = $false }
            } else {
                $doUpdate = $false
                Write-Warn 'Mode -CheckOnly : mise a jour du launcher detectee mais ignoree.'
            }

            if ($doUpdate) {
                Write-Step 'Telechargement de la nouvelle version du launcher...'
                $tmpLauncher = Join-Path $env:TEMP 'vodka-auto-launcher.new.ps1'
                if (Test-Path $tmpLauncher) { Remove-Item $tmpLauncher -Force }
                & curl.exe -L --fail -s -o $tmpLauncher $LauncherRawUrl
                if ($LASTEXITCODE -eq 0 -and (Test-Path $tmpLauncher) -and ((Get-Item $tmpLauncher).Length -gt 500)) {
                    Copy-Item -Path $tmpLauncher -Destination $MyInvocation.MyCommand.Path -Force
                    Remove-Item $tmpLauncher -Force -ErrorAction SilentlyContinue
                    Set-Content -Path $LauncherVerFile -Value $remoteSha -Encoding utf8
                    Write-Ok "Launcher mis a jour ($shortSha) ! Relance automatique..."
                    Write-Host ''
                    $relaunchArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($MyInvocation.MyCommand.Path)`"", '-SkipSelfUpdate')
                    if ($SeriesS)   { $relaunchArgs += '-SeriesS' }
                    if ($SeriesX)   { $relaunchArgs += '-SeriesX' }
                    if ($CheckOnly) { $relaunchArgs += '-CheckOnly' }
                    & powershell.exe @relaunchArgs
                    exit $LASTEXITCODE
                } else {
                    Write-Warn 'Echec du telechargement de la mise a jour du launcher. Poursuite avec la version actuelle.'
                }
            }
        } else {
            Write-Ok "Launcher deja a jour ($shortSha)."
        }
    } catch {
        Write-Warn "Impossible de verifier les mises a jour du launcher ($($_.Exception.Message))."
    }
}

# ---------------------------------------------------------------------------
# 1. Verification / mise a jour de VODKA (skuza-oss/vodka + miroir)
# ---------------------------------------------------------------------------
Write-Step 'Verification des mises a jour de VODKA (skuza-oss/vodka)...'
$currentVer = if (Test-Path $VersionFile) { (Get-Content $VersionFile -TotalCount 1).Trim() } else { 'unknown' }
$release = $null

foreach ($api in $RepoApis) {
    try {
        $release = Invoke-RestMethod -Uri $api -Headers @{ 'User-Agent' = 'GTAVI-VODKA-Launcher' } -TimeoutSec 10
        if ($release -and $release.tag_name) { break }
    } catch { }
}

if ($release -and $release.tag_name) {
    $latestVer = $release.tag_name.Trim()
    if ($latestVer -ne $currentVer) {
        Write-Host "    Nouvelle version de VODKA trouvee : $latestVer (installee : $currentVer)" -ForegroundColor Yellow
        $doVodkaUpdate = $true
        if (-not $CheckOnly) {
            $ans = (Read-Host "    Voulez-vous mettre a jour VODKA vers $latestVer maintenant ? [O/n] (Entree = Oui)").Trim().ToUpperInvariant()
            if ($ans -eq 'N' -or $ans -eq 'NON') { $doVodkaUpdate = $false }
        } else {
            $doVodkaUpdate = $false
            Write-Warn "Mode -CheckOnly : mise a jour VODKA $latestVer detectee mais ignoree."
        }

        if ($doVodkaUpdate) {
            $asset = $release.assets | Where-Object { $_.name -match '^vodka-win64\.zip$' } | Select-Object -First 1
            if ($asset) {
                $sizeMB = [math]::Round($asset.size / 1MB, 1)
                Write-Step "Telechargement de $($asset.name) ($sizeMB Mo)..."
                $tmpZip   = Join-Path $env:TEMP "vodka-update-$latestVer.zip"
                $tmpStage = Join-Path $env:TEMP "vodka-stage-$latestVer"
                if (Test-Path $tmpZip)   { Remove-Item $tmpZip -Force }
                if (Test-Path $tmpStage) { Remove-Item $tmpStage -Recurse -Force }

                & curl.exe -L --fail --progress-bar -o $tmpZip $asset.browser_download_url
                if ($LASTEXITCODE -eq 0) {
                    Write-Step 'Installation de la mise a jour (vos runtimes, saves et cache sont conserves)...'
                    Expand-Archive -Path $tmpZip -DestinationPath $tmpStage -Force
                    $preserve = @('D3D12', 'dlss', 'streamline', 'fsr', 'xess', 'logs', 'game-dir.txt', '.rt-mode', '.launcher-version', 'vodka-auto-launcher.ps1', '.installed-version', 'SDL3.dll')
                    Get-ChildItem -Path $tmpStage | ForEach-Object {
                        if ($preserve -contains $_.Name) { return }
                        if ($_.PSIsContainer) {
                            Copy-Item -Path $_.FullName -Destination $VodkaDir -Recurse -Force
                        } else {
                            Copy-Item -Path $_.FullName -Destination (Join-Path $VodkaDir $_.Name) -Force
                        }
                    }
                    Set-Content -Path $VersionFile -Value $latestVer -Encoding utf8
                    Remove-Item $tmpZip -Force -ErrorAction SilentlyContinue
                    Remove-Item $tmpStage -Recurse -Force -ErrorAction SilentlyContinue
                    Write-Ok "Mise a jour terminee vers $latestVer !"
                } else {
                    Write-Warn "Echec du telechargement ($LASTEXITCODE). Lancement avec $currentVer."
                }
            }
        } else {
            Write-Warn "Mise a jour VODKA ignoree. Lancement avec $currentVer."
        }
    } else {
        Write-Ok "VODKA deja a jour ($currentVer)."
    }
} else {
    Write-Warn "Impossible de contacter GitHub/miroir. Lancement hors-ligne avec $currentVer."
}

# ---------------------------------------------------------------------------
# 2. Verifications & preparations avant lancement
# ---------------------------------------------------------------------------
Write-Step 'Preparation de l''environnement...'

$GameDir = if (Test-Path $GameDirFile) { (Get-Content $GameDirFile -TotalCount 1).Trim().Trim('"') } else { '' }
$GameExe = if ($GameDir) { Join-Path $GameDir 'game_scarlett_master.exe' } else { '' }

if (-not $GameExe -or -not (Test-Path $GameExe)) {
    Write-Warn 'Chemin du jeu non configure ou introuvable.'
    $inputPath = (Read-Host 'Chemin du dossier du jeu (contenant game_scarlett_master.exe)').Trim().Trim('"')
    if (Test-Path $inputPath -PathType Leaf) { $inputPath = Split-Path -Parent $inputPath }
    $GameExe = Join-Path $inputPath 'game_scarlett_master.exe'
    if (-not (Test-Path $GameExe)) {
        Write-Err "game_scarlett_master.exe introuvable dans $inputPath"
        Read-Host 'Appuyez sur Entree pour fermer'
        exit 1
    }
    $GameDir = (Resolve-Path $inputPath).Path
    Set-Content -Path $GameDirFile -Value $GameDir -Encoding utf8
    $GameExe = Join-Path $GameDir 'game_scarlett_master.exe'
}

# 2a. Forcer GPU Hautes Performances dans Windows
try {
    $regPath = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }
    $curPref = (Get-ItemProperty -Path $regPath -Name $VodkaExe -ErrorAction SilentlyContinue).$VodkaExe
    if ($curPref -ne 'GpuPreference=2;') {
        Set-ItemProperty -Path $regPath -Name $VodkaExe -Value 'GpuPreference=2;'
        Write-Ok 'GPU Hautes Performances force pour vodka.exe.'
    } else {
        Write-Ok 'GPU Hautes Performances deja actif.'
    }
} catch {
    Write-Warn "Impossible de verifier la preference GPU : $($_.Exception.Message)"
}

# 2b. Profil NVIDIA shader heap
try {
    $nvProc = Start-Process -FilePath $VodkaExe -ArgumentList 'nvprofile' -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput "$env:TEMP\vodka-nv.out" -RedirectStandardError "$env:TEMP\vodka-nv.err"
    $nvCode = $nvProc.ExitCode
    Remove-Item "$env:TEMP\vodka-nv.out","$env:TEMP\vodka-nv.err" -Force -ErrorAction SilentlyContinue
    if ($nvCode -eq 0 -or $nvCode -eq 3) {
        Write-Ok 'Profil NVIDIA shader heap OK.'
    } elseif ($nvCode -eq 2 -and -not $CheckOnly) {
        Write-Warn 'Profil NVIDIA shader heap requis -> demande d''elevation Admin...'
        Start-Process -Verb RunAs -Wait powershell -ArgumentList '-NoProfile','-Command',"& `"$VodkaExe`" nvprofile"
    } elseif ($nvCode -eq 2) {
        Write-Warn 'Profil NVIDIA non encore applique (sera propose au premier lancement).'
    }
} catch {
    Write-Warn "Verification nvprofile ignoree : $($_.Exception.Message)"
}

# 2c. Memoire virtuelle libre + arret WSL2 si < 16 Go
try {
    $os = Get-CimInstance Win32_OperatingSystem
    $freeCommitGB = [math]::Round($os.FreeVirtualMemory / 1MB, 1)
    $freeRamGB    = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    Write-Host "    RAM libre : $freeRamGB Go | Memoire virtuelle libre : $freeCommitGB Go" -ForegroundColor Gray

    if ($freeCommitGB -lt 16) {
        $wslProc = Get-Process -Name 'vmmemWSL' -ErrorAction SilentlyContinue
        if ($wslProc) {
            Write-Warn "Memoire virtuelle juste ($freeCommitGB Go) : arret de WSL2..."
            & wsl.exe --shutdown 2>$null
            Start-Sleep -Seconds 2
            $os2 = Get-CimInstance Win32_OperatingSystem
            $freeCommitGB = [math]::Round($os2.FreeVirtualMemory / 1MB, 1)
            Write-Ok "Memoire virtuelle libre apres arret WSL : $freeCommitGB Go"
        }
    }
} catch { }

if ($CheckOnly) {
    Write-Host ''
    Write-Ok 'Mode -CheckOnly termine sans erreur.'
    exit 0
}

# ---------------------------------------------------------------------------
# 3. Menu de configuration avant lancement
# ---------------------------------------------------------------------------
$consoleMode = if ($SeriesS) { 'S' } else { 'X' }

if (-not $SeriesS -and -not $SeriesX) {
    while ($true) {
        $curUpscaler = Get-IniValue $SettingsFile 'upscaler'
        $curUpMode   = Get-IniValue $SettingsFile 'upscaler_mode'
        $curFg       = Get-IniValue $SettingsFile 'frame_generation'
        $curFgType   = Get-IniValue $SettingsFile 'frame_generator'
        $curReflex   = Get-IniValue $SettingsFile 'reflex'
        $curRes      = Get-IniValue $SettingsFile 'resolution'
        $curRt       = Get-RtPreset $SettingsFile

        Write-Host ''
        Write-Host '---------- Configuration VODKA ----------' -ForegroundColor White
        Write-Host ("  [1] Console      : Xbox Series {0}" -f $consoleMode) -ForegroundColor Cyan
        Write-Host ("  [2] DLSS         : {0} (mode: {1})" -f $curUpscaler, $curUpMode) -ForegroundColor Cyan
        Write-Host ("  [3] Frame Gen    : {0} (moteur: {1}, Reflex: {2})" -f $curFg, $curFgType, $curReflex) -ForegroundColor Cyan
        Write-Host ("  [4] Ray Tracing  : {0}" -f $curRt) -ForegroundColor Cyan
        Write-Host ("  [5] Resolution   : {0}" -f $curRes) -ForegroundColor Cyan
        Write-Host '  [6] Preset RTX recommande (DLSS Quality + Frame Gen 2x + Reflex Boost + RT High)' -ForegroundColor Green
        Write-Host '  [7] Ouvrir le launcher graphique VODKA (vodka-launcher.exe)' -ForegroundColor DarkCyan
        Write-Host '  [Entree] Lancer le jeu maintenant  (F10 en jeu = reglages, F9 = HUD)' -ForegroundColor Magenta
        Write-Host '-----------------------------------------' -ForegroundColor White

        $cmd = (Read-Host 'Choix').Trim().ToUpperInvariant()

        if ($cmd -eq '' -or $cmd -eq 'L' -or $cmd -eq 'GO') {
            break
        }
        elseif ($cmd -eq '1' -or $cmd -eq 'X' -or $cmd -eq 'S') {
            if ($cmd -eq 'X') { $consoleMode = 'X' }
            elseif ($cmd -eq 'S') { $consoleMode = 'S' }
            else { $consoleMode = if ($consoleMode -eq 'X') { 'S' } else { 'X' } }
        }
        elseif ($cmd -eq '2') {
            Write-Host '  Mode DLSS : [1] Quality  [2] Balanced  [3] Performance  [4] Ultra Quality  [5] Native  [0] Off' -ForegroundColor Yellow
            $c = (Read-Host '  Choix DLSS').Trim()
            switch ($c) {
                '1' { Set-IniValue $SettingsFile 'upscaler' 'dlss'; Set-IniValue $SettingsFile 'upscaler_mode' 'quality' }
                '2' { Set-IniValue $SettingsFile 'upscaler' 'dlss'; Set-IniValue $SettingsFile 'upscaler_mode' 'balanced' }
                '3' { Set-IniValue $SettingsFile 'upscaler' 'dlss'; Set-IniValue $SettingsFile 'upscaler_mode' 'performance' }
                '4' { Set-IniValue $SettingsFile 'upscaler' 'dlss'; Set-IniValue $SettingsFile 'upscaler_mode' 'ultra quality' }
                '5' { Set-IniValue $SettingsFile 'upscaler' 'dlss'; Set-IniValue $SettingsFile 'upscaler_mode' 'native' }
                '0' { Set-IniValue $SettingsFile 'upscaler' 'off';  Set-IniValue $SettingsFile 'upscaler_mode' 'default'; Set-IniValue $SettingsFile 'frame_generation' 'off' }
            }
        }
        elseif ($cmd -eq '3') {
            Write-Host '  DLSS Frame Gen : [0] Off  [2] 2x (recommande)  [3] 3x  [4] 4x' -ForegroundColor Yellow
            $c = (Read-Host '  Choix Frame Gen').Trim()
            switch ($c) {
                '0' { Set-IniValue $SettingsFile 'frame_generation' 'off' }
                '2' {
                    if ((Get-IniValue $SettingsFile 'upscaler') -in 'default','off') { Set-IniValue $SettingsFile 'upscaler' 'dlss'; Set-IniValue $SettingsFile 'upscaler_mode' 'quality' }
                    Set-IniValue $SettingsFile 'frame_generator' 'dlss'; Set-IniValue $SettingsFile 'frame_generation' '2x'; Set-IniValue $SettingsFile 'reflex' 'boost'
                }
                '3' {
                    if ((Get-IniValue $SettingsFile 'upscaler') -in 'default','off') { Set-IniValue $SettingsFile 'upscaler' 'dlss'; Set-IniValue $SettingsFile 'upscaler_mode' 'quality' }
                    Set-IniValue $SettingsFile 'frame_generator' 'dlss'; Set-IniValue $SettingsFile 'frame_generation' '3x'; Set-IniValue $SettingsFile 'reflex' 'boost'
                }
                '4' {
                    if ((Get-IniValue $SettingsFile 'upscaler') -in 'default','off') { Set-IniValue $SettingsFile 'upscaler' 'dlss'; Set-IniValue $SettingsFile 'upscaler_mode' 'quality' }
                    Set-IniValue $SettingsFile 'frame_generator' 'dlss'; Set-IniValue $SettingsFile 'frame_generation' '4x'; Set-IniValue $SettingsFile 'reflex' 'boost'
                }
            }
        }
        elseif ($cmd -eq '4') {
            Write-Host '  Ray Tracing : [X] OFF (desactiver RT)  [0] Default (RT actif)  [1] Low  [2] Medium  [3] High  [4] Ultra' -ForegroundColor Yellow
            $c = (Read-Host '  Choix RT').Trim().ToUpperInvariant()
            switch ($c) {
                'X' { Set-RtPreset $SettingsFile 'off' }
                'OFF' { Set-RtPreset $SettingsFile 'off' }
                '0' { Set-RtPreset $SettingsFile 'default' }
                '1' { Set-RtPreset $SettingsFile 'low' }
                '2' { Set-RtPreset $SettingsFile 'medium' }
                '3' { Set-RtPreset $SettingsFile 'high' }
                '4' { Set-RtPreset $SettingsFile 'ultra' }
            }
        }
        elseif ($cmd -eq '5') {
            Write-Host '  Resolution : [0] Default  [1] 3840x2160 (4K)  [2] 2560x1440 (1440p)  [3] 1920x1080 (1080p)' -ForegroundColor Yellow
            $c = (Read-Host '  Choix resolution').Trim()
            switch ($c) {
                '0' { Set-IniValue $SettingsFile 'resolution' 'default' }
                '1' { Set-IniValue $SettingsFile 'resolution' '3840x2160' }
                '2' { Set-IniValue $SettingsFile 'resolution' '2560x1440' }
                '3' { Set-IniValue $SettingsFile 'resolution' '1920x1080' }
            }
        }
        elseif ($cmd -eq '6') {
            Set-IniValue $SettingsFile 'language' 'fr'
            Set-IniValue $SettingsFile 'upscaler' 'dlss'
            Set-IniValue $SettingsFile 'upscaler_mode' 'quality'
            Set-IniValue $SettingsFile 'frame_generator' 'dlss'
            Set-IniValue $SettingsFile 'frame_generation' '2x'
            Set-IniValue $SettingsFile 'reflex' 'boost'
            Set-RtPreset $SettingsFile 'high'
            Write-Ok 'Preset RTX applique dans settings.ini !'
        }
        elseif ($cmd -eq '7') {
            if (Test-Path $VodkaGui) {
                Start-Process -FilePath $VodkaGui -WorkingDirectory $VodkaDir
                exit 0
            } else {
                Write-Warn 'vodka-launcher.exe introuvable.'
            }
        }
    }
}

# ---------------------------------------------------------------------------
# 4. Lancement direct via vodka.exe
# ---------------------------------------------------------------------------
New-Item -ItemType Directory -Force $CacheDir, $DataDir, $LogsDir | Out-Null
$log = Join-Path $LogsDir 'play.log'

Get-ChildItem env:LARP_* -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "env:$($_.Name)" }
$env:LARP_GAME_DIR        = $GameDir
$env:LARP_CACHE_DIR       = $CacheDir
$env:LARP_DATA_DIR        = $DataDir
$env:LARP_DLSS_PATH       = Join-Path $VodkaDir 'dlss'
$env:LARP_STREAMLINE_PATH = Join-Path $VodkaDir 'streamline'
$env:LARP_SHADER_REPLACE  = Join-Path $VodkaDir 'shader-replace'
$env:LARP_FRAME_RATE      = '60'
$env:LARP_DS_TRIGGERS     = '1'
$env:LARP_PROMPTS         = 'auto'
$env:LARP_PRELOAD_THREADS = '4'
if ((Test-Path $RtModeFile) -and ((Get-Content $RtModeFile -TotalCount 1).Trim() -eq 'off')) {
    $env:LARP_RT = 'off'
}

$consoleArg = if ($consoleMode -eq 'S') { 'series-s' } else { 'series-x' }
$args_ = @('run', "`"$GameExe`"", '--execute', '--console', $consoleArg, '--', '-skipToIIS')

Write-Host ''
Write-Step "Lancement de GTA VI avec VODKA (Xbox Series $consoleMode)..."
Write-Host "    log : $log" -ForegroundColor Gray
Write-Host ''

Push-Location $VodkaDir
try {
    $p = Start-Process -FilePath $VodkaExe -ArgumentList $args_ -NoNewWindow -PassThru `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $null = $p.Handle
    $p.WaitForExit()
    if (Test-Path "$log.err") {
        Get-Content "$log.err" | Add-Content $log
        Remove-Item -LiteralPath "$log.err" -Force
    }
    $exitCode = $p.ExitCode
} finally {
    Pop-Location
}

if ($exitCode -ne 0) {
    Write-Host ''
    Write-Err "VODKA s'est ferme avec le code $exitCode."
    if (Test-Path $log) {
        Write-Host '--- Dernieres lignes de logs\play.log ---' -ForegroundColor Yellow
        Get-Content $log -Tail 12 | ForEach-Object { Write-Host $_ -ForegroundColor DarkGray }
    }
    Write-Host ''
    Read-Host 'Appuyez sur Entree pour fermer'
    exit $exitCode
}

Write-Ok 'Jeu ferme proprement.'
Start-Sleep -Seconds 2
exit 0
