@echo off
setlocal
set "INSTALL_DIR=%LOCALAPPDATA%\MultiPageScreenOCR"

echo Installing MLPocr (Multi-Page Screen & Image OCR Extractor)...
if not exist "%INSTALL_DIR%" mkdir "%INSTALL_DIR%"

copy /Y "%~dp0MultiPageOCR.ps1" "%INSTALL_DIR%\" >nul
copy /Y "%~dp0ocr-core.ps1" "%INSTALL_DIR%\" >nul
if exist "%~dp0vision-ocr.ps1" copy /Y "%~dp0vision-ocr.ps1" "%INSTALL_DIR%\" >nul
copy /Y "%~dp0Launch-MultiPageOCR.bat" "%INSTALL_DIR%\" >nul
copy /Y "%~dp0Uninstall-MultiPageOCR.bat" "%INSTALL_DIR%\" >nul
if exist "%~dp0app-icon.ico" copy /Y "%~dp0app-icon.ico" "%INSTALL_DIR%\" >nul
if exist "%~dp0README.md" copy /Y "%~dp0README.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0DOWNLOADS.md" copy /Y "%~dp0DOWNLOADS.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0CHANGELOG.md" copy /Y "%~dp0CHANGELOG.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0PRIVACY.md" copy /Y "%~dp0PRIVACY.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0TERMS.md" copy /Y "%~dp0TERMS.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0LICENSE" copy /Y "%~dp0LICENSE" "%INSTALL_DIR%\" >nul

powershell -NoProfile -ExecutionPolicy Bypass -Command "$ws = New-Object -ComObject WScript.Shell; $ico = Join-Path $env:INSTALL_DIR 'app-icon.ico'; $oldDesk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Multi-Page Screen OCR.lnk'; if (Test-Path $oldDesk) { Remove-Item $oldDesk -Force }; $oldSm = Join-Path ([Environment]::GetFolderPath('Programs')) 'Multi-Page Screen OCR'; if (Test-Path $oldSm) { Remove-Item $oldSm -Recurse -Force }; $targets = @([Environment]::GetFolderPath('Desktop'), (Join-Path ([Environment]::GetFolderPath('Programs')) 'MLPocr')); foreach ($t in $targets) { if (-not (Test-Path $t)) { New-Item -ItemType Directory -Path $t -Force | Out-Null }; $s = $ws.CreateShortcut((Join-Path $t 'MLPocr.lnk')); $s.TargetPath = 'powershell.exe'; $s.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"' + $env:INSTALL_DIR + '\MultiPageOCR.ps1\"'; $s.WorkingDirectory = $env:INSTALL_DIR; $s.IconLocation = if (Test-Path $ico) { $ico } else { 'shell32.dll,22' }; $s.Description = 'MLPocr - Multi-Page Screen, PDF & Handwriting OCR'; $s.Save() }"

echo.
echo Installed successfully to: %INSTALL_DIR%
echo Shortcuts added to Desktop and Start Menu!
echo.
set /p RUN_NOW="Launch Multi-Page Screen OCR now? (Y/N): "
if /I "%RUN_NOW%"=="Y" start "" "%INSTALL_DIR%\Launch-MultiPageOCR.bat"
endlocal
