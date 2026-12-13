@echo off
setlocal DisableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
if exist "%SCRIPT_DIR%AuthorName-RealWorldNetworking\" (
    set "REPO_ROOT=%SCRIPT_DIR%"
) else if exist "%SCRIPT_DIR%..\AuthorName-RealWorldNetworking\" (
    for %%I in ("%SCRIPT_DIR%..") do set "REPO_ROOT=%%~fI\"
) else (
    set "REPO_ROOT=%SCRIPT_DIR%"
)

set "BOOT_PCK=%REPO_ROOT%build\rwn_boot.pck"
if not exist "%BOOT_PCK%" if exist "%SCRIPT_DIR%rwn_boot.pck" if not exist "%REPO_ROOT%build_rwn_pck.py" (
    set "BOOT_PCK=%SCRIPT_DIR%rwn_boot.pck"
)

set "RWN_ARG1="
set "GAME_ARGS="
set "FIRST=%~1"
if not defined FIRST goto args_done
if "%FIRST:~0,1%"=="-" (
    set "GAME_ARGS=%*"
    goto args_done
)
if exist "%FIRST%" (
    set "RWN_ARG1=%FIRST%"
    shift
) else (
    set "GAME_ARGS=%*"
    goto args_done
)
:collect_args
if "%~1"=="" goto args_done
if defined GAME_ARGS (
    set "GAME_ARGS=%GAME_ARGS% %1"
) else (
    set "GAME_ARGS=%1"
)
shift
goto collect_args
:args_done

set "RWN_SELF=%~f0"
set "RWN_SCRIPT_DIR=%SCRIPT_DIR%"
set "RWN_REPO_ROOT=%REPO_ROOT%"
set "RWN_BOOT_PCK=%BOOT_PCK%"
set "RWN_OUT_FILE=%TEMP%\rwn_disc_%RANDOM%_%RANDOM%.txt"
if exist "%RWN_OUT_FILE%" del /q "%RWN_OUT_FILE%" 2>nul

powershell.exe -Sta -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:RWN_SELF); $m='# --- RWN_PS_START ---'; $i=$s.IndexOf($m); if($i -lt 0){exit 2}; Invoke-Expression ($s.Substring($i))"
if errorlevel 1 (
    if exist "%RWN_OUT_FILE%" del /q "%RWN_OUT_FILE%" 2>nul
    echo [RWN] Game discovery was canceled or failed.
    pause
    exit /b 1
)

set "GAME_DIR="
set "GAME_EXE="
set "MAIN_PCK="
set "NEED_BUILD=0"
for /f "usebackq tokens=1* delims==" %%A in ("%RWN_OUT_FILE%") do set "%%A=%%B"
del /q "%RWN_OUT_FILE%" 2>nul

if not defined GAME_DIR (
    echo [RWN] Could not resolve Tower Networking Inc. directory.
    pause
    exit /b 1
)
echo [RWN] Using game directory: "%GAME_DIR%"

if "%NEED_BUILD%"=="1" (
    if not exist "%REPO_ROOT%build_rwn_pck.py" (
        echo [RWN] ERROR: rwn_boot.pck is missing and build_rwn_pck.py was not found.
        pause
        exit /b 1
    )
    set "PY_CMD="
    python -c "import sys" >nul 2>&1 && set "PY_CMD=python"
    if not defined PY_CMD (
        py -3 -c "import sys" >nul 2>&1 && set "PY_CMD=py -3"
    )
    if not defined PY_CMD (
        python3 -c "import sys" >nul 2>&1 && set "PY_CMD=python3"
    )
    if not defined PY_CMD (
        echo [RWN] ERROR: Python 3 is required to build rwn_boot.pck.
        echo [RWN] Download Python 3 from https://www.python.org/downloads/ and enable "Add Python to PATH".
        pause
        exit /b 1
    )
    echo [RWN] Building "%BOOT_PCK%"...
    call %PY_CMD% "%REPO_ROOT%build_rwn_pck.py" --base-pck "%GAME_DIR%\%MAIN_PCK%" --output "%BOOT_PCK%"
    if errorlevel 1 (
        echo [RWN] ERROR: Failed to build rwn_boot.pck.
        pause
        exit /b 1
    )
)

set "STAGE_DIR=%TEMP%\rwn_launch"
for %%D in (localizations steam) do (
    if exist "%STAGE_DIR%\%%D" rmdir "%STAGE_DIR%\%%D" 2>nul
)
if exist "%STAGE_DIR%" rmdir /s /q "%STAGE_DIR%" 2>nul
mkdir "%STAGE_DIR%" || goto stage_fail

copy /b /y "%GAME_EXE%" "%STAGE_DIR%\rwn_boot.exe" >nul || goto stage_fail
copy /b /y "%BOOT_PCK%" "%STAGE_DIR%\rwn_boot.pck" >nul || goto stage_fail
for %%F in ("%GAME_DIR%\*.dll") do (
    copy /b /y "%%~fF" "%STAGE_DIR%\%%~nxF" >nul || goto stage_fail
)
if exist "%GAME_DIR%\override.cfg" (
    copy /b /y "%GAME_DIR%\override.cfg" "%STAGE_DIR%\override.cfg" >nul
)
if exist "%GAME_DIR%\steam_appid.txt" (
    copy /b /y "%GAME_DIR%\steam_appid.txt" "%STAGE_DIR%\steam_appid.txt" >nul
) else (
    > "%STAGE_DIR%\steam_appid.txt" echo 2939600
)
if exist "%GAME_DIR%\localizations" (
    mklink /J "%STAGE_DIR%\localizations" "%GAME_DIR%\localizations" >nul 2>&1
    if errorlevel 1 xcopy /E /I /Q /Y "%GAME_DIR%\localizations" "%STAGE_DIR%\localizations" >nul
)
if exist "%GAME_DIR%\steam" (
    mklink /J "%STAGE_DIR%\steam" "%GAME_DIR%\steam" >nul 2>&1
    if errorlevel 1 xcopy /E /I /Q /Y "%GAME_DIR%\steam" "%STAGE_DIR%\steam" >nul
)

set "RWN_GAME_DIR=%GAME_DIR%"
set "RWN_BASE_PCK=%GAME_DIR%\%MAIN_PCK%"

pushd "%GAME_DIR%" || goto stage_fail
"%STAGE_DIR%\rwn_boot.exe" %GAME_ARGS%
set "EXIT_CODE=%ERRORLEVEL%"
popd

for %%D in (localizations steam) do (
    if exist "%STAGE_DIR%\%%D" rmdir "%STAGE_DIR%\%%D" 2>nul
)
rmdir /s /q "%STAGE_DIR%" 2>nul
exit /b %EXIT_CODE%

:stage_fail
for %%D in (localizations steam) do (
    if exist "%STAGE_DIR%\%%D" rmdir "%STAGE_DIR%\%%D" 2>nul
)
rmdir /s /q "%STAGE_DIR%" 2>nul
echo [RWN] Failed to stage launch files in "%STAGE_DIR%".
pause
exit /b 1

# --- RWN_PS_START ---
$ErrorActionPreference = 'Stop'
$repoRoot = $env:RWN_REPO_ROOT.TrimEnd('\', '/')
$scriptDir = $env:RWN_SCRIPT_DIR.TrimEnd('\', '/')
$bootPck = $env:RWN_BOOT_PCK
$cacheFile = Join-Path $repoRoot 'rwn_game_dir.txt'

$exeNames = @('Tower Networking Inc.exe', 'tower_networking_inc.exe')
$pckNames = @('Tower Networking Inc.pck', 'tower_networking_inc.pck')
$gameFolders = @('Tower Networking Inc', 'Tower Networking Inc.')

function Test-InternalDir([string]$dirPath) {
    foreach ($sub in @('launch', 'build')) {
        $internal = Join-Path $repoRoot $sub
        if ($dirPath.Equals($internal, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Resolve-GameDir([string]$raw, [bool]$allowCustomPck = $false) {
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    $clean = $raw.Trim().Trim('"').Trim("'")
    if ([string]::IsNullOrWhiteSpace($clean)) { return $null }
    $customPck = ''
    $baseDir = ''
    if (Test-Path -LiteralPath $clean -PathType Leaf) {
        $item = Get-Item -LiteralPath $clean
        $baseDir = $item.DirectoryName
        if ($allowCustomPck -and $item.Extension.Equals('.pck', [StringComparison]::OrdinalIgnoreCase) -and -not $item.Name.Equals('rwn_boot.pck', [StringComparison]::OrdinalIgnoreCase)) {
            $customPck = $item.Name
        }
    } elseif (Test-Path -LiteralPath $clean -PathType Container) {
        $baseDir = (Get-Item -LiteralPath $clean).FullName
    } else {
        return $null
    }

    foreach ($cand in @($baseDir, (Join-Path $baseDir 'game'))) {
        if (-not (Test-Path -LiteralPath $cand -PathType Container)) { continue }
        $fullCand = (Get-Item -LiteralPath $cand).FullName.TrimEnd('\', '/')
        if (Test-InternalDir $fullCand) { continue }
        $foundExe = ''
        foreach ($en in $exeNames) {
            $ep = Join-Path $fullCand $en
            if (Test-Path -LiteralPath $ep -PathType Leaf) { $foundExe = $ep; break }
        }
        if (-not $foundExe) { continue }
        $foundPck = ''
        if ($customPck -and (Test-Path -LiteralPath (Join-Path $fullCand $customPck) -PathType Leaf)) {
            $foundPck = $customPck
        } else {
            foreach ($pn in $pckNames) {
                $pp = Join-Path $fullCand $pn
                if (Test-Path -LiteralPath $pp -PathType Leaf) { $foundPck = $pn; break }
            }
        }
        if ($foundPck) {
            return [pscustomobject]@{ Dir = $fullCand; Exe = $foundExe; Pck = $foundPck }
        }
    }
    return $null
}

function Save-GameCache([string]$dirPath) {
    $tempBase = [IO.Path]::GetTempPath().TrimEnd('\', '/')
    if ($dirPath.StartsWith($tempBase, [StringComparison]::OrdinalIgnoreCase)) { return }
    if (Test-InternalDir $dirPath) { return }
    try {
        [IO.File]::WriteAllText($cacheFile, $dirPath + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
    } catch {}
}

function Get-SteamLibraries {
    $roots = [System.Collections.Generic.List[string]]::new()
    foreach ($pair in @(
        @('HKCU:\Software\Valve\Steam', 'SteamPath'),
        @('HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'InstallPath'),
        @('HKLM:\SOFTWARE\Valve\Steam', 'InstallPath')
    )) {
        try {
            $val = (Get-ItemProperty -LiteralPath $pair[0] -Name $pair[1] -ErrorAction SilentlyContinue).($pair[1])
            if ($val) { $roots.Add([string]$val) }
        } catch {}
    }
    foreach ($pf in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
        if ($pf) { $roots.Add((Join-Path $pf 'Steam')) }
    }

    $libs = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in $roots) {
        if ([string]::IsNullOrWhiteSpace($r) -or -not (Test-Path -LiteralPath $r -PathType Container)) { continue }
        $normR = (Get-Item -LiteralPath $r).FullName
        if ($seen.Add($normR)) { $libs.Add($normR) }
        $vdf = Join-Path $normR 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf -PathType Leaf) {
            $content = [IO.File]::ReadAllText($vdf)
            foreach ($m in [regex]::Matches($content, '"path"\s+"([^"]+)"')) {
                $libPath = $m.Groups[1].Value.Replace('\\', '\').Trim()
                if ($libPath -and $seen.Add($libPath)) { $libs.Add($libPath) }
            }
        }
    }
    return $libs
}

$found = $null

# 1. CLI / Drag-and-Drop
if ($env:RWN_ARG1) {
    $found = Resolve-GameDir $env:RWN_ARG1 $true
    if ($found) { Save-GameCache $found.Dir }
}

# 2. Environment variables
if (-not $found -and $env:RWN_BASE_PCK) {
    $found = Resolve-GameDir $env:RWN_BASE_PCK $true
    if ($found -and -not (Test-Path -LiteralPath $cacheFile)) { Save-GameCache $found.Dir }
}
if (-not $found -and $env:RWN_GAME_DIR) {
    $found = Resolve-GameDir $env:RWN_GAME_DIR $false
    if ($found -and -not (Test-Path -LiteralPath $cacheFile)) { Save-GameCache $found.Dir }
}

# 3. Local user cache
if (-not $found -and (Test-Path -LiteralPath $cacheFile -PathType Leaf)) {
    $cached = ([IO.File]::ReadAllLines($cacheFile) | Select-Object -First 1)
    if ($cached) { $found = Resolve-GameDir $cached $false }
}

# 4. Local / sibling / parent
if (-not $found) {
    $parentDir = Split-Path -Parent $repoRoot
    $locals = @($scriptDir, $repoRoot, $parentDir)
    foreach ($gf in $gameFolders) {
        if ($parentDir) { $locals += (Join-Path $parentDir $gf) }
    }
    foreach ($c in $locals) {
        $found = Resolve-GameDir $c $false
        if ($found) { Save-GameCache $found.Dir; break }
    }
}

# 5. Steam multi-drive & common non-Steam folders
if (-not $found) {
    $candidates = [System.Collections.Generic.List[string]]::new()
    foreach ($lib in (Get-SteamLibraries)) {
        foreach ($gf in $gameFolders) {
            $candidates.Add((Join-Path $lib (Join-Path 'steamapps\common' $gf)))
        }
    }
    if ($env:USERPROFILE) {
        foreach ($gf in $gameFolders) {
            $candidates.Add((Join-Path $env:USERPROFILE (Join-Path 'Games' $gf)))
        }
    }
    foreach ($drv in [IO.DriveInfo]::GetDrives()) {
        if ($drv.DriveType -in @([IO.DriveType]::Fixed, [IO.DriveType]::Removable)) {
            foreach ($gf in $gameFolders) {
                $candidates.Add((Join-Path $drv.RootDirectory.FullName (Join-Path 'Games' $gf)))
            }
        }
    }
    foreach ($c in $candidates) {
        $found = Resolve-GameDir $c $false
        if ($found) { Save-GameCache $found.Dir; break }
    }
}

# 6. One-time interactive fallback
if (-not $found) {
    $picked = ''
    if ([Environment]::UserInteractive) {
        try {
            Add-Type -AssemblyName System.Windows.Forms
            $dlg = New-Object System.Windows.Forms.OpenFileDialog
            $dlg.Title = 'Select Tower Networking Inc. executable'
            $dlg.Filter = 'Tower Networking Inc.|Tower Networking Inc.exe;tower_networking_inc.exe;*.exe|All files (*.*)|*.*'
            if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $picked = $dlg.FileName
            }
        } catch {
            $picked = ''
        }
    }
    if (-not $picked) {
        Write-Host '[RWN] Tower Networking Inc. installation was not auto-detected.'
        $picked = Read-Host '[RWN] Enter path to game folder or Tower Networking Inc.exe'
    }
    if ($picked) {
        $found = Resolve-GameDir $picked $true
        if ($found) { Save-GameCache $found.Dir }
    }
}

if (-not $found) { exit 1 }

$needBuild = '0'
if (-not (Test-Path -LiteralPath $bootPck -PathType Leaf)) {
    $needBuild = '1'
} else {
    $bootTime = (Get-Item -LiteralPath $bootPck).LastWriteTimeUtc
    $buildPy = Join-Path $repoRoot 'build_rwn_pck.py'
    $modDir = Join-Path $repoRoot 'AuthorName-RealWorldNetworking'
    if ((Test-Path -LiteralPath $buildPy -PathType Leaf) -and ((Get-Item -LiteralPath $buildPy).LastWriteTimeUtc -gt $bootTime)) {
        $needBuild = '1'
    } elseif (Test-Path -LiteralPath $modDir -PathType Container) {
        $newer = Get-ChildItem -LiteralPath $modDir -Recurse -File | Where-Object { $_.LastWriteTimeUtc -gt $bootTime } | Select-Object -First 1
        if ($newer) { $needBuild = '1' }
    }
}

$outLines = @(
    'GAME_DIR=' + $found.Dir,
    'GAME_EXE=' + $found.Exe,
    'MAIN_PCK=' + $found.Pck,
    'NEED_BUILD=' + $needBuild
)
[IO.File]::WriteAllLines($env:RWN_OUT_FILE, $outLines, [Text.UTF8Encoding]::new($false))
exit 0
