param(
    [ValidateSet('', 'vodka', 'victory-bogdy', 'larpcity', 'darner')]
    [string]$Runner = '',
    [switch]$SeriesS,
    [switch]$SeriesX,
    [switch]$CheckOnly,
    [switch]$SkipSelfUpdate
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$RootDir           = Split-Path -Parent $MyInvocation.MyCommand.Path
$RunnersDir        = Join-Path $RootDir 'runners'
$SharedDataDir     = Join-Path $RootDir 'shared-data'
$SharedTitleDir    = Join-Path $SharedDataDir '7952987A'
$SettingsFile      = Join-Path $SharedTitleDir 'settings.ini'
$LauncherVerFile   = Join-Path $RootDir '.launcher-version'
$LastRunnerFile    = Join-Path $RootDir '.last-runner'
$RtModeFile        = Join-Path $RootDir '.rt-mode'
$GameDirFile       = Join-Path $RootDir 'game-dir.txt'
$LauncherCommitApi = 'https://api.github.com/repos/soulgp22/vodka-easy-installer/commits/main'
$LauncherRawUrl    = 'https://raw.githubusercontent.com/soulgp22/vodka-easy-installer/main/vodka-auto-launcher.ps1'

$Host.UI.RawUI.WindowTitle = 'GTA VI - Multi-Version Launcher'

function Write-Step([string]$msg) { Write-Host "[*] $msg" -ForegroundColor Cyan }
function Write-Ok([string]$msg)   { Write-Host "[OK] $msg" -ForegroundColor Green }
function Write-Warn([string]$msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }
function Write-Err([string]$msg)  { Write-Host "[ERREUR] $msg" -ForegroundColor Red }

# ===========================================================================
# Helpers INI & RT
# ===========================================================================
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

function Is-RtOff {
    return ((Test-Path $RtModeFile) -and ((Get-Content $RtModeFile -TotalCount 1).Trim() -eq 'off'))
}

function Get-RtPreset([string]$path) {
    if (Is-RtOff) { return 'OFF (RT desactive)' }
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

# ===========================================================================
# Helpers Sauvegardes communes (un seul dossier pour toutes les versions)
# ===========================================================================
function Initialize-SharedSaves {
    $savesDst   = Join-Path $SharedTitleDir 'saves'
    $storageDst = Join-Path $SharedTitleDir 'storage'
    New-Item -ItemType Directory -Path $SharedTitleDir -Force | Out-Null

    if ((Test-Path $savesDst) -and (Get-ChildItem $savesDst -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)) {
        return
    }

    $parentDir = Split-Path -Parent $RootDir
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'larp\data\7952987A'),
        (Join-Path $parentDir 'Larp\data\7952987A'),
        (Join-Path $env:LOCALAPPDATA 'VIctoryBogdy\data\7952987A'),
        (Join-Path $env:LOCALAPPDATA 'darner\data\7952987A')
    )

    $bestPath = $null
    $bestTime = [datetime]::MinValue
    foreach ($cand in $candidates) {
        $candSaves = Join-Path $cand 'saves'
        if (Test-Path $candSaves) {
            $newest = Get-ChildItem $candSaves -File -Recurse -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if ($newest -and $newest.LastWriteTime -gt $bestTime) {
                $bestTime = $newest.LastWriteTime
                $bestPath = $cand
            }
        }
    }

    if ($bestPath) {
        Write-Step "Importation automatique des sauvegardes les plus recentes ($($bestTime.ToString('dd/MM/yyyy HH:mm')))..."
        Copy-Item -Path (Join-Path $bestPath 'saves') -Destination $SharedTitleDir -Recurse -Force
        if (Test-Path (Join-Path $bestPath 'storage')) {
            Copy-Item -Path (Join-Path $bestPath 'storage') -Destination $SharedTitleDir -Recurse -Force
        }
        if ((-not (Test-Path $SettingsFile)) -and (Test-Path (Join-Path $bestPath 'settings.ini'))) {
            Copy-Item -Path (Join-Path $bestPath 'settings.ini') -Destination $SettingsFile -Force
        }
        Write-Ok "Sauvegardes importees depuis $bestPath -> $SharedTitleDir"
    } else {
        New-Item -ItemType Directory -Path $savesDst, $storageDst -Force | Out-Null
    }
}

function Ensure-DirectoryJunction([string]$linkPath, [string]$targetPath) {
    New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
    $linkParent = Split-Path -Parent $linkPath
    if (-not (Test-Path $linkParent)) { New-Item -ItemType Directory -Path $linkParent -Force | Out-Null }

    if (Test-Path $linkPath) {
        $item = Get-Item -LiteralPath $linkPath -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            return
        }
        # Deplace l'ancien dossier reel en sauvegarde avant de creer la jonction
        $bak = "$linkPath.pre-shared-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Move-Item -LiteralPath $linkPath -Destination $bak -Force
    }
    $null = & cmd.exe /c "mklink /J `"$linkPath`" `"$targetPath`"" 2>&1
}

function Set-HighPerfGpu([string]$exePath) {
    if (-not (Test-Path $exePath)) { return }
    try {
        $regPath = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
        if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }
        $curPref = (Get-ItemProperty -Path $regPath -Name $exePath -ErrorAction SilentlyContinue).$exePath
        if ($curPref -ne 'GpuPreference=2;') {
            Set-ItemProperty -Path $regPath -Name $exePath -Value 'GpuPreference=2;'
            Write-Ok "GPU Hautes Performances force pour $(Split-Path -Leaf $exePath)."
        }
    } catch { }
}

# ===========================================================================
# Catalogue des versions / moteurs supportes
# ===========================================================================
function Get-RunnerInfo([string]$id) {
    switch ($id) {
        'vodka' {
            return [ordered]@{
                Id          = 'vodka'
                Name        = 'VODKA (skuza-oss/vodka)'
                Desc        = 'NVIDIA RTX optimise, DLSS/FG natif'
                Dir         = $RootDir
                Exe         = (Join-Path $RootDir 'vodka.exe')
                GuiExe      = (Join-Path $RootDir 'vodka-launcher.exe')
                VerFile     = (Join-Path $RootDir '.installed-version')
                CacheDir    = (Join-Path $env:LOCALAPPDATA 'larp\cache')
                LogsDir     = (Join-Path $RootDir 'logs')
            }
        }
        'victory-bogdy' {
            $d = Join-Path $RunnersDir 'victory-bogdy'
            return [ordered]@{
                Id          = 'victory-bogdy'
                Name        = 'VIctory-Bogdy (ByBogdy)'
                Desc        = '#1 progression, AMD & NVIDIA (git.gtahub.st)'
                Dir         = $d
                Exe         = (Join-Path $d 'victory-amd.exe')
                GuiExe      = (Join-Path $d 'VIctory-Bogdy-Launcher.exe')
                VerFile     = (Join-Path $d '.installed-version')
                CacheDir    = (Join-Path $d 'cache')
                LogsDir     = (Join-Path $d 'logs')
            }
        }
        'larpcity' {
            $d = Join-Path $RunnersDir 'larpcity'
            return [ordered]@{
                Id          = 'larpcity'
                Name        = 'LarpCity (git.larpcity.xyz)'
                Desc        = 'Fork communautaire NVIDIA / AMD'
                Dir         = $d
                Exe         = (Join-Path $d 'bin\larp.exe')
                GuiExe      = ''
                VerFile     = (Join-Path $d '.installed-version')
                CacheDir    = (Join-Path $d 'cache')
                LogsDir     = (Join-Path $d 'logs')
            }
        }
        'darner' {
            $d = Join-Path $RunnersDir 'darner'
            return [ordered]@{
                Id          = 'darner'
                Name        = 'Darner (tyr0nsur/Darner)'
                Desc        = 'Alternative NVIDIA DLSS / Multi-Frame Gen'
                Dir         = $d
                Exe         = (Join-Path $d 'darner.exe')
                GuiExe      = ''
                VerFile     = (Join-Path $d '.installed-version')
                CacheDir    = (Join-Path $d 'home\cache')
                LogsDir     = (Join-Path $d 'home\logs')
            }
        }
    }
}

function Get-RunnerInstalledStatus($info) {
    if (Test-Path $info.Exe) {
        $v = if (Test-Path $info.VerFile) { (Get-Content $info.VerFile -TotalCount 1).Trim() } else { 'installe' }
        return "Installe : $v"
    }
    return 'Non installe (telechargement auto)'
}

# ===========================================================================
# Installation & Mise a jour par moteur
# ===========================================================================
function Install-OrUpdate-Vodka($info) {
    $apis = @(
        'https://api.github.com/repos/skuza-oss/vodka/releases/latest',
        'https://git.gtahub.st/api/v1/repos/skuza/vodka/releases/latest'
    )
    $installed  = Test-Path $info.Exe
    $currentVer = if ($installed -and (Test-Path $info.VerFile)) { (Get-Content $info.VerFile -TotalCount 1).Trim() } else { '' }

    Write-Step 'Verification des mises a jour de VODKA (skuza-oss/vodka)...'
    $release = $null
    foreach ($api in $apis) {
        try {
            $release = Invoke-RestMethod -Uri $api -Headers @{ 'User-Agent' = 'GTAVI-Multi-Launcher' } -TimeoutSec 10
            if ($release -and $release.tag_name) { break }
        } catch { }
    }

    if (-not $release -or -not $release.tag_name) {
        if (-not $installed) { throw 'Impossible de telecharger VODKA (GitHub et miroir injoignables).' }
        Write-Warn "Hors-ligne. Lancement de VODKA avec $currentVer."
        return
    }

    $latestVer = $release.tag_name.Trim()
    if ($installed -and $latestVer -eq $currentVer) {
        Write-Ok "VODKA deja a jour ($currentVer)."
        return
    }

    if ($installed) {
        Write-Host "    Nouvelle version de VODKA trouvee : $latestVer (installee : $currentVer)" -ForegroundColor Yellow
        if ($CheckOnly) { Write-Warn "Mode -CheckOnly : mise a jour VODKA $latestVer detectee mais ignoree."; return }
        $ans = (Read-Host "    Voulez-vous mettre a jour VODKA vers $latestVer maintenant ? [O/n] (Entree = Oui)").Trim().ToUpperInvariant()
        if ($ans -eq 'N' -or $ans -eq 'NON') { Write-Warn "Mise a jour ignoree. Lancement avec $currentVer."; return }
    } else {
        Write-Step "Installation de VODKA $latestVer..."
    }

    $asset = $release.assets | Where-Object { $_.name -eq 'vodka-win64.zip' } | Select-Object -First 1
    if (-not $asset) { throw "vodka-win64.zip introuvable dans $latestVer." }

    $sizeMB   = [math]::Round($asset.size / 1MB, 1)
    $tmpZip   = Join-Path $env:TEMP "vodka-$latestVer.zip"
    $tmpStage = Join-Path $env:TEMP "vodka-stage-$latestVer"
    if (Test-Path $tmpZip)   { Remove-Item $tmpZip -Force }
    if (Test-Path $tmpStage) { Remove-Item $tmpStage -Recurse -Force }

    Write-Step "Telechargement de $($asset.name) ($sizeMB Mo)..."
    & curl.exe -L --fail --progress-bar -o $tmpZip $asset.browser_download_url
    if ($LASTEXITCODE -ne 0) { throw "Echec du telechargement ($LASTEXITCODE)" }

    Expand-Archive -Path $tmpZip -DestinationPath $tmpStage -Force
    $preserve = @('D3D12', 'dlss', 'streamline', 'fsr', 'xess', 'logs', 'runners', 'shared-data', 'game-dir.txt', '.rt-mode', '.launcher-version', '.last-runner', 'vodka-auto-launcher.ps1', '.installed-version', 'SDL3.dll')
    Get-ChildItem -Path $tmpStage | ForEach-Object {
        if ($preserve -contains $_.Name) { return }
        if ($_.PSIsContainer) {
            Copy-Item -Path $_.FullName -Destination $info.Dir -Recurse -Force
        } else {
            Copy-Item -Path $_.FullName -Destination (Join-Path $info.Dir $_.Name) -Force
        }
    }
    Set-Content -Path $info.VerFile -Value $latestVer -Encoding utf8
    Remove-Item $tmpZip -Force -ErrorAction SilentlyContinue
    Remove-Item $tmpStage -Recurse -Force -ErrorAction SilentlyContinue

    $rtScript = Join-Path $info.Dir 'scripts\get-runtimes.ps1'
    if ((-not (Test-Path (Join-Path $info.Dir 'D3D12\D3D12Core.dll'))) -and (Test-Path $rtScript)) {
        Write-Step 'Installation des runtimes VODKA (D3D12, DLSS, Streamline, SDL3)...'
        & $rtScript -Components D3D12,DLSS,Streamline,SDL3
    }
    Write-Ok "VODKA $latestVer pret !"
}

function Install-OrUpdate-VictoryBogdy($info) {
    $installed  = Test-Path $info.Exe
    $currentVer = if ($installed -and (Test-Path $info.VerFile)) { (Get-Content $info.VerFile -TotalCount 1).Trim() } else { '' }

    Write-Step 'Verification des mises a jour de VIctory-Bogdy (git.gtahub.st/ByBogdy/victory-bogdy)...'
    $release = $null
    try {
        $rels = Invoke-RestMethod -Uri 'https://git.gtahub.st/api/v1/repos/ByBogdy/victory-bogdy/releases?limit=15' -Headers @{ 'User-Agent' = 'GTAVI-Multi-Launcher' } -TimeoutSec 15
        $release = $rels | Where-Object { $_.tag_name -match '^v\d' -and -not $_.prerelease } | Select-Object -First 1
    } catch { }

    if (-not $release -or -not $release.tag_name) {
        if (-not $installed) { throw 'Impossible de joindre git.gtahub.st pour telecharger VIctory-Bogdy.' }
        Write-Warn "Hors-ligne. Lancement de VIctory-Bogdy avec $currentVer."
        return
    }

    $latestVer = $release.tag_name.Trim()
    if ($installed -and $latestVer -eq $currentVer) {
        Write-Ok "VIctory-Bogdy deja a jour ($currentVer)."
        return
    }

    if ($installed) {
        Write-Host "    Nouvelle version de VIctory-Bogdy trouvee : $latestVer (installee : $currentVer)" -ForegroundColor Yellow
        if ($CheckOnly) { Write-Warn "Mode -CheckOnly : mise a jour VIctory-Bogdy $latestVer detectee mais ignoree."; return }
        $ans = (Read-Host "    Voulez-vous mettre a jour VIctory-Bogdy vers $latestVer maintenant ? [O/n] (Entree = Oui)").Trim().ToUpperInvariant()
        if ($ans -eq 'N' -or $ans -eq 'NON') { Write-Warn "Mise a jour ignoree. Lancement avec $currentVer."; return }
    } else {
        Write-Step "Installation de VIctory-Bogdy $latestVer (archive complete + verification SHA-256)..."
    }

    New-Item -ItemType Directory -Path $info.Dir -Force | Out-Null
    $tmpDir = Join-Path $env:TEMP "bogdy-dl-$latestVer"
    if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

    $singleZip = $release.assets | Where-Object { $_.name -match 'windows.*\.zip$' } | Select-Object -First 1
    $partZips  = @($release.assets | Where-Object { $_.name -match 'windows.*\.zip\.\d{3}$' } | Sort-Object name)
    $shaAsset  = $release.assets | Where-Object { $_.name -eq 'SHA256SUMS.txt' } | Select-Object -First 1

    $finalZip = $null
    if ($singleZip) {
        $finalZip = Join-Path $tmpDir $singleZip.name
        Write-Step "Telechargement de $($singleZip.name) ($([math]::Round($singleZip.size/1MB,1)) Mo)..."
        & curl.exe -L --fail --progress-bar -o $finalZip $singleZip.browser_download_url
        if ($LASTEXITCODE -ne 0) { throw "Echec du telechargement ($LASTEXITCODE)" }
    } elseif ($partZips.Count -gt 0) {
        $baseName = $partZips[0].name -replace '\.\d{3}$', ''
        $finalZip = Join-Path $tmpDir $baseName
        $idx = 0
        $partFiles = @()
        foreach ($p in $partZips) {
            $idx++
            $pFile = Join-Path $tmpDir $p.name
            Write-Step "Telechargement partie $idx/$($partZips.Count) : $($p.name) ($([math]::Round($p.size/1MB,1)) Mo)..."
            & curl.exe -L --fail --progress-bar -o $pFile $p.browser_download_url
            if ($LASTEXITCODE -ne 0) { throw "Echec du telechargement de $($p.name) ($LASTEXITCODE)" }
            $partFiles += $pFile
        }
        Write-Step 'Assemblage des parties ZIP...'
        $outStream = [IO.File]::Open($finalZip, [IO.FileMode]::Create, [IO.FileAccess]::Write)
        try {
            foreach ($pf in $partFiles) {
                $inStream = [IO.File]::OpenRead($pf)
                try { $inStream.CopyTo($outStream) } finally { $inStream.Dispose() }
            }
        } finally { $outStream.Dispose() }
    } else {
        throw "Aucune archive Windows trouvee dans VIctory-Bogdy $latestVer."
    }

    if ($shaAsset) {
        $shaFile = Join-Path $tmpDir 'SHA256SUMS.txt'
        & curl.exe -L --fail -s -o $shaFile $shaAsset.browser_download_url
        if ($LASTEXITCODE -eq 0 -and (Test-Path $shaFile)) {
            $actualHash = (Get-FileHash -LiteralPath $finalZip -Algorithm SHA256).Hash.ToLowerInvariant()
            $shaText    = (Get-Content -LiteralPath $shaFile -Raw).ToLowerInvariant()
            if ($shaText -notmatch $actualHash) { throw 'Verification SHA-256 echouee pour VIctory-Bogdy !' }
            Write-Ok 'Integrite SHA-256 verifiee.'
        }
    }

    Write-Step "Extraction de VIctory-Bogdy $latestVer..."
    $stageDir = Join-Path $tmpDir 'stage'
    Expand-Archive -Path $finalZip -DestinationPath $stageDir -Force
    $stageItems = @(Get-ChildItem -Path $stageDir)
    $srcRoot = if ($stageItems.Count -eq 1 -and $stageItems[0].PSIsContainer) { $stageItems[0].FullName } else { $stageDir }

    Get-ChildItem -Path $srcRoot | ForEach-Object {
        if ($_.Name -in @('cache', 'logs', '.installed-version')) { return }
        if ($_.PSIsContainer) {
            Copy-Item -Path $_.FullName -Destination $info.Dir -Recurse -Force
        } else {
            Copy-Item -Path $_.FullName -Destination (Join-Path $info.Dir $_.Name) -Force
        }
    }

    # Partage les DLLs NVIDIA DLSS et Streamline (DLSS Frame Gen + HUDLess) deja presentes dans VODKA
    foreach ($nvFolder in @('dlss', 'streamline')) {
        $srcNv = Join-Path $RootDir $nvFolder
        $dstNv = Join-Path $info.Dir $nvFolder
        if ((Test-Path $srcNv) -and -not (Test-Path $dstNv)) {
            Copy-Item -Path $srcNv -Destination $info.Dir -Recurse -Force
        }
    }

    Set-Content -Path $info.VerFile -Value $latestVer -Encoding utf8
    Remove-Item $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Ok "VIctory-Bogdy $latestVer pret !"
}

function Install-OrUpdate-LarpCity($info) {
    $installed  = Test-Path $info.Exe
    $currentVer = if ($installed -and (Test-Path $info.VerFile)) { (Get-Content $info.VerFile -TotalCount 1).Trim() } else { '' }

    Write-Step 'Verification des mises a jour de LarpCity (git.larpcity.xyz)...'
    $release = $null
    try {
        $release = Invoke-RestMethod -Uri 'https://git.larpcity.xyz/api/v1/repos/larpcity/larp/releases/latest' -Headers @{ 'User-Agent' = 'GTAVI-Multi-Launcher' } -TimeoutSec 12
    } catch { }

    if (-not $release -or -not $release.tag_name) {
        if (-not $installed) { throw 'Impossible de joindre git.larpcity.xyz pour telecharger LarpCity.' }
        Write-Warn "Hors-ligne. Lancement de LarpCity avec $currentVer."
        return
    }

    $latestVer = $release.tag_name.Trim()
    if ($installed -and $latestVer -eq $currentVer) {
        Write-Ok "LarpCity deja a jour ($currentVer)."
        return
    }

    if ($installed) {
        Write-Host "    Nouvelle version de LarpCity trouvee : $latestVer (installee : $currentVer)" -ForegroundColor Yellow
        if ($CheckOnly) { Write-Warn "Mode -CheckOnly : mise a jour LarpCity $latestVer detectee mais ignoree."; return }
        $ans = (Read-Host "    Voulez-vous mettre a jour LarpCity vers $latestVer maintenant ? [O/n] (Entree = Oui)").Trim().ToUpperInvariant()
        if ($ans -eq 'N' -or $ans -eq 'NON') { Write-Warn "Mise a jour ignoree. Lancement avec $currentVer."; return }
    } else {
        Write-Step "Installation de LarpCity $latestVer..."
    }

    $pattern = if ($installed) { 'windows(-nvidia)?-UPDATE\.zip$' } else { 'windows(-nvidia)?-FULL\.zip$' }
    $asset = $release.assets | Where-Object { $_.name -match $pattern -and $_.name -notmatch 'amd|linux' } | Select-Object -First 1
    if (-not $asset) {
        $asset = $release.assets | Where-Object { $_.name -match 'windows(-nvidia)?-FULL\.zip$' -and $_.name -notmatch 'amd|linux' } | Select-Object -First 1
    }
    if (-not $asset) { throw "Archive Windows LarpCity introuvable dans $latestVer." }

    New-Item -ItemType Directory -Path $info.Dir -Force | Out-Null
    $tmpZip   = Join-Path $env:TEMP "larpcity-$latestVer.zip"
    $tmpStage = Join-Path $env:TEMP "larpcity-stage-$latestVer"
    if (Test-Path $tmpZip)   { Remove-Item $tmpZip -Force }
    if (Test-Path $tmpStage) { Remove-Item $tmpStage -Recurse -Force }

    Write-Step "Telechargement de $($asset.name) ($([math]::Round($asset.size/1MB,1)) Mo)..."
    & curl.exe -L --fail --progress-bar -o $tmpZip $asset.browser_download_url
    if ($LASTEXITCODE -ne 0) { throw "Echec du telechargement ($LASTEXITCODE)" }

    Expand-Archive -Path $tmpZip -DestinationPath $tmpStage -Force
    $stageItems = @(Get-ChildItem -Path $tmpStage)
    $srcRoot = if ($stageItems.Count -eq 1 -and $stageItems[0].PSIsContainer) { $stageItems[0].FullName } else { $tmpStage }

    Get-ChildItem -Path $srcRoot | ForEach-Object {
        if ($_.Name -in @('data', 'cache', 'logs', '.installed-version')) { return }
        if ($_.PSIsContainer) {
            Copy-Item -Path $_.FullName -Destination $info.Dir -Recurse -Force
        } else {
            Copy-Item -Path $_.FullName -Destination (Join-Path $info.Dir $_.Name) -Force
        }
    }

    Set-Content -Path $info.VerFile -Value $latestVer -Encoding utf8
    Remove-Item $tmpZip -Force -ErrorAction SilentlyContinue
    Remove-Item $tmpStage -Recurse -Force -ErrorAction SilentlyContinue
    Write-Ok "LarpCity $latestVer pret !"
}

function Install-OrUpdate-Darner($info) {
    $installed  = Test-Path $info.Exe
    $currentVer = if ($installed -and (Test-Path $info.VerFile)) { (Get-Content $info.VerFile -TotalCount 1).Trim() } else { '' }

    Write-Step 'Verification des mises a jour de Darner (tyr0nsur/Darner)...'
    $release = $null
    try {
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/tyr0nsur/Darner/releases/latest' -Headers @{ 'User-Agent' = 'GTAVI-Multi-Launcher' } -TimeoutSec 12
    } catch { }

    if (-not $release -or -not $release.tag_name) {
        if (-not $installed) { throw 'Impossible de joindre GitHub pour telecharger Darner.' }
        Write-Warn "Hors-ligne. Lancement de Darner avec $currentVer."
        return
    }

    $latestVer = $release.tag_name.Trim()
    if ($installed -and $latestVer -eq $currentVer) {
        Write-Ok "Darner deja a jour ($currentVer)."
        return
    }

    if ($installed) {
        Write-Host "    Nouvelle version de Darner trouvee : $latestVer (installee : $currentVer)" -ForegroundColor Yellow
        if ($CheckOnly) { Write-Warn "Mode -CheckOnly : mise a jour Darner $latestVer detectee mais ignoree."; return }
        $ans = (Read-Host "    Voulez-vous mettre a jour Darner vers $latestVer maintenant ? [O/n] (Entree = Oui)").Trim().ToUpperInvariant()
        if ($ans -eq 'N' -or $ans -eq 'NON') { Write-Warn "Mise a jour ignoree. Lancement avec $currentVer."; return }
    } else {
        Write-Step "Installation de Darner $latestVer..."
    }

    $asset = $release.assets | Where-Object { $_.name -eq 'darner.exe' } | Select-Object -First 1
    if (-not $asset) { throw "darner.exe introuvable dans $latestVer." }

    New-Item -ItemType Directory -Path $info.Dir -Force | Out-Null
    $tmpExe = Join-Path $env:TEMP "darner-$latestVer.exe"
    Write-Step "Telechargement de darner.exe ($([math]::Round($asset.size/1MB,1)) Mo)..."
    & curl.exe -L --fail --progress-bar -o $tmpExe $asset.browser_download_url
    if ($LASTEXITCODE -ne 0) { throw "Echec du telechargement ($LASTEXITCODE)" }

    Move-Item -Path $tmpExe -Destination $info.Exe -Force
    Set-Content -Path $info.VerFile -Value $latestVer -Encoding utf8

    # Pre-telecharge les DLLs NVIDIA DLSS pour Darner si premiere installation
    if (-not $installed) {
        Write-Step 'Verification/telechargement de NVIDIA DLSS pour Darner...'
        $darnerHome = Join-Path $info.Dir 'home'
        New-Item -ItemType Directory -Path $darnerHome -Force | Out-Null
        $env:DARNER_HOME = $darnerHome
        Push-Location $info.Dir
        try { & $info.Exe get-dlss } catch { } finally { Pop-Location }
    }
    Write-Ok "Darner $latestVer pret !"
}

# ===========================================================================
# 0. Auto-mise a jour du launcher (soulgp22/vodka-easy-installer)
# ===========================================================================
Write-Host '=================================================' -ForegroundColor Magenta
Write-Host '     GTA VI - Multi-Version Launcher (Hub)       ' -ForegroundColor Magenta
Write-Host '=================================================' -ForegroundColor Magenta
Write-Host ''

if (-not $SkipSelfUpdate) {
    Write-Step 'Verification des mises a jour du launcher (soulgp22/vodka-easy-installer)...'
    $curLauncherSha = if (Test-Path $LauncherVerFile) { (Get-Content $LauncherVerFile -TotalCount 1).Trim() } else { '' }
    try {
        $commitInfo = Invoke-RestMethod -Uri $LauncherCommitApi -Headers @{ 'User-Agent' = 'GTAVI-Multi-Launcher' } -TimeoutSec 10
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
                    if ($Runner)    { $relaunchArgs += @('-Runner', $Runner) }
                    if ($SeriesS)   { $relaunchArgs += '-SeriesS' }
                    if ($SeriesX)   { $relaunchArgs += '-SeriesX' }
                    if ($CheckOnly) { $relaunchArgs += '-CheckOnly' }
                    & powershell.exe @relaunchArgs
                    exit $LASTEXITCODE
                } else {
                    Write-Warn 'Echec du telechargement du launcher. Poursuite avec la version actuelle.'
                }
            }
        } else {
            Write-Ok "Launcher deja a jour ($shortSha)."
        }
    } catch {
        Write-Warn "Impossible de verifier les mises a jour du launcher ($($_.Exception.Message))."
    }
}

# ===========================================================================
# 1. Verification du jeu + initialisation du dossier commun de sauvegardes
# ===========================================================================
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

Initialize-SharedSaves
Write-Ok "Sauvegardes communes : $SharedTitleDir"

# ===========================================================================
# 2. Boucle principale : Selection de version -> Installation/MAJ -> Config
# ===========================================================================
$defaultRunner = if (Test-Path $LastRunnerFile) { (Get-Content $LastRunnerFile -TotalCount 1).Trim() } else { 'vodka' }
if ($defaultRunner -notin 'vodka','victory-bogdy','larpcity','darner') { $defaultRunner = 'vodka' }
$selectedRunner = if ($Runner) { $Runner } else { '' }

$consoleMode = if ($SeriesS) { 'S' } else { 'X' }
$readyToLaunch = $false
$activeInfo = $null

while (-not $readyToLaunch) {
    # 2a. Ecran de choix de version
    while (-not $selectedRunner) {
        if ($CheckOnly) {
            $selectedRunner = $defaultRunner
            break
        }
        $r1 = Get-RunnerInfo 'vodka'
        $r2 = Get-RunnerInfo 'victory-bogdy'
        $r3 = Get-RunnerInfo 'larpcity'
        $r4 = Get-RunnerInfo 'darner'

        Write-Host ''
        Write-Host '---------- Choisissez la version / le moteur ----------' -ForegroundColor White
        Write-Host ("  [1] {0,-28} [{1}]" -f $r1.Name, (Get-RunnerInstalledStatus $r1)) -ForegroundColor Cyan
        Write-Host ("      {0}" -f $r1.Desc) -ForegroundColor DarkGray
        Write-Host ("  [2] {0,-28} [{1}]" -f $r2.Name, (Get-RunnerInstalledStatus $r2)) -ForegroundColor Green
        Write-Host ("      {0}" -f $r2.Desc) -ForegroundColor DarkGray
        Write-Host ("  [3] {0,-28} [{1}]" -f $r3.Name, (Get-RunnerInstalledStatus $r3)) -ForegroundColor Cyan
        Write-Host ("      {0}" -f $r3.Desc) -ForegroundColor DarkGray
        Write-Host ("  [4] {0,-28} [{1}]" -f $r4.Name, (Get-RunnerInstalledStatus $r4)) -ForegroundColor Cyan
        Write-Host ("      {0}" -f $r4.Desc) -ForegroundColor DarkGray
        Write-Host '  [S] Ouvrir le dossier commun des sauvegardes' -ForegroundColor Yellow
        Write-Host ("  [Entree] Utiliser la derniere version ({0})" -f $defaultRunner) -ForegroundColor Magenta
        Write-Host '-------------------------------------------------------' -ForegroundColor White

        $pick = (Read-Host 'Version').Trim().ToUpperInvariant()
        switch ($pick) {
            ''  { $selectedRunner = $defaultRunner }
            '1' { $selectedRunner = 'vodka' }
            '2' { $selectedRunner = 'victory-bogdy' }
            '3' { $selectedRunner = 'larpcity' }
            '4' { $selectedRunner = 'darner' }
            'S' { Start-Process explorer.exe -ArgumentList "`"$SharedTitleDir`"" }
            default { Write-Warn 'Choix invalide (1, 2, 3, 4 ou Entree).' }
        }
    }

    Set-Content -Path $LastRunnerFile -Value $selectedRunner -Encoding utf8
    $defaultRunner = $selectedRunner
    $activeInfo = Get-RunnerInfo $selectedRunner

    # 2b. Installation / Verification mise a jour de la version choisie
    Write-Host ''
    switch ($selectedRunner) {
        'vodka'         { Install-OrUpdate-Vodka $activeInfo }
        'victory-bogdy' { Install-OrUpdate-VictoryBogdy $activeInfo }
        'larpcity'      { Install-OrUpdate-LarpCity $activeInfo }
        'darner'        { Install-OrUpdate-Darner $activeInfo }
    }

    # 2c. Preparation environnement (GPU Hautes Perfs, nvprofile, RAM/WSL2)
    Write-Step "Preparation de l'environnement pour $($activeInfo.Name)..."
    Set-HighPerfGpu $activeInfo.Exe

    if ($selectedRunner -eq 'vodka') {
        try {
            $nvProc = Start-Process -FilePath $activeInfo.Exe -ArgumentList 'nvprofile' -NoNewWindow -Wait -PassThru `
                -RedirectStandardOutput "$env:TEMP\gtavi-nv.out" -RedirectStandardError "$env:TEMP\gtavi-nv.err"
            $nvCode = $nvProc.ExitCode
            Remove-Item "$env:TEMP\gtavi-nv.out","$env:TEMP\gtavi-nv.err" -Force -ErrorAction SilentlyContinue
            if ($nvCode -eq 0 -or $nvCode -eq 3) { Write-Ok 'Profil NVIDIA shader heap OK.' }
            elseif ($nvCode -eq 2 -and -not $CheckOnly) {
                Write-Warn 'Profil NVIDIA shader heap requis -> demande Admin UAC...'
                Start-Process -Verb RunAs -Wait powershell -ArgumentList '-NoProfile','-Command',"& `"$($activeInfo.Exe)`" nvprofile"
            }
        } catch { }
    } elseif ($selectedRunner -in 'larpcity','darner') {
        try {
            $statusArg = if ($selectedRunner -eq 'darner') { @('nv-profile', '--status') } else { @('nv-profile') }
            $nvOut = & $activeInfo.Exe @statusArg 2>&1 | Out-String
            if ($nvOut -match '2048 MiB|1024 MiB') { Write-Ok 'Profil NVIDIA shader heap OK.' }
            elseif (-not $CheckOnly) {
                Write-Warn "Profil NVIDIA shader heap requis pour $($activeInfo.Name) -> demande Admin UAC..."
                Start-Process -Verb RunAs -Wait powershell -ArgumentList '-NoProfile','-Command',"& `"$($activeInfo.Exe)`" nv-profile --mb 2048"
            }
        } catch { }
    }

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
            }
        }
    } catch { }

    if ($CheckOnly) {
        Write-Host ''
        Write-Ok "Mode -CheckOnly termine sans erreur (version active : $($activeInfo.Name))."
        exit 0
    }

    # 2d. Ecran de configuration habituel avant lancement
    if ($SeriesS -or $SeriesX) {
        $readyToLaunch = $true
        break
    }

    $switchVersion = $false
    while ($true) {
        $curUpscaler = Get-IniValue $SettingsFile 'upscaler'
        $curUpMode   = Get-IniValue $SettingsFile 'upscaler_mode'
        $curFg       = Get-IniValue $SettingsFile 'frame_generation'
        $curFgType   = Get-IniValue $SettingsFile 'frame_generator'
        $curReflex   = Get-IniValue $SettingsFile 'reflex'
        $curRes      = Get-IniValue $SettingsFile 'resolution'
        $curRt       = Get-RtPreset $SettingsFile
        $curVerTag   = if (Test-Path $activeInfo.VerFile) { (Get-Content $activeInfo.VerFile -TotalCount 1).Trim() } else { '' }

        Write-Host ''
        Write-Host ("---------- Configuration : {0} ({1}) ----------" -f $activeInfo.Name, $curVerTag) -ForegroundColor White
        Write-Host ("  [1] Console      : Xbox Series {0}" -f $consoleMode) -ForegroundColor Cyan
        Write-Host ("  [2] DLSS         : {0} (mode: {1})" -f $curUpscaler, $curUpMode) -ForegroundColor Cyan
        Write-Host ("  [3] Frame Gen    : {0} (moteur: {1}, Reflex: {2})" -f $curFg, $curFgType, $curReflex) -ForegroundColor Cyan
        Write-Host ("  [4] Ray Tracing  : {0}" -f $curRt) -ForegroundColor Cyan
        Write-Host ("  [5] Resolution   : {0}" -f $curRes) -ForegroundColor Cyan
        Write-Host '  [6] Preset RTX recommande (DLSS Quality + Frame Gen 2x + Reflex Boost + RT High)' -ForegroundColor Green
        Write-Host '  [7] Changer de version (VODKA / VIctory-Bogdy / LarpCity / Darner)' -ForegroundColor Yellow
        if ($activeInfo.GuiExe -and (Test-Path $activeInfo.GuiExe)) {
            Write-Host ("  [8] Ouvrir le launcher graphique natif ({0})" -f (Split-Path -Leaf $activeInfo.GuiExe)) -ForegroundColor DarkCyan
        }
        Write-Host '  [Entree] Lancer le jeu maintenant  (F10/F1 en jeu = reglages)' -ForegroundColor Magenta
        Write-Host '---------------------------------------------------------------' -ForegroundColor White

        $cmd = (Read-Host 'Choix').Trim().ToUpperInvariant()

        if ($cmd -eq '' -or $cmd -eq 'L' -or $cmd -eq 'GO') {
            $readyToLaunch = $true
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
                'X'   { Set-RtPreset $SettingsFile 'off' }
                'OFF' { Set-RtPreset $SettingsFile 'off' }
                '0'   { Set-RtPreset $SettingsFile 'default' }
                '1'   { Set-RtPreset $SettingsFile 'low' }
                '2'   { Set-RtPreset $SettingsFile 'medium' }
                '3'   { Set-RtPreset $SettingsFile 'high' }
                '4'   { Set-RtPreset $SettingsFile 'ultra' }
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
            $selectedRunner = ''
            $switchVersion = $true
            break
        }
        elseif ($cmd -eq '8' -and $activeInfo.GuiExe -and (Test-Path $activeInfo.GuiExe)) {
            Start-Process -FilePath $activeInfo.GuiExe -WorkingDirectory $activeInfo.Dir
            exit 0
        }
    }

    if ($switchVersion) { continue }
}

# ===========================================================================
# 3. Lancement du moteur selectionne avec le dossier de sauvegardes commun
# ===========================================================================
$consoleArg = if ($consoleMode -eq 'S') { 'series-s' } else { 'series-x' }
New-Item -ItemType Directory -Force $activeInfo.CacheDir, $activeInfo.LogsDir, $SharedDataDir | Out-Null
$log = Join-Path $activeInfo.LogsDir 'play.log'
$exitCode = 0

Write-Host ''
Write-Step "Lancement de GTA VI avec $($activeInfo.Name) (Xbox Series $consoleMode)..."
Write-Host "    Sauvegardes : $SharedTitleDir" -ForegroundColor Gray
Write-Host "    Cache       : $($activeInfo.CacheDir)" -ForegroundColor Gray
Write-Host ''

if ($selectedRunner -eq 'vodka') {
    Get-ChildItem env:LARP_* -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "env:$($_.Name)" }
    $env:LARP_GAME_DIR        = $GameDir
    $env:LARP_CACHE_DIR       = $activeInfo.CacheDir
    $env:LARP_DATA_DIR        = $SharedDataDir
    $env:LARP_DLSS_PATH       = Join-Path $activeInfo.Dir 'dlss'
    $env:LARP_STREAMLINE_PATH = Join-Path $activeInfo.Dir 'streamline'
    $env:LARP_SHADER_REPLACE  = Join-Path $activeInfo.Dir 'shader-replace'
    $env:LARP_FRAME_RATE      = '60'
    $env:LARP_DS_TRIGGERS     = '1'
    $env:LARP_PROMPTS         = 'auto'
    $env:LARP_PRELOAD_THREADS = '4'
    if (Is-RtOff) { $env:LARP_RT = 'off' }

    $args_ = @('run', "`"$GameExe`"", '--execute', '--console', $consoleArg, '--', '-skipToIIS')
    Push-Location $activeInfo.Dir
    try {
        $p = Start-Process -FilePath $activeInfo.Exe -ArgumentList $args_ -NoNewWindow -PassThru `
            -RedirectStandardOutput $log -RedirectStandardError "$log.err"
        $null = $p.Handle
        $p.WaitForExit()
        if (Test-Path "$log.err") { Get-Content "$log.err" | Add-Content $log; Remove-Item -LiteralPath "$log.err" -Force }
        $exitCode = $p.ExitCode
    } finally { Pop-Location }
}
elseif ($selectedRunner -eq 'victory-bogdy') {
    foreach ($nvFolder in @('dlss', 'streamline')) {
        $srcNv = Join-Path $RootDir $nvFolder
        $dstNv = Join-Path $activeInfo.Dir $nvFolder
        if ((Test-Path $srcNv) -and -not (Test-Path $dstNv)) {
            Copy-Item -Path $srcNv -Destination $activeInfo.Dir -Recurse -Force
        }
    }
    Get-ChildItem env:BOGDY_* -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "env:$($_.Name)" }
    $env:BOGDY_PRELOAD_THREADS = '4'
    $env:BOGDY_FSR_HUDLESS     = '1'
    if (Is-RtOff) { $env:BOGDY_RT = 'off' }

    $playScript = Join-Path $activeInfo.Dir 'scripts\PLAY_AMD.ps1'
    if (Test-Path $playScript) {
        Push-Location $activeInfo.Dir
        try {
            & $playScript -GameDirectory $GameDir -DataDirectory $SharedDataDir -CacheDirectory $activeInfo.CacheDir -LogDirectory $activeInfo.LogsDir -Console $consoleArg
            $exitCode = $LASTEXITCODE
        } finally { Pop-Location }
    } else {
        $env:BOGDY_GAME_DIR  = $GameDir
        $env:BOGDY_DATA_DIR  = $SharedDataDir
        $env:BOGDY_CACHE_DIR = $activeInfo.CacheDir
        $args_ = @('run', "`"$GameExe`"", '--execute', '--console', $consoleArg, '--', '-skipToIIS')
        Push-Location $activeInfo.Dir
        try {
            $p = Start-Process -FilePath $activeInfo.Exe -ArgumentList $args_ -NoNewWindow -PassThru `
                -RedirectStandardOutput $log -RedirectStandardError "$log.err"
            $null = $p.Handle
            $p.WaitForExit()
            if (Test-Path "$log.err") { Get-Content "$log.err" | Add-Content $log; Remove-Item -LiteralPath "$log.err" -Force }
            $exitCode = $p.ExitCode
        } finally { Pop-Location }
    }
}
elseif ($selectedRunner -eq 'larpcity') {
    $binDir = Join-Path $activeInfo.Dir 'bin'
    Get-ChildItem env:LARP_* -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "env:$($_.Name)" }
    $env:LARP_GAME_DIR        = $GameDir
    $env:LARP_CACHE_DIR       = $activeInfo.CacheDir
    $env:LARP_DATA_DIR        = $SharedDataDir
    $env:LARP_DLSS_PATH       = Join-Path $binDir 'dlss'
    $env:LARP_FSR_PATH        = Join-Path $binDir 'fsr'
    $env:LARP_SHADER_REPLACE  = Join-Path $binDir 'shader-replace'
    $env:LARP_FRAME_RATE      = '60'
    $env:LARP_DS_TRIGGERS     = '1'
    $env:LARP_PROMPTS         = 'auto'
    $env:LARP_TRAINER         = '1'
    $env:LARP_PRELOAD_THREADS = '4'
    if (Is-RtOff) { $env:LARP_RT = 'off' }

    $args_ = @('run', "`"$GameExe`"", '--execute', '--console', $consoleArg, '--', '-skipToIIS')
    Push-Location $activeInfo.Dir
    try {
        $p = Start-Process -FilePath $activeInfo.Exe -ArgumentList $args_ -NoNewWindow -PassThru `
            -RedirectStandardOutput $log -RedirectStandardError "$log.err"
        $null = $p.Handle
        $p.WaitForExit()
        if (Test-Path "$log.err") { Get-Content "$log.err" | Add-Content $log; Remove-Item -LiteralPath "$log.err" -Force }
        $exitCode = $p.ExitCode
    } finally { Pop-Location }
}
elseif ($selectedRunner -eq 'darner') {
    $darnerHome  = Join-Path $activeInfo.Dir 'home'
    $darnerTitle = Join-Path $darnerHome 'data\7952987A'
    Ensure-DirectoryJunction (Join-Path $darnerTitle 'saves')   (Join-Path $SharedTitleDir 'saves')
    Ensure-DirectoryJunction (Join-Path $darnerTitle 'storage') (Join-Path $SharedTitleDir 'storage')
    $env:DARNER_HOME = $darnerHome

    $resVal = switch (Get-IniValue $SettingsFile 'resolution') {
        '3840x2160' { '4k' }
        '1920x1080' { '1080to1440' }
        default     { '1440' }
    }
    $dlssVal = switch (Get-IniValue $SettingsFile 'upscaler_mode') {
        'native'      { 'dlaa' }
        'balanced'    { 'balanced' }
        'performance' { 'performance' }
        default       { if ((Get-IniValue $SettingsFile 'upscaler') -eq 'off') { 'off' } else { 'quality' } }
    }
    $fgVal = (Get-IniValue $SettingsFile 'frame_generation') -replace 'x$',''
    $rtVal = if (Is-RtOff) { 'off' } else { 'on' }

    $args_ = @('play', '--language', 'fr', '--res', $resVal, '--dlss', $dlssVal, '--reflex', 'boost', '--set', "DARNER_MENU_RT=$rtVal")
    if ($consoleMode -eq 'S') { $args_ += '--series-s' }
    if ($fgVal -in '2','3','4','5','6') { $args_ += @('--framegen', $fgVal, '--fg-type', 'dlss') }
    $args_ += $GameExe

    Push-Location $activeInfo.Dir
    try {
        & $activeInfo.Exe @args_
        $exitCode = $LASTEXITCODE
    } finally { Pop-Location }
}

if ($exitCode -ne 0) {
    Write-Host ''
    Write-Err "$($activeInfo.Name) s'est ferme avec le code $exitCode."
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
