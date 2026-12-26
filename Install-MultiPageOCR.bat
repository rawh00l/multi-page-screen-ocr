@echo off
setlocal
set "INSTALL_DIR=%LOCALAPPDATA%\MultiPageScreenOCR"

echo Installing MLPocr (Multi-Page Screen ^& Image OCR Extractor)...
taskkill /F /IM MLPocr.exe >nul 2>&1
ping -n 2 127.0.0.1 >nul
if not exist "%INSTALL_DIR%" mkdir "%INSTALL_DIR%"

copy /Y "%~dp0MultiPageOCR.ps1" "%INSTALL_DIR%\" >nul
copy /Y "%~dp0ocr-core.ps1" "%INSTALL_DIR%\" >nul
if exist "%~dp0ocr-tools.ps1" copy /Y "%~dp0ocr-tools.ps1" "%INSTALL_DIR%\" >nul
if exist "%~dp0vision-ocr.ps1" copy /Y "%~dp0vision-ocr.ps1" "%INSTALL_DIR%\" >nul
if exist "%~dp0lib\zxing.dll" (
    if not exist "%INSTALL_DIR%\lib" mkdir "%INSTALL_DIR%\lib"
    copy /Y "%~dp0lib\zxing.dll" "%INSTALL_DIR%\lib\" >nul
)
if exist "%~dp0MLPocr.exe" copy /Y "%~dp0MLPocr.exe" "%INSTALL_DIR%\" >nul
if exist "%~dp0MLPocrLauncher.cs" copy /Y "%~dp0MLPocrLauncher.cs" "%INSTALL_DIR%\" >nul
copy /Y "%~dp0Launch-MultiPageOCR.bat" "%INSTALL_DIR%\" >nul
copy /Y "%~dp0Uninstall-MultiPageOCR.bat" "%INSTALL_DIR%\" >nul
if exist "%~dp0app-icon.ico" copy /Y "%~dp0app-icon.ico" "%INSTALL_DIR%\" >nul
if exist "%~dp0app-icon-dark.ico" copy /Y "%~dp0app-icon-dark.ico" "%INSTALL_DIR%\" >nul
if exist "%~dp0app-icon-light.ico" copy /Y "%~dp0app-icon-light.ico" "%INSTALL_DIR%\" >nul
if exist "%~dp0README.md" copy /Y "%~dp0README.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0DOWNLOADS.md" copy /Y "%~dp0DOWNLOADS.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0CHANGELOG.md" copy /Y "%~dp0CHANGELOG.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0PRIVACY.md" copy /Y "%~dp0PRIVACY.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0TERMS.md" copy /Y "%~dp0TERMS.md" "%INSTALL_DIR%\" >nul
if exist "%~dp0LICENSE" copy /Y "%~dp0LICENSE" "%INSTALL_DIR%\" >nul

if not exist "%INSTALL_DIR%\MLPocr.exe" (
    if exist "%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe" (
        if exist "%INSTALL_DIR%\MLPocrLauncher.cs" (
            for /f "usebackq delims=" %%A in (`powershell -NoProfile -Command "[System.Management.Automation.PSObject].Assembly.Location"`) do set "SMA_DLL=%%A"
            if defined SMA_DLL (
                "%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /platform:anycpu /optimize+ /win32icon:"%INSTALL_DIR%\app-icon.ico" /r:System.Windows.Forms.dll /r:"%SMA_DLL%" /out:"%INSTALL_DIR%\MLPocr.exe" "%INSTALL_DIR%\MLPocrLauncher.cs" >nul 2>&1
            )
        )
    )
)

powershell -NoProfile -ExecutionPolicy Bypass -Command "$q = [char]34; $ws = New-Object -ComObject WScript.Shell; $ico = Join-Path $env:INSTALL_DIR 'app-icon.ico'; $exe = Join-Path $env:INSTALL_DIR 'MLPocr.exe'; $uninst = Join-Path $env:INSTALL_DIR 'Uninstall-MultiPageOCR.bat'; $psMain = Join-Path $env:INSTALL_DIR 'MultiPageOCR.ps1'; $ver = '1.8.1'; if (Test-Path $psMain) { $m = [regex]::Match((Get-Content -Raw $psMain), '\$script:AppVersion\s*=\s*\x22([^\x22]+)\x22'); if ($m.Success) { $ver = $m.Groups[1].Value } }; $oldDesk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Multi-Page Screen OCR.lnk'; if (Test-Path $oldDesk) { Remove-Item $oldDesk -Force }; $oldSm = Join-Path ([Environment]::GetFolderPath('Programs')) 'Multi-Page Screen OCR'; if (Test-Path $oldSm) { Remove-Item $oldSm -Recurse -Force }; $targets = @([Environment]::GetFolderPath('Desktop'), (Join-Path ([Environment]::GetFolderPath('Programs')) 'MLPocr')); foreach ($t in $targets) { if (-not (Test-Path $t)) { New-Item -ItemType Directory -Path $t -Force | Out-Null }; $s = $ws.CreateShortcut((Join-Path $t 'MLPocr.lnk')); if (Test-Path $exe) { $s.TargetPath = $exe; $s.Arguments = '' } else { $s.TargetPath = 'powershell.exe'; $s.Arguments = ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ' + $q + $psMain + $q) }; $s.WorkingDirectory = $env:INSTALL_DIR; $s.IconLocation = if (Test-Path $ico) { $ico } elseif (Test-Path $exe) { $exe + ',0' } else { 'shell32.dll,22' }; $s.Description = 'MLPocr - Multi-Page Screen, PDF & Handwriting OCR'; $s.Save() }; $dispIcon = if (Test-Path $ico) { $ico } else { $exe }; $regPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiPageScreenOCR'; if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }; $sizeKb = [int][Math]::Max(200, [Math]::Ceiling(((Get-ChildItem $env:INSTALL_DIR -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum) / 1KB)); $props = @{ DisplayName = 'MLPocr (Multi-Page Screen & PDF OCR)'; DisplayVersion = $ver; Publisher = 'Rahul Patel (rahool.me)'; InstallLocation = $env:INSTALL_DIR; URLInfoAbout = 'https://rahool.me'; DisplayIcon = $dispIcon; UninstallString = ('cmd.exe /c ' + $q + $q + $uninst + $q + ' /quiet' + $q); QuietUninstallString = ('cmd.exe /c ' + $q + $q + $uninst + $q + ' /quiet' + $q); InstallDate = (Get-Date -Format 'yyyyMMdd') }; foreach ($k in $props.Keys) { New-ItemProperty -Path $regPath -Name $k -Value $props[$k] -PropertyType String -Force | Out-Null }; New-ItemProperty -Path $regPath -Name 'EstimatedSize' -Value $sizeKb -PropertyType DWord -Force | Out-Null; New-ItemProperty -Path $regPath -Name 'NoModify' -Value 1 -PropertyType DWord -Force | Out-Null; New-ItemProperty -Path $regPath -Name 'NoRepair' -Value 1 -PropertyType DWord -Force | Out-Null"

echo.
echo Installed successfully to: %INSTALL_DIR%
echo Registered in Windows Installed apps + Desktop and Start Menu shortcuts!
echo.
set /p RUN_NOW="Launch MLPocr now? (Y/N): "
if /I "%RUN_NOW%"=="Y" (
    if exist "%INSTALL_DIR%\MLPocr.exe" (
        start "" "%INSTALL_DIR%\MLPocr.exe"
    ) else (
        start "" "%INSTALL_DIR%\Launch-MultiPageOCR.bat"
    )
)
endlocal
