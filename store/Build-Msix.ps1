param(
    [string]$IdentityName = "RahulPatel.MLPocr",
    [string]$Publisher = "CN=00000000-0000-0000-0000-000000000000",
    [string]$PublisherDisplayName = "Rahul Patel",
    [string]$DisplayName = "MLPocr",
    [string]$Version = "1.10.1.0",
    [string]$OutputPath = ""
)

$ErrorActionPreference = "Stop"

$storeDir = $PSScriptRoot
$rootDir = Split-Path -Parent $storeDir

function Resolve-MakeAppxPath {
    $kitHit = Get-ChildItem "C:\Program Files (x86)\Windows Kits\10\bin" -Recurse -Filter "makeappx.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\x64\\makeappx\.exe$' } |
        Sort-Object FullName -Descending |
        Select-Object -First 1
    if ($kitHit) { return $kitHit.FullName }

    $cmdHit = Get-Command makeappx.exe -ErrorAction SilentlyContinue
    if ($cmdHit) { return $cmdHit.Source }

    $toolsCache = Join-Path $env:LOCALAPPDATA "MLPocr-BuildTools\sdk-tools"
    $cachedExe = Get-ChildItem $toolsCache -Recurse -Filter "makeappx.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\x64\\makeappx\.exe$' } |
        Select-Object -First 1
    if ($cachedExe) { return $cachedExe.FullName }

    Write-Host "makeappx.exe not found locally; downloading Microsoft.Windows.SDK.BuildTools from NuGet..."
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $idx = Invoke-RestMethod -Uri "https://api.nuget.org/v3-flatcontainer/microsoft.windows.sdk.buildtools/index.json" -TimeoutSec 20
    $stableVer = ($idx.versions | Where-Object { $_ -notmatch '-' } | Select-Object -Last 1)
    if (-not $stableVer) { $stableVer = $idx.versions[-1] }
    $nupkgUrl = "https://api.nuget.org/v3-flatcontainer/microsoft.windows.sdk.buildtools/$stableVer/microsoft.windows.sdk.buildtools.$stableVer.nupkg"
    $tmpPkg = Join-Path $env:TEMP "win-sdk-buildtools-$stableVer.zip"
    Invoke-WebRequest -Uri $nupkgUrl -OutFile $tmpPkg -UseBasicParsing
    if (Test-Path $toolsCache) { Remove-Item $toolsCache -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Path $toolsCache -Force | Out-Null
    Expand-Archive -Path $tmpPkg -DestinationPath $toolsCache -Force
    Remove-Item $tmpPkg -Force -ErrorAction SilentlyContinue

    $downloadedExe = Get-ChildItem $toolsCache -Recurse -Filter "makeappx.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\x64\\makeappx\.exe$' } |
        Select-Object -First 1
    if (-not $downloadedExe) { throw "Could not find makeappx.exe inside Microsoft.Windows.SDK.BuildTools ($stableVer)." }
    return $downloadedExe.FullName
}

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $distDir = Join-Path $rootDir "dist"
    New-Item -ItemType Directory -Path $distDir -Force | Out-Null
    $OutputPath = Join-Path $distDir "MLPocr-$Version-x64.msix"
} else {
    $outParent = Split-Path -Parent $OutputPath
    if (-not [string]::IsNullOrWhiteSpace($outParent) -and -not (Test-Path $outParent)) {
        New-Item -ItemType Directory -Path $outParent -Force | Out-Null
    }
}

$makeAppx = Resolve-MakeAppxPath
Write-Host "Using MakeAppx: $makeAppx"

# Ensure MLPocr.exe matches current launcher source
$exePath = Join-Path $rootDir "MLPocr.exe"
$launcherCs = Join-Path $rootDir "MLPocrLauncher.cs"
if (-not (Test-Path $exePath)) {
    $csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    $sma = [System.Management.Automation.PSObject].Assembly.Location
    & $csc /nologo /target:winexe /platform:anycpu /optimize+ /win32icon:(Join-Path $rootDir "app-icon.ico") /r:System.Windows.Forms.dll /r:"$sma" /out:"$exePath" "$launcherCs"
    if ($LASTEXITCODE -ne 0) { throw "Failed to compile MLPocr.exe" }
}

$stageDir = Join-Path $env:TEMP ("mlpocr-msix-stage-" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path (Join-Path $stageDir "lib"), (Join-Path $stageDir "Assets") -Force | Out-Null

try {
    Copy-Item (Join-Path $rootDir "MLPocr.exe") $stageDir -Force
    Copy-Item (Join-Path $rootDir "MultiPageOCR.ps1") $stageDir -Force
    Copy-Item (Join-Path $rootDir "ocr-core.ps1") $stageDir -Force
    Copy-Item (Join-Path $rootDir "ocr-tools.ps1") $stageDir -Force
    Copy-Item (Join-Path $rootDir "vision-ocr.ps1") $stageDir -Force
    Copy-Item (Join-Path $rootDir "app-icon.ico") $stageDir -Force
    if (Test-Path (Join-Path $rootDir "app-icon-dark.ico")) { Copy-Item (Join-Path $rootDir "app-icon-dark.ico") $stageDir -Force }
    if (Test-Path (Join-Path $rootDir "app-icon-light.ico")) { Copy-Item (Join-Path $rootDir "app-icon-light.ico") $stageDir -Force }
    Copy-Item (Join-Path $rootDir "LICENSE") $stageDir -Force
    Copy-Item (Join-Path $rootDir "lib\zxing.dll") (Join-Path $stageDir "lib\zxing.dll") -Force
    Copy-Item (Join-Path $storeDir "Assets\*.png") (Join-Path $stageDir "Assets") -Force

    $tpl = Get-Content -Raw (Join-Path $storeDir "AppxManifest.template.xml")
    $manifestXml = $tpl.
        Replace("__IDENTITY_NAME__", [System.Security.SecurityElement]::Escape($IdentityName)).
        Replace("__PUBLISHER_CN__", [System.Security.SecurityElement]::Escape($Publisher)).
        Replace("__PUBLISHER_DISPLAY__", [System.Security.SecurityElement]::Escape($PublisherDisplayName)).
        Replace("__DISPLAY_NAME__", [System.Security.SecurityElement]::Escape($DisplayName)).
        Replace("__VERSION__", [System.Security.SecurityElement]::Escape($Version))
    [System.IO.File]::WriteAllText((Join-Path $stageDir "AppxManifest.xml"), $manifestXml, [System.Text.UTF8Encoding]::new($false))

    if (Test-Path $OutputPath) { Remove-Item $OutputPath -Force }
    & $makeAppx pack /d "$stageDir" /p "$OutputPath" /o
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $OutputPath)) {
        throw "MakeAppx pack failed with exit code $LASTEXITCODE."
    }
    $fi = Get-Item $OutputPath
    Write-Host "MSIX built successfully: $($fi.FullName) ($([Math]::Round($fi.Length / 1KB, 1)) KB)"
} finally {
    if (Test-Path $stageDir) { Remove-Item $stageDir -Recurse -Force -ErrorAction SilentlyContinue }
}
