@echo off
setlocal
set "INSTALL_DIR=%LOCALAPPDATA%\MultiPageScreenOCR"

echo Removing Multi-Page Screen & Image OCR Extractor...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$d = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Multi-Page Screen OCR.lnk'; if (Test-Path $d) { Remove-Item $d -Force }; $sm = Join-Path ([Environment]::GetFolderPath('Programs')) 'Multi-Page Screen OCR'; if (Test-Path $sm) { Remove-Item $sm -Recurse -Force }"

if exist "%INSTALL_DIR%" (
    rmdir /S /Q "%INSTALL_DIR%"
    echo Removed %INSTALL_DIR%.
) else (
    echo Install directory not found.
)
echo Uninstall complete.
pause
endlocal
