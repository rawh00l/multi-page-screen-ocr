@echo off
setlocal
set "INSTALL_DIR=%LOCALAPPDATA%\MultiPageScreenOCR"
set "QUIET=0"
if /I "%~1"=="/quiet" set "QUIET=1"
if /I "%~1"=="/S" set "QUIET=1"

if "%QUIET%"=="0" echo Removing MLPocr (Multi-Page Screen & Image OCR Extractor)...
taskkill /F /IM MLPocr.exe >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -Command "foreach ($n in @('MLPocr.lnk','Multi-Page Screen OCR.lnk')) { $d = Join-Path ([Environment]::GetFolderPath('Desktop')) $n; if (Test-Path $d) { Remove-Item $d -Force } }; foreach ($f in @('MLPocr','Multi-Page Screen OCR')) { $sm = Join-Path ([Environment]::GetFolderPath('Programs')) $f; if (Test-Path $sm) { Remove-Item $sm -Recurse -Force } }; Remove-Item -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiPageScreenOCR' -Force -ErrorAction SilentlyContinue"

if exist "%INSTALL_DIR%" (
    cd /d "%TEMP%"
    start "" /b cmd /c "ping -n 2 127.0.0.1 >nul & rmdir /S /Q \"%INSTALL_DIR%\""
    if "%QUIET%"=="0" echo Removed %INSTALL_DIR% and Installed apps registry entry.
) else (
    if "%QUIET%"=="0" echo Install directory not found.
)
if "%QUIET%"=="0" (
    echo Uninstall complete.
    pause
)
endlocal
exit /b 0
