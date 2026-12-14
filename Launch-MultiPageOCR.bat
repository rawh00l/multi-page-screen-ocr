@echo off
setlocal
cd /d "%~dp0"
if exist "%~dp0MLPocr.exe" (
    start "" "%~dp0MLPocr.exe"
) else (
    start "" /b powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0MultiPageOCR.ps1"
)
