@echo off
setlocal DisableDelayedExpansion
set "BOOT=%~dp0rwn_boot.pck"
if not exist "%BOOT%" set "BOOT=%~dp0build\rwn_boot.pck"
if not exist "%BOOT%" (
    echo [RWN] Salin rwn_boot.pck ke folder yang sama dengan launcher ini.
    pause
    exit /b 1
)

set "GAME="
if /i "%~x1"==".exe" if exist "%~f1" set "GAME=%~f1"
if defined GAME goto launch

set "STEAM_DIR=%ProgramFiles(x86)%\Steam\steamapps\common\Tower Networking Inc"
for %%F in (
    "%~dp0tower_networking_inc.exe"
    "%~dp0game\tower_networking_inc.exe"
    "%STEAM_DIR%\tower_networking_inc.exe"
    "%STEAM_DIR%\game\tower_networking_inc.exe"
) do if exist "%%~fF" (
    set "GAME=%%~fF"
    goto launch
)

echo [RWN] Game tidak ditemukan. Seret tower_networking_inc.exe ke launch_rwn_mod.bat.
pause
exit /b 1

:launch
for %%F in ("%GAME%") do set "GAME_DIR=%%~dpF"
rem Some export templates compile out --main-pack and include this diagnostic.
"%SystemRoot%\System32\findstr.exe" /m /l /c:"compiled without support for path overrides" "%GAME%" >nul 2>&1
if not errorlevel 1 goto compat
start "" /D "%GAME_DIR%" "%GAME%" --main-pack "%BOOT%"
if errorlevel 1 (
    echo [RWN] Game gagal dijalankan. Periksa lokasi file game.
    pause
    exit /b 1
)
exit /b 0

:compat
rem Godot also loads a pack matching the executable's basename.
set "RWN_GAME_DIR=%GAME_DIR%"
set "RUN_DIR=%TEMP%\RWN-%RANDOM%-%RANDOM%"
set "RESULT=1"
mkdir "%RUN_DIR%" || goto failed
copy /b "%GAME%" "%RUN_DIR%\rwn_boot.exe" >nul || goto cleanup
copy /b "%BOOT%" "%RUN_DIR%\rwn_boot.pck" >nul || goto cleanup
for %%F in ("%GAME_DIR%*.dll") do (
    copy /b "%%~fF" "%RUN_DIR%\%%~nxF" >nul || goto cleanup
)
start "" /wait /D "%GAME_DIR%" "%RUN_DIR%\rwn_boot.exe"
set "RESULT=%errorlevel%"
:cleanup
del /q "%RUN_DIR%\rwn_boot.exe" "%RUN_DIR%\rwn_boot.pck" "%RUN_DIR%\*.dll" 2>nul
rmdir "%RUN_DIR%" 2>nul
if "%RESULT%"=="0" exit /b 0

:failed
echo [RWN] Mode kompatibilitas gagal. Periksa folder TEMP dan instalasi game.
pause
exit /b 1
