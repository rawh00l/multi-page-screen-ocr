@echo off
setlocal
set "INSTALL_DIR=%LOCALAPPDATA%\MultiPageScreenOCR"

echo Removing MLPocr (Multi-Page Screen & Image OCR Extractor)...
powershell -NoProfile -ExecutionPolicy Bypass -Command "foreach ($n in @('MLPocr.lnk','Multi-Page Screen OCR.lnk')) { $d = Join-Path ([Environment]::GetFolderPath('Desktop')) $n; if (Test-Path $d) { Remove-Item $d -Force } }; foreach ($f in @('MLPocr','Multi-Page Screen OCR')) { $sm = Join-Path ([Environment]::GetFolderPath('Programs')) $f; if (Test-Path $sm) { Remove-Item $sm -Recurse -Force } }"

if exist "%INSTALL_DIR%" (
    rmdir /S /Q "%INSTALL_DIR%"
    echo Removed %INSTALL_DIR%.
) else (
    echo Install directory not found.
)
echo Uninstall complete.
pause
endlocal
