# Multi-Page Screen & Image OCR Extractor (Modern WPF Edition v1.1)
# DPI-safe, Auto/Light/Dark themed Windows 10/11 desktop app powered by Windows.Media.Ocr

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
. (Join-Path $PSScriptRoot "ocr-core.ps1")
if (Test-Path (Join-Path $PSScriptRoot "ocr-tools.ps1")) { . (Join-Path $PSScriptRoot "ocr-tools.ps1") }
if (Test-Path (Join-Path $PSScriptRoot "vision-ocr.ps1")) { . (Join-Path $PSScriptRoot "vision-ocr.ps1") }

[NativeInput]::SetProcessDPIAware() | Out-Null
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:OcrEngine = Get-WindowsOcrEngine
if (-not $script:OcrEngine) {
    [System.Windows.Forms.MessageBox]::Show("Windows OCR Engine could not be initialized on this system.", "Error", "OK", "Error") | Out-Null
    exit 1
}

$script:AppVersion = "1.10.8"
$script:Queue = New-Object System.Collections.Generic.List[hashtable]
$script:LastSnapshots = New-Object System.Collections.Generic.List[hashtable]
$script:CompareIdx = 0
$script:PreferCompareCache = $false
$script:MaxCompareCache = 40
$script:SelectedRegion = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$script:TargetWindowHwnd = [IntPtr]::Zero
$script:TargetWindowTitle = ""
$script:PendingUpdateRelease = $null
$script:StagedUpdate = $null
$script:UpdateDownloadInProgress = $false
$script:UpdateStatusText = "Up to date (v1.10.8)"
$script:TrayIcon = $null
$script:FloatingPillWindow = $null
$script:FloatingPillControls = @{}
$script:FloatingPillEnabled = $false
$script:SavedPillLeft = [double]::NaN
$script:SavedPillTop = [double]::NaN
$script:IsExitRequested = $false
$script:HotkeyId = 9001
$script:PillHotkeyId = 9002
$script:HotkeyRegistered = $false
$script:PillHotkeyRegistered = $false
$script:HwndSourceRef = $null
$script:HotkeyHookDelegate = $null

# Persist lightweight preferences (Theme, Appearance, OCR Engine, Multi-Key Failover, Capture Goal, Notifications, Auto-Update)
$script:ConfigDir = Join-Path $env:LOCALAPPDATA "MultiPageScreenOCR"
$script:ConfigPath = Join-Path $script:ConfigDir "settings.json"
$script:IsStorePackage = Test-IsPackagedStoreApp -ScriptRoot $PSScriptRoot
$script:CapturesRoot = if ($script:IsStorePackage) { Join-Path $script:ConfigDir "captures" } else { Join-Path $PSScriptRoot "captures" }
$script:ThemeMode = "Auto"
$script:EditorFontSize = 13.5
$script:ShowGuidedHighlights = $true
$script:AlwaysOnTop = $false
$script:SavedEngineMode = "SmartAuto"
$script:SavedCaptureGoal = "Ocr"
$script:SavedImageFormat = "png"
$script:SavedOcrLanguage = "Auto"
$script:SavedTranslateTo = "Off"
$script:GlobalHotkeyEnabled = $true
$script:SavedBoostInk = $false
$script:SavedIncludeHeaders = $false
$script:SavedMathLatex = $false
$script:SavedTableMode = $false
$script:SavedMarkdownMode = $false
$script:SavedScanQr = $true
$script:VisionProvider = "Gemini"
$script:VisionApiKey = ""
$script:VisionEndpoint = "http://localhost:11434/v1/chat/completions"
$script:VisionModel = "llama3.2-vision"
$script:UpdateNotifyEnabled = $true
$script:AutoUpdateEnabled = $true
$script:PreventSleep = $false
$script:KeepInTray = $true
$script:FloatingPillEnabled = $false
$script:WorkNotifyEnabled = $true
$script:WorkSoundEnabled = $true
$script:WorkSoundVolume = 75
$script:LastUpdateCheckUtc = ""
$script:LastNotifiedVersion = ""
$script:LastSeenVersion = ""
$script:SeenAutoCopyHint = $false
$script:RegionPickedByUser = $false
if (Test-Path $script:ConfigPath) {
    try {
        $cfg = Get-Content -Raw $script:ConfigPath | ConvertFrom-Json
        if ($cfg.theme -in @("Auto", "Light", "Dark")) { $script:ThemeMode = $cfg.theme }
        if ($null -ne $cfg.editorFontSize -and [double]$cfg.editorFontSize -ge 10 -and [double]$cfg.editorFontSize -le 22) { $script:EditorFontSize = [double]$cfg.editorFontSize }
        if ($null -ne $cfg.showGuidedHighlights) { $script:ShowGuidedHighlights = [bool]$cfg.showGuidedHighlights }
        if ($null -ne $cfg.alwaysOnTop) { $script:AlwaysOnTop = [bool]$cfg.alwaysOnTop }
        if ($cfg.visionProvider -in @("Gemini", "Custom")) { $script:VisionProvider = $cfg.visionProvider }
        if ($cfg.visionApiKeys -and @($cfg.visionApiKeys).Count -gt 0) {
            $script:VisionApiKey = ((@($cfg.visionApiKeys) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }) -join "`n")
        } elseif ($null -ne $cfg.visionKey) {
            $script:VisionApiKey = [string]$cfg.visionKey
        }
        if ($cfg.engine -eq "SmartAuto") {
            $script:SavedEngineMode = "SmartAuto"
        } elseif ($cfg.engine -eq "Vision") {
            $script:SavedEngineMode = "Vision"
        } elseif ($cfg.engine -eq "Handwriting") {
            $script:SavedEngineMode = if (-not [string]::IsNullOrWhiteSpace($script:VisionApiKey)) { "Vision" } else { "SmartAuto" }
        } elseif ($cfg.engine -eq "Standard") {
            $script:SavedEngineMode = "Standard"
        } else {
            $script:SavedEngineMode = "SmartAuto"
        }
        if ($cfg.captureGoal -in @("Ocr", "ImagesOnly")) { $script:SavedCaptureGoal = $cfg.captureGoal }
        if ($cfg.imageFormat -in @("png", "jpg")) { $script:SavedImageFormat = $cfg.imageFormat }
        if (-not [string]::IsNullOrWhiteSpace($cfg.ocrLanguage)) { $script:SavedOcrLanguage = [string]$cfg.ocrLanguage }
        if (-not [string]::IsNullOrWhiteSpace($cfg.translateTo)) { $script:SavedTranslateTo = [string]$cfg.translateTo }
        if ($null -ne $cfg.globalHotkeyEnabled) { $script:GlobalHotkeyEnabled = [bool]$cfg.globalHotkeyEnabled }
        if ($null -ne $cfg.boostInk) { $script:SavedBoostInk = [bool]$cfg.boostInk }
        if ($null -ne $cfg.includeHeaders) { $script:SavedIncludeHeaders = [bool]$cfg.includeHeaders }
        if ($null -ne $cfg.mathLatex) { $script:SavedMathLatex = [bool]$cfg.mathLatex }
        if ($null -ne $cfg.tableMode) { $script:SavedTableMode = [bool]$cfg.tableMode }
        if ($null -ne $cfg.markdownMode) { $script:SavedMarkdownMode = [bool]$cfg.markdownMode }
        if ($null -ne $cfg.scanQr) { $script:SavedScanQr = [bool]$cfg.scanQr }
        if (-not [string]::IsNullOrWhiteSpace($cfg.visionEndpoint)) { $script:VisionEndpoint = [string]$cfg.visionEndpoint }
        if (-not [string]::IsNullOrWhiteSpace($cfg.visionModel)) { $script:VisionModel = [string]$cfg.visionModel }
        if ($null -ne $cfg.updateNotify) { $script:UpdateNotifyEnabled = [bool]$cfg.updateNotify }
        if ($null -ne $cfg.autoUpdate) { $script:AutoUpdateEnabled = [bool]$cfg.autoUpdate }
        if ($null -ne $cfg.preventSleep) { $script:PreventSleep = [bool]$cfg.preventSleep }
        if ($null -ne $cfg.keepInTray) { $script:KeepInTray = [bool]$cfg.keepInTray }
        if ($null -ne $cfg.floatingPillEnabled) { $script:FloatingPillEnabled = [bool]$cfg.floatingPillEnabled }
        if ($null -ne $cfg.floatingPillLeft) {
            try { $script:SavedPillLeft = [double]$cfg.floatingPillLeft } catch {}
        }
        if ($null -ne $cfg.floatingPillTop) {
            try { $script:SavedPillTop = [double]$cfg.floatingPillTop } catch {}
        }
        if ($null -ne $cfg.workNotify) { $script:WorkNotifyEnabled = [bool]$cfg.workNotify }
        if ($null -ne $cfg.workSound) { $script:WorkSoundEnabled = [bool]$cfg.workSound }
        if ($null -ne $cfg.workSoundVolume) { $script:WorkSoundVolume = [Math]::Max(0, [Math]::Min(100, [int]$cfg.workSoundVolume)) }
        if (-not [string]::IsNullOrWhiteSpace($cfg.lastUpdateCheckUtc)) { $script:LastUpdateCheckUtc = [string]$cfg.lastUpdateCheckUtc }
        if (-not [string]::IsNullOrWhiteSpace($cfg.lastNotifiedVersion)) { $script:LastNotifiedVersion = [string]$cfg.lastNotifiedVersion }
        if (-not [string]::IsNullOrWhiteSpace($cfg.lastSeenVersion)) { $script:LastSeenVersion = [string]$cfg.lastSeenVersion }
        if ($null -ne $cfg.seenAutoCopyHint) { $script:SeenAutoCopyHint = [bool]$cfg.seenAutoCopyHint }
    } catch {}
}

$script:OcrEngine = Get-WindowsOcrEngine -LanguageTag $script:SavedOcrLanguage

function Save-AppSettings {
    try {
        if (-not (Test-Path $script:ConfigDir)) { New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null }
        $keyArr = if (Get-Command Split-VisionApiKeys -ErrorAction SilentlyContinue) { @(Split-VisionApiKeys -RawKeys $script:VisionApiKey) } else { @($script:VisionApiKey) }
        @{
            theme                = $script:ThemeMode
            editorFontSize       = $script:EditorFontSize
            showGuidedHighlights = $script:ShowGuidedHighlights
            alwaysOnTop          = $script:AlwaysOnTop
            engine               = $script:SavedEngineMode
            captureGoal          = $script:SavedCaptureGoal
            imageFormat          = $script:SavedImageFormat
            ocrLanguage          = $script:SavedOcrLanguage
            translateTo          = $script:SavedTranslateTo
            globalHotkeyEnabled  = $script:GlobalHotkeyEnabled
            boostInk             = $script:SavedBoostInk
            includeHeaders       = $script:SavedIncludeHeaders
            mathLatex            = $script:SavedMathLatex
            tableMode            = $script:SavedTableMode
            markdownMode         = $script:SavedMarkdownMode
            scanQr               = $script:SavedScanQr
            visionProvider       = $script:VisionProvider
            visionKey            = $script:VisionApiKey
            visionApiKeys        = $keyArr
            visionEndpoint       = $script:VisionEndpoint
            visionModel          = $script:VisionModel
            updateNotify         = $script:UpdateNotifyEnabled
            autoUpdate           = $script:AutoUpdateEnabled
            preventSleep         = $script:PreventSleep
            keepInTray           = $script:KeepInTray
            floatingPillEnabled  = $script:FloatingPillEnabled
            floatingPillLeft     = if ([double]::IsNaN($script:SavedPillLeft)) { $null } else { [Math]::Round($script:SavedPillLeft, 0) }
            floatingPillTop      = if ([double]::IsNaN($script:SavedPillTop))  { $null } else { [Math]::Round($script:SavedPillTop, 0) }
            workNotify           = $script:WorkNotifyEnabled
            workSound            = $script:WorkSoundEnabled
            workSoundVolume      = $script:WorkSoundVolume
            lastUpdateCheckUtc   = $script:LastUpdateCheckUtc
            lastNotifiedVersion  = $script:LastNotifiedVersion
            lastSeenVersion      = $script:LastSeenVersion
            seenAutoCopyHint     = $script:SeenAutoCopyHint
        } | ConvertTo-Json | Set-Content -Path $script:ConfigPath -Encoding UTF8
    } catch {}
}

# ==================== REGION SNIP OVERLAY ====================
function Select-ScreenRegion {
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $overlay = New-Object System.Windows.Forms.Form
    $overlay.FormBorderStyle = "None"
    $overlay.StartPosition = "Manual"
    $overlay.Bounds = $bounds
    $overlay.TopMost = $true
    $overlay.BackColor = [System.Drawing.Color]::FromArgb(14, 18, 28)
    $overlay.Opacity = 0.34
    $overlay.Cursor = [System.Windows.Forms.Cursors]::Cross
    $overlay.ShowInTaskbar = $false

    $script:dragStart = $null
    $script:dragRect = [System.Drawing.Rectangle]::Empty
    $script:picked = $null

    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = "Drag across the exact document or webpage area (ESC to cancel)"
    $hint.ForeColor = [System.Drawing.Color]::White
    $hint.BackColor = [System.Drawing.Color]::FromArgb(15, 23, 42)
    $hint.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
    $hint.AutoSize = $true
    $hint.Padding = New-Object System.Windows.Forms.Padding(12, 6, 12, 6)
    $hint.Location = New-Object System.Drawing.Point(28, 24)
    $overlay.Controls.Add($hint)

    $dimHud = New-Object System.Windows.Forms.Label
    $dimHud.Text = ""
    $dimHud.ForeColor = [System.Drawing.Color]::White
    $dimHud.BackColor = [System.Drawing.Color]::FromArgb(0, 103, 192)
    $dimHud.Font = New-Object System.Drawing.Font("Consolas", 10.5, [System.Drawing.FontStyle]::Bold)
    $dimHud.AutoSize = $true
    $dimHud.Padding = New-Object System.Windows.Forms.Padding(8, 3, 8, 3)
    $dimHud.Visible = $false
    $overlay.Controls.Add($dimHud)

    $overlay.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $overlay.Close() }
    })
    $overlay.Add_MouseDown({
        param($s, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
            $script:dragStart = $e.Location
            $script:dragRect = New-Object System.Drawing.Rectangle($e.X, $e.Y, 0, 0)
        }
    })
    $script:lastPaintTick = 0
    $overlay.Add_MouseMove({
        param($s, $e)
        if ($script:dragStart) {
            $x = [Math]::Min($script:dragStart.X, $e.X)
            $y = [Math]::Min($script:dragStart.Y, $e.Y)
            $w = [Math]::Abs($e.X - $script:dragStart.X)
            $h = [Math]::Abs($e.Y - $script:dragStart.Y)
            $script:dragRect = New-Object System.Drawing.Rectangle($x, $y, $w, $h)
            $dimHud.Text = "${w} x ${h} px  ($($bounds.X + $x), $($bounds.Y + $y))"
            $dimHud.Location = New-Object System.Drawing.Point($x, [Math]::Max(8, $y - 28))
            $dimHud.Visible = ($w -gt 20 -and $h -gt 20)
            $now = [Environment]::TickCount
            if (($now - $script:lastPaintTick) -ge 20) {
                $script:lastPaintTick = $now
                $overlay.Invalidate()
            }
        }
    })
    $overlay.Add_Paint({
        param($s, $e)
        if ($script:dragRect.Width -gt 4 -and $script:dragRect.Height -gt 4) {
            $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(56, 189, 248), 2.5)
            $fill = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(65, 14, 165, 233))
            $e.Graphics.FillRectangle($fill, $script:dragRect)
            $e.Graphics.DrawRectangle($pen, $script:dragRect)
            $pen.Dispose(); $fill.Dispose()
        }
    })
    $overlay.Add_MouseUp({
        param($s, $e)
        if ($script:dragStart) {
            $script:dragStart = $null
            if ($script:dragRect.Width -gt 20 -and $script:dragRect.Height -gt 20) {
                $script:picked = New-Object System.Drawing.Rectangle(
                    ($bounds.X + $script:dragRect.X),
                    ($bounds.Y + $script:dragRect.Y),
                    $script:dragRect.Width,
                    $script:dragRect.Height
                )
            }
            $overlay.Close()
        }
    })

    $overlay.ShowDialog() | Out-Null
    $overlay.Dispose()
    return $script:picked
}

# ==================== WPF XAML MAIN WINDOW ====================
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="MLPocr — Multi-Page &amp; Handwriting OCR"
        Width="1080" Height="760" MinWidth="660" MinHeight="480"
        WindowStartupLocation="CenterScreen" WindowStyle="None"
        Background="{DynamicResource AppBg}" Foreground="{DynamicResource TextPrimary}"
        FontFamily="Segoe UI Variable, Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
    <SolidColorBrush x:Key="AppBg" Color="#F3F5F8"/>
    <SolidColorBrush x:Key="CardBg" Color="#FFFFFF"/>
    <SolidColorBrush x:Key="SubBg" Color="#F8FAFC"/>
    <SolidColorBrush x:Key="InputBg" Color="#FFFFFF"/>
    <SolidColorBrush x:Key="BorderBrushCol" Color="#D9E1EC"/>
    <SolidColorBrush x:Key="TextPrimary" Color="#111419"/>
    <SolidColorBrush x:Key="TextHeading" Color="#0067B8"/>
    <SolidColorBrush x:Key="TextMuted" Color="#475569"/>
    <SolidColorBrush x:Key="BadgeBg" Color="#EAF3FC"/>
    <SolidColorBrush x:Key="BadgeFg" Color="#0067B8"/>
    <SolidColorBrush x:Key="SelectedBg" Color="#E6F2FC"/>
    <SolidColorBrush x:Key="SelectedBorder" Color="#2B88D8"/>
    <SolidColorBrush x:Key="SelectedFg" Color="#005A9E"/>
    <SolidColorBrush x:Key="HoverBg" Color="#EDF2F7"/>
    <SolidColorBrush x:Key="ScrollThumbBg" Color="#B6C2D2"/>

    <Style x:Key="WinCapBtn" TargetType="Button">
      <Setter Property="Width" Value="42"/>
      <Setter Property="Height" Value="36"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="wcb" Background="{TemplateBinding Background}" CornerRadius="6" Margin="1,2">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="wcb" Property="Background" Value="{DynamicResource HoverBg}"/>
                <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="WinCloseBtn" TargetType="Button" BasedOn="{StaticResource WinCapBtn}">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="wcb" Background="{TemplateBinding Background}" CornerRadius="6" Margin="1,2">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="wcb" Property="Background" Value="#E81123"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="CardStyle" TargetType="Border">
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="14"/>
      <Setter Property="Padding" Value="18,14"/>
    </Style>
    <Style x:Key="BtnBase" TargetType="Button">
      <Setter Property="Padding" Value="14,6"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="Background" Value="{DynamicResource SubBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="10" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Opacity" Value="0.88"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="bd" Property="BorderBrush" Value="#38BDF8"/>
                <Setter TargetName="bd" Property="BorderThickness" Value="2"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="bd" Property="Opacity" Value="0.38"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnSelected" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="{DynamicResource SelectedBg}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource SelectedBorder}"/>
      <Setter Property="Foreground" Value="{DynamicResource SelectedFg}"/>
    </Style>
    <Style x:Key="BtnPrimary" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#0078D4"/>
      <Setter Property="BorderBrush" Value="#2B88D8"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Style.Triggers>
        <Trigger Property="IsEnabled" Value="False">
          <Setter Property="Background" Value="{DynamicResource SubBg}"/>
          <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
          <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="BtnSuccess" TargetType="Button" BasedOn="{StaticResource BtnSelected}">
    </Style>
    <Style x:Key="BtnTeal" TargetType="Button" BasedOn="{StaticResource BtnPrimary}">
    </Style>
    <Style x:Key="BtnDark" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="{DynamicResource SubBg}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
    </Style>
    <Style x:Key="BtnDanger" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="{DynamicResource SubBg}"/>
      <Setter Property="BorderBrush" Value="#F87171"/>
      <Setter Property="Foreground" Value="#EF4444"/>
    </Style>
    <Style x:Key="BtnNav" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="{DynamicResource SubBg}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="Padding" Value="13,5"/>
      <Setter Property="FontSize" Value="12.5"/>
    </Style>
    <Style x:Key="InputBox" TargetType="TextBox">
      <Setter Property="Padding" Value="8,5"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Background" Value="{DynamicResource InputBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,3,14,3"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Background="Transparent">
              <Border x:Name="box" Width="18" Height="18" CornerRadius="5" Margin="0,0,7,0"
                      Background="{DynamicResource InputBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1.5">
                <Path x:Name="mark" Data="M3,8.5 L6.5,12 L13,4.5" Stroke="White" StrokeThickness="2.1"
                      StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"
                      Visibility="Collapsed" Width="12" Height="12" Stretch="Uniform" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <ContentPresenter VerticalAlignment="Center" RecognizesAccessKey="True"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="box" Property="BorderBrush" Value="#3B82F6"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="box" Property="Background" Value="#0078D4"/>
                <Setter TargetName="box" Property="BorderBrush" Value="#0078D4"/>
                <Setter TargetName="mark" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="Padding" Value="10,7"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="bd" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}" CornerRadius="6" Margin="3,1">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsHighlighted" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource HoverBg}"/>
              </Trigger>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource SelectedBg}"/>
                <Setter Property="Foreground" Value="{DynamicResource SelectedFg}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Background" Value="{DynamicResource InputBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="10,5"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="SnapsToDevicePixels" Value="True"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton x:Name="ToggleButton" Focusable="False" ClickMode="Press"
                            IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border x:Name="cbBorder" Background="{DynamicResource InputBg}" BorderBrush="{DynamicResource BorderBrushCol}"
                            BorderThickness="1" CornerRadius="8">
                      <Grid>
                        <Grid.ColumnDefinitions>
                          <ColumnDefinition Width="*"/>
                          <ColumnDefinition Width="26"/>
                        </Grid.ColumnDefinitions>
                        <Path Grid.Column="1" Data="M0,0 L4,4 L8,0" Stroke="{DynamicResource TextMuted}" StrokeThickness="1.6"
                              StrokeStartLineCap="Round" StrokeEndLineCap="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                      </Grid>
                    </Border>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsMouseOver" Value="True">
                        <Setter TargetName="cbBorder" Property="BorderBrush" Value="#3B82F6"/>
                      </Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter x:Name="ContentSite" IsHitTestVisible="False"
                                Content="{TemplateBinding SelectionBoxItem}"
                                ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                ContentTemplateSelector="{TemplateBinding ItemTemplateSelector}"
                                Margin="10,5,28,5" VerticalAlignment="Center" HorizontalAlignment="Left"/>
              <Popup x:Name="Popup" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
                <Border x:Name="DropDownBorder" MinWidth="{TemplateBinding ActualWidth}" MaxHeight="{TemplateBinding MaxDropDownHeight}"
                        Margin="0,3,0,0" Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource BorderBrushCol}"
                        BorderThickness="1" CornerRadius="8" Padding="2,4">
                  <ScrollViewer SnapsToDevicePixels="True" VerticalScrollBarVisibility="Auto">
                    <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Contained"/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Width" Value="9"/>
      <Setter Property="MinWidth" Value="9"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent" Margin="1">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.Thumb>
                  <Thumb>
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb">
                        <Border Background="{DynamicResource ScrollThumbBg}" CornerRadius="4" Opacity="0.72"/>
                      </ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="MinWidth" Value="0"/>
          <Setter Property="Height" Value="9"/>
          <Setter Property="MinHeight" Value="9"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Grid Background="Transparent" Margin="1">
                  <Track x:Name="PART_Track" IsDirectionReversed="False">
                    <Track.Thumb>
                      <Thumb>
                        <Thumb.Template>
                          <ControlTemplate TargetType="Thumb">
                            <Border Background="{DynamicResource ScrollThumbBg}" CornerRadius="4" Opacity="0.72"/>
                          </ControlTemplate>
                        </Thumb.Template>
                      </Thumb>
                    </Track.Thumb>
                  </Track>
                </Grid>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
  </Window.Resources>

  <Border x:Name="RootChromeBorder" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" Background="{DynamicResource AppBg}">
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Option B: Seamless Unified Frameless Titlebar (44px, whisper-soft fading hairline bottom) -->
    <StackPanel x:Name="UnifiedHeaderBar" Grid.Row="0" Background="Transparent">
      <Grid Height="44" Margin="14,0,6,0">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
          <Image x:Name="ImgHeaderBrand" Width="22" Height="22" Margin="0,0,9,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
          <TextBlock Text="MLPocr" Foreground="{DynamicResource TextPrimary}" FontSize="14.5" FontWeight="Bold" VerticalAlignment="Center"/>
          <Ellipse Width="6" Height="6" Fill="#10B981" Margin="10,1,6,0" VerticalAlignment="Center"/>
          <TextBlock Text="Offline OCR Studio" Foreground="{DynamicResource TextMuted}" FontSize="12" VerticalAlignment="Center"/>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnHeaderUpdate" Content="Checking..." Style="{StaticResource BtnBase}" Visibility="Collapsed" Padding="10,4" FontSize="11.5" Margin="0,0,6,0" WindowChrome.IsHitTestVisibleInChrome="True"/>
          <Button x:Name="BtnHeaderPill" Style="{StaticResource BtnBase}" Padding="11,4" FontSize="12" Margin="0,0,6,0" WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Float an always-on-top mini capture pill over any app (Ctrl+Shift+F)">
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
              <Path Data="M2,4 A2,2 0 0,1 4,2 L12,2 A2,2 0 0,1 14,4 L14,10 A2,2 0 0,1 12,12 L4,12 A2,2 0 0,1 2,10 Z M5,6 L11,6 M8,4 L8,8"
                    Stroke="{DynamicResource TextPrimary}" StrokeThickness="1.35" Width="12" Height="12" Stretch="Uniform" Margin="0,0,5,0" VerticalAlignment="Center"/>
              <TextBlock x:Name="TxtHeaderPillLabel" Text="Float Pill" VerticalAlignment="Center"/>
            </StackPanel>
          </Button>
          <Button x:Name="BtnWhatsNew" Content="Release Notes" Visibility="Collapsed" Style="{StaticResource BtnBase}"/>
          <Button x:Name="BtnSettings" Style="{StaticResource BtnBase}" Padding="11,4" FontSize="12" Margin="0,0,8,0" WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Settings &amp; Release Notes (Ctrl+,)">
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
              <Path Data="M8,5.2 A2.8,2.8 0 1,1 7.99,5.2 Z M8,1 L8,2.8 M8,13.2 L8,15 M1,8 L2.8,8 M13.2,8 L15,8 M3,3 L4.3,4.3 M11.7,11.7 L13,13 M13,3 L11.7,4.3 M4.3,11.7 L3,13"
                    Stroke="{DynamicResource TextPrimary}" StrokeThickness="1.35" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                    Width="13" Height="13" Stretch="Uniform" Margin="0,0,5,0" VerticalAlignment="Center"/>
              <TextBlock Text="Settings" VerticalAlignment="Center"/>
            </StackPanel>
          </Button>
          <Border Width="1" Height="18" Background="{DynamicResource BorderBrushCol}" Opacity="0.65" Margin="0,0,4,0" VerticalAlignment="Center"/>
          <Button x:Name="BtnWinMin" Style="{StaticResource WinCapBtn}" WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Minimize">
            <Path Data="M0,0 L10,0" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.2" VerticalAlignment="Center" HorizontalAlignment="Center"/>
          </Button>
          <Button x:Name="BtnWinMax" Style="{StaticResource WinCapBtn}" WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Maximize / Restore">
            <Path x:Name="PathWinMaxIcon" Data="M0.5,0.5 L9.5,0.5 L9.5,9.5 L0.5,9.5 Z" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.2" VerticalAlignment="Center" HorizontalAlignment="Center"/>
          </Button>
          <Button x:Name="BtnWinClose" Style="{StaticResource WinCloseBtn}" WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Close">
            <Path Data="M0,0 L9.5,9.5 M9.5,0 L0,9.5" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.25" VerticalAlignment="Center" HorizontalAlignment="Center"/>
          </Button>
        </StackPanel>
      </Grid>
      <!-- Whisper-soft fading hairline instead of harsh flat border -->
      <Rectangle Height="1" Margin="20,0">
        <Rectangle.Fill>
          <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
            <GradientStop Color="#0094A3B8" Offset="0.0"/>
            <GradientStop Color="#3A94A3B8" Offset="0.18"/>
            <GradientStop Color="#3A94A3B8" Offset="0.82"/>
            <GradientStop Color="#0094A3B8" Offset="1.0"/>
          </LinearGradientBrush>
        </Rectangle.Fill>
      </Rectangle>
    </StackPanel>

    <!-- New Update Notification Banner -->
    <Border x:Name="PanelUpdateBanner" Grid.Row="1" Visibility="Collapsed" Background="{DynamicResource BadgeBg}" BorderBrush="#0067C0" BorderThickness="0,0,0,1" Padding="20,8">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <TextBlock x:Name="LblUpdateBanner" Text="New MLPocr update available!" VerticalAlignment="Center" Foreground="{DynamicResource BadgeFg}" FontWeight="SemiBold" FontSize="12.5"/>
        <Button x:Name="BtnUpdateBannerNow" Grid.Column="1" Content="Update Now" Style="{StaticResource BtnPrimary}" Padding="12,4" FontSize="12" Margin="0,0,8,0"/>
        <Button x:Name="BtnUpdateBannerDismiss" Grid.Column="2" Content="Dismiss" Style="{StaticResource BtnBase}" Padding="10,4" FontSize="12"/>
      </Grid>
    </Border>

    <!-- Calm Result-First Scrollable Workspace -->
    <ScrollViewer x:Name="MainWorkspaceScroll" Grid.Row="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel Margin="0,6,0,8">
        <!-- Card 1: Capture Pages (Primary Action Zone + Reserved Queue Strip + Collapsible Auto-Capture) -->
        <Border Style="{StaticResource CardStyle}" Padding="18,14" Margin="18,8,18,8">
      <StackPanel>
        <DockPanel Margin="0,0,0,10">
          <Border DockPanel.Dock="Right" Background="{DynamicResource BadgeBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="11,4" VerticalAlignment="Center">
            <TextBlock x:Name="LblQueue" Text="Queued: 0" FontWeight="SemiBold" Foreground="{DynamicResource BadgeFg}" FontSize="12"/>
          </Border>
          <TextBlock Text="1. Capture pages"
                     FontWeight="SemiBold" FontSize="14" Foreground="{DynamicResource TextHeading}" VerticalAlignment="Center"/>
        </DockPanel>

        <WrapPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,8">
          <Button x:Name="BtnPasteAdd" Visibility="Collapsed" Style="{StaticResource BtnBase}" Margin="0" ToolTip="Paste screenshot from clipboard (Ctrl+V)">
            <StackPanel Orientation="Horizontal"><Path Data="M5,3 L11,3 L11,5 L5,5 Z M3,4 L5,4 M11,4 L13,4 L13,14 L3,14 Z" Stroke="{DynamicResource TextPrimary}" StrokeThickness="1.4" Width="13" Height="13" Stretch="Uniform" Margin="0,0,6,0"/><TextBlock Text="Paste (Ctrl+V)"/></StackPanel>
          </Button>
          <Button x:Name="BtnLoadFiles" Visibility="Collapsed" Style="{StaticResource BtnBase}" Margin="0" ToolTip="Import PNG, JPG, or WebP images">
            <StackPanel Orientation="Horizontal"><Path Data="M2,3 L14,3 L14,13 L2,13 Z M2,10 L6,6 L10,10 L12,8 L14,10" Stroke="{DynamicResource TextPrimary}" StrokeThickness="1.4" Width="13" Height="13" Stretch="Uniform" Margin="0,0,6,0"/><TextBlock Text="Images"/></StackPanel>
          </Button>
          <Button x:Name="BtnLoadPdf" Visibility="Collapsed" Style="{StaticResource BtnBase}" Margin="0" ToolTip="Load a multi-page PDF locally on this PC">
            <StackPanel Orientation="Horizontal"><Path Data="M3,2 L10,2 L13,5 L13,14 L3,14 Z M10,2 L10,5 L13,5 M5,9 L11,9 M5,11.5 L9,11.5" Stroke="{DynamicResource TextPrimary}" StrokeThickness="1.4" Width="13" Height="13" Stretch="Uniform" Margin="0,0,6,0"/><TextBlock Text="PDF"/></StackPanel>
          </Button>
          <Button x:Name="BtnSnapAdd" Style="{StaticResource BtnBase}" Margin="0,3,8,3" ToolTip="Snap a screen region in 3 seconds">
            <StackPanel Orientation="Horizontal"><Path Data="M2,5 L2,2 L5,2 M11,2 L14,2 L14,5 M14,11 L14,14 L11,14 M5,14 L2,14 L2,11" Stroke="{DynamicResource TextPrimary}" StrokeThickness="1.4" Width="13" Height="13" Stretch="Uniform" Margin="0,0,6,0"/><TextBlock Text="Snap Area"/></StackPanel>
          </Button>
          <Button x:Name="BtnFloatingPill" Content="Float Pill" Visibility="Collapsed" Style="{StaticResource BtnBase}" Margin="0"/>

          <Button x:Name="BtnSaveImagesNow" Content="Save Images" Style="{StaticResource BtnBase}" Margin="0,3,6,3" ToolTip="Save all queued captures directly as JPG or PNG without running OCR"/>
          <Button x:Name="BtnClearQueue" Content="Clear" Style="{StaticResource BtnBase}" Margin="0,3,0,3" ToolTip="Clear queued pages"/>
        </WrapPanel>

        <WrapPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,8">
          <StackPanel Orientation="Horizontal" Margin="0,3,8,3" VerticalAlignment="Center">
            <TextBlock Text="Engine:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,6,0" FontSize="12"/>
            <ComboBox x:Name="CmbOcrEngine" Width="230" SelectedIndex="0" FontSize="12.5" Padding="8,4" ToolTip="Smart Auto runs fast offline OCR first and only uses AI Vision for handwriting or math">
              <ComboBoxItem Content="Smart Auto (Offline first)"/>
              <ComboBoxItem Content="Offline (on this PC)"/>
              <ComboBoxItem Content="AI Vision (handwriting &amp; math)"/>
            </ComboBox>
          </StackPanel>
          <Button x:Name="BtnSetupVision" Content="AI Keys" Style="{StaticResource BtnBase}" Padding="12,5" FontSize="12" Margin="0,3,12,3" ToolTip="Configure optional Gemini API keys (multi-key failover) or local Ollama"/>
          <WrapPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="0,3,0,3">
            <TextBlock Text="Output:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,6,0" FontSize="12"/>
            <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="2">
              <WrapPanel Orientation="Horizontal">
                <Button x:Name="BtnFmtNormal" Content="Normal Text" Style="{StaticResource BtnSelected}" Padding="11,4" FontSize="12" Margin="1"/>
                <Button x:Name="BtnFmtMarkdown" Content="Markdown" Style="{StaticResource BtnBase}" BorderThickness="0" Padding="11,4" FontSize="12" Margin="1"/>
                <Button x:Name="BtnFmtTable" Content="Table (CSV)" Style="{StaticResource BtnBase}" BorderThickness="0" Padding="11,4" FontSize="12" Margin="1"/>
                <Button x:Name="BtnFmtLatex" Content="LaTeX Math" Style="{StaticResource BtnBase}" BorderThickness="0" Padding="11,4" FontSize="12" Margin="1"/>
              </WrapPanel>
            </Border>
            <Button x:Name="BtnToggleAdvOpts" Content="More Options" Style="{StaticResource BtnBase}" Padding="12,5" FontSize="12" Margin="8,2,0,2"/>
          </WrapPanel>
        </WrapPanel>

        <!-- Language Switcher + Translate + Quick Hotkey Hint -->
        <WrapPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,6">
          <StackPanel Orientation="Horizontal" Margin="0,3,12,3" VerticalAlignment="Center">
            <TextBlock Text="Language:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,6,0" FontSize="12"/>
            <ComboBox x:Name="CmbOcrLang" Width="195" FontSize="12" Padding="8,4" ToolTip="OCR recognition language / script (Windows Offline + AI Vision)"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" Margin="0,3,12,3" VerticalAlignment="Center">
            <TextBlock Text="Translate:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,6,0" FontSize="12"/>
            <ComboBox x:Name="CmbTranslateTo" Width="160" SelectedIndex="0" FontSize="12" Padding="8,4" ToolTip="Translate extracted text (triggers AI Vision cleanly when enabled)">
              <ComboBoxItem Content="Off (Original Script)" Tag="Off"/>
              <ComboBoxItem Content="English" Tag="English"/>
              <ComboBoxItem Content="Hindi" Tag="Hindi"/>
              <ComboBoxItem Content="Tamil" Tag="Tamil"/>
              <ComboBoxItem Content="Bengali" Tag="Bengali"/>
              <ComboBoxItem Content="Spanish" Tag="Spanish"/>
              <ComboBoxItem Content="French" Tag="French"/>
              <ComboBoxItem Content="German" Tag="German"/>
              <ComboBoxItem Content="Japanese" Tag="Japanese"/>
              <ComboBoxItem Content="Arabic" Tag="Arabic"/>
            </ComboBox>
          </StackPanel>
          <TextBlock Text="Quick-Snap: Ctrl+Shift+O  •  Pill: Ctrl+Shift+F" VerticalAlignment="Center" Foreground="{DynamicResource TextMuted}" FontSize="11.5" Margin="0,3,0,3"/>
        </WrapPanel>

        <!-- Unified Click / Drag-Drop / Paste Zone + Side-by-Side More Options -->
        <Grid Margin="0,4,0,4">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <Border x:Name="PanelQueuePreview" Grid.Column="0" Height="148" AllowDrop="True" Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1.5" CornerRadius="12" Padding="14,9" ToolTip="Click to browse images or PDF, drag &amp; drop files, or press Ctrl+V to paste">
            <Grid>
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
              </Grid.ColumnDefinitions>
              <Grid Grid.Column="0" Margin="0,0,12,0">
                <StackPanel x:Name="PanelQueueEmpty" VerticalAlignment="Center" HorizontalAlignment="Center" Cursor="Hand" Background="Transparent">
                  <Path Data="M12,3 L12,13 M8,7 L12,3 L16,7 M4,14 L4,18 C4,19.1 4.9,20 6,20 L18,20 C19.1,20 20,19.1 20,18 L20,14"
                        Stroke="{DynamicResource TextHeading}" StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"
                        Width="26" Height="26" Stretch="Uniform" HorizontalAlignment="Center" Margin="0,0,0,6"/>
                  <TextBlock Text="Click or drop Images / PDF  •  Paste (Ctrl+V)" Foreground="{DynamicResource TextPrimary}" FontSize="13" FontWeight="SemiBold" HorizontalAlignment="Center" TextWrapping="Wrap" TextAlignment="Center"/>
                  <TextBlock Text="PNG, JPG, WebP, BMP, TIFF &amp; PDF (up to 50 pages)" Foreground="{DynamicResource TextMuted}" FontSize="11.5" HorizontalAlignment="Center" Margin="0,3,0,0"/>
                </StackPanel>
                <StackPanel x:Name="PanelQueueItems" Visibility="Collapsed">
                  <DockPanel Margin="0,0,0,6">
                    <TextBlock DockPanel.Dock="Right" Text="+ Add more" Foreground="{DynamicResource TextHeading}" FontSize="11.5" FontWeight="SemiBold" Cursor="Hand" x:Name="LblAddMoreLink" VerticalAlignment="Center" Margin="8,0,0,0"/>
                    <TextBlock x:Name="LblSelectedBanner" Text="Selected 0 item(s)" Foreground="#10B981" FontWeight="SemiBold" FontSize="12" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                  </DockPanel>
                  <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
                    <StackPanel x:Name="PnlThumbnails" Orientation="Horizontal"/>
                  </ScrollViewer>
                </StackPanel>
              </Grid>
              <StackPanel Grid.Column="1" VerticalAlignment="Center" HorizontalAlignment="Right">
                <Button x:Name="BtnRunQueue" Content="Extract Text →" Style="{StaticResource BtnPrimary}" Padding="20,11" FontSize="13.5" MinWidth="156" IsEnabled="False" ToolTipService.ShowOnDisabled="True" ToolTip="Add an image, PDF, or screenshot first (Ctrl+Enter)"/>
                <TextBlock Text="Ctrl + Enter" Foreground="{DynamicResource TextMuted}" FontSize="11" HorizontalAlignment="Center" Margin="0,6,0,0" Opacity="0.82"/>
              </StackPanel>
            </Grid>
          </Border>

          <!-- Side-by-Side More Options Panel (opens right beside Drop Zone with zero vertical shift) -->
          <Border x:Name="PanelAdvOptions" Grid.Column="1" Visibility="Collapsed" Width="388" Height="148" Margin="10,0,0,0" Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource SelectedBorder}" BorderThickness="1.5" CornerRadius="12" Padding="12,9">
            <StackPanel VerticalAlignment="Center">
              <UniformGrid Columns="2" Margin="0,0,0,8">
                <CheckBox x:Name="ChkBoostInk" Content="Boost faded ink" IsChecked="False" FontSize="11.5" Margin="0,2,6,2"/>
                <CheckBox x:Name="ChkIncludeHeaders" Content="Page labels" IsChecked="False" FontSize="11.5" Margin="0,2,0,2"/>
                <CheckBox x:Name="ChkStripWatermarks" Content="Strip headers (3+)" IsChecked="True" FontSize="11.5" Margin="0,2,6,2"/>
                <CheckBox x:Name="ChkIncludeFigures" Content="Diagram crops" IsChecked="False" FontSize="11.5" Margin="0,2,0,2" ToolTip="Only when checked: auto-crops non-text diagrams/figures/circuits into Rich View &amp; Save PDF"/>
                <CheckBox x:Name="ChkScanQr" Content="Scan QR / Barcodes" IsChecked="True" FontSize="11.5" Margin="0,2,6,2"/>
                <CheckBox x:Name="ChkSavePngs" Content="Auto-save captures" IsChecked="False" FontSize="11.5" Margin="0,2,0,2"/>
                <CheckBox x:Name="ChkAutoResetQueue" Content="Auto-reset queue" IsChecked="True" FontSize="11.5" Margin="0,2,6,2"/>
                <CheckBox x:Name="ChkAppendMode" Content="Append output" IsChecked="False" FontSize="11.5" Margin="0,2,0,2"/>
              </UniformGrid>
              <StackPanel Orientation="Horizontal" Margin="0,2,0,0">
                <Button x:Name="BtnSaveQueuePng" Content="Save PNGs" Style="{StaticResource BtnBase}" Padding="9,3" FontSize="11.5" Margin="0,0,6,0" ToolTip="Save queued screenshots as PNG files"/>
                <Button x:Name="BtnSaveQueueJpg" Content="Save JPGs" Style="{StaticResource BtnBase}" Padding="9,3" FontSize="11.5" Margin="0,0,6,0" ToolTip="Save queued screenshots as JPG files"/>
                <Button x:Name="BtnSaveQueuePdf" Content="Searchable PDF" Style="{StaticResource BtnSelected}" Padding="9,3" FontSize="11.5" Margin="0,0,6,0" ToolTip="Export queued images into a multi-page Ctrl+F Searchable PDF"/>
                <Button x:Name="BtnOpenCaptures" Content="captures/" Style="{StaticResource BtnBase}" Padding="9,3" FontSize="11.5"/>
              </StackPanel>
            </StackPanel>
          </Border>
        </Grid>

        <!-- Collapsible Multi-Page Auto-Capture (Progressive Disclosure — collapsed by default) -->
        <Expander x:Name="ExpAutoCapture" IsExpanded="False" Margin="0,6,0,0" Foreground="{DynamicResource TextHeading}" FontWeight="SemiBold" FontSize="12.5">
          <Expander.Header>
            <TextBlock Text="Auto-Capture scrolling slides &amp; PDFs (advanced)" Foreground="{DynamicResource TextHeading}" FontWeight="SemiBold" FontSize="12.5"/>
          </Expander.Header>
          <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="12,10" Margin="0,6,0,0">
            <StackPanel>
              <Grid Margin="0,0,0,8">
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="Auto"/>
                  <ColumnDefinition Width="Auto"/>
                  <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Button x:Name="BtnRegion" Grid.Column="0" Content="Select Screen Area" Style="{StaticResource BtnBase}" Margin="0,0,8,0"/>
                <Button x:Name="BtnPickWindow" Grid.Column="1" Content="Snap Window" Style="{StaticResource BtnBase}" Margin="0,0,10,0" ToolTip="Auto-detect &amp; snap cleanly to an open Browser or PDF viewer viewport (prevents cut pages)"/>
                <Border Grid.Column="2" Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="8" Padding="10,5" VerticalAlignment="Center">
                  <TextBlock x:Name="LblRegion" Text="Area: Full Primary Screen" Foreground="{DynamicResource TextMuted}" FontSize="12" TextTrimming="CharacterEllipsis"/>
                </Border>
              </Grid>

              <WrapPanel Orientation="Horizontal" Margin="0,0,0,6">
                <CheckBox x:Name="ChkDuplicateStop" Content="Auto-stop on last page (no change)" IsChecked="True" FontSize="12"/>
                <CheckBox x:Name="ChkAutoDetectEnd" Content="Capture until end (max 50)" IsChecked="False" FontSize="12"/>
              </WrapPanel>

              <WrapPanel Orientation="Horizontal" VerticalAlignment="Center">
                <StackPanel Orientation="Horizontal" Margin="0,3,10,3" VerticalAlignment="Center">
                  <TextBlock Text="Pages:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,6,0" FontSize="12"/>
                  <TextBox x:Name="TxtPages" Width="52" Text="5" Style="{StaticResource InputBox}"/>
                </StackPanel>

                <StackPanel Orientation="Horizontal" Margin="0,3,10,3" VerticalAlignment="Center">
                  <TextBlock Text="Scroll key:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,6,0" FontSize="12"/>
                  <ComboBox x:Name="CmbAction" Width="155" SelectedIndex="0" FontSize="12">
                    <ComboBoxItem Content="Page Down"/>
                    <ComboBoxItem Content="Right Arrow"/>
                    <ComboBoxItem Content="Down Arrow"/>
                    <ComboBoxItem Content="Spacebar"/>
                    <ComboBoxItem Content="Mouse Wheel"/>
                  </ComboBox>
                </StackPanel>

                <StackPanel Orientation="Horizontal" Margin="0,3,10,3" VerticalAlignment="Center">
                  <TextBlock Text="Wait (ms):" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,6,0" FontSize="12"/>
                  <TextBox x:Name="TxtDelay" Width="62" Text="1200" Style="{StaticResource InputBox}"/>
                </StackPanel>

                <StackPanel Orientation="Horizontal" Margin="0,3,10,3" VerticalAlignment="Center">
                  <TextBlock Text="Mode:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,6,0" FontSize="12"/>
                  <ComboBox x:Name="CmbCaptureGoal" Width="168" SelectedIndex="0" FontSize="12" ToolTip="Choose whether captured pages auto-extract text or save directly as JPG/PNG without OCR">
                    <ComboBoxItem Content="Extract Text (OCR)"/>
                    <ComboBoxItem Content="Images Only"/>
                  </ComboBox>
                </StackPanel>

                <StackPanel Orientation="Horizontal" Margin="0,3,10,3" VerticalAlignment="Center">
                  <ComboBox x:Name="CmbImageFormat" Width="76" SelectedIndex="0" FontSize="12" ToolTip="Image format used when saving captures">
                    <ComboBoxItem Content="PNG"/>
                    <ComboBoxItem Content="JPG"/>
                  </ComboBox>
                </StackPanel>

                <Button x:Name="BtnAutoCapture" Content="Start Auto-Capture (3s)" Style="{StaticResource BtnSelected}" Padding="14,6" Margin="0,3,0,3"/>
              </WrapPanel>
            </StackPanel>
          </Border>
        </Expander>

        <!-- Options moved side-by-side beside Drop Zone -->
      </StackPanel>
    </Border>

    <!-- Card 2: Result (Big Editor with Empty State & Crisp Compare Photo) -->
    <Border Style="{StaticResource CardStyle}" Margin="18,0,18,10" Padding="18,12" MinHeight="210">
      <Grid>
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>
        <DockPanel Grid.Row="0" Margin="0,0,0,8" MinHeight="30">
          <TextBlock x:Name="LblStats" DockPanel.Dock="Right" Text="0 chars • 0 lines" VerticalAlignment="Center" Foreground="{DynamicResource TextMuted}" FontSize="12" Margin="10,0,0,0"/>
          <WrapPanel Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock Text="2. Result" FontWeight="SemiBold" FontSize="14" Foreground="{DynamicResource TextHeading}" VerticalAlignment="Center" Margin="0,2,10,2"/>
            <Border x:Name="BadgeLiveStream" Visibility="Collapsed" Background="#0F766E" CornerRadius="8" Padding="9,2" Margin="0,2,8,2" VerticalAlignment="Center">
              <TextBlock x:Name="LblStreamBadge" Text="LIVE STREAMING" Foreground="White" FontWeight="Bold" FontSize="11"/>
            </Border>
            <Border Background="{DynamicResource BadgeBg}" CornerRadius="8" Padding="10,3" Margin="0,2,8,2" VerticalAlignment="Center">
              <TextBlock x:Name="LblNextStep" Text="Step 1/3: Paste Ctrl+V, drop Images/PDF, or Snap Area" Foreground="{DynamicResource BadgeFg}" FontWeight="SemiBold" FontSize="11.5" TextTrimming="CharacterEllipsis"/>
            </Border>
            <Button x:Name="BtnToggleCompare" Content="Compare Photo" Style="{StaticResource BtnBase}" Padding="10,3" FontSize="11.5" Margin="0,2,6,2" Visibility="Collapsed"/>
            <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="2" Margin="0,2,6,2">
              <StackPanel Orientation="Horizontal">
                <Button x:Name="BtnEditorPlain" Content="Text" Style="{StaticResource BtnSelected}" Padding="10,2" FontSize="11.5" Margin="1"/>
                <Button x:Name="BtnEditorRich" Content="Rich View (Images)" Style="{StaticResource BtnBase}" BorderThickness="0" Padding="10,2" FontSize="11.5" Margin="1" ToolTip="Preview &amp; inspect inline cropped diagrams right where they appeared in the document"/>
              </StackPanel>
            </Border>
            <Button x:Name="BtnInsertImage" Content="+ Image" Style="{StaticResource BtnBase}" Padding="10,3" FontSize="11.5" Margin="0,2,0,2" ToolTip="Manually insert an image/diagram inline at the end of the editor (exports straight into Save Text PDF)"/>
          </WrapPanel>
        </DockPanel>
        <Grid Grid.Row="1">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <Border x:Name="PanelComparePhoto" Grid.Column="0" Width="320" MaxWidth="400" MaxHeight="315" Visibility="Collapsed" Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="10" Margin="0,0,12,0">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <DockPanel Grid.Row="0" Margin="0,0,0,6">
                <TextBlock x:Name="LblComparePhoto" Text="Photo (1/1)" FontSize="11.5" FontWeight="SemiBold" Foreground="{DynamicResource TextPrimary}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                  <Button x:Name="BtnComparePrev" Content="&lt;" Style="{StaticResource BtnBase}" Padding="8,2" FontSize="12" Margin="0,0,4,0"/>
                  <Button x:Name="BtnCompareNext" Content="&gt;" Style="{StaticResource BtnBase}" Padding="8,2" FontSize="12"/>
                </StackPanel>
              </DockPanel>
              <Image x:Name="ImgComparePreview" Grid.Row="1" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality"/>
              <DockPanel Grid.Row="2" Margin="0,6,0,0">
                <Button x:Name="BtnCompareLoadText" DockPanel.Dock="Right" Content="Show Page Text" Style="{StaticResource BtnSelected}" Padding="8,2" FontSize="11" ToolTip="Display this cached snapshot's exact OCR output"/>
                <TextBlock x:Name="LblCompareMeta" Text="Session cache ready" FontSize="11" Foreground="{DynamicResource TextMuted}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="0,0,6,0"/>
              </DockPanel>
            </Grid>
          </Border>
          <Grid Grid.Column="1">
            <TextBox x:Name="TxtOut" MinHeight="170" MaxHeight="520" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                     HorizontalScrollBarVisibility="Auto" FontFamily="Consolas, Cascadia Mono, Segoe UI" FontSize="13.5" Padding="12"
                     Background="{DynamicResource InputBg}" Foreground="{DynamicResource TextPrimary}"
                     CaretBrush="{DynamicResource TextPrimary}"
                     BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1"/>
            <RichTextBox x:Name="RtbRichOut" Visibility="Collapsed" IsReadOnly="True" MinHeight="170" MaxHeight="520"
                         VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" FontFamily="Segoe UI" FontSize="13.5" Padding="12"
                         Background="{DynamicResource InputBg}" Foreground="{DynamicResource TextPrimary}"
                         BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1"/>
            <StackPanel x:Name="PanelEditorEmpty" IsHitTestVisible="False" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="20">
              <Path Data="M4,2 L12,2 L16,6 L16,18 L4,18 Z M12,2 L12,6 L16,6 M7,10 L13,10 M7,13 L11,13"
                    Stroke="{DynamicResource TextMuted}" StrokeThickness="1.4" Width="32" Height="32" Stretch="Uniform" Opacity="0.5" HorizontalAlignment="Center" Margin="0,0,0,10"/>
              <TextBlock Text="Extracted text will appear here" Foreground="{DynamicResource TextMuted}" FontSize="14" FontWeight="SemiBold" HorizontalAlignment="Center"/>
              <TextBlock Text="Add an image or PDF above, press Ctrl+V, or use Ctrl+Shift+O anywhere" Foreground="{DynamicResource TextMuted}" FontSize="12" HorizontalAlignment="Center" Margin="0,4,0,0" Opacity="0.82"/>
            </StackPanel>
          </Grid>
        </Grid>
      </Grid>
    </Border>
      </StackPanel>
    </ScrollViewer>

    <!-- Bottom Status, Animated Progress & Always-Visible Export Actions -->
    <Border Grid.Row="3" Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="0,1,0,0">
      <StackPanel>
        <ProgressBar x:Name="PbOcrProgress" Height="3.5" Minimum="0" Maximum="100" Value="0"
                     Foreground="#0067C0" Background="Transparent" BorderThickness="0" Visibility="Collapsed"/>
        <StackPanel Margin="20,10">
          <TextBlock x:Name="LblStatus" Text="Ready. Drop an image/PDF, paste (Ctrl+V), or press Ctrl+Shift+O to quick-snap."
                     VerticalAlignment="Center" Foreground="{DynamicResource TextMuted}" FontSize="12" TextTrimming="CharacterEllipsis"/>
          <WrapPanel x:Name="PanelOutputActions" Orientation="Horizontal" Visibility="Visible" Margin="0,8,0,0">
            <Button x:Name="BtnCopyAll" Content="Copy All" Style="{StaticResource BtnBase}" Margin="0,2,8,2" IsEnabled="False"/>
            <Button x:Name="BtnSaveTextPdf" Content="Save PDF" Style="{StaticResource BtnBase}" Margin="0,2,8,2" IsEnabled="False" ToolTip="Compile and save your edited text directly as a formatted multi-page A4 PDF"/>
            <Button x:Name="BtnCopyExcel" Content="Copy Excel" Style="{StaticResource BtnBase}" Margin="0,2,8,2" IsEnabled="False" ToolTip="Copy extracted tables as spreadsheet columns (TSV) for Excel or Sheets"/>
            <Button x:Name="BtnSaveCsv" Content="Save .csv" Style="{StaticResource BtnBase}" Margin="0,2,8,2" IsEnabled="False"/>
            <Button x:Name="BtnSaveMd" Content="Save .md" Style="{StaticResource BtnBase}" Margin="0,2,8,2" IsEnabled="False" ToolTip="Save clean Markdown note (.md) for Notion or Obsidian"/>
            <Button x:Name="BtnSaveTxt" Content="Save .txt" Style="{StaticResource BtnBase}" Margin="0,2,8,2" IsEnabled="False"/>
            <Button x:Name="BtnCleanText" Content="Clean" Style="{StaticResource BtnBase}" Margin="0,2,8,2" IsEnabled="False"/>
            <Button x:Name="BtnClearText" Content="Clear" Style="{StaticResource BtnDanger}" Margin="0,2,0,2" IsEnabled="False"/>
          </WrapPanel>
        </StackPanel>
      </StackPanel>
    </Border>

    <!-- In-Window Settings Sub-Page Overlay -->
    <Grid x:Name="PanelSettingsOverlay" Grid.Row="0" Grid.RowSpan="4" Visibility="Collapsed" Background="#C4000000">
      <Border x:Name="SettingsBackdrop" Background="Transparent"/>
      <Viewbox Stretch="Uniform" StretchDirection="DownOnly" Margin="20" VerticalAlignment="Center" HorizontalAlignment="Center">
      <Border Width="780" Height="525"
              Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="14">
        <Grid>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <Border Grid.Row="0" Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="0,0,0,1" CornerRadius="14,14,0,0" Padding="18,11">
            <Grid>
              <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                <Button x:Name="BtnSetBack" Content="← Back" Style="{StaticResource BtnBase}" Padding="10,4" FontSize="12" Margin="0,0,12,0"/>
                <StackPanel VerticalAlignment="Center">
                  <TextBlock Text="Settings" Foreground="{DynamicResource TextPrimary}" FontSize="15" FontWeight="Bold"/>
                  <TextBlock Text="General, Appearance, Application, Shortcuts &amp; Notifications" Foreground="{DynamicResource TextMuted}" FontSize="11.5"/>
                </StackPanel>
              </StackPanel>
              <Button x:Name="BtnSetCloseX" Content="✕" Style="{StaticResource BtnBase}" HorizontalAlignment="Right" Padding="10,4" FontSize="12"/>
            </Grid>
          </Border>
          <Grid Grid.Row="1">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="185"/>
              <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <Border Grid.Column="0" Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="0,0,1,0" Padding="10,12">
              <StackPanel>
                <Button x:Name="TabGeneral" Content="1. General" HorizontalContentAlignment="Left" Padding="12,9" Margin="0,0,0,6" Style="{StaticResource BtnBase}"/>
                <Button x:Name="TabAppearance" Content="2. Appearance" HorizontalContentAlignment="Left" Padding="12,9" Margin="0,0,0,6" Style="{StaticResource BtnBase}"/>
                <Button x:Name="TabApplication" Content="3. Application" HorizontalContentAlignment="Left" Padding="12,9" Margin="0,0,0,6" Style="{StaticResource BtnBase}"/>
                <Button x:Name="TabShortcuts" Content="4. Shortcuts" HorizontalContentAlignment="Left" Padding="12,9" Margin="0,0,0,6" Style="{StaticResource BtnBase}"/>
                <Button x:Name="TabNotifications" Content="5. Notifications" HorizontalContentAlignment="Left" Padding="12,9" Margin="0,0,0,6" Style="{StaticResource BtnBase}"/>
              </StackPanel>
            </Border>
            <ScrollViewer Grid.Column="1" VerticalScrollBarVisibility="Auto" Padding="18,14">
              <Grid>
                <!-- TAB 1: GENERAL -->
                <StackPanel x:Name="PanelGeneral" Visibility="Visible">
                  <TextBlock Text="General Settings" Foreground="{DynamicResource TextHeading}" FontSize="15.5" FontWeight="Bold" Margin="0,0,0,10"/>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11" Margin="0,0,0,10">
                    <StackPanel>
                      <TextBlock Text="OCR Engine &amp; Format Defaults" FontWeight="Bold" FontSize="13" Margin="0,0,0,10"/>
                      <Grid Margin="0,0,0,9">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="165"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                        <TextBlock Text="Default OCR Engine:" VerticalAlignment="Center" FontSize="12.5"/>
                        <ComboBox x:Name="CmbSetEngine" Grid.Column="1" Padding="8,5">
                          <ComboBoxItem Content="Smart Auto (Offline first)"/>
                          <ComboBoxItem Content="Offline (on this PC)"/>
                          <ComboBoxItem Content="AI Vision (handwriting &amp; math)"/>
                        </ComboBox>
                      </Grid>
                      <Grid Margin="0,0,0,10">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="165"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                        <TextBlock Text="Default Output Format:" VerticalAlignment="Center" FontSize="12.5"/>
                        <ComboBox x:Name="CmbSetFormat" Grid.Column="1" Padding="8,5">
                          <ComboBoxItem Content="Normal Text"/>
                          <ComboBoxItem Content="Markdown (.md)"/>
                          <ComboBoxItem Content="Table (Excel/CSV)"/>
                          <ComboBoxItem Content="LaTeX Math"/>
                        </ComboBox>
                      </Grid>
                      <Button x:Name="BtnSetVisionCfg" Content="Configure AI Vision API Key / Ollama..." Style="{StaticResource BtnBase}" HorizontalAlignment="Left" Padding="12,5"/>
                    </StackPanel>
                  </Border>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11" Margin="0,0,0,10">
                    <StackPanel>
                      <TextBlock Text="Capture &amp; Output Toggles" FontWeight="Bold" FontSize="13" Margin="0,0,0,8"/>
                      <CheckBox x:Name="ChkSetBoostInk" Content="Boost faded ink before OCR" Margin="0,0,0,6"/>
                      <CheckBox x:Name="ChkSetHeaders" Content="Include page headers / filenames in output" Margin="0,0,0,6"/>
                      <CheckBox x:Name="ChkSetStripWm" Content="Auto-strip repeated page headers &amp; watermarks (3+ pages)" Margin="0,0,0,6"/>
                      <CheckBox x:Name="ChkSetSavePngs" Content="Auto-save session PNGs inside captures/ folder" Margin="0,0,0,6"/>
                      <CheckBox x:Name="ChkSetAutoReset" Content="Auto-reset queue after OCR completes" Margin="0,0,0,6"/>
                      <CheckBox x:Name="ChkSetAppend" Content="Append new extracted text instead of replacing"/>
                    </StackPanel>
                  </Border>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11">
                    <StackPanel>
                      <TextBlock Text="Guides, Support &amp; Policies" FontWeight="Bold" FontSize="13" Margin="0,0,0,8"/>
                      <WrapPanel>
                        <Button x:Name="BtnSetGuide" Content="How to Use (Guide) [F1]" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,8,6"/>
                        <Button x:Name="BtnSetWhatsNew" Content="What's New" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,8,6"/>
                        <Button x:Name="BtnSetHelp" Content="Help &amp; Support" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,8,6"/>
                        <Button x:Name="BtnSetPrivacy" Content="Privacy &amp; Terms" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,0,6"/>
                      </WrapPanel>
                    </StackPanel>
                  </Border>
                </StackPanel>

                <!-- TAB 2: APPEARANCE -->
                <StackPanel x:Name="PanelAppearance" Visibility="Collapsed">
                  <TextBlock Text="Appearance &amp; Display" Foreground="{DynamicResource TextHeading}" FontSize="15.5" FontWeight="Bold" Margin="0,0,0,10"/>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11" Margin="0,0,0,10">
                    <StackPanel>
                      <TextBlock Text="Color Theme" FontWeight="Bold" FontSize="13" Margin="0,0,0,8"/>
                      <Grid Margin="0,0,0,10">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="165"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                        <TextBlock Text="Theme Mode:" VerticalAlignment="Center" FontSize="12.5"/>
                        <ComboBox x:Name="CmbSetTheme" Grid.Column="1" Padding="8,5">
                          <ComboBoxItem Content="Auto (Sync Windows)"/>
                          <ComboBoxItem Content="Light"/>
                          <ComboBoxItem Content="Dark"/>
                        </ComboBox>
                      </Grid>
                      <StackPanel Orientation="Horizontal">
                        <Button x:Name="BtnSetThemeAuto" Content="Auto (Windows)" Style="{StaticResource BtnBase}" Padding="12,5" Margin="0,0,8,0"/>
                        <Button x:Name="BtnSetThemeLight" Content="Light Theme" Style="{StaticResource BtnBase}" Padding="12,5" Margin="0,0,8,0"/>
                        <Button x:Name="BtnSetThemeDark" Content="Dark Obsidian" Style="{StaticResource BtnBase}" Padding="12,5"/>
                      </StackPanel>
                    </StackPanel>
                  </Border>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11" Margin="0,0,0,10">
                    <StackPanel>
                      <TextBlock Text="Output Text &amp; Layout" FontWeight="Bold" FontSize="13" Margin="0,0,0,8"/>
                      <Grid Margin="0,0,0,10">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="165"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                        <TextBlock Text="Output Font Size:" VerticalAlignment="Center" FontSize="12.5"/>
                        <ComboBox x:Name="CmbSetFontSize" Grid.Column="1" Padding="8,5">
                          <ComboBoxItem Content="Compact (12 pt)"/>
                          <ComboBoxItem Content="Standard (13.5 pt)"/>
                          <ComboBoxItem Content="Comfortable (15 pt)"/>
                          <ComboBoxItem Content="Large (17 pt)"/>
                        </ComboBox>
                      </Grid>
                      <CheckBox x:Name="ChkSetGuided" Content="Show Next-Step Guided Highlights &amp; glowing action cues" Margin="0,0,0,6"/>
                      <CheckBox x:Name="ChkSetTopmost" Content="Keep MLPocr window Always on Top of other apps"/>
                    </StackPanel>
                  </Border>
                </StackPanel>

                <!-- TAB 3: APPLICATION -->
                <StackPanel x:Name="PanelApplication" Visibility="Collapsed">
                  <TextBlock Text="Application &amp; Advanced" Foreground="{DynamicResource TextHeading}" FontSize="15.5" FontWeight="Bold" Margin="0,0,0,10"/>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11" Margin="0,0,0,10">
                    <StackPanel>
                      <TextBlock Text="About MLPocr Desktop" FontWeight="Bold" FontSize="13" Margin="0,0,0,6"/>
                      <TextBlock x:Name="LblSetAppVersion" Text="MLPocr Desktop v1.10.8 • MIT Open Source • rahool.me" Foreground="{DynamicResource TextMuted}" FontSize="12.5" Margin="0,0,0,8"/>
                      <WrapPanel>
                        <Button x:Name="BtnSetAbout" Content="About &amp; Feature Summary" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,8,4"/>
                        <Button x:Name="BtnSetReleases" Content="Download &amp; Release History (GitHub)" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,8,4"/>
                        <Button x:Name="BtnSetRateStore" Content="Rate MLPocr on Microsoft Store" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,0,4" ToolTip="Enjoying MLPocr? Leave an honest review on the Microsoft Store"/>
                      </WrapPanel>
                    </StackPanel>
                  </Border>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11" Margin="0,0,0,10">
                    <StackPanel>
                      <TextBlock Text="Power &amp; Menu Bar / Tray Behavior" FontWeight="Bold" FontSize="13" Margin="0,0,0,8"/>
                      <CheckBox x:Name="ChkSetPreventSleep" Content="Keep PC awake while MLPocr is active (prevent sleep during captures &amp; OCR)" Margin="0,0,0,7"/>
                      <CheckBox x:Name="ChkSetKeepTray" Content="Keep MLPocr in System Tray / Menu Bar when window is closed" Margin="0,0,0,7"/>
                      <CheckBox x:Name="ChkSetGlobalHotkey" Content="Enable Global Quick-Snap Hotkey (Ctrl+Shift+O) from anywhere on Windows" Margin="0,0,0,7"/>
                      <CheckBox x:Name="ChkSetAppNotify" Content="Show OS push notification when updates are ready"/>
                    </StackPanel>
                  </Border>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11">
                    <StackPanel>
                      <TextBlock Text="Advanced — Background Auto-Update" FontWeight="Bold" FontSize="13" Margin="0,0,0,8"/>
                      <CheckBox x:Name="ChkSetAutoUpdate" Content="Automatically download updates in background on startup (shows progress in header)" Margin="0,0,0,6"/>
                      <TextBlock Text="When enabled, MLPocr quietly downloads newer releases in the background, shows progress &amp; 'Install' in the header bar, and deletes old update files from your PC automatically." TextWrapping="Wrap" Foreground="{DynamicResource TextMuted}" FontSize="11.5" Margin="0,0,0,8"/>
                      <TextBlock x:Name="LblSetUpdStatus" Text="Status: Up to date" FontWeight="SemiBold" FontSize="12.5" Margin="0,0,0,8"/>
                      <WrapPanel>
                        <Button x:Name="BtnSetCheckUpd" Content="Check for Updates Now" Style="{StaticResource BtnPrimary}" Padding="11,5" Margin="0,0,8,4"/>
                        <Button x:Name="BtnSetInstallNow" Content="Install Staged Update" Style="{StaticResource BtnPrimary}" Padding="11,5" Margin="0,0,8,4" Visibility="Collapsed"/>
                        <Button x:Name="BtnSetCleanUpd" Content="Remove Old Cached Updates" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,0,4"/>
                      </WrapPanel>
                    </StackPanel>
                  </Border>
                </StackPanel>

                <!-- TAB 4: SHORTCUTS -->
                <StackPanel x:Name="PanelShortcuts" Visibility="Collapsed">
                  <TextBlock Text="Quick Shortcuts &amp; Direct Actions" Foreground="{DynamicResource TextHeading}" FontSize="15.5" FontWeight="Bold" Margin="0,0,0,4"/>
                  <TextBlock Text="Run any OCR workflow directly from here or press its keyboard shortcut anywhere in MLPocr." TextWrapping="Wrap" Foreground="{DynamicResource TextMuted}" FontSize="12" Margin="0,0,0,10"/>
                  <StackPanel x:Name="PanelShortcutRows" Margin="0,0,0,10"/>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11">
                    <StackPanel>
                      <TextBlock Text="Desktop &amp; Folder Shortcuts" FontWeight="Bold" FontSize="13" Margin="0,0,0,8"/>
                      <WrapPanel>
                        <Button x:Name="BtnSetCreateLinks" Content="Create / Repair Desktop &amp; Start Menu Shortcuts" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,8,6"/>
                        <Button x:Name="BtnSetOpenCaptures" Content="Open Captures Folder" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,8,6"/>
                        <Button x:Name="BtnSetOpenConfig" Content="Open App Data Folder" Style="{StaticResource BtnBase}" Padding="11,5" Margin="0,0,0,6"/>
                      </WrapPanel>
                    </StackPanel>
                  </Border>
                </StackPanel>

                <!-- TAB 5: NOTIFICATIONS -->
                <StackPanel x:Name="PanelNotifications" Visibility="Collapsed">
                  <TextBlock Text="Notifications &amp; Sound Alerts" Foreground="{DynamicResource TextHeading}" FontSize="15.5" FontWeight="Bold" Margin="0,0,0,10"/>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11" Margin="0,0,0,10">
                    <StackPanel>
                      <TextBlock Text="Work Completion &amp; Update Alerts" FontWeight="Bold" FontSize="13" Margin="0,0,0,8"/>
                      <CheckBox x:Name="ChkSetWorkNotify" Content="Notify me when OCR extraction or Auto-Capture finishes" Margin="0,0,0,7"/>
                      <CheckBox x:Name="ChkSetUpdateNotify2" Content="Notify me when a new MLPocr update is downloaded or available"/>
                    </StackPanel>
                  </Border>
                  <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,11">
                    <StackPanel>
                      <TextBlock Text="Completion Sound &amp; Volume" FontWeight="Bold" FontSize="13" Margin="0,0,0,8"/>
                      <CheckBox x:Name="ChkSetWorkSound" Content="Play chime sound when work finishes" Margin="0,0,0,10"/>
                      <Grid Margin="0,0,0,10">
                        <Grid.ColumnDefinitions>
                          <ColumnDefinition Width="130"/>
                          <ColumnDefinition Width="*"/>
                          <ColumnDefinition Width="52"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock Text="Alert Volume:" VerticalAlignment="Center" FontSize="12.5"/>
                        <Slider x:Name="SldSetVolume" Grid.Column="1" Minimum="0" Maximum="100" TickFrequency="5" IsSnapToTickEnabled="True" VerticalAlignment="Center" Margin="8,0"/>
                        <TextBlock x:Name="LblSetVolumePct" Grid.Column="2" Text="75%" VerticalAlignment="Center" HorizontalAlignment="Right" FontWeight="Bold" FontSize="12.5"/>
                      </Grid>
                      <Button x:Name="BtnSetTestSound" Content="🔊 Test Sound &amp; Notification" Style="{StaticResource BtnPrimary}" HorizontalAlignment="Left" Padding="13,6"/>
                    </StackPanel>
                  </Border>
                </StackPanel>
              </Grid>
            </ScrollViewer>
          </Grid>
          <Border Grid.Row="2" Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="0,1,0,0" CornerRadius="0,0,14,14" Padding="18,10">
            <Grid>
              <TextBlock Text="Changes save automatically." Foreground="{DynamicResource TextMuted}" VerticalAlignment="Center" FontSize="11.5"/>
              <Button x:Name="BtnSetDone" Content="Done" Style="{StaticResource BtnPrimary}" HorizontalAlignment="Right" Padding="18,5"/>
            </Grid>
          </Border>
        </Grid>
      </Border>
      </Viewbox>
    </Grid>

    <!-- In-Window Animated Installing Update View (Keeps Taskbar Icon Alive & Zero Blackout) -->
    <Grid x:Name="PanelInstallingOverlay" Grid.Row="0" Grid.RowSpan="4" Visibility="Collapsed" Background="#E603060C">
      <Border Width="510" VerticalAlignment="Center" HorizontalAlignment="Center"
              Background="{DynamicResource CardBg}" BorderBrush="#0078D4" BorderThickness="1.5" CornerRadius="16" Padding="26,22">
        <StackPanel>
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,14">
            <Grid Width="44" Height="44" Margin="0,0,14,0">
              <Ellipse x:Name="ElInstallPulse" Width="44" Height="44" Fill="#0078D4" Opacity="0.28"/>
              <Border Width="34" Height="34" CornerRadius="10" Background="#0078D4" VerticalAlignment="Center" HorizontalAlignment="Center">
                <TextBlock Text="↻" Foreground="White" FontSize="20" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,-2,0,0"/>
              </Border>
            </Grid>
            <StackPanel VerticalAlignment="Center">
              <TextBlock x:Name="LblInstallTitle" Text="Installing MLPocr Update..." Foreground="{DynamicResource TextPrimary}" FontSize="16.5" FontWeight="Bold"/>
              <TextBlock x:Name="LblInstallSub" Text="Keeping app active on your Taskbar — workspace reloads automatically." Foreground="{DynamicResource TextMuted}" FontSize="12"/>
            </StackPanel>
          </StackPanel>

          <ProgressBar x:Name="PbInstallAnim" Height="8" Minimum="0" Maximum="100" Value="10"
                       Foreground="#0078D4" Background="{DynamicResource SubBg}" BorderThickness="0" Margin="0,0,0,14"/>

          <Border Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="10" Padding="14,12" Margin="0,0,0,12">
            <StackPanel>
              <TextBlock x:Name="LblInstStep1" Text="⏳ 1. Verifying &amp; preparing update package" FontSize="12.5" FontWeight="SemiBold" Foreground="{DynamicResource TextPrimary}" Margin="0,0,0,6"/>
              <TextBlock x:Name="LblInstStep2" Text="○ 2. Installing updated MLPocr modules" FontSize="12.5" Foreground="{DynamicResource TextMuted}" Margin="0,0,0,6"/>
              <TextBlock x:Name="LblInstStep3" Text="○ 3. Refreshing shortcuts &amp; cleaning old updates" FontSize="12.5" Foreground="{DynamicResource TextMuted}" Margin="0,0,0,6"/>
              <TextBlock x:Name="LblInstStep4" Text="○ 4. Opening updated MLPocr" FontSize="12.5" Foreground="{DynamicResource TextMuted}"/>
            </StackPanel>
          </Border>

          <TextBlock x:Name="LblInstallDetail" Text="Preparing update..." Foreground="#60B5FF" FontSize="12" FontWeight="SemiBold"/>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
  </Border>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
try {
    # Unified frameless Windows 11 WindowChrome (single 44px seamless bar — no stacked solid Win32 titlebar)
    $chrome = New-Object System.Windows.Shell.WindowChrome
    $chrome.CaptionHeight = 44
    $chrome.CornerRadius = New-Object System.Windows.CornerRadius(10)
    $chrome.GlassFrameThickness = New-Object System.Windows.Thickness(0)
    $chrome.ResizeBorderThickness = New-Object System.Windows.Thickness(6)
    $chrome.UseAeroCaptionButtons = $false
    [System.Windows.Shell.WindowChrome]::SetWindowChrome($window, $chrome)
} catch {}
$BtnWinMin = $window.FindName("BtnWinMin")
$BtnWinMax = $window.FindName("BtnWinMax")
$BtnWinClose = $window.FindName("BtnWinClose")
$PathWinMaxIcon = $window.FindName("PathWinMaxIcon")
$RootChromeBorder = $window.FindName("RootChromeBorder")
if ($BtnWinMin)   { $BtnWinMin.Add_Click({ $window.WindowState = [System.Windows.WindowState]::Minimized }) }
if ($BtnWinMax)   { $BtnWinMax.Add_Click({ $window.WindowState = if ($window.WindowState -eq [System.Windows.WindowState]::Maximized) { [System.Windows.WindowState]::Normal } else { [System.Windows.WindowState]::Maximized } }) }
if ($BtnWinClose) { $BtnWinClose.Add_Click({ $window.Close() }) }
$window.Add_StateChanged({
    $isMax = ($window.WindowState -eq [System.Windows.WindowState]::Maximized)
    if ($RootChromeBorder) {
        $RootChromeBorder.BorderThickness = if ($isMax) { New-Object System.Windows.Thickness(0) } else { New-Object System.Windows.Thickness(1) }
        $RootChromeBorder.Padding = if ($isMax) { New-Object System.Windows.Thickness(6) } else { New-Object System.Windows.Thickness(0) }
    }
    if ($PathWinMaxIcon) {
        $geom = if ($isMax) { "M2,0.5 L9.5,0.5 L9.5,8 M0.5,2.5 L8,2.5 L8,9.5 L0.5,9.5 Z" } else { "M0.5,0.5 L9.5,0.5 L9.5,9.5 L0.5,9.5 Z" }
        $PathWinMaxIcon.Data = [System.Windows.Media.Geometry]::Parse($geom)
    }
})
try {
    $waInit = [System.Windows.SystemParameters]::WorkArea
    if ($waInit.Width -gt 400 -and $waInit.Height -gt 400) {
        $window.MaxWidth = $waInit.Width
        $window.MaxHeight = $waInit.Height
        $window.Width = [Math]::Min(1080, [Math]::Max(660, $waInit.Width - 36))
        $window.Height = [Math]::Min(760, [Math]::Max(480, $waInit.Height - 28))
    }
} catch {}
$script:WindowBigIcon = $null
$script:WindowSmallIcon = $null
$script:CurrentWindowIconDark = $null

function Get-ThemedAppIconPath {
    param([bool]$IsDark = $true)
    $preferred = Join-Path $PSScriptRoot ($(if ($IsDark) { "app-icon-dark.ico" } else { "app-icon-light.ico" }))
    if (Test-Path $preferred) { return $preferred }
    $fallback = Join-Path $PSScriptRoot "app-icon.ico"
    if (Test-Path $fallback) { return $fallback }
    return $null
}

function Sync-WindowThemeIcon {
    param([bool]$IsDark = $true)
    if ($null -ne $script:CurrentWindowIconDark -and $script:CurrentWindowIconDark -eq $IsDark -and $script:WindowBigIcon -and $script:WindowSmallIcon) {
        return
    }
    $icoPath = Get-ThemedAppIconPath -IsDark $IsDark
    if (-not $icoPath) { return }
    try {
        [byte[]]$icoBytes = [System.IO.File]::ReadAllBytes($icoPath)
        $icoMs = New-Object System.IO.MemoryStream(, $icoBytes)
        try {
            $icoDecoder = [System.Windows.Media.Imaging.BitmapDecoder]::Create(
                $icoMs,
                [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat,
                [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            )
            $bestFrame = $icoDecoder.Frames | Sort-Object PixelWidth -Descending | Where-Object { $_.PixelWidth -le 64 } | Select-Object -First 1
            if (-not $bestFrame) { $bestFrame = $icoDecoder.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1 }
            if ($bestFrame) {
                if ($bestFrame.CanFreeze -and -not $bestFrame.IsFrozen) { $bestFrame.Freeze() }
                $window.Icon = $bestFrame
            }
            $headerFrame = $icoDecoder.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1
            if ($headerFrame) {
                if ($headerFrame.CanFreeze -and -not $headerFrame.IsFrozen) { $headerFrame.Freeze() }
                $hdrImg = $window.FindName("ImgHeaderBrand")
                if ($hdrImg) { $hdrImg.Source = $headerFrame }
            }
        } finally {
            $icoMs.Dispose()
        }
    } catch {}
    try {
        $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
        if ($hwnd -ne [IntPtr]::Zero) {
            $newBig = New-MemoryDrawingIcon -Path $icoPath -Width 48 -Height 48
            $newSmall = New-MemoryDrawingIcon -Path $icoPath -Width 16 -Height 16
            $oldBig = $script:WindowBigIcon
            $oldSmall = $script:WindowSmallIcon
            if ($newBig) {
                [void][NativeInput]::SendMessage($hwnd, [NativeInput]::WM_SETICON, [IntPtr]1, $newBig.Handle)
                $script:WindowBigIcon = $newBig
            }
            if ($newSmall) {
                [void][NativeInput]::SendMessage($hwnd, [NativeInput]::WM_SETICON, [IntPtr]0, $newSmall.Handle)
                $script:WindowSmallIcon = $newSmall
            }
            if ($oldBig -and $oldBig -ne $script:WindowBigIcon) { try { $oldBig.Dispose() } catch {} }
            if ($oldSmall -and $oldSmall -ne $script:WindowSmallIcon) { try { $oldSmall.Dispose() } catch {} }
            $script:CurrentWindowIconDark = $IsDark
        }
    } catch {}
    if ($script:TrayIcon) {
        try {
            $newTrayIco = New-MemoryDrawingIcon -Path $icoPath
            if ($newTrayIco) {
                $oldTrayIco = $script:TrayIcon.Icon
                $script:TrayIcon.Icon = $newTrayIco
                if ($oldTrayIco -and $oldTrayIco -ne $newTrayIco) { try { $oldTrayIco.Dispose() } catch {} }
            }
        } catch {}
    }
}

$script:InitialIsDark = $true
try { $script:InitialIsDark = Resolve-IsDarkTheme -Mode $script:ThemeMode } catch {}
Sync-WindowThemeIcon -IsDark $script:InitialIsDark

$window.Add_SourceInitialized({
    $isDarkNow = Resolve-IsDarkTheme -Mode $script:ThemeMode
    $script:CurrentWindowIconDark = $null
    Sync-WindowThemeIcon -IsDark $isDarkNow
})

$window.Add_SourceInitialized({
    Sync-GlobalQuickSnapHotkey
})

# Bind named elements
$BtnHeaderUpdate  = $window.FindName("BtnHeaderUpdate")
$BtnHeaderPill    = $window.FindName("BtnHeaderPill")
$BtnWhatsNew      = $window.FindName("BtnWhatsNew")
$BtnSettings      = $window.FindName("BtnSettings")
$LblNextStep      = $window.FindName("LblNextStep")
$PanelUpdateBanner     = $window.FindName("PanelUpdateBanner")
$LblUpdateBanner       = $window.FindName("LblUpdateBanner")
$BtnUpdateBannerNow    = $window.FindName("BtnUpdateBannerNow")
$BtnUpdateBannerDismiss= $window.FindName("BtnUpdateBannerDismiss")
$BtnRegion        = $window.FindName("BtnRegion")
$BtnPickWindow    = $window.FindName("BtnPickWindow")
$TxtHeaderPillLabel = $window.FindName("TxtHeaderPillLabel")
$CmbCaptureGoal   = $window.FindName("CmbCaptureGoal")
$CmbImageFormat   = $window.FindName("CmbImageFormat")
$BtnSaveImagesNow = $window.FindName("BtnSaveImagesNow")
$BtnSaveQueueJpg  = $window.FindName("BtnSaveQueueJpg")
$BtnSaveTextPdf   = $window.FindName("BtnSaveTextPdf")
$BadgeLiveStream  = $window.FindName("BadgeLiveStream")
$LblStreamBadge   = $window.FindName("LblStreamBadge")
$LblRegion        = $window.FindName("LblRegion")
$ChkDuplicateStop = $window.FindName("ChkDuplicateStop")
$ChkAutoDetectEnd = $window.FindName("ChkAutoDetectEnd")
$TxtPages         = $window.FindName("TxtPages")
$CmbAction        = $window.FindName("CmbAction")
$TxtDelay         = $window.FindName("TxtDelay")
$BtnAutoCapture   = $window.FindName("BtnAutoCapture")
$BtnSnapAdd       = $window.FindName("BtnSnapAdd")
$BtnFloatingPill  = $window.FindName("BtnFloatingPill")
$BtnPasteAdd      = $window.FindName("BtnPasteAdd")
$BtnLoadFiles     = $window.FindName("BtnLoadFiles")
$BtnLoadPdf       = $window.FindName("BtnLoadPdf")
$CmbOcrEngine     = $window.FindName("CmbOcrEngine")
$BtnSetupVision   = $window.FindName("BtnSetupVision")
$CmbOcrLang       = $window.FindName("CmbOcrLang")
$CmbTranslateTo   = $window.FindName("CmbTranslateTo")
$BtnFmtNormal     = $window.FindName("BtnFmtNormal")
$BtnFmtMarkdown   = $window.FindName("BtnFmtMarkdown")
$BtnFmtTable      = $window.FindName("BtnFmtTable")
$BtnFmtLatex      = $window.FindName("BtnFmtLatex")
$BtnToggleAdvOpts = $window.FindName("BtnToggleAdvOpts")
$PanelAdvOptions  = $window.FindName("PanelAdvOptions")
$ChkBoostInk      = $window.FindName("ChkBoostInk")
$ChkIncludeHeaders = $window.FindName("ChkIncludeHeaders")
$ImgHeaderBrand   = $window.FindName("ImgHeaderBrand")
$LblAddMoreLink     = $window.FindName("LblAddMoreLink")
$LblCompareMeta     = $window.FindName("LblCompareMeta")
$BtnCompareLoadText = $window.FindName("BtnCompareLoadText")
$PanelQueueEmpty    = $window.FindName("PanelQueueEmpty")
$PanelQueueItems  = $window.FindName("PanelQueueItems")
$PanelEditorEmpty = $window.FindName("PanelEditorEmpty")
$PanelQueuePreview = $window.FindName("PanelQueuePreview")
$LblSelectedBanner = $window.FindName("LblSelectedBanner")
$PnlThumbnails     = $window.FindName("PnlThumbnails")
$LblQueue         = $window.FindName("LblQueue")
$BtnRunQueue      = $window.FindName("BtnRunQueue")
$BtnClearQueue    = $window.FindName("BtnClearQueue")
$ChkStripWatermarks = $window.FindName("ChkStripWatermarks")
$ChkIncludeFigures = $window.FindName("ChkIncludeFigures")
$ChkScanQr        = $window.FindName("ChkScanQr")
$ChkSavePngs      = $window.FindName("ChkSavePngs")
$ChkAutoResetQueue = $window.FindName("ChkAutoResetQueue")
$ChkAppendMode    = $window.FindName("ChkAppendMode")
$BtnSaveQueuePng  = $window.FindName("BtnSaveQueuePng")
$BtnSaveQueuePdf  = $window.FindName("BtnSaveQueuePdf")
$BtnOpenCaptures  = $window.FindName("BtnOpenCaptures")
$LblStats         = $window.FindName("LblStats")
$BtnToggleCompare = $window.FindName("BtnToggleCompare")
$PanelComparePhoto = $window.FindName("PanelComparePhoto")
$LblComparePhoto  = $window.FindName("LblComparePhoto")
$BtnComparePrev   = $window.FindName("BtnComparePrev")
$BtnCompareNext   = $window.FindName("BtnCompareNext")
$ImgComparePreview = $window.FindName("ImgComparePreview")
$TxtOut           = $window.FindName("TxtOut")
$RtbRichOut       = $window.FindName("RtbRichOut")
$BtnEditorPlain   = $window.FindName("BtnEditorPlain")
$BtnEditorRich    = $window.FindName("BtnEditorRich")
$BtnInsertImage   = $window.FindName("BtnInsertImage")
$PbOcrProgress    = $window.FindName("PbOcrProgress")
$LblStatus        = $window.FindName("LblStatus")
$PanelOutputActions = $window.FindName("PanelOutputActions")
$BtnCleanText     = $window.FindName("BtnCleanText")
$BtnClearText     = $window.FindName("BtnClearText")
$BtnCopyAll       = $window.FindName("BtnCopyAll")
$BtnCopyExcel     = $window.FindName("BtnCopyExcel")
$BtnSaveCsv       = $window.FindName("BtnSaveCsv")
$BtnSaveMd        = $window.FindName("BtnSaveMd")
$BtnSaveTxt       = $window.FindName("BtnSaveTxt")
$PanelInstallingOverlay = $window.FindName("PanelInstallingOverlay")
$ElInstallPulse   = $window.FindName("ElInstallPulse")
$LblInstallTitle  = $window.FindName("LblInstallTitle")
$LblInstallSub    = $window.FindName("LblInstallSub")
$PbInstallAnim    = $window.FindName("PbInstallAnim")
$LblInstStep1     = $window.FindName("LblInstStep1")
$LblInstStep2     = $window.FindName("LblInstStep2")
$LblInstStep3     = $window.FindName("LblInstStep3")
$LblInstStep4     = $window.FindName("LblInstStep4")
$LblInstallDetail = $window.FindName("LblInstallDetail")

# Populate OCR Language selector (installed Windows WinRT packs + AI Vision script hints)
if ($CmbOcrLang) {
    $addedTags = @{}
    $addLangOpt = {
        param([string]$Tag, [string]$Label)
        if ($addedTags.ContainsKey($Tag)) { return }
        $addedTags[$Tag] = $true
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = $Label
        $ci.Tag = $Tag
        [void]$CmbOcrLang.Items.Add($ci)
    }
    & $addLangOpt "Auto" "Auto (System / Multi-script)"
    foreach ($wl in (Get-AvailableWindowsOcrLanguages)) {
        & $addLangOpt $wl.Tag "$($wl.DisplayName) [$($wl.Tag)]"
    }
    foreach ($hint in @(
        @("Hindi", "Hindi / Devanagari (AI)"),
        @("Tamil", "Tamil (AI)"),
        @("Bengali", "Bengali (AI)"),
        @("Telugu", "Telugu (AI)"),
        @("Marathi", "Marathi (AI)"),
        @("Arabic", "Arabic (AI)"),
        @("Japanese", "Japanese (AI)"),
        @("Chinese", "Chinese (AI)")
    )) {
        & $addLangOpt $hint[0] $hint[1]
    }
    $selLangIdx = 0
    for ($li = 0; $li -lt $CmbOcrLang.Items.Count; $li++) {
        if ([string]$CmbOcrLang.Items[$li].Tag -eq $script:SavedOcrLanguage) { $selLangIdx = $li; break }
    }
    $CmbOcrLang.SelectedIndex = $selLangIdx
}
if ($CmbTranslateTo) {
    $selTrIdx = 0
    for ($ti = 0; $ti -lt $CmbTranslateTo.Items.Count; $ti++) {
        if ([string]$CmbTranslateTo.Items[$ti].Tag -eq $script:SavedTranslateTo) { $selTrIdx = $ti; break }
    }
    $CmbTranslateTo.SelectedIndex = $selTrIdx
}

$LblRegion.Text = "Area: Full Primary Screen ($($script:SelectedRegion.Width)x$($script:SelectedRegion.Height))"

function Set-ThemeBrush {
    param([string]$Key, [string]$Hex)
    $color = [System.Windows.Media.ColorConverter]::ConvertFromString($Hex)
    $brush = $window.Resources[$Key]
    if ($brush -is [System.Windows.Media.SolidColorBrush] -and -not $brush.IsFrozen) {
        $brush.Color = $color
    } else {
        $window.Resources.Remove($Key)
        $window.Resources.Add($Key, (New-Object System.Windows.Media.SolidColorBrush($color)))
    }
}

function Apply-Theme {
    param([string]$Mode)
    $script:ThemeMode = $Mode
    $isDark = Resolve-IsDarkTheme -Mode $Mode
    if ($isDark) {
        Set-ThemeBrush "AppBg"          "#0B0F17"
        Set-ThemeBrush "CardBg"         "#131A26"
        Set-ThemeBrush "SubBg"          "#1A2232"
        Set-ThemeBrush "InputBg"        "#0B0F17"
        Set-ThemeBrush "BorderBrushCol" "#2B3648"
        Set-ThemeBrush "TextPrimary"    "#F1F5F9"
        Set-ThemeBrush "TextHeading"    "#60A5FA"
        Set-ThemeBrush "TextMuted"      "#A5B1C2"
        Set-ThemeBrush "BadgeBg"        "#152C4A"
        Set-ThemeBrush "BadgeFg"        "#93C5FD"
        Set-ThemeBrush "SelectedBg"     "#173459"
        Set-ThemeBrush "SelectedBorder" "#3B82F6"
        Set-ThemeBrush "SelectedFg"     "#BFDBFE"
        Set-ThemeBrush "HoverBg"        "#243045"
        Set-ThemeBrush "ScrollThumbBg"  "#3E4C63"
    } else {
        Set-ThemeBrush "AppBg"          "#F3F5F8"
        Set-ThemeBrush "CardBg"         "#FFFFFF"
        Set-ThemeBrush "SubBg"          "#F8FAFC"
        Set-ThemeBrush "InputBg"        "#FFFFFF"
        Set-ThemeBrush "BorderBrushCol" "#CBD5E1"
        Set-ThemeBrush "TextPrimary"    "#0F172A"
        Set-ThemeBrush "TextHeading"    "#0067C0"
        Set-ThemeBrush "TextMuted"      "#475569"
        Set-ThemeBrush "BadgeBg"        "#EAF3FC"
        Set-ThemeBrush "BadgeFg"        "#005A9E"
        Set-ThemeBrush "SelectedBg"     "#E6F2FC"
        Set-ThemeBrush "SelectedBorder" "#2B88D8"
        Set-ThemeBrush "SelectedFg"     "#005A9E"
        Set-ThemeBrush "HoverBg"        "#EDF2F7"
        Set-ThemeBrush "ScrollThumbBg"  "#B6C2D2"
    }
    Sync-WindowThemeIcon -IsDark $isDark
    Save-AppSettings
}

Apply-Theme $script:ThemeMode

function Sync-AppearanceSettings {
    try {
        if ($TxtOut) { $TxtOut.FontSize = [double]$script:EditorFontSize }
        if ($window) { $window.Topmost = [bool]$script:AlwaysOnTop }
    } catch {}
    Update-GuidedHighlight
}

# ==================== FORMATTED WPF INFO DIALOG ====================
function Show-FormattedDialog {
    param(
        [string]$Title,
        [string]$Subtitle,
        [hashtable[]]$Sections,
        [switch]$NoShow
    )
    [xml]$dlgXml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Info" Width="680" Height="500" MinWidth="520" MinHeight="380"
        WindowStartupLocation="CenterOwner" Background="#F1F5F9" FontFamily="Segoe UI">
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <Border Grid.Row="0" Background="#090B10" BorderBrush="#1F273B" BorderThickness="0,0,0,1" Padding="18,12">
      <StackPanel>
        <TextBlock x:Name="DlgTitle" Text="" Foreground="White" FontSize="15.5" FontWeight="Bold" TextWrapping="Wrap"/>
        <TextBlock x:Name="DlgSubtitle" Text="" Foreground="#9CA3AF" FontSize="12" Margin="0,2,0,0" TextWrapping="Wrap"/>
      </StackPanel>
    </Border>
    <ScrollViewer x:Name="DlgScroll" Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="16">
      <StackPanel x:Name="ContentHost"/>
    </ScrollViewer>
    <Border x:Name="DlgFooter" Grid.Row="2" Background="#FFFFFF" BorderBrush="#D9E1EC" BorderThickness="0,1,0,0" Padding="16,10">
      <Button x:Name="BtnCloseDlg" Content="Close" HorizontalAlignment="Right" Padding="18,6" FontWeight="SemiBold" Cursor="Hand"/>
    </Border>
  </Grid>
</Window>
'@
    $dlg = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $dlgXml))
    $dlg.Title = $Title
    $dlg.FindName("DlgTitle").Text = $Title
    $dlg.FindName("DlgSubtitle").Text = $Subtitle
    if ($window -and $window.IsVisible) { $dlg.Owner = $window }

    $isDark = Resolve-IsDarkTheme
    $conv = [System.Windows.Media.BrushConverter]::new()
    if ($isDark) {
        $dlg.Background = $conv.ConvertFromString("#020202")
        $dlg.FindName("DlgFooter").Background = $conv.ConvertFromString("#121622")
        $dlg.FindName("DlgFooter").BorderBrush = $conv.ConvertFromString("#273046")
    }

    $hostPanel = $dlg.FindName("ContentHost")
    foreach ($sec in $Sections) {
        $card = New-Object System.Windows.Controls.Border
        $card.Background = $conv.ConvertFromString($(if ($isDark) { "#121622" } else { "#FFFFFF" }))
        $card.BorderBrush = $conv.ConvertFromString($(if ($isDark) { "#273046" } else { "#D9E1EC" }))
        $card.BorderThickness = New-Object System.Windows.Thickness(1)
        $card.CornerRadius = New-Object System.Windows.CornerRadius(12)
        $card.Padding = New-Object System.Windows.Thickness(14, 10, 14, 10)
        $card.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)

        $sp = New-Object System.Windows.Controls.StackPanel
        $hdr = New-Object System.Windows.Controls.TextBlock
        $hdr.Text = $sec.Heading
        $hdr.FontWeight = [System.Windows.FontWeights]::Bold
        $hdr.FontSize = 13.5
        $hdr.Foreground = $conv.ConvertFromString($(if ($isDark) { "#60B5FF" } else { "#0067B8" }))
        $hdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
        $sp.Children.Add($hdr) | Out-Null

        $body = New-Object System.Windows.Controls.TextBlock
        $body.Text = $sec.Body
        $body.TextWrapping = [System.Windows.TextWrapping]::Wrap
        $body.FontSize = 13
        $body.LineHeight = 20
        $body.Foreground = $conv.ConvertFromString($(if ($isDark) { "#E2E8F0" } else { "#334155" }))
        $sp.Children.Add($body) | Out-Null

        $card.Child = $sp
        $hostPanel.Children.Add($card) | Out-Null
    }

    $btnClose = $dlg.FindName("BtnCloseDlg")
    $btnClose.Add_Click({ $dlg.Close() })
    if ($NoShow) { return $dlg }
    [void]$dlg.ShowDialog()
}

# ==================== HELPERS ====================
function ConvertTo-WpfThumb {
    param([System.Drawing.Bitmap]$Bitmap)
    $ms = New-Object System.IO.MemoryStream
    try {
        $tw = 68; $th = [Math]::Max(48, [Math]::Min(88, [int](68.0 * $Bitmap.Height / [Math]::Max(1, $Bitmap.Width))))
        $small = New-Object System.Drawing.Bitmap($tw, $th)
        $g = [System.Drawing.Graphics]::FromImage($small)
        try {
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear
            $g.DrawImage($Bitmap, 0, 0, $tw, $th)
        } finally { $g.Dispose() }
        $small.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $small.Dispose()
        $ms.Position = 0
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bi.StreamSource = $ms
        $bi.EndInit()
        $bi.Freeze()
        return $bi
    } finally { $ms.Dispose() }
}

function ConvertTo-WpfPreview {
    param(
        [System.Drawing.Bitmap]$Bitmap,
        [int]$MaxSide = 920
    )
    $ms = New-Object System.IO.MemoryStream
    try {
        $scale = [Math]::Min(1.0, [double]$MaxSide / [Math]::Max(1, [Math]::Max($Bitmap.Width, $Bitmap.Height)))
        $pw = [Math]::Max(1, [int]([Math]::Round($Bitmap.Width * $scale)))
        $ph = [Math]::Max(1, [int]([Math]::Round($Bitmap.Height * $scale)))
        $scaled = New-Object System.Drawing.Bitmap($pw, $ph)
        $g = [System.Drawing.Graphics]::FromImage($scaled)
        try {
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
            $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $g.DrawImage($Bitmap, 0, 0, $pw, $ph)
        } finally { $g.Dispose() }
        $scaled.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $scaled.Dispose()
        $ms.Position = 0
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bi.StreamSource = $ms
        $bi.EndInit()
        $bi.Freeze()
        return $bi
    } finally { $ms.Dispose() }
}

function Update-FormatPillsUI {
    $selectedStyle = $window.Resources["BtnSelected"]
    $baseStyle = $window.Resources["BtnBase"]
    if ($BtnFmtNormal)   { $BtnFmtNormal.Style   = if (-not $script:SavedTableMode -and -not $script:SavedMathLatex -and -not $script:SavedMarkdownMode) { $selectedStyle } else { $baseStyle } }
    if ($BtnFmtMarkdown) { $BtnFmtMarkdown.Style = if ($script:SavedMarkdownMode) { $selectedStyle } else { $baseStyle } }
    if ($BtnFmtTable)    { $BtnFmtTable.Style    = if ($script:SavedTableMode) { $selectedStyle } else { $baseStyle } }
    if ($BtnFmtLatex)    { $BtnFmtLatex.Style    = if ($script:SavedMathLatex) { $selectedStyle } else { $baseStyle } }
}

function Set-OutputFormatMode {
    param([ValidateSet("unicode", "markdown", "table", "latex")][string]$Mode)
    $script:SavedMarkdownMode = ($Mode -eq "markdown")
    $script:SavedTableMode = ($Mode -eq "table")
    $script:SavedMathLatex = ($Mode -eq "latex")
    if ($Mode -ne "unicode" -and $CmbOcrEngine.SelectedIndex -eq 1) {
        # Escalate from Local-Only to Smart Auto so AI formatting can assist when keys exist
        $CmbOcrEngine.SelectedIndex = 0
        $script:SavedEngineMode = "SmartAuto"
        Update-VisionStatusUI
        $LblStatus.Text = switch ($Mode) {
            "table"    { "Table format active — Smart Auto / AI Vision enabled." }
            "markdown" { "Markdown (.md) active — Smart Auto / AI Vision enabled." }
            default    { "LaTeX Math active — Smart Auto / AI Vision enabled." }
        }
    }
    Update-FormatPillsUI
    Save-AppSettings
    Update-GuidedHighlight
}

function Clear-LastSnapshots {
    foreach ($s in $script:LastSnapshots) {
        try { if ($s.Bitmap) { $s.Bitmap.Dispose() } } catch {}
    }
    $script:LastSnapshots.Clear()
}

function Update-ComparePhotoUI {
    # Prefer in-memory OCR Compare Cache when cached results exist (even across queue resets), else queued items
    # Use statement if/else (never expression `$src = if(...)`) so PowerShell 5.1 does not unroll a 1-item List[hashtable] into a bare Hashtable!
    if ($script:LastSnapshots.Count -gt 0 -and ($script:Queue.Count -eq 0 -or $script:PreferCompareCache)) {
        $src = $script:LastSnapshots
    } elseif ($script:Queue.Count -gt 0) {
        $src = $script:Queue
    } else {
        $src = $script:LastSnapshots
    }
    if ($BtnToggleCompare) {
        $BtnToggleCompare.Visibility = if ($src -and $src.Count -gt 0) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    }
    if (-not $src -or $src.Count -eq 0) {
        if ($PanelComparePhoto) { $PanelComparePhoto.Visibility = [System.Windows.Visibility]::Collapsed }
        return
    }
    $script:CompareIdx = [Math]::Max(0, [Math]::Min($script:CompareIdx, $src.Count - 1))
    $cur = $src[$script:CompareIdx]
    if (-not $cur) { return }
    if ($LblComparePhoto) { $LblComparePhoto.Text = "Photo ($($script:CompareIdx + 1)/$($src.Count)): $($cur.Label)" }
    if ($ImgComparePreview -and $cur.Bitmap) {
        try { $ImgComparePreview.Source = ConvertTo-WpfPreview -Bitmap $cur.Bitmap -MaxSide 1000 } catch {}
    }
    $hasCachedText = ($cur -is [System.Collections.IDictionary] -and $cur.ContainsKey("OutputText") -and -not [string]::IsNullOrWhiteSpace([string]$cur.OutputText))
    if ($LblCompareMeta) {
        $LblCompareMeta.Text = if ($hasCachedText) { "Synced OCR: $(([string]$cur.OutputText).Length) chars" } else { "Preview only (run Extract Text)" }
    }
    if ($BtnCompareLoadText) {
        $BtnCompareLoadText.Visibility = if ($hasCachedText) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    }
    if ($BtnComparePrev) { $BtnComparePrev.IsEnabled = ($script:CompareIdx -gt 0) }
    if ($BtnCompareNext) { $BtnCompareNext.IsEnabled = ($script:CompareIdx -lt ($src.Count - 1)) }
}

function Get-FloatingPillXaml {
    return @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="MLPocr Floating Capture Pill"
        SizeToContent="WidthAndHeight" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        FontFamily="Segoe UI Variable, Segoe UI">
  <Window.Resources>
    <Style x:Key="PillBtn" TargetType="Button">
      <Setter Property="Padding" Value="10,5"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Foreground" Value="#F3F4F6"/>
      <Setter Property="Background" Value="#1E293B"/>
      <Setter Property="BorderBrush" Value="#334155"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="14" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#334155"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="bd" Property="Opacity" Value="0.82"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Border Background="#F4111827" BorderBrush="#3B82F6" BorderThickness="1.2" CornerRadius="22" Padding="10,6" Margin="6">
    <Border.Effect>
      <DropShadowEffect BlurRadius="14" ShadowDepth="3" Opacity="0.42" Color="#000000"/>
    </Border.Effect>
    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
      <StackPanel x:Name="PillDragGrip" Orientation="Horizontal" VerticalAlignment="Center" Cursor="SizeAll" Margin="2,0,8,0" ToolTip="Drag anywhere to move Floating Capture Pill">
        <Border Background="#0067C0" CornerRadius="10" Padding="8,2.5" Margin="0,0,6,0" VerticalAlignment="Center">
          <TextBlock Text="MLPocr" Foreground="White" FontWeight="Bold" FontSize="11"/>
        </Border>
        <TextBlock x:Name="LblPillArea" Text="Full" Foreground="#CBD5E1" FontSize="11" FontWeight="SemiBold" VerticalAlignment="Center"/>
      </StackPanel>
      <Button x:Name="BtnPillArea" Content="Area" Style="{StaticResource PillBtn}" Margin="0,0,5,0" ToolTip="Select capture rectangle"/>
      <Button x:Name="BtnPillSnap" Content="+ Snap" Style="{StaticResource PillBtn}" Background="#0067C0" BorderBrush="#0067C0" Foreground="White" Margin="0,0,5,0" ToolTip="Instantly capture selected area into queue"/>
      <Button x:Name="BtnPillSaveImgs" Content="Save Img" Style="{StaticResource PillBtn}" Background="#1D4ED8" BorderBrush="#2563EB" Foreground="White" Margin="0,0,5,0" ToolTip="Save snapped images directly as PNG/JPG without running OCR"/>
      <Button x:Name="BtnPillOcr" Content="OCR (0)" Style="{StaticResource PillBtn}" Background="#0F766E" BorderBrush="#0F766E" Foreground="White" Margin="0,0,5,0" ToolTip="Extract &amp; copy all snapped pages to Clipboard"/>
      <Button x:Name="BtnPillMin" Content="Min" Style="{StaticResource PillBtn}" Margin="0,0,4,0" ToolTip="Minimize main window (pill stays on top)"/>
      <Button x:Name="BtnPillOpen" Content="Open" Style="{StaticResource PillBtn}" Margin="0,0,4,0" ToolTip="Focus main window"/>
      <Button x:Name="BtnPillClose" Content="Close" Style="{StaticResource PillBtn}" Padding="9,5" Foreground="#FCA5A5" BorderBrush="#4C1D24" Background="#2A1216" ToolTip="Close Floating Capture Pill"/>
    </StackPanel>
  </Border>
</Window>
'@
}

function Update-FloatingPillState {
    $isActive = ($null -ne $script:FloatingPillWindow -and $script:FloatingPillWindow.IsVisible)
    $label = if ($isActive) { "Pill: Active" } else { "Float Pill" }
    if ($TxtHeaderPillLabel) { $TxtHeaderPillLabel.Text = $label }
    if ($BtnHeaderPill) {
        $BtnHeaderPill.Style = if ($isActive) { $window.Resources["BtnSelected"] } else { $window.Resources["BtnBase"] }
    }
    if (-not $isActive) { return }
    try {
        $cnt = $script:Queue.Count
        if ($script:FloatingPillControls["BtnOcr"]) {
            $script:FloatingPillControls["BtnOcr"].Content = "OCR ($cnt)"
        }
        if ($script:FloatingPillControls["BtnSaveImgs"]) {
            $fmt = if ($script:SavedImageFormat -eq "jpg") { "JPG" } else { "PNG" }
            $script:FloatingPillControls["BtnSaveImgs"].Content = "Save $fmt ($cnt)"
        }
        if ($script:FloatingPillControls["LblArea"]) {
            $r = $script:SelectedRegion
            $pb = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
            $isFull = ($r.X -eq $pb.X -and $r.Y -eq $pb.Y -and $r.Width -eq $pb.Width -and $r.Height -eq $pb.Height)
            $script:FloatingPillControls["LblArea"].Text = if ($isFull) { "Full" } else { "$($r.Width)x$($r.Height)" }
        }
    } catch {}
}

function Close-FloatingCapturePill {
    $script:FloatingPillEnabled = $false
    Save-AppSettings
    if ($script:FloatingPillWindow) {
        try { $script:FloatingPillWindow.Close() } catch {}
        $script:FloatingPillWindow = $null
        $script:FloatingPillControls = @{}
    }
    Update-FloatingPillState
}

function Test-PointInsideScreenWorkArea {
    param([double]$X, [double]$Y)
    try {
        foreach ($scr in [System.Windows.Forms.Screen]::AllScreens) {
            $b = $scr.WorkingArea
            if ($X -ge ($b.Left - 40) -and $X -le ($b.Right - 140) -and $Y -ge $b.Top -and $Y -le ($b.Bottom - 40)) {
                return $true
            }
        }
    } catch {}
    return $false
}

function Show-FloatingCapturePill {
    param([switch]$MinimizeMain)
    try {
        if ($script:FloatingPillWindow) {
            try {
                if ($script:FloatingPillWindow.WindowState -eq "Minimized") { $script:FloatingPillWindow.WindowState = "Normal" }
                $script:FloatingPillWindow.Topmost = $true
                $script:FloatingPillWindow.Show()
                $null = $script:FloatingPillWindow.Activate()
                $script:FloatingPillEnabled = $true
                Save-AppSettings
                Update-FloatingPillState
                if ($MinimizeMain -and $window) { $window.WindowState = "Minimized" }
                return
            } catch {
                $script:FloatingPillWindow = $null
                $script:FloatingPillControls = @{}
            }
        }

        [xml]$px = Get-FloatingPillXaml
        $pill = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $px))
        $wa = [System.Windows.SystemParameters]::WorkArea
        $defaultLeft = [Math]::Max($wa.Left + 24, $wa.Left + [int](($wa.Width - 520) / 2))
        $defaultTop = $wa.Top + 18
        if (-not [double]::IsNaN($script:SavedPillLeft) -and -not [double]::IsNaN($script:SavedPillTop) -and (Test-PointInsideScreenWorkArea -X $script:SavedPillLeft -Y $script:SavedPillTop)) {
            $pill.Left = $script:SavedPillLeft
            $pill.Top = $script:SavedPillTop
        } else {
            $pill.Left = $defaultLeft
            $pill.Top = $defaultTop
        }

        $dragGrip = $pill.FindName("PillDragGrip")
        $btnArea  = $pill.FindName("BtnPillArea")
        $btnSnap  = $pill.FindName("BtnPillSnap")
        $btnSaveI = $pill.FindName("BtnPillSaveImgs")
        $btnOcr   = $pill.FindName("BtnPillOcr")
        $btnMin   = $pill.FindName("BtnPillMin")
        $btnOpen  = $pill.FindName("BtnPillOpen")
        $btnClose = $pill.FindName("BtnPillClose")
        $lblArea  = $pill.FindName("LblPillArea")

        $script:FloatingPillControls = @{
            BtnArea = $btnArea; BtnSnap = $btnSnap; BtnSaveImgs = $btnSaveI; BtnOcr = $btnOcr; BtnMin = $btnMin; BtnOpen = $btnOpen; BtnClose = $btnClose; LblArea = $lblArea
        }

        if ($dragGrip) {
            $dragGrip.Add_MouseLeftButtonDown({
                try {
                    $script:FloatingPillWindow.DragMove()
                    $script:SavedPillLeft = $script:FloatingPillWindow.Left
                    $script:SavedPillTop = $script:FloatingPillWindow.Top
                    Save-AppSettings
                } catch {}
            })
        }

        $btnArea.Add_Click({
            $pillRef = $script:FloatingPillWindow
            if ($pillRef) { $pillRef.Visibility = [System.Windows.Visibility]::Collapsed; Pump-UI }
            Start-Sleep -Milliseconds 120
            $rect = Select-ScreenRegion
            if ($pillRef) { $pillRef.Visibility = [System.Windows.Visibility]::Visible }
            if ($rect) {
                $script:SelectedRegion = $rect
                $script:RegionPickedByUser = $true
                $script:TargetWindowHwnd = [IntPtr]::Zero
                $LblRegion.Text = "Area: X=$($rect.X), Y=$($rect.Y) ($($rect.Width)x$($rect.Height))"
                Update-GuidedHighlight
                Update-FloatingPillState
            }
        })

        $btnSnap.Add_Click({
            $pillRef = $script:FloatingPillWindow
            $mainVis = ($window.Visibility -eq [System.Windows.Visibility]::Visible -and $window.WindowState -ne "Minimized")
            try {
                if ($pillRef) { $pillRef.Visibility = [System.Windows.Visibility]::Collapsed }
                if ($mainVis) { $window.Opacity = 0 }
                Pump-UI
                Start-Sleep -Milliseconds 60
                $bmp = Capture-ScreenRegion -Rect $script:SelectedRegion
                $idx = $script:Queue.Count + 1
                $script:Queue.Add(@{ Label = "Snap $idx"; Bitmap = $bmp })
                Update-QueueUI
                $LblStatus.Text = "Floating Pill snapped #${idx} ($($script:SelectedRegion.Width)x$($script:SelectedRegion.Height))."
                if ($script:FloatingPillControls["LblArea"]) {
                    $script:FloatingPillControls["LblArea"].Text = "Snapped #$idx"
                }
            } finally {
                if ($mainVis) { $window.Opacity = 1 }
                if ($pillRef) {
                    $pillRef.Visibility = [System.Windows.Visibility]::Visible
                    $pillRef.Topmost = $true
                }
            }
        })

        if ($btnSaveI) {
            $btnSaveI.Add_Click({
                if ($script:Queue.Count -eq 0) {
                    if ($script:FloatingPillControls["LblArea"]) { $script:FloatingPillControls["LblArea"].Text = "Snap first!" }
                    return
                }
                $fmt = if ($script:SavedImageFormat -eq "jpg") { "jpg" } else { "png" }
                $subDir = Join-Path $script:CapturesRoot ("saved-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
                $savedPaths = Export-BitmapsToImages -Items $script:Queue.ToArray() -TargetDir $subDir -Format $fmt
                $LblStatus.Text = "Saved $($savedPaths.Count) $($fmt.ToUpperInvariant()) file(s) without OCR to $subDir"
                if ($script:FloatingPillControls["LblArea"]) {
                    $script:FloatingPillControls["LblArea"].Text = "Saved $($savedPaths.Count) $($fmt.ToUpperInvariant())"
                }
                Invoke-WorkCompleteNotify -CustomTitle "Images Saved ($($fmt.ToUpperInvariant()))" -CustomBody "Saved $($savedPaths.Count) image(s) directly to captures folder."
            })
        }

        $btnOcr.Add_Click({
            if ($script:Queue.Count -eq 0) {
                if ($script:FloatingPillControls["LblArea"]) { $script:FloatingPillControls["LblArea"].Text = "Snap first!" }
                return
            }
            Run-OcrOnQueue
            if ($script:FloatingPillControls["LblArea"] -and -not [string]::IsNullOrWhiteSpace($TxtOut.Text)) {
                $script:FloatingPillControls["LblArea"].Text = "Copied"
            }
        })

        if ($btnMin) {
            $btnMin.Add_Click({
                if ($window) { $window.WindowState = "Minimized" }
                if ($script:FloatingPillWindow) { $script:FloatingPillWindow.Topmost = $true }
            })
        }
        $btnOpen.Add_Click({ Show-MainWindowFromTray })
        $btnClose.Add_Click({ Close-FloatingCapturePill })

        $pill.Add_Closed({
            $script:FloatingPillWindow = $null
            $script:FloatingPillControls = @{}
            Update-FloatingPillState
        })

        $script:FloatingPillWindow = $pill
        $script:FloatingPillEnabled = $true
        Save-AppSettings
        $pill.Add_SourceInitialized({
            param($s, $e)
            try {
                $ph = (New-Object System.Windows.Interop.WindowInteropHelper($s)).Handle
                if ($ph -ne [IntPtr]::Zero -and ([System.Management.Automation.PSTypeName]'MlpPillCaptureGuard').Type) {
                    $script:PillCaptureExcluded = [MlpPillCaptureGuard]::ExcludeFromCapture($ph)
                }
            } catch {}
        })
        $pill.Show()
        $pill.Topmost = $true
        $null = $pill.Activate()
        Update-FloatingPillState
        if ($MinimizeMain -and $window) { $window.WindowState = "Minimized" }
        $LblStatus.Text = "Floating Capture Pill active on top! Drag anywhere, pick Area, and click '+ Snap' repeatedly."
    } catch {
        $LblStatus.Text = "Could not open Floating Capture Pill: $($_.Exception.Message)"
        [System.Windows.MessageBox]::Show($window, "Could not open Floating Capture Pill: $($_.Exception.Message)", "Floating Pill Error", "OK", "Warning") | Out-Null
    }
}

function Toggle-FloatingCapturePill {
    param([switch]$MinimizeOnShow)
    if ($script:FloatingPillWindow -and $script:FloatingPillWindow.IsVisible) {
        Close-FloatingCapturePill
    } else {
        Show-FloatingCapturePill -MinimizeMain:$MinimizeOnShow
    }
}

function Update-GuidedHighlight {
    $allTargets = @($BtnRegion, $BtnPickWindow, $BtnAutoCapture, $BtnSnapAdd, $BtnLoadFiles, $BtnSetupVision, $BtnRunQueue, $BtnSaveImagesNow, $BtnCopyAll, $BtnSaveTextPdf, $BtnCopyExcel, $BtnSaveCsv, $BtnSaveMd, $BtnSaveTxt)
    $skyBrush = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.Color]::FromRgb(56, 189, 248)))
    foreach ($ctrl in $allTargets) {
        if ($null -eq $ctrl) { continue }
        $ctrl.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
        $ctrl.ClearValue([System.Windows.Controls.Control]::BorderThicknessProperty)
    }
    $applyGlow = {
        param($ctrl)
        if ($null -ne $ctrl) {
            $ctrl.BorderBrush = $skyBrush
            $ctrl.BorderThickness = [System.Windows.Thickness]::new(2.2)
        }
    }

    $qCount = $script:Queue.Count
    $outTxt = if ($TxtOut) { $TxtOut.Text.Trim() } else { "" }
    $isImagesOnly = ($script:SavedCaptureGoal -eq "ImagesOnly")
    $useVisionAlways = ($CmbOcrEngine.SelectedIndex -eq 2)
    $keysCount = if (Get-Command Split-VisionApiKeys -ErrorAction SilentlyContinue) { (Split-VisionApiKeys -RawKeys $script:VisionApiKey).Count } else { 0 }
    $needsVisionKey = ($useVisionAlways -and $script:VisionProvider -eq "Gemini" -and $keysCount -eq 0)
    $isTableOut = ([bool]$script:SavedTableMode) -or (($outTxt -match '\|[^\r\n]+\|') -and ($outTxt -match '(?m)^\|?\s*-{2,}'))
    $isMarkdownOut = ([bool]$script:SavedMarkdownMode) -and (-not $isTableOut)

    # Always-visible Export Action Bar (disabled cleanly when empty so users discover exports immediately)
    $hasOut = -not [string]::IsNullOrWhiteSpace($outTxt)
    if ($PanelOutputActions) {
        $PanelOutputActions.Visibility = [System.Windows.Visibility]::Visible
    }
    if ($PanelEditorEmpty) {
        $PanelEditorEmpty.Visibility = if ($hasOut) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }
    }
    foreach ($expBtn in @($BtnCopyAll, $BtnSaveTextPdf, $BtnCopyExcel, $BtnSaveCsv, $BtnSaveMd, $BtnSaveTxt, $BtnCleanText, $BtnClearText)) {
        if ($expBtn) { $expBtn.IsEnabled = $hasOut }
    }
    if ($BtnRunQueue) {
        $BtnRunQueue.IsEnabled = ($qCount -gt 0)
        $BtnRunQueue.ToolTip = if ($qCount -gt 0) { "Extract text from $qCount queued page(s) (Ctrl+Enter)" } else { "Add an image, PDF, or screenshot first (Ctrl+Enter)" }
    }
    if ($BtnCopyAll -and $BtnCopyExcel) {
        $BtnCopyAll.Style = if ($hasOut -and -not $isTableOut) { $window.Resources["BtnSelected"] } else { $window.Resources["BtnBase"] }
        $BtnCopyExcel.Style = if ($hasOut -and $isTableOut) { $window.Resources["BtnSelected"] } else { $window.Resources["BtnBase"] }
    }
    if ($BtnSaveMd) {
        $BtnSaveMd.Style = if ($hasOut -and $isMarkdownOut) { $window.Resources["BtnSelected"] } else { $window.Resources["BtnBase"] }
    }
    if (-not $script:ShowGuidedHighlights) {
        if ($LblNextStep -and $LblNextStep.Parent) { $LblNextStep.Parent.Visibility = [System.Windows.Visibility]::Collapsed }
        return
    }
    if ($LblNextStep -and $LblNextStep.Parent) { $LblNextStep.Parent.Visibility = [System.Windows.Visibility]::Visible }

    if ($qCount -gt 0 -and $isImagesOnly) {
        & $applyGlow $BtnSaveImagesNow
        if ($LblNextStep) { $LblNextStep.Text = "Next: Click 'Save Images' or 'Extract Text'" }
        return
    }
    if ($qCount -gt 0 -and $needsVisionKey) {
        & $applyGlow $BtnSetupVision
        if ($LblNextStep) { $LblNextStep.Text = "Next: Add Gemini API key(s) or switch to Smart Auto / Local Hardware" }
        return
    }
    if ($qCount -gt 0) {
        & $applyGlow $BtnRunQueue
        if ($LblNextStep) { $LblNextStep.Text = "Step 2/3: Click 'Extract Text' (Ctrl+Enter)" }
        return
    }
    if (-not [string]::IsNullOrWhiteSpace($outTxt)) {
        if ($isTableOut) {
            & $applyGlow $BtnCopyExcel
            if ($LblNextStep) { $LblNextStep.Text = "Step 3/3: Edit if needed, then 'Copy Excel' or 'Save .csv...'" }
        } elseif ($isMarkdownOut) {
            & $applyGlow $BtnSaveMd
            if ($LblNextStep) { $LblNextStep.Text = "Step 3/3: Edit Markdown or export via 'Save Text PDF...' / 'Save .md...'" }
        } else {
            & $applyGlow $BtnCopyAll
            if ($LblNextStep) { $LblNextStep.Text = "Step 3/3: Edit text above, then 'Copy All' or 'Save Text PDF...'" }
        }
        return
    }
    if ($script:RegionPickedByUser) {
        & $applyGlow $BtnAutoCapture
        if ($LblNextStep) { $LblNextStep.Text = "Area calibrated! Click 'Start Auto-Capture (3s)'" }
        return
    }
    & $applyGlow $BtnRegion
    if ($LblNextStep) { $LblNextStep.Text = "Step 1/3: Select Screen Area, Snap Window Viewport, or load Images/PDF" }
}

function Update-QueueUI {
    $count = $script:Queue.Count
    $LblQueue.Text = "Queued: $count"
    if ($PnlThumbnails) { $PnlThumbnails.Children.Clear() }
    if ($count -le 0) {
        if ($PanelQueuePreview) { $PanelQueuePreview.Visibility = [System.Windows.Visibility]::Visible }
        if ($PanelQueueEmpty)   { $PanelQueueEmpty.Visibility = [System.Windows.Visibility]::Visible }
        if ($PanelQueueItems)   { $PanelQueueItems.Visibility = [System.Windows.Visibility]::Collapsed }
        Update-ComparePhotoUI
        Update-GuidedHighlight
        Update-FloatingPillState
        return
    }

    if ($PanelQueuePreview) { $PanelQueuePreview.Visibility = [System.Windows.Visibility]::Visible }
    if ($PanelQueueEmpty)   { $PanelQueueEmpty.Visibility = [System.Windows.Visibility]::Collapsed }
    if ($PanelQueueItems)   { $PanelQueueItems.Visibility = [System.Windows.Visibility]::Visible }
    $names = ($script:Queue | ForEach-Object { $_.Label } | Select-Object -First 3) -join ", "
    if ($count -gt 3) { $names += " +$($count - 3) more" }
    $LblSelectedBanner.Text = "Ready: $count page(s) — $names"

    for ($idx = 0; $idx -lt $count; $idx++) {
        $q = $script:Queue[$idx]
        if (-not $q.ContainsKey("Thumb") -or $null -eq $q.Thumb) {
            try { $q.Thumb = ConvertTo-WpfThumb -Bitmap $q.Bitmap } catch {}
        }

        $card = New-Object System.Windows.Controls.Border
        $card.Width = 86
        $card.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0)
        $card.Padding = [System.Windows.Thickness]::new(4)
        $card.CornerRadius = [System.Windows.CornerRadius]::new(6)
        $card.BorderThickness = [System.Windows.Thickness]::new(1)
        $card.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBg")
        $card.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrushCol")

        $sp = New-Object System.Windows.Controls.StackPanel
        $grid = New-Object System.Windows.Controls.Grid
        $imgCtrl = New-Object System.Windows.Controls.Image
        $imgCtrl.Height = 56
        $imgCtrl.Stretch = [System.Windows.Media.Stretch]::UniformToFill
        if ($q.Thumb) { $imgCtrl.Source = $q.Thumb }
        $grid.Children.Add($imgCtrl) | Out-Null

        $btnDel = New-Object System.Windows.Controls.Button
        $btnDel.Content = "×"
        $btnDel.Tag = $idx
        $btnDel.Width = 18; $btnDel.Height = 18
        $btnDel.HorizontalAlignment = "Right"
        $btnDel.VerticalAlignment = "Top"
        $btnDel.FontWeight = "Bold"; $btnDel.FontSize = 11
        $btnDel.Foreground = [System.Windows.Media.Brushes]::White
        $btnDel.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.Color]::FromArgb(210, 220, 38, 38)))
        $btnDel.BorderThickness = [System.Windows.Thickness]::new(0)
        $btnDel.Add_Click({
            param($s, $e)
            $remIdx = [int]$s.Tag
            if ($remIdx -ge 0 -and $remIdx -lt $script:Queue.Count) {
                $script:Queue[$remIdx].Bitmap.Dispose()
                $script:Queue.RemoveAt($remIdx)
                Update-QueueUI
                $LblStatus.Text = "Removed item. Remaining in queue: $($script:Queue.Count)"
            }
        })
        $grid.Children.Add($btnDel) | Out-Null
        $sp.Children.Add($grid) | Out-Null

        $lbl = New-Object System.Windows.Controls.TextBlock
        $lbl.Text = $q.Label
        $lbl.FontSize = 10
        $lbl.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
        $lbl.Margin = [System.Windows.Thickness]::new(0, 3, 0, 0)
        $lbl.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "TextMuted")
        $sp.Children.Add($lbl) | Out-Null

        $card.Child = $sp
        $PnlThumbnails.Children.Add($card) | Out-Null
    }
    Update-ComparePhotoUI
    Update-GuidedHighlight
    Update-FloatingPillState
}

function Update-OutputStats {
    $txt = $TxtOut.Text
    $lines = if ([string]::IsNullOrEmpty($txt)) { 0 } else { ($txt -split "\r?\n").Count }
    $LblStats.Text = "$($txt.Length) chars • $lines lines"
    if ($PanelEditorEmpty) {
        $PanelEditorEmpty.Visibility = if ([string]::IsNullOrWhiteSpace($txt)) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    }
}

function Clear-QueueInternal {
    foreach ($q in $script:Queue) { $q.Bitmap.Dispose() }
    $script:Queue.Clear()
    Update-QueueUI
}

function Set-ExtractingProgressState {
    param(
        [bool]$Active,
        [bool]$Indeterminate = $false,
        [double]$Percent = 0,
        [string]$Status = ""
    )
    if ($PbOcrProgress) {
        $PbOcrProgress.Visibility = if ($Active) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
        $PbOcrProgress.IsIndeterminate = $Indeterminate
        if (-not $Indeterminate) { $PbOcrProgress.Value = [Math]::Max(0, [Math]::Min(100, $Percent)) }
    }
    $BtnRunQueue.IsEnabled = (-not $Active -and $script:Queue.Count -gt 0)
    $BtnAutoCapture.IsEnabled = (-not $Active)
    $BtnClearQueue.IsEnabled = (-not $Active)
    $BtnRunQueue.Content = if ($Active) { "Extracting..." } else { "Extract Text →" }
    if (-not [string]::IsNullOrEmpty($Status)) { $LblStatus.Text = $Status }
    Pump-UI
}

function Invoke-VisionAsyncWithProgress {
    param(
        [System.Drawing.Bitmap]$Bitmap,
        [string]$Provider,
        [string]$ApiKey,
        [string[]]$ApiKeys = @(),
        [int]$StartKeyIndex = -1,
        [string]$CustomEndpoint,
        [string]$CustomModel,
        [string]$MathFormat = "unicode",
        [string]$SourceLanguage = "Auto",
        [string]$TranslateTo = "Off",
        [string]$StatusPrefix
    )
    $visionFile = Join-Path $PSScriptRoot "vision-ocr.ps1"
    $bmpClone = New-Object System.Drawing.Bitmap($Bitmap)
    $ps = [PowerShell]::Create()
    try {
        [void]$ps.AddScript({
            param($VisionPath, $Bmp, $Prov, $Key, $Keys, $StartIdx, $Ep, $Model, $MathFmt, $SrcLang, $TransTo)
            try {
                . $VisionPath
                $outText = Invoke-VisionOcrOnBitmap -Bitmap $Bmp -Provider $Prov -ApiKey $Key -ApiKeys $Keys -StartKeyIndex $StartIdx -CustomEndpoint $Ep -CustomModel $Model -MathFormat $MathFmt -SourceLanguage $SrcLang -TranslateTo $TransTo
                return @{
                    Text     = [string]$outText
                    KeyIndex = [int]$script:LastVisionKeyUsedIndex
                    KeyCount = [int]$script:LastVisionKeyCount
                }
            } finally {
                if ($Bmp) { $Bmp.Dispose() }
            }
        }).AddArgument($visionFile).AddArgument($bmpClone).AddArgument($Provider).AddArgument($ApiKey).AddArgument($ApiKeys).AddArgument($StartKeyIndex).AddArgument($CustomEndpoint).AddArgument($CustomModel).AddArgument($MathFormat).AddArgument($SourceLanguage).AddArgument($TranslateTo)

        $handle = $ps.BeginInvoke()
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $handle.IsCompleted) {
            $elapsedSec = [Math]::Round($sw.Elapsed.TotalSeconds, 1)
            $LblStatus.Text = "$StatusPrefix ($elapsedSec s)..."
            Pump-UI
            Start-Sleep -Milliseconds 30
        }
        $res = $ps.EndInvoke($handle)
        if ($ps.HadErrors -and $ps.Streams.Error.Count -gt 0) {
            throw $ps.Streams.Error[0].Exception
        }
        $first = $res | Select-Object -First 1
        if ($first -is [hashtable]) {
            $script:_ActiveVisionKeyIndex = [int]$first.KeyIndex
            return [string]$first.Text
        }
        return ([string]$first)
    } finally {
        $ps.Dispose()
    }
}

function Pump-UI {
    $frame = New-Object System.Windows.Threading.DispatcherFrame
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
        [System.Windows.Threading.DispatcherPriority]::Background,
        [System.Action[object]]{ param($f) $f.Continue = $false },
        $frame
    ) | Out-Null
    [System.Windows.Threading.Dispatcher]::PushFrame($frame)
}

function Update-VisionStatusUI {
    $keysCount = if (Get-Command Split-VisionApiKeys -ErrorAction SilentlyContinue) { (Split-VisionApiKeys -RawKeys $script:VisionApiKey).Count } else { 0 }
    if ($script:VisionProvider -eq "Custom") {
        $BtnSetupVision.Content = "AI Keys: Ollama"
        $BtnSetupVision.ToolTip = "Using local Ollama / custom OpenAI-compatible endpoint"
    } elseif ($keysCount -gt 1) {
        $BtnSetupVision.Content = "AI Keys ($keysCount)"
        $BtnSetupVision.ToolTip = "$keysCount Gemini API keys configured with automatic failover"
    } elseif ($keysCount -eq 1) {
        $BtnSetupVision.Content = "AI Keys (1)"
        $BtnSetupVision.ToolTip = "1 Gemini API key ready — click to add backup keys for failover"
    } else {
        $BtnSetupVision.Content = "AI Keys"
        $BtnSetupVision.ToolTip = "Optional: add Gemini API keys or local Ollama for handwriting & math"
    }
    $BtnSetupVision.IsEnabled = $true
}

function Show-WindowViewportPicker {
    $isDark = Resolve-IsDarkTheme
    $bgHex = if ($isDark) { "#0D1117" } else { "#F3F5F8" }
    $fgHex = if ($isDark) { "#F0F6FC" } else { "#0F172A" }
    $cardHex = if ($isDark) { "#161B22" } else { "#FFFFFF" }
    $borderHex = if ($isDark) { "#30363D" } else { "#D9E1EC" }

    $myHwnd = [IntPtr]::Zero
    try { if ($window) { $myHwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle } } catch {}
    $wins = @(Get-OpenAppWindows -IgnoreHandle $myHwnd)
    if ($wins.Count -eq 0) {
        [System.Windows.MessageBox]::Show($window, "No open external application or browser windows were found.", "Snap Window Viewport", "OK", "Information") | Out-Null
        return $null
    }

    [xml]$wx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Snap Window Viewport (Calibrated Capture)"
        Width="560" Height="430" WindowStartupLocation="CenterOwner" ResizeMode="CanResize"
        Background="$bgHex" Foreground="$fgHex" FontFamily="Segoe UI Variable, Segoe UI">
  <Grid Margin="18">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0" Margin="0,0,0,10">
      <TextBlock Text="Pick Open Browser or Document Window" FontWeight="Bold" FontSize="15"/>
      <TextBlock Text="Automatically snaps to the exact client content area (removing window frames, taskbar &amp; optional browser toolbar)." TextWrapping="Wrap" FontSize="12" Opacity="0.8" Margin="0,4,0,0"/>
    </StackPanel>
    <ListBox x:Name="LstWins" Grid.Row="1" Background="$cardHex" Foreground="$fgHex" BorderBrush="$borderHex" BorderThickness="1" Padding="6" FontSize="12.5"/>
    <StackPanel Grid.Row="2" Margin="0,12,0,10">
      <CheckBox x:Name="ChkTrimBrowserTop" Content="Trim top browser address/tab strip (~104 px) &amp; right scrollbar (18 px)" IsChecked="True" Foreground="$fgHex" FontSize="12"/>
    </StackPanel>
    <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right">
      <Button x:Name="BtnWinCancel" Content="Cancel" Padding="14,7" Margin="0,0,8,0" IsCancel="True" Cursor="Hand"/>
      <Button x:Name="BtnWinApply" Content="Calibrate Viewport" Padding="16,7" Background="#0067C0" Foreground="White" FontWeight="SemiBold" BorderThickness="0" IsDefault="True" Cursor="Hand"/>
    </StackPanel>
  </Grid>
</Window>
"@
    $wd = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $wx))
    if ($window -and $window.IsVisible) { $wd.Owner = $window }
    $lst = $wd.FindName("LstWins")
    foreach ($wi in $wins) {
        $li = New-Object System.Windows.Controls.ListBoxItem
        $t = if ($wi.Title.Length -gt 65) { $wi.Title.Substring(0, 62) + "..." } else { $wi.Title }
        $li.Content = "$t   [$($wi.Width) x $($wi.Height) px]"
        $li.Tag = $wi
        $li.Padding = [System.Windows.Thickness]::new(6, 5, 6, 5)
        [void]$lst.Items.Add($li)
    }
    if ($lst.Items.Count -gt 0) { $lst.SelectedIndex = 0 }

    $chkTrim = $wd.FindName("ChkTrimBrowserTop")
    $script:_pickedWin = $null
    $wd.FindName("BtnWinApply").Add_Click({
        $sel = $lst.SelectedItem
        if ($sel -and $sel.Tag) {
            $wi = $sel.Tag
            $topTrim = if ($chkTrim.IsChecked) { 104 } else { 0 }
            $rightTrim = if ($chkTrim.IsChecked) { 18 } else { 0 }
            $rect = Get-WindowCaptureRegion -Handle $wi.Handle -TopChromeInset $topTrim -RightScrollbarInset $rightTrim
            $script:_pickedWin = @{
                Handle = $wi.Handle
                Title  = $wi.Title
                Rect   = $rect
            }
        }
        $wd.Close()
    })
    $wd.FindName("BtnWinCancel").Add_Click({ $wd.Close() })
    [void]$wd.ShowDialog()
    return $script:_pickedWin
}

function Sync-KeepAwakeState {
    Set-PreventSleepState -Enabled ([bool]$script:PreventSleep)
}

function Show-MainWindowFromTray {
    try {
        $window.Show()
        if ($window.WindowState -eq "Minimized") { $window.WindowState = "Normal" }
        $null = $window.Activate()
    } catch {}
}

function Update-WindowsAppShortcuts {
    param([string]$TargetDir = $PSScriptRoot, [string]$Version = $script:AppVersion)
    if ($script:IsStorePackage) { return $true }
    try {
        $ws = New-Object -ComObject WScript.Shell
        $exe = Join-Path $TargetDir "MLPocr.exe"
        $ico = Join-Path $TargetDir "app-icon.ico"
        $psMain = Join-Path $TargetDir "MultiPageOCR.ps1"
        $q = [char]34
        $targets = @([Environment]::GetFolderPath("Desktop"), (Join-Path ([Environment]::GetFolderPath("Programs")) "MLPocr"))
        foreach ($dir in $targets) {
            if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            $lnkPath = Join-Path $dir "MLPocr.lnk"
            $s = $ws.CreateShortcut($lnkPath)
            if (Test-Path $exe) {
                $s.TargetPath = $exe
                $s.Arguments = ""
            } else {
                $s.TargetPath = "powershell.exe"
                $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $q$psMain$q"
            }
            $s.WorkingDirectory = $TargetDir
            $darkIco = Join-Path $TargetDir "app-icon-dark.ico"
            $s.IconLocation = if (Test-Path $darkIco) { "$darkIco,0" } elseif (Test-Path $exe) { "$exe,0" } elseif (Test-Path $ico) { "$ico,0" } else { "shell32.dll,22" }
            $s.Description = "MLPocr - Multi-Page Screen, PDF & Handwriting OCR"
            $s.Save()
        }
        try { Start-Process -FilePath "ie4uinit.exe" -ArgumentList "-show" -WindowStyle Hidden -ErrorAction SilentlyContinue } catch {}
        $regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiPageScreenOCR"
        $cleanVer = $Version.TrimStart("v", "V")
        $uninstExe = Join-Path $TargetDir "Uninstall.exe"
        if (-not (Test-Path $regPath) -and (Test-Path $exe)) {
            $null = New-Item -Path $regPath -Force
            Set-ItemProperty -Path $regPath -Name "DisplayName" -Value "MLPocr (Multi-Page Screen & PDF OCR)" -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $regPath -Name "Publisher" -Value "Rahul Patel (rahool.me)" -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $regPath -Name "InstallLocation" -Value $TargetDir -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $regPath -Name "URLInfoAbout" -Value "https://rahool.me" -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $regPath -Name "DisplayIcon" -Value $(if (Test-Path (Join-Path $TargetDir "app-icon-dark.ico")) { Join-Path $TargetDir "app-icon-dark.ico" } elseif (Test-Path $ico) { $ico } else { $exe }) -ErrorAction SilentlyContinue
            if (Test-Path $uninstExe) {
                Set-ItemProperty -Path $regPath -Name "UninstallString" -Value "`"$uninstExe`" --uninstall" -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $regPath -Name "QuietUninstallString" -Value "`"$uninstExe`" --uninstall --silent" -ErrorAction SilentlyContinue
            }
            Set-ItemProperty -Path $regPath -Name "NoModify" -Value 1 -Type DWord -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $regPath -Name "NoRepair" -Value 1 -Type DWord -ErrorAction SilentlyContinue
        }
        if (Test-Path $regPath) {
            Set-ItemProperty -Path $regPath -Name "DisplayVersion" -Value $cleanVer -ErrorAction SilentlyContinue
        }
        return $true
    } catch {
        return $false
    }
}

function Sync-SystemTrayIcon {
    if ($script:KeepInTray) {
        if (-not $script:TrayIcon) {
            try {
                $ni = New-Object System.Windows.Forms.NotifyIcon
                $icoPath = Get-ThemedAppIconPath -IsDark (Resolve-IsDarkTheme -Mode $script:ThemeMode)
                $memIco = if ($icoPath) { New-MemoryDrawingIcon -Path $icoPath } else { $null }
                if ($memIco) {
                    $ni.Icon = $memIco
                } else {
                    $ni.Icon = [System.Drawing.SystemIcons]::Application
                }
                $ni.Text = "MLPocr Desktop v$($script:AppVersion)"
                $cms = New-Object System.Windows.Forms.ContextMenuStrip
                $miOpen = $cms.Items.Add("Open MLPocr")
                $miOpen.Font = New-Object System.Drawing.Font($cms.Font, [System.Drawing.FontStyle]::Bold)
                $miOpen.Add_Click({ Show-MainWindowFromTray })

                $miQuickSnap = $cms.Items.Add("Quick-Snap & Copy (Ctrl+Shift+O)")
                $miQuickSnap.Add_Click({ Invoke-GlobalQuickSnap })

                $miFloatPill = $cms.Items.Add("Toggle Floating Capture Pill (Ctrl+Shift+F)")
                $miFloatPill.Add_Click({ Toggle-FloatingCapturePill })

                $miSnap = $cms.Items.Add("Snap Screen Area (3s)")
                $miSnap.Add_Click({ Show-MainWindowFromTray; $BtnSnapAdd.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent)) })

                $miPaste = $cms.Items.Add("Paste Clipboard Image")
                $miPaste.Add_Click({ Show-MainWindowFromTray; Invoke-PasteFromClipboard })

                $miAuto = $cms.Items.Add("Start Auto-Capture Slides")
                $miAuto.Add_Click({ Show-MainWindowFromTray; $BtnAutoCapture.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent)) })

                $miSet = $cms.Items.Add("Settings...")
                $miSet.Add_Click({ Show-MainWindowFromTray; Show-SettingsDialog })

                [void]$cms.Items.Add("-")
                $miExit = $cms.Items.Add("Exit MLPocr")
                $miExit.Add_Click({
                    $script:IsExitRequested = $true
                    try { $window.Close() } catch {}
                })

                $ni.ContextMenuStrip = $cms
                $ni.Add_DoubleClick({ Show-MainWindowFromTray })
                $ni.Add_BalloonTipClicked({ Show-MainWindowFromTray })
                $ni.Visible = $true
                $script:TrayIcon = $ni
            } catch {}
        } else {
            try { $script:TrayIcon.Visible = $true } catch {}
        }
    } else {
        if ($script:TrayIcon) {
            try {
                $script:TrayIcon.Visible = $false
                $script:TrayIcon.Dispose()
            } catch {}
            $script:TrayIcon = $null
        }
    }
}

function Invoke-WorkCompleteNotify {
    param(
        [int]$Pages = 1,
        [int]$Chars = 0,
        [string]$CustomTitle = "",
        [string]$CustomBody = ""
    )
    if ($script:WorkSoundEnabled -and $script:WorkSoundVolume -gt 0) {
        Invoke-PlayNotificationChime -VolumePercent $script:WorkSoundVolume
    }
    if (-not $script:WorkNotifyEnabled) { return }
    $title = if ($CustomTitle) { $CustomTitle } else { "MLPocr — Extraction Complete" }
    $body = if ($CustomBody) { $CustomBody } else { "Extracted $Pages page(s) ($Chars chars) and copied text to Clipboard." }
    try {
        if ($script:TrayIcon -and $script:TrayIcon.Visible) {
            $script:TrayIcon.ShowBalloonTip(5500, $title, $body, [System.Windows.Forms.ToolTipIcon]::Info)
        } else {
            $tmpNi = New-Object System.Windows.Forms.NotifyIcon
            $icoPath = Join-Path $PSScriptRoot "app-icon.ico"
            $memTmpIco = New-MemoryDrawingIcon -Path $icoPath
            $tmpNi.Icon = if ($memTmpIco) { $memTmpIco } else { [System.Drawing.SystemIcons]::Information }
            $tmpNi.Visible = $true
            $tmpTimer = New-Object System.Windows.Threading.DispatcherTimer
            $tmpTimer.Interval = [TimeSpan]::FromSeconds(7)
            $tmpTimer.Tag = $tmpNi
            $tmpNi.Tag = $tmpTimer
            $tmpTimer.Add_Tick({
                param($s, $e)
                if ($s) {
                    try { $s.Stop() } catch {}
                    if ($s.Tag) {
                        try { $s.Tag.Visible = $false; $s.Tag.Dispose() } catch {}
                        $s.Tag = $null
                    }
                }
            })
            $tmpNi.Add_BalloonTipClicked({
                param($s, $e)
                if ($s) {
                    if ($s.Tag) { try { $s.Tag.Stop() } catch {}; $s.Tag = $null }
                    try { $s.Visible = $false; $s.Dispose() } catch {}
                }
                Show-MainWindowFromTray
            })
            $tmpNi.ShowBalloonTip(5500, $title, $body, [System.Windows.Forms.ToolTipIcon]::Info)
            $tmpTimer.Start()
        }
    } catch {}
}

function Sync-GlobalQuickSnapHotkey {
    try {
        if (-not $window) { return }
        $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
        if ($hwnd -eq [IntPtr]::Zero) { return }

        if ($null -eq $script:HwndSourceRef) {
            $script:HwndSourceRef = [System.Windows.Interop.HwndSource]::FromHwnd($hwnd)
            if ($script:HwndSourceRef) {
                $script:HotkeyHookDelegate = [System.Windows.Interop.HwndSourceHook]{
                    param([IntPtr]$h, [int]$msg, [IntPtr]$wParam, [IntPtr]$lParam, [ref]$handled)
                    if ($msg -eq [NativeInput]::WM_HOTKEY) {
                        $idVal = $wParam.ToInt32()
                        if ($idVal -eq $script:HotkeyId) {
                            $handled.Value = $true
                            $window.Dispatcher.BeginInvoke([Action]{ Invoke-GlobalQuickSnap }) | Out-Null
                        } elseif ($idVal -eq $script:PillHotkeyId) {
                            $handled.Value = $true
                            $window.Dispatcher.BeginInvoke([Action]{ Toggle-FloatingCapturePill }) | Out-Null
                        }
                    }
                    return [IntPtr]::Zero
                }
                $script:HwndSourceRef.AddHook($script:HotkeyHookDelegate)
            }
        }

        $mods = [NativeInput]::MOD_CONTROL -bor [NativeInput]::MOD_SHIFT -bor [NativeInput]::MOD_NOREPEAT
        if ($script:GlobalHotkeyEnabled -and -not $script:HotkeyRegistered) {
            $script:HotkeyRegistered = [NativeInput]::RegisterHotKey($hwnd, $script:HotkeyId, $mods, [NativeInput]::VK_O)
        } elseif (-not $script:GlobalHotkeyEnabled -and $script:HotkeyRegistered) {
            [void][NativeInput]::UnregisterHotKey($hwnd, $script:HotkeyId)
            $script:HotkeyRegistered = $false
        }
        if (-not $script:PillHotkeyRegistered) {
            $script:PillHotkeyRegistered = [NativeInput]::RegisterHotKey($hwnd, $script:PillHotkeyId, $mods, [NativeInput]::VK_F)
        }
    } catch {}
}

function Unregister-GlobalQuickSnapHotkey {
    try {
        if ($window) {
            $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
            if ($hwnd -ne [IntPtr]::Zero) {
                if ($script:HotkeyRegistered) {
                    [void][NativeInput]::UnregisterHotKey($hwnd, $script:HotkeyId)
                    $script:HotkeyRegistered = $false
                }
                if ($script:PillHotkeyRegistered) {
                    [void][NativeInput]::UnregisterHotKey($hwnd, $script:PillHotkeyId)
                    $script:PillHotkeyRegistered = $false
                }
            }
        }
    } catch {}
}

function Invoke-GlobalQuickSnap {
    if ($script:QuickSnapActive) { return }
    $script:QuickSnapActive = $true
    $bmp = $null
    try {
        $rect = Select-ScreenRegion
        if (-not $rect) { return }
        $bmp = Capture-ScreenRegion -Rect $rect
        if (-not $bmp) { return }

        if ($script:SavedCaptureGoal -eq "ImagesOnly") {
            $fmt = if ($script:SavedImageFormat -eq "jpg") { "jpg" } else { "png" }
            $subDir = Join-Path $script:CapturesRoot ("quicksnap-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
            $saved = Export-BitmapsToImages -Items @($bmp) -TargetDir $subDir -Format $fmt
            $LblStatus.Text = "Quick-Snap saved $($fmt.ToUpperInvariant()) without OCR to $($saved[0])"
            Invoke-WorkCompleteNotify -CustomTitle "Quick-Snap Saved ($($fmt.ToUpperInvariant()))" -CustomBody "Saved screenshot directly without running OCR."
            return
        }

        $boost = [bool]$ChkBoostInk.IsChecked
        $mathFormat = if ($script:SavedTableMode) { "table" } elseif ($script:SavedMarkdownMode) { "markdown" } elseif ($script:SavedMathLatex) { "latex" } else { "unicode" }
        $engIdx = $CmbOcrEngine.SelectedIndex
        $keyList = @(Split-VisionApiKeys -RawKeys $script:VisionApiKey)
        $hasAiCfg = ($script:VisionProvider -eq "Custom") -or ($keyList.Count -gt 0)

        $text = ""
        if ($engIdx -eq 2 -and $hasAiCfg) {
            $text = Invoke-VisionAsyncWithProgress -Bitmap $bmp -Provider $script:VisionProvider -ApiKey $script:VisionApiKey -ApiKeys $keyList -CustomEndpoint $script:VisionEndpoint -CustomModel $script:VisionModel -MathFormat $mathFormat -SourceLanguage $script:SavedOcrLanguage -TranslateTo $script:SavedTranslateTo -StatusPrefix "Quick-Snap AI OCR"
        } else {
            $text = Invoke-OcrOnBitmap -Bitmap $bmp -OcrEngine $script:OcrEngine -Upscale2x $true -BoostInk:$boost
            if ($engIdx -eq 0) {
                $route = Test-ShouldEscalateToAiVision -LocalText $text -Bitmap $bmp -MathFormat $mathFormat -TranslateTo $script:SavedTranslateTo -HasAiVisionConfigured $hasAiCfg
                if ($route.Escalate) {
                    $text = Invoke-VisionAsyncWithProgress -Bitmap $bmp -Provider $script:VisionProvider -ApiKey $script:VisionApiKey -ApiKeys $keyList -CustomEndpoint $script:VisionEndpoint -CustomModel $script:VisionModel -MathFormat $mathFormat -SourceLanguage $script:SavedOcrLanguage -TranslateTo $script:SavedTranslateTo -StatusPrefix "Quick-Snap AI ($($route.Reason))"
                }
            }
        }
        if ($script:SavedScanQr -or ($ChkScanQr -and $ChkScanQr.IsChecked)) {
            $qrHits = @(Invoke-BarcodeScanOnBitmap -Bitmap $bmp)
            if ($qrHits -and $qrHits.Count -gt 0) {
                $qrBlock = "[QR / Barcode Detected]`r`n" + ($qrHits -join "`r`n")
                $text = if ([string]::IsNullOrWhiteSpace($text)) { $qrBlock } else { $text.TrimEnd() + "`r`n`r`n" + $qrBlock }
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($text)) {
            $TxtOut.Text = $text
            Update-OutputStats
            $null = Set-ClipboardSafe -Text $text
            $LblStatus.Text = "Quick-Snap copied ($($text.Length) chars) to Clipboard!"
            Invoke-WorkCompleteNotify -CustomTitle "Quick-Snap Copied! (Ctrl+Shift+O)" -CustomBody "Copied $($text.Length) characters to Clipboard."
        } else {
            $LblStatus.Text = "Quick-Snap finished: no readable text found."
            Invoke-WorkCompleteNotify -CustomTitle "Quick-Snap — No Text" -CustomBody "No readable printed text detected in that area."
        }
    } catch {
        $LblStatus.Text = "Quick-Snap error: $($_.Exception.Message)"
    } finally {
        if ($bmp) { $bmp.Dispose() }
        $script:QuickSnapActive = $false
    }
}

Sync-KeepAwakeState
Sync-SystemTrayIcon

function Show-MissingVisionKeyPrompt {
    $isDark = Resolve-IsDarkTheme
    $bgHex = if ($isDark) { "#020202" } else { "#F6F8FB" }
    $fgHex = if ($isDark) { "#FFFFFF" } else { "#111419" }
    $footBgHex = if ($isDark) { "#121622" } else { "#FFFFFF" }
    $borderHex = if ($isDark) { "#273046" } else { "#D9E1EC" }
    [xml]$mx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="API Key Needed for AI Vision"
        Width="490" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="$bgHex" Foreground="$fgHex" FontFamily="Segoe UI Variable, Segoe UI">
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0" Margin="20,18,20,14">
      <TextBlock Text="No API Key Saved Yet" FontWeight="Bold" FontSize="15" Margin="0,0,0,8"/>
      <TextBlock Text="AI Vision uses a free Google Gemini API key (best for handwritten notes and cursive text) or Local Ollama." TextWrapping="Wrap" FontSize="13" LineHeight="19" Margin="0,0,0,10"/>
      <TextBlock Text="• Click 'Setup API Key' to paste your free Gemini key (from aistudio.google.com) or configure Ollama.&#10;• Or click 'Use Offline Print' to extract printed text immediately with zero API key." TextWrapping="Wrap" FontSize="12.5" Opacity="0.85" LineHeight="19"/>
    </StackPanel>
    <Border Grid.Row="1" Background="$footBgHex" BorderBrush="$borderHex" BorderThickness="0,1,0,0" Padding="18,12">
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
        <Button x:Name="BtnMkCancel" Content="Cancel" Padding="12,7" Margin="0,0,8,0" IsCancel="True" Cursor="Hand"/>
        <Button x:Name="BtnMkOffline" Content="Use Offline Print" Padding="14,7" Margin="0,0,8,0" Cursor="Hand"/>
        <Button x:Name="BtnMkSetup" Content="Setup API Key" Padding="16,7" Background="#0078D4" Foreground="White" FontWeight="SemiBold" BorderThickness="0" IsDefault="True" Cursor="Hand"/>
      </StackPanel>
    </Border>
  </Grid>
</Window>
"@
    $md = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $mx))
    if ($window -and $window.IsVisible) { $md.Owner = $window }
    $script:_mkChoice = "Cancel"
    $md.FindName("BtnMkSetup").Add_Click({ $script:_mkChoice = "Setup"; $md.Close() })
    $md.FindName("BtnMkOffline").Add_Click({ $script:_mkChoice = "Offline"; $md.Close() })
    $md.FindName("BtnMkCancel").Add_Click({ $script:_mkChoice = "Cancel"; $md.Close() })
    [void]$md.ShowDialog()
    return $script:_mkChoice
}

function Show-AiVisionConfigDialog {
    $isDark = Resolve-IsDarkTheme
    $bgHex = if ($isDark) { "#0D1117" } else { "#F3F5F8" }
    $fgHex = if ($isDark) { "#F0F6FC" } else { "#0F172A" }
    $boxHex = if ($isDark) { "#161B22" } else { "#FFFFFF" }
    $footBgHex = if ($isDark) { "#161B22" } else { "#FFFFFF" }
    $borderHex = if ($isDark) { "#30363D" } else { "#D9E1EC" }
    [xml]$vx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI Vision Keys &amp; Auto-Failover Setup"
        Width="540" SizeToContent="Height" MinHeight="490" MaxHeight="700"
        WindowStartupLocation="CenterOwner" ResizeMode="CanResize"
        Background="$bgHex" Foreground="$fgHex" FontFamily="Segoe UI Variable, Segoe UI">
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <ScrollViewer Grid.Row="0" VerticalScrollBarVisibility="Auto">
      <StackPanel Margin="20,18,20,14">
        <TextBlock Text="Multi-Key AI Vision &amp; Automatic Failover" FontWeight="Bold" FontSize="15" Margin="0,0,0,6"/>
        <TextBlock Text="Add 1 or more free Google Gemini keys (1 per line or comma-separated). If one key hits a rate limit mid-batch on a big PDF, MLPocr switches to the next key automatically without failing." TextWrapping="Wrap" FontSize="12" Opacity="0.82" Margin="0,0,0,14"/>
        <TextBlock Text="Provider:" FontWeight="SemiBold" FontSize="12" Margin="0,0,0,4"/>
        <ComboBox x:Name="CmbVp" SelectedIndex="0" Padding="8,5" Margin="0,0,0,12">
          <ComboBoxItem Content="Google Gemini (Auto-Latest Live Model)"/>
          <ComboBoxItem Content="Local Ollama / OpenAI-Compatible Endpoint"/>
        </ComboBox>
        <DockPanel Margin="0,0,0,4">
          <TextBlock x:Name="LblKeyCount" DockPanel.Dock="Right" Text="0 keys ready" FontSize="11.5" FontWeight="SemiBold" Foreground="#0EA5E9"/>
          <TextBlock Text="API Keys (1 per line for auto-failover; leave blank for Ollama):" FontWeight="SemiBold" FontSize="12"/>
        </DockPanel>
        <TextBox x:Name="TxtVk" Height="96" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="12" Padding="8,6" Background="$boxHex" Foreground="$fgHex" BorderBrush="$borderHex" Margin="0,0,0,12"/>
        <TextBlock Text="Endpoint URL (for Ollama / Groq / Custom only):" FontWeight="SemiBold" FontSize="12" Margin="0,0,0,4"/>
        <TextBox x:Name="TxtVe" Padding="8,5" Background="$boxHex" Foreground="$fgHex" BorderBrush="$borderHex" Margin="0,0,0,10"/>
        <TextBlock Text="Model Name (for Ollama / Custom only):" FontWeight="SemiBold" FontSize="12" Margin="0,0,0,4"/>
        <TextBox x:Name="TxtVm" Padding="8,5" Background="$boxHex" Foreground="$fgHex" BorderBrush="$borderHex" Margin="0,0,0,4"/>
      </StackPanel>
    </ScrollViewer>
    <Border Grid.Row="1" Background="$footBgHex" BorderBrush="$borderHex" BorderThickness="0,1,0,0" Padding="18,12">
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
        <Button x:Name="BtnVCancel" Content="Cancel" Padding="14,7" Margin="0,0,10,0" IsCancel="True" Cursor="Hand"/>
        <Button x:Name="BtnVSave" Content="Save Keys" Padding="18,7" Background="#0067C0" Foreground="White" FontWeight="SemiBold" BorderThickness="0" IsDefault="True" Cursor="Hand"/>
      </StackPanel>
    </Border>
  </Grid>
</Window>
"@
    $vd = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $vx))
    $vd.Owner = $window
    $cmbVp = $vd.FindName("CmbVp")
    $txtVk = $vd.FindName("TxtVk")
    $txtVe = $vd.FindName("TxtVe")
    $txtVm = $vd.FindName("TxtVm")
    $lblKc = $vd.FindName("LblKeyCount")
    $cmbVp.SelectedIndex = if ($script:VisionProvider -eq "Custom") { 1 } else { 0 }
    $txtVk.Text = $script:VisionApiKey
    $txtVe.Text = $script:VisionEndpoint
    $txtVm.Text = $script:VisionModel

    $syncKeyCount = {
        $n = (Split-VisionApiKeys -RawKeys $txtVk.Text).Count
        $lblKc.Text = if ($n -eq 1) { "1 key configured" } else { "$n keys configured (auto-failover)" }
    }
    & $syncKeyCount
    $txtVk.Add_TextChanged($syncKeyCount)

    $script:_vSaved = $false
    $vd.FindName("BtnVSave").Add_Click({
        $script:VisionProvider = if ($cmbVp.SelectedIndex -eq 1) { "Custom" } else { "Gemini" }
        $script:VisionApiKey = ((Split-VisionApiKeys -RawKeys $txtVk.Text) -join "`n")
        $script:VisionEndpoint = $txtVe.Text.Trim()
        $script:VisionModel = $txtVm.Text.Trim()
        Save-AppSettings
        $script:_vSaved = $true
        $vd.Close()
    })
    $vd.FindName("BtnVCancel").Add_Click({ $vd.Close() })
    [void]$vd.ShowDialog()
    return $script:_vSaved
}

# Apply saved engine & capture preferences
$CmbOcrEngine.SelectedIndex = switch ($script:SavedEngineMode) { "Standard" { 1 } "Vision" { 2 } default { 0 } }
if ($CmbCaptureGoal) { $CmbCaptureGoal.SelectedIndex = if ($script:SavedCaptureGoal -eq "ImagesOnly") { 1 } else { 0 } }
if ($CmbImageFormat) { $CmbImageFormat.SelectedIndex = if ($script:SavedImageFormat -eq "jpg") { 1 } else { 0 } }
$ChkBoostInk.IsChecked = $script:SavedBoostInk
$ChkIncludeHeaders.IsChecked = $script:SavedIncludeHeaders
if ($ChkScanQr) { $ChkScanQr.IsChecked = $script:SavedScanQr }
Update-FormatPillsUI
Update-VisionStatusUI

function Show-MathDetectedPrompt {
    $isDark = Resolve-IsDarkTheme
    $bgHex = if ($isDark) { "#020202" } else { "#F6F8FB" }
    $fgHex = if ($isDark) { "#FFFFFF" } else { "#111419" }
    $footBgHex = if ($isDark) { "#121622" } else { "#FFFFFF" }
    $borderHex = if ($isDark) { "#273046" } else { "#D9E1EC" }
    [xml]$mx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Math / Matrix Layout Detected"
        Width="520" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="$bgHex" Foreground="$fgHex" FontFamily="Segoe UI Variable, Segoe UI">
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0" Margin="20,18,20,14">
      <TextBlock Text="Exact Math / Matrix Extraction Available" FontWeight="Bold" FontSize="15" Margin="0,0,0,8"/>
      <TextBlock Text="Offline Print OCR cannot read 2D matrix brackets, fractions, or raised powers cleanly. AI Vision can transcribe the exact equation in Visual Unicode or LaTeX (for MS Word / Notion / Overleaf)." TextWrapping="Wrap" FontSize="13" LineHeight="19"/>
    </StackPanel>
    <Border Grid.Row="1" Background="$footBgHex" BorderBrush="$borderHex" BorderThickness="0,1,0,0" Padding="18,12">
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
        <Button x:Name="BtnMathKeep" Content="Keep Offline Text" Padding="12,7" Margin="0,0,8,0" IsCancel="True" Cursor="Hand"/>
        <Button x:Name="BtnMathLatex" Content="Re-run LaTeX" Padding="13,7" Margin="0,0,8,0" Cursor="Hand"/>
        <Button x:Name="BtnMathVision" Content="Re-run Visual Math" Padding="15,7" Background="#0078D4" Foreground="White" FontWeight="SemiBold" BorderThickness="0" IsDefault="True" Cursor="Hand"/>
      </StackPanel>
    </Border>
  </Grid>
</Window>
"@
    $md = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $mx))
    if ($window -and $window.IsVisible) { $md.Owner = $window }
    $script:_mathChoice = "Keep"
    $md.FindName("BtnMathVision").Add_Click({ $script:_mathChoice = "Vision"; $md.Close() })
    $md.FindName("BtnMathLatex").Add_Click({ $script:_mathChoice = "Latex"; $md.Close() })
    $md.FindName("BtnMathKeep").Add_Click({ $script:_mathChoice = "Keep"; $md.Close() })
    [void]$md.ShowDialog()
    return $script:_mathChoice
}

function Set-ClipboardSafe {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $false }
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            [System.Windows.Clipboard]::SetDataObject($Text, $true)
            return $true
        } catch {
            try {
                [System.Windows.Forms.Clipboard]::SetText($Text)
                return $true
            } catch {
                Start-Sleep -Milliseconds 120
            }
        }
    }
    return $false
}

function Render-RichOutputFromTxtOut {
    if (-not $RtbRichOut -or -not $TxtOut) { return }
    try {
        $doc = New-Object System.Windows.Documents.FlowDocument
        $doc.PagePadding = New-Object System.Windows.Thickness(4)
        $doc.ColumnWidth = 9999
        $doc.PageWidth = if ($RtbRichOut.ActualWidth -gt 80) { $RtbRichOut.ActualWidth - 36 } else { 780 }
        $doc.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe UI")
        $doc.FontSize = [double]$script:EditorFontSize
        $raw = [string]$TxtOut.Text
        $lines = $raw -split "\r?\n"
        $figRegex = [regex]'^\[\[FIGURE:([^|\]]+)(?:\|([^\]]*))?\]\]$'
        foreach ($line in $lines) {
            $t = $line.Trim()
            $fm = $figRegex.Match($t)
            if ($fm.Success) {
                $imgPath = $fm.Groups[1].Value.Trim()
                $caption = if ($fm.Groups[2].Success) { $fm.Groups[2].Value.Trim() } else { "" }
                if (Test-Path $imgPath) {
                    try {
                        [byte[]]$ib = [System.IO.File]::ReadAllBytes($imgPath)
                        $ms = New-Object System.IO.MemoryStream(, $ib)
                        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
                        $bi.BeginInit()
                        $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
                        $bi.StreamSource = $ms
                        $bi.EndInit()
                        $bi.Freeze()
                        $ms.Dispose()
                        $imgEl = New-Object System.Windows.Controls.Image
                        $imgEl.Source = $bi
                        $imgEl.MaxWidth = 520
                        $imgEl.MaxHeight = 290
                        $imgEl.Stretch = [System.Windows.Media.Stretch]::Uniform
                        $border = New-Object System.Windows.Controls.Border
                        $border.BorderBrush = $window.Resources["BorderBrushCol"]
                        $border.BorderThickness = New-Object System.Windows.Thickness(1)
                        $border.CornerRadius = New-Object System.Windows.CornerRadius(6)
                        $border.Padding = New-Object System.Windows.Thickness(4)
                        $border.Background = [System.Windows.Media.Brushes]::White
                        $border.Child = $imgEl
                        $pImg = New-Object System.Windows.Documents.Paragraph
                        $pImg.Margin = New-Object System.Windows.Thickness(0, 6, 0, 2)
                        $pImg.Inlines.Add((New-Object System.Windows.Documents.InlineUIContainer($border)))
                        $doc.Blocks.Add($pImg)
                        if ($caption) {
                            $pCap = New-Object System.Windows.Documents.Paragraph((New-Object System.Windows.Documents.Run($caption)))
                            $pCap.FontSize = 11
                            $pCap.Margin = New-Object System.Windows.Thickness(2, 0, 0, 8)
                            $pCap.Foreground = $window.Resources["TextMuted"]
                            $doc.Blocks.Add($pCap)
                        }
                        continue
                    } catch {}
                }
            }
            $p = New-Object System.Windows.Documents.Paragraph
            $p.Margin = New-Object System.Windows.Thickness(0, 1, 0, 2)
            $p.Foreground = $window.Resources["TextPrimary"]
            if ($t.StartsWith("=====") -and $t.EndsWith("=====")) {
                $run = New-Object System.Windows.Documents.Run($line)
                $run.FontWeight = [System.Windows.FontWeights]::Bold
                $run.Foreground = $window.Resources["TextHeading"]
                $p.Inlines.Add($run)
            } else {
                $p.Inlines.Add((New-Object System.Windows.Documents.Run($line)))
            }
            $doc.Blocks.Add($p)
        }
        $RtbRichOut.Document = $doc
    } catch {}
}

function Set-OutputEditorView {
    param([ValidateSet("Plain","Rich")][string]$View = "Plain")
    if (-not $TxtOut -or -not $RtbRichOut) { return }
    if ($View -eq "Rich") {
        Render-RichOutputFromTxtOut
        $TxtOut.Visibility = [System.Windows.Visibility]::Collapsed
        $RtbRichOut.Visibility = [System.Windows.Visibility]::Visible
        if ($BtnEditorRich) { $BtnEditorRich.Style = $window.Resources["BtnSelected"] }
        if ($BtnEditorPlain) { $BtnEditorPlain.Style = $window.Resources["BtnBase"]; $BtnEditorPlain.BorderThickness = New-Object System.Windows.Thickness(0) }
    } else {
        $RtbRichOut.Visibility = [System.Windows.Visibility]::Collapsed
        $TxtOut.Visibility = [System.Windows.Visibility]::Visible
        if ($BtnEditorPlain) { $BtnEditorPlain.Style = $window.Resources["BtnSelected"] }
        if ($BtnEditorRich) { $BtnEditorRich.Style = $window.Resources["BtnBase"]; $BtnEditorRich.BorderThickness = New-Object System.Windows.Thickness(0) }
    }
}

$script:IncludeFiguresCount = 0
function Run-OcrOnQueue {
    if ($script:Queue.Count -eq 0) {
        $LblStatus.Text = "Queue is empty — drop an image or PDF, press Ctrl+V, or click Snap Area first."
        return
    }
    try {
        $total = $script:Queue.Count
        $rawPages = New-Object System.Collections.Generic.List[string]
        $engIdx = $CmbOcrEngine.SelectedIndex # 0 = SmartAuto, 1 = Local Hardware Only, 2 = AI Vision Always
        $keyList = @(Split-VisionApiKeys -RawKeys $script:VisionApiKey)
        $hasAiCfg = ($script:VisionProvider -eq "Custom") -or ($keyList.Count -gt 0)
        $wantsTranslate = ($script:SavedTranslateTo -ne "Off")

        $explicitVision = ($engIdx -eq 2) -or ($engIdx -eq 0 -and $wantsTranslate -and $hasAiCfg)
        if ($engIdx -eq 2 -and $script:VisionProvider -eq "Gemini" -and $keyList.Count -eq 0) {
            $choice = Show-MissingVisionKeyPrompt
            if ($choice -eq "Setup") {
                if (Show-AiVisionConfigDialog) {
                    Update-VisionStatusUI
                    $keyList = @(Split-VisionApiKeys -RawKeys $script:VisionApiKey)
                    $hasAiCfg = ($script:VisionProvider -eq "Custom") -or ($keyList.Count -gt 0)
                }
                if ($script:VisionProvider -eq "Gemini" -and $keyList.Count -eq 0) {
                    $LblStatus.Text = "Canceled OCR — add a free Gemini API key or switch to Smart Auto / Local Hardware."
                    return
                }
            } elseif ($choice -eq "Offline") {
                $engIdx = 1
                $explicitVision = $false
                $CmbOcrEngine.SelectedIndex = 1
                $script:SavedEngineMode = "Standard"
                Save-AppSettings
            } else {
                $LblStatus.Text = "OCR canceled."
                return
            }
        }

        $sessionDir = $null
        if ($ChkSavePngs.IsChecked) {
            $sessionDir = Join-Path $script:CapturesRoot ("session-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
            New-Item -ItemType Directory -Path $sessionDir -Force | Out-Null
        }

        # Record run start index in session Compare Cache (never loses prior snaps until Clear / Exit)
        if (-not $script:LastSnapshots) { $script:LastSnapshots = New-Object System.Collections.Generic.List[hashtable] }
        $cacheStartIdx = $script:LastSnapshots.Count
        foreach ($qItem in $script:Queue) {
            if ($qItem.Bitmap) {
                while ($script:LastSnapshots.Count -ge $script:MaxCompareCache) {
                    try { if ($script:LastSnapshots[0].Bitmap) { $script:LastSnapshots[0].Bitmap.Dispose() } } catch {}
                    $script:LastSnapshots.RemoveAt(0)
                    $cacheStartIdx = [Math]::Max(0, $cacheStartIdx - 1)
                }
                $script:LastSnapshots.Add(@{
                    Label      = $qItem.Label
                    Bitmap     = (New-Object System.Drawing.Bitmap($qItem.Bitmap))
                    OutputText = ""
                    Timestamp  = (Get-Date).ToString("HH:mm:ss")
                })
            }
        }
        $script:CompareIdx = [Math]::Max(0, [Math]::Min($cacheStartIdx, $script:LastSnapshots.Count - 1))
        $script:PreferCompareCache = $true
        Update-ComparePhotoUI

        $boost = [bool]$ChkBoostInk.IsChecked
        $mathFormat = if ($script:SavedTableMode) { "table" } elseif ($script:SavedMarkdownMode) { "markdown" } elseif ($script:SavedMathLatex) { "latex" } else { "unicode" }
        $includeHdrs = [bool]$ChkIncludeHeaders.IsChecked
        $appendBase = if ($ChkAppendMode.IsChecked -and -not [string]::IsNullOrWhiteSpace($TxtOut.Text)) { $TxtOut.Text.TrimEnd() } else { "" }
        if (-not $ChkAppendMode.IsChecked) { $TxtOut.Text = "" }
        if ($BadgeLiveStream) { $BadgeLiveStream.Visibility = [System.Windows.Visibility]::Visible }

        $localHandledCount = 0
        $aiHandledCount = 0
        $proofreadCount = 0
        $croppedFigCount = 0
        $saveFmt = if ($script:SavedImageFormat -eq "jpg") { "jpg" } else { "png" }
        $wantFigures = [bool]($ChkIncludeFigures -and $ChkIncludeFigures.IsChecked)
        $figOutDir = if ($wantFigures) {
            if ($sessionDir) { Join-Path $sessionDir "figures" } else { Join-Path $script:CapturesRoot ("figures-" + (Get-Date -Format "yyyyMMdd-HHmmss")) }
        } else { "" }
        $noisyLocalIndices = New-Object System.Collections.Generic.List[int]

        for ($i = 0; $i -lt $total; $i++) {
            $item = $script:Queue[$i]
            $pct = [Math]::Round(($i / [double][Math]::Max(1, $total)) * 100)
            if ($LblStreamBadge) { $LblStreamBadge.Text = "STREAMING $($i + 1)/$total" }

            if ($sessionDir) {
                try { $null = Export-BitmapsToImages -Items @($item) -TargetDir $sessionDir -Format $saveFmt } catch {}
            }

            $text = ""
            $pageWords = @()
            if ($engIdx -eq 2 -or $explicitVision) {
                $prefix = "Streaming AI Vision ($($i + 1)/$total): $($item.Label)"
                Set-ExtractingProgressState -Active:$true -Indeterminate:$true -Status "$prefix..."
                $text = Invoke-VisionAsyncWithProgress -Bitmap $item.Bitmap -Provider $script:VisionProvider -ApiKey $script:VisionApiKey -ApiKeys $keyList -CustomEndpoint $script:VisionEndpoint -CustomModel $script:VisionModel -MathFormat $mathFormat -SourceLanguage $script:SavedOcrLanguage -TranslateTo $script:SavedTranslateTo -StatusPrefix $prefix
                $aiHandledCount++
            } else {
                Set-ExtractingProgressState -Active:$true -Indeterminate:($total -eq 1) -Percent:$pct -Status "Hardware OCR ($($i + 1)/$total): $($item.Label)..."
                $ocrDetail = Invoke-OcrDetailedOnBitmap -Bitmap $item.Bitmap -OcrEngine $script:OcrEngine -Upscale2x $true -BoostInk:$boost
                $text = [string]$ocrDetail.Text
                $pageWords = @($ocrDetail.Words)

                # Zero-API retry with watermark whitening when initial local OCR looks noisy
                $noiseNow = Measure-OcrNoiseScore -Text $text
                if (-not $boost -and $noiseNow -ge 0.07) {
                    Set-ExtractingProgressState -Active:$true -Indeterminate:($total -eq 1) -Percent:$pct -Status "Cleaning watermark ($($i + 1)/$total)..."
                    $retryDetail = Invoke-OcrDetailedOnBitmap -Bitmap $item.Bitmap -OcrEngine $script:OcrEngine -Upscale2x $true -BoostInk:$true
                    $retryNoise = Measure-OcrNoiseScore -Text ([string]$retryDetail.Text)
                    if ($retryDetail.Text -and ($retryNoise -le $noiseNow -or $text.Length -lt 20)) {
                        $text = [string]$retryDetail.Text
                        $pageWords = @($retryDetail.Words)
                        $noiseNow = $retryNoise
                    }
                }

                $escalated = $false
                if ($engIdx -eq 0 -and $hasAiCfg) {
                    $needsImageVision = ($script:SavedTranslateTo -ne "Off") -or ($mathFormat -eq "latex") -or ($mathFormat -eq "table") -or ($text.Trim().Length -lt 12)
                    if ($needsImageVision) {
                        $route = Test-ShouldEscalateToAiVision -LocalText $text -Bitmap $item.Bitmap -MathFormat $mathFormat -TranslateTo $script:SavedTranslateTo -HasAiVisionConfigured $hasAiCfg
                        if ($route.Escalate) {
                            $prefix = "Smart Route -> AI Vision ($($i + 1)/$total, $($route.Reason))"
                            Set-ExtractingProgressState -Active:$true -Indeterminate:$true -Status "$prefix..."
                            $text = Invoke-VisionAsyncWithProgress -Bitmap $item.Bitmap -Provider $script:VisionProvider -ApiKey $script:VisionApiKey -ApiKeys $keyList -CustomEndpoint $script:VisionEndpoint -CustomModel $script:VisionModel -MathFormat $mathFormat -SourceLanguage $script:SavedOcrLanguage -TranslateTo $script:SavedTranslateTo -StatusPrefix $prefix
                            $escalated = $true
                            $aiHandledCount++
                        }
                    } elseif ($noiseNow -ge 0.08 -or (Test-LikelyMathOrMatrixContent -Text $text)) {
                        # Queue for batched text-only AI proofread (up to 6 pages per single API request — minimal RPD usage!)
                        $noisyLocalIndices.Add($i)
                    }
                }
                if (-not $escalated) { $localHandledCount++ }
                Set-ExtractingProgressState -Active:$true -Indeterminate:$false -Percent:([Math]::Round((($i + 1) / [double]$total) * 100))
            }

            # Deduplicate overlapping bottom/top lines from Auto-Capture scroll drift
            if ($rawPages.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($text)) {
                $text = Remove-ConsecutivePageTextOverlap -PrevText ([string]$rawPages[$rawPages.Count - 1]) -CurrText $text
            }

            # Inline figure cropping ONLY when user explicitly checked 'Include diagram crops (images)'
            if ($wantFigures -and $figOutDir -and $item.Bitmap) {
                $figRes = Invoke-AutoCropFiguresFromPage -Bitmap $item.Bitmap -Words $pageWords -OutputDir $figOutDir -PageNumber ($i + 1) -RawText $text
                $text = [string]$figRes.Text
                $croppedFigCount += @($figRes.FigurePaths).Count
            }

            if ($ChkScanQr -and $ChkScanQr.IsChecked) {
                $qrHits = @(Invoke-BarcodeScanOnBitmap -Bitmap $item.Bitmap)
                if ($qrHits -and $qrHits.Count -gt 0) {
                    $qrBlock = "[QR / Barcode Detected]`r`n" + ($qrHits -join "`r`n")
                    $text = if ([string]::IsNullOrWhiteSpace($text)) { $qrBlock } else { $text.TrimEnd() + "`r`n`r`n" + $qrBlock }
                }
            }
            $rawPages.Add($text)
            $ci = $cacheStartIdx + $i
            if ($ci -ge 0 -and $ci -lt $script:LastSnapshots.Count) {
                $script:LastSnapshots[$ci].OutputText = [string]$text
            }

            # Live page-by-page stream render so user can read completed pages immediately while remaining pages extract
            $streamSb = New-Object System.Text.StringBuilder
            for ($k = 0; $k -lt $rawPages.Count; $k++) {
                [string]$body = [string]$rawPages[$k]
                if ($includeHdrs) {
                    $null = $streamSb.AppendLine("===== $($script:Queue[$k].Label) =====")
                    if ([string]::IsNullOrWhiteSpace($body)) { $null = $streamSb.AppendLine("[No text detected]") } else { $null = $streamSb.AppendLine($body) }
                    $null = $streamSb.AppendLine("")
                } elseif (-not [string]::IsNullOrWhiteSpace($body)) {
                    $null = $streamSb.AppendLine($body.Trim())
                    if ($k -lt ($rawPages.Count - 1)) { $null = $streamSb.AppendLine("") }
                }
            }
            $streamText = $streamSb.ToString().Trim()
            $TxtOut.Text = if ($appendBase) { $appendBase + [Environment]::NewLine + [Environment]::NewLine + $streamText } else { $streamText }
            Update-OutputStats
            Pump-UI
        }

        # Staged batched AI text-only proofread (fixes OCR typos across up to 6 pages per SINGLE API request!)
        if ($engIdx -eq 0 -and $hasAiCfg -and $noisyLocalIndices.Count -gt 0) {
            for ($bStart = 0; $bStart -lt $noisyLocalIndices.Count; $bStart += 6) {
                $bEnd = [Math]::Min($noisyLocalIndices.Count - 1, $bStart + 5)
                $batchIdxs = @($noisyLocalIndices[$bStart..$bEnd])
                $batchTexts = @($batchIdxs | ForEach-Object { [string]$rawPages[$_] })
                Set-ExtractingProgressState -Active:$true -Indeterminate:$true -Status "AI Proofreading $($batchIdxs.Count) noisy page(s) in 1 text-only call..."
                $fixedBatch = Invoke-VisionTextProofread -PageTexts $batchTexts -Provider $script:VisionProvider -ApiKey $script:VisionApiKey -ApiKeys $keyList -CustomEndpoint $script:VisionEndpoint -CustomModel $script:VisionModel
                for ($bi = 0; $bi -lt $batchIdxs.Count; $bi++) {
                    $rawPages[$batchIdxs[$bi]] = [string]$fixedBatch[$bi]
                    $ciFix = $cacheStartIdx + $batchIdxs[$bi]
                    if ($ciFix -ge 0 -and $ciFix -lt $script:LastSnapshots.Count) {
                        $script:LastSnapshots[$ciFix].OutputText = [string]$fixedBatch[$bi]
                    }
                }
                $proofreadCount++
            }
            $sbAfter = New-Object System.Text.StringBuilder
            for ($k = 0; $k -lt $rawPages.Count; $k++) {
                [string]$body = [string]$rawPages[$k]
                if ($includeHdrs) {
                    $null = $sbAfter.AppendLine("===== $($script:Queue[$k].Label) =====")
                    if ([string]::IsNullOrWhiteSpace($body)) { $null = $sbAfter.AppendLine("[No text detected]") } else { $null = $sbAfter.AppendLine($body) }
                    $null = $sbAfter.AppendLine("")
                } elseif (-not [string]::IsNullOrWhiteSpace($body)) {
                    $null = $sbAfter.AppendLine($body.Trim())
                    if ($k -lt ($rawPages.Count - 1)) { $null = $sbAfter.AppendLine("") }
                }
            }
            $afterTxt = $sbAfter.ToString().Trim()
            $TxtOut.Text = if ($appendBase) { $appendBase + [Environment]::NewLine + [Environment]::NewLine + $afterTxt } else { $afterTxt }
            Update-OutputStats
        }

        if ($ChkStripWatermarks.IsChecked -and $rawPages.Count -ge 3) {
            $cleanedPages = Remove-RepeatedWatermarks -PageTexts ([string[]]$rawPages.ToArray()) -MinPageOccurrences 3
            $sb = New-Object System.Text.StringBuilder
            for ($i = 0; $i -lt $total; $i++) {
                [string]$body = if ($i -lt $cleanedPages.Count) { [string]$cleanedPages[$i] } else { "" }
                $ciWm = $cacheStartIdx + $i
                if ($ciWm -ge 0 -and $ciWm -lt $script:LastSnapshots.Count) {
                    $script:LastSnapshots[$ciWm].OutputText = [string]$body
                }
                if ($includeHdrs) {
                    $null = $sb.AppendLine("===== $($script:Queue[$i].Label) =====")
                    if ([string]::IsNullOrWhiteSpace($body)) { $null = $sb.AppendLine("[No text detected]") } else { $null = $sb.AppendLine($body) }
                    $null = $sb.AppendLine("")
                } elseif (-not [string]::IsNullOrWhiteSpace($body)) {
                    $null = $sb.AppendLine($body.Trim())
                    if ($i -lt ($total - 1)) { $null = $sb.AppendLine("") }
                }
            }
            $finalChunk = $sb.ToString().Trim()
            $TxtOut.Text = if ($appendBase) { $appendBase + [Environment]::NewLine + [Environment]::NewLine + $finalChunk } else { $finalChunk }
            Update-OutputStats
        }

        if (-not [string]::IsNullOrWhiteSpace($TxtOut.Text)) {
            $copied = Set-ClipboardSafe -Text $TxtOut.Text
            $extra = if ($sessionDir) { " Captures saved ($($saveFmt.ToUpperInvariant()))." } else { "" }
            $clipNote = if ($copied) { "copied to Clipboard." } else { "ready in editor." }
            $routeSummary = if ($engIdx -eq 0) {
                $prNote = if ($proofreadCount -gt 0) { ", Proofread calls: $proofreadCount" } else { "" }
                " [Local Fast: $localHandledCount, AI Vision: $aiHandledCount$prNote]"
            } else { "" }
            $figNote = if ($croppedFigCount -gt 0) { " • $croppedFigCount diagram(s) embedded" } else { "" }
            $autoCopyTip = ""
            if ($copied -and -not $script:SeenAutoCopyHint) {
                $script:SeenAutoCopyHint = $true
                Save-AppSettings
                $autoCopyTip = " • Tip: text auto-copies to Clipboard after OCR."
            }
            $LblStatus.Text = "Done! $total page(s) streamed & $clipNote$routeSummary$figNote$extra$autoCopyTip"
            Update-ComparePhotoUI
            if ($croppedFigCount -gt 0) { Set-OutputEditorView -View "Rich" } elseif ($RtbRichOut -and $RtbRichOut.Visibility -eq [System.Windows.Visibility]::Visible) { Render-RichOutputFromTxtOut }
            if ($engIdx -eq 1 -and (Test-LikelyMathOrMatrixContent -Text $TxtOut.Text)) {
                Set-ExtractingProgressState -Active:$false
                $mathAction = Show-MathDetectedPrompt
                if ($mathAction -eq "Vision" -or $mathAction -eq "Latex") {
                    Set-OutputFormatMode -Mode $(if ($mathAction -eq "Latex") { "latex" } else { "unicode" })
                    $CmbOcrEngine.SelectedIndex = 2
                    $script:SavedEngineMode = "Vision"
                    Save-AppSettings
                    Update-VisionStatusUI
                    Run-OcrOnQueue
                    return
                }
            }
            Invoke-WorkCompleteNotify -Pages $total -Chars $TxtOut.Text.Length
        } else {
            $hint = if ($engIdx -eq 2) { "No readable text was found in this image." } else { "No text found locally. Tip: Add an AI Vision key for handwriting or stylized text!" }
            $LblStatus.Text = $hint
            [System.Windows.MessageBox]::Show($window, $hint, "No Text Detected", "OK", "Information") | Out-Null
        }

        if ($ChkAutoResetQueue.IsChecked) {
            Clear-QueueInternal
        }
        Update-GuidedHighlight
    } catch {
        $rawErr = $_.Exception.Message
        $friendlyErr = Format-FriendlyOcrError -RawMessage $rawErr
        $LblStatus.Text = $friendlyErr
        try {
            if (-not (Test-Path $script:ConfigDir)) { New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null }
            "[$(Get-Date -Format s)] Run-OcrOnQueue: $($_.Exception.ToString())" | Add-Content -Path (Join-Path $script:ConfigDir "last-error.log") -Encoding UTF8
        } catch {}
        [System.Windows.MessageBox]::Show($window, $friendlyErr, "Could Not Complete OCR", "OK", "Warning") | Out-Null
    } finally {
        if ($BadgeLiveStream) { $BadgeLiveStream.Visibility = [System.Windows.Visibility]::Collapsed }
        Set-ExtractingProgressState -Active:$false
    }
}

# ==================== EVENT HANDLERS ====================
$ChkAutoDetectEnd.Add_Checked({
    $TxtPages.IsEnabled = $false
    $ChkDuplicateStop.IsChecked = $true
})
$ChkAutoDetectEnd.Add_Unchecked({
    $TxtPages.IsEnabled = $true
})

$TxtOut.Add_TextChanged({ Update-OutputStats; Update-GuidedHighlight })
if ($RtbRichOut) {
    $RtbRichOut.Add_SizeChanged({
        if ($RtbRichOut.Document -and $RtbRichOut.ActualWidth -gt 80) {
            $RtbRichOut.Document.PageWidth = $RtbRichOut.ActualWidth - 36
        }
    })
}
function Import-FilesIntoQueue {
    param([string[]]$Paths)
    if (-not $Paths -or $Paths.Count -eq 0) { return }
    $imgExts = @(".png",".jpg",".jpeg",".bmp",".webp",".gif",".tif",".tiff")
    $loadedImgs = 0
    $loadedPdfPages = 0
    try {
        foreach ($file in ($Paths | Sort-Object)) {
            if ([string]::IsNullOrWhiteSpace($file) -or -not (Test-Path -LiteralPath $file)) { continue }
            $ext = [System.IO.Path]::GetExtension($file).ToLowerInvariant()
            if ($ext -eq ".pdf") {
                Set-ExtractingProgressState -Active:$true -Indeterminate:$true -Status "Rendering PDF pages from $([System.IO.Path]::GetFileName($file))..."
                $pages = Convert-PdfToBitmaps -PdfPath $file -MaxPages 50
                foreach ($pg in $pages) { $script:Queue.Add($pg) }
                $loadedPdfPages += $pages.Count
            } elseif ($imgExts -contains $ext) {
                $fs = [System.IO.File]::OpenRead($file)
                try {
                    $bmp = ConvertTo-OpaqueBitmapFromStream -Stream $fs
                } finally {
                    $fs.Dispose()
                }
                $script:Queue.Add(@{ Label = [System.IO.Path]::GetFileName($file); Bitmap = $bmp })
                $loadedImgs++
            }
        }
        $script:PreferCompareCache = $false
        Update-QueueUI
        $parts = @()
        if ($loadedImgs -gt 0) { $parts += "$loadedImgs image(s)" }
        if ($loadedPdfPages -gt 0) { $parts += "$loadedPdfPages PDF page(s)" }
        if ($parts.Count -gt 0) {
            $LblStatus.Text = "Added $($parts -join ' + ') to queue. Click 'Extract Text' (Ctrl+Enter)."
        } else {
            $LblStatus.Text = "No supported image or PDF files found in selection."
        }
    } catch {
        $LblStatus.Text = "File load error: $($_.Exception.Message)"
        [System.Windows.MessageBox]::Show($window, "Could not load selected file(s):`n$($_.Exception.Message)", "Import Error", "OK", "Warning") | Out-Null
    } finally {
        Set-ExtractingProgressState -Active:$false
    }
}

function Invoke-UnifiedFilePicker {
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Multiselect = $true
    $dlg.Title = "Select Images or PDF"
    $dlg.Filter = "All Supported (Images & PDF)|*.png;*.jpg;*.jpeg;*.bmp;*.webp;*.gif;*.tif;*.tiff;*.pdf|Images (*.png;*.jpg;*.jpeg;*.bmp;*.webp;*.gif;*.tif;*.tiff)|*.png;*.jpg;*.jpeg;*.bmp;*.webp;*.gif;*.tif;*.tiff|PDF Documents (*.pdf)|*.pdf"
    try {
        if ($dlg.ShowDialog() -eq "OK") {
            Import-FilesIntoQueue -Paths $dlg.FileNames
        }
    } finally {
        $dlg.Dispose()
    }
}

if ($PanelQueueEmpty) {
    $PanelQueueEmpty.Add_MouseLeftButtonUp({ Invoke-UnifiedFilePicker })
}
if ($LblAddMoreLink) {
    $LblAddMoreLink.Add_MouseLeftButtonUp({ Invoke-UnifiedFilePicker })
}
if ($PanelQueuePreview) {
    $PanelQueuePreview.Add_DragEnter({
        param($s, $e)
        if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
            $e.Effects = [System.Windows.DragDropEffects]::Copy
            $PanelQueuePreview.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "SelectedBorder")
        } else {
            $e.Effects = [System.Windows.DragDropEffects]::None
        }
        $e.Handled = $true
    })
    $PanelQueuePreview.Add_DragLeave({
        $PanelQueuePreview.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrushCol")
    })
    $PanelQueuePreview.Add_Drop({
        param($s, $e)
        $PanelQueuePreview.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrushCol")
        if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
            $files = [string[]]$e.Data.GetData([System.Windows.DataFormats]::FileDrop)
            Import-FilesIntoQueue -Paths $files
        }
        $e.Handled = $true
    })
}
if ($BtnCompareLoadText) {
    $BtnCompareLoadText.Add_Click({
        if ($script:LastSnapshots.Count -gt 0 -and ($script:Queue.Count -eq 0 -or $script:PreferCompareCache)) {
            $src = $script:LastSnapshots
        } else {
            $src = $script:Queue
        }
        if ($src -and $src.Count -gt 0 -and $script:CompareIdx -ge 0 -and $script:CompareIdx -lt $src.Count) {
            $cur = $src[$script:CompareIdx]
            if ($cur -is [System.Collections.IDictionary] -and $cur.ContainsKey("OutputText") -and -not [string]::IsNullOrWhiteSpace([string]$cur.OutputText)) {
                $TxtOut.Text = [string]$cur.OutputText
                Update-OutputStats
                $LblStatus.Text = "Loaded cached OCR output for '$($cur.Label)' (Snapshot $($script:CompareIdx + 1)/$($src.Count))."
            }
        }
    })
}
if ($BtnEditorPlain) { $BtnEditorPlain.Add_Click({ Set-OutputEditorView -View "Plain" }) }
if ($BtnEditorRich)  { $BtnEditorRich.Add_Click({ Set-OutputEditorView -View "Rich" }) }
if ($BtnInsertImage) {
    $BtnInsertImage.Add_Click({
        $fd = New-Object System.Windows.Forms.OpenFileDialog
        $fd.Filter = "Images (*.png;*.jpg;*.jpeg;*.bmp;*.webp)|*.png;*.jpg;*.jpeg;*.bmp;*.webp"
        $fd.Title = "Insert Diagram / Figure Inline"
        if ($fd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $cap = [System.IO.Path]::GetFileNameWithoutExtension($fd.FileName)
            $marker = "[[FIGURE:$($fd.FileName)|$cap]]"
            if ([string]::IsNullOrWhiteSpace($TxtOut.Text)) {
                $TxtOut.Text = $marker
            } else {
                $TxtOut.Text = $TxtOut.Text.TrimEnd() + [Environment]::NewLine + $marker + [Environment]::NewLine
            }
            Update-OutputStats
            Set-OutputEditorView -View "Rich"
            $LblStatus.Text = "Inserted diagram '$cap' inline. Click 'Save Text PDF...' to export with image embedded."
        }
    })
}

$BtnRegion.Add_Click({
    $window.WindowState = "Minimized"
    Start-Sleep -Milliseconds 250
    $rect = Select-ScreenRegion
    $window.WindowState = "Normal"
    $null = $window.Activate()
    if ($rect) {
        $script:SelectedRegion = $rect
        $script:TargetWindowHwnd = [IntPtr]::Zero
        $script:RegionPickedByUser = $true
        $LblRegion.Text = "Area: X=$($rect.X), Y=$($rect.Y) ($($rect.Width)x$($rect.Height))"
        Update-GuidedHighlight
        Update-FloatingPillState
    }
})

if ($BtnPickWindow) {
    $BtnPickWindow.Add_Click({
        $picked = Show-WindowViewportPicker
        if ($picked -and $picked.Rect) {
            $script:SelectedRegion = $picked.Rect
            $script:TargetWindowHwnd = $picked.Handle
            $script:TargetWindowTitle = $picked.Title
            $script:RegionPickedByUser = $true
            $r = $picked.Rect
            $shortT = if ($picked.Title.Length -gt 28) { $picked.Title.Substring(0, 25) + "..." } else { $picked.Title }
            $LblRegion.Text = "Window [$shortT]: $($r.Width)x$($r.Height) @ ($($r.X),$($r.Y))"
            $LblStatus.Text = "Calibrated capture viewport to '$($picked.Title)' ($($r.Width)x$($r.Height))."
            Update-GuidedHighlight
            Update-FloatingPillState
        }
    })
}

if ($CmbCaptureGoal) {
    $CmbCaptureGoal.Add_SelectionChanged({
        $script:SavedCaptureGoal = if ($CmbCaptureGoal.SelectedIndex -eq 1) { "ImagesOnly" } else { "Ocr" }
        Save-AppSettings
        Update-GuidedHighlight
        if ($script:SavedCaptureGoal -eq "ImagesOnly") {
            $LblStatus.Text = "Images-Only mode active: Auto-Capture will save clean $($script:SavedImageFormat.ToUpperInvariant()) files without running OCR."
        } else {
            $LblStatus.Text = "Extract Text mode active: captures stream straight into OCR."
        }
    })
}

if ($CmbImageFormat) {
    $CmbImageFormat.Add_SelectionChanged({
        $script:SavedImageFormat = if ($CmbImageFormat.SelectedIndex -eq 1) { "jpg" } else { "png" }
        Save-AppSettings
        Update-FloatingPillState
        $LblStatus.Text = "Capture image save format set to $($script:SavedImageFormat.ToUpperInvariant())."
    })
}

if ($BtnHeaderPill) {
    $BtnHeaderPill.Add_Click({
        Toggle-FloatingCapturePill
    })
}

if ($BtnFloatingPill) {
    $BtnFloatingPill.Add_Click({
        Toggle-FloatingCapturePill
    })
}

$BtnAutoCapture.Add_Click({
    $parsedPages = 5
    if (-not [int]::TryParse($TxtPages.Text, [ref]$parsedPages) -or $parsedPages -lt 1) { $parsedPages = 5 }
    $pages = if ($ChkAutoDetectEnd.IsChecked) { 50 } else { [Math]::Min(100, $parsedPages) }

    $delayMs = 1200
    if (-not [int]::TryParse($TxtDelay.Text, [ref]$delayMs) -or $delayMs -lt 300) { $delayMs = 1200 }

    $mode = $CmbAction.SelectedIndex
    $rect = $script:SelectedRegion
    if ($script:TargetWindowHwnd -ne [IntPtr]::Zero) {
        try {
            $freshRect = Get-WindowCaptureRegion -Handle $script:TargetWindowHwnd -TopChromeInset 0 -RightScrollbarInset 0
            # Keep user's calibrated height/top trim relative to refreshed window handle when possible
        } catch {}
    }

    Clear-QueueInternal

    $pillWasVisible = $false
    if ($script:FloatingPillWindow -and $script:FloatingPillWindow.IsVisible) {
        $pillWasVisible = $true
        $script:FloatingPillWindow.Visibility = [System.Windows.Visibility]::Collapsed
    }
    $window.WindowState = "Minimized"
    Start-Sleep -Seconds 3

    # Safe window focus: bring calibrated target window to foreground without clicking center hyperlinks
    $safeX = $rect.X + [Math]::Min(12, [int]($rect.Width / 2))
    $safeY = $rect.Y + [Math]::Min(12, [int]($rect.Height / 2))
    $focused = $false
    if ($script:TargetWindowHwnd -ne [IntPtr]::Zero) {
        try {
            $aeTarget = [System.Windows.Automation.AutomationElement]::FromHandle($script:TargetWindowHwnd)
            if ($aeTarget) { $aeTarget.SetFocus(); $focused = $true }
        } catch {}
    }
    if (-not $focused) {
        [NativeInput]::ClickAt($safeX, $safeY)
    }
    Start-Sleep -Milliseconds 250

    $cx = $rect.X + [int]($rect.Width / 2)
    $cy = $rect.Y + [int]($rect.Height / 2)
    $prevSig = $null
    $prevBmp = $null
    try {
        for ($p = 1; $p -le $pages; $p++) {
            $bmp = Capture-ScreenRegion -Rect $rect
            $sig = Get-BitmapSignature -Bitmap $bmp
            if ($ChkDuplicateStop.IsChecked -and $prevSig -and ($sig -eq $prevSig)) {
                $bmp.Dispose()
                break
            }
            $prevSig = $sig

            $storeBmp = $bmp
            if ($prevBmp -and $mode -ne 1) {
                # Trim overlapping top strip when scrolling vertically (fixes Page Down drift duplicates!)
                try {
                    $ovPx = Get-VerticalImageOverlapPx -PreviousBitmap $prevBmp -CurrentBitmap $bmp
                    if ($ovPx -gt 24 -and $ovPx -lt ($bmp.Height * 0.58)) {
                        $storeBmp = Crop-BitmapTopPx -Bitmap $bmp -CropTopPx $ovPx
                    }
                } catch {}
            }
            $prevBmp = $bmp
            $script:Queue.Add(@{ Label = "Page $p"; Bitmap = $storeBmp })

            if ($p -lt $pages) {
                switch ($mode) {
                    0 { [System.Windows.Forms.SendKeys]::SendWait("{PGDN}") }
                    1 { [System.Windows.Forms.SendKeys]::SendWait("{RIGHT}") }
                    2 { [System.Windows.Forms.SendKeys]::SendWait("{DOWN}") }
                    3 { [System.Windows.Forms.SendKeys]::SendWait(" ") }
                    4 { [NativeInput]::ScrollDown($cx, $cy, 8) }
                }
                Start-Sleep -Milliseconds $delayMs
            }
        }
    } finally {
        if ($pillWasVisible -and $script:FloatingPillWindow) {
            try { $script:FloatingPillWindow.Visibility = [System.Windows.Visibility]::Visible } catch {}
        }
    }

    $window.WindowState = "Normal"
    $null = $window.Activate()
    Update-QueueUI
    if ($script:SavedCaptureGoal -eq "ImagesOnly") {
        if ($script:Queue.Count -gt 0) {
            $fmt = if ($script:SavedImageFormat -eq "jpg") { "jpg" } else { "png" }
            $subDir = Join-Path $script:CapturesRoot ("auto-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
            $savedPaths = Export-BitmapsToImages -Items $script:Queue.ToArray() -TargetDir $subDir -Format $fmt
            $LblStatus.Text = "Saved $($savedPaths.Count) $($fmt.ToUpperInvariant()) capture(s) without OCR to $subDir"
            Invoke-WorkCompleteNotify -CustomTitle "Captured $($savedPaths.Count) $($fmt.ToUpperInvariant()) Images" -CustomBody "Skipped OCR per Images-Only mode. Files ready in captures/."
        }
    } else {
        Run-OcrOnQueue
    }
})

$BtnSnapAdd.Add_Click({
    $pillWasVisible = $false
    if ($script:FloatingPillWindow -and $script:FloatingPillWindow.IsVisible) {
        $pillWasVisible = $true
        $script:FloatingPillWindow.Visibility = [System.Windows.Visibility]::Collapsed
    }
    $window.WindowState = "Minimized"
    Start-Sleep -Seconds 3
    $bmp = Capture-ScreenRegion -Rect $script:SelectedRegion
    if ($pillWasVisible -and $script:FloatingPillWindow) {
        try { $script:FloatingPillWindow.Visibility = [System.Windows.Visibility]::Visible } catch {}
    }
    $window.WindowState = "Normal"
    $null = $window.Activate()
    $idx = $script:Queue.Count + 1
    $script:Queue.Add(@{ Label = "Snap $idx"; Bitmap = $bmp })
    Update-QueueUI
    $LblStatus.Text = "Added Snap $idx to queue. Scroll manually & snap again, or click 'Extract Text'."
})

function Invoke-PasteFromClipboard {
    try {
        $items = @(Get-ClipboardImages)
        if ($items.Count -eq 0) {
            [System.Windows.MessageBox]::Show($window, "Clipboard does not contain a readable image (or copied image file).`n`nTip: Take a screenshot (Win+Shift+S), right-click Copy Image, or copy an image file and click '+ Paste Image'.", "No Image in Clipboard", "OK", "Information") | Out-Null
            return
        }
        $added = 0
        foreach ($item in $items) {
            if ($null -eq $item -or $null -eq $item.Bitmap) { continue }
            $idx = $script:Queue.Count + 1
            $lbl = if ($item.Label -eq "Clipboard" -or [string]::IsNullOrWhiteSpace($item.Label)) { "Clipboard $idx" } else { [string]$item.Label }
            $script:Queue.Add(@{ Label = $lbl; Bitmap = $item.Bitmap })
            $added++
        }
        if ($added -gt 0) {
            Update-QueueUI
            $LblStatus.Text = if ($added -eq 1) { "Added clipboard image to queue." } else { "Added $added clipboard image(s) to queue." }
        } else {
            [System.Windows.MessageBox]::Show($window, "Clipboard image could not be decoded cleanly.", "Clipboard Paste", "OK", "Warning") | Out-Null
        }
    } catch {
        $LblStatus.Text = "Clipboard paste error: $($_.Exception.Message)"
        [System.Windows.MessageBox]::Show($window, "Could not paste image from Clipboard:`n$($_.Exception.Message)", "Paste Error", "OK", "Warning") | Out-Null
    }
}

$BtnPasteAdd.Add_Click({
    Invoke-PasteFromClipboard
})

$BtnLoadFiles.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Multiselect = $true
    $dlg.Filter = "Images (*.png;*.jpg;*.jpeg;*.bmp;*.webp;*.gif;*.tif;*.tiff)|*.png;*.jpg;*.jpeg;*.bmp;*.webp;*.gif;*.tif;*.tiff"
    try {
        if ($dlg.ShowDialog() -eq "OK") {
            foreach ($file in ($dlg.FileNames | Sort-Object)) {
                $fs = [System.IO.File]::OpenRead($file)
                try {
                    $bmp = ConvertTo-OpaqueBitmapFromStream -Stream $fs
                } finally {
                    $fs.Dispose()
                }
                $script:Queue.Add(@{ Label = [System.IO.Path]::GetFileName($file); Bitmap = $bmp })
            }
            Update-QueueUI
            $LblStatus.Text = "Loaded $($dlg.FileNames.Count) image(s) into queue. Click 'Extract Text'."
        }
    } catch {
        $LblStatus.Text = "Image load error: $($_.Exception.Message)"
        [System.Windows.MessageBox]::Show($window, "Could not load selected image:`n$($_.Exception.Message)", "Image Error", "OK", "Warning") | Out-Null
    } finally {
        $dlg.Dispose()
    }
})

$BtnLoadPdf.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Multiselect = $false
    $dlg.Filter = "PDF Documents (*.pdf)|*.pdf"
    if ($dlg.ShowDialog() -eq "OK") {
        try {
            Set-ExtractingProgressState -Active:$true -Indeterminate:$true -Status "Rendering PDF pages from $([System.IO.Path]::GetFileName($dlg.FileName))..."
            $pages = Convert-PdfToBitmaps -PdfPath $dlg.FileName -MaxPages 50
            if ($pages.Count -eq 0) {
                $LblStatus.Text = "Could not render any pages from PDF."
            } else {
                foreach ($pg in $pages) { $script:Queue.Add($pg) }
                Update-QueueUI
                $LblStatus.Text = "Rendered $($pages.Count) PDF page(s) into queue. Click 'Extract Text'."
            }
        } catch {
            $LblStatus.Text = "PDF load failed: $($_.Exception.Message)"
            [System.Windows.MessageBox]::Show($window, "Could not render PDF: $($_.Exception.Message)", "PDF Error", "OK", "Warning") | Out-Null
        } finally {
            Set-ExtractingProgressState -Active:$false
        }
    }
    $dlg.Dispose()
})

$CmbOcrEngine.Add_SelectionChanged({
    $script:SavedEngineMode = switch ($CmbOcrEngine.SelectedIndex) { 1 { "Standard" } 2 { "Vision" } default { "SmartAuto" } }
    Save-AppSettings
    Update-VisionStatusUI
    Update-GuidedHighlight
    $LblStatus.Text = switch ($CmbOcrEngine.SelectedIndex) {
        0 { "Smart Auto active: runs offline OCR first and uses AI Vision only when needed." }
        1 { "Offline (on this PC) active: 100% local Windows.Media.Ocr (zero AI quota used)." }
        default { "AI Vision active (handwriting, math & translation)." }
    }
})

if ($CmbOcrLang) {
    $CmbOcrLang.Add_SelectionChanged({
        $selItem = $CmbOcrLang.SelectedItem
        if (-not $selItem) { return }
        $tag = [string]$selItem.Tag
        if ([string]::IsNullOrWhiteSpace($tag)) { $tag = "Auto" }
        $script:SavedOcrLanguage = $tag
        $script:OcrEngine = Get-WindowsOcrEngine -LanguageTag $tag
        Save-AppSettings
        $LblStatus.Text = "OCR language set to: $($selItem.Content)"
    })
}

if ($CmbTranslateTo) {
    $CmbTranslateTo.Add_SelectionChanged({
        $selItem = $CmbTranslateTo.SelectedItem
        if (-not $selItem) { return }
        $t = [string]$selItem.Tag
        if ([string]::IsNullOrWhiteSpace($t)) { $t = "Off" }
        $script:SavedTranslateTo = $t
        Save-AppSettings
        if ($t -ne "Off") {
            $LblStatus.Text = "OCR + Translate active → $t (uses AI Vision during extraction)."
        } else {
            $LblStatus.Text = "Translation off — preserving original document language."
        }
    })
}

$ChkBoostInk.Add_Checked({ $script:SavedBoostInk = $true; Save-AppSettings })
$ChkBoostInk.Add_Unchecked({ $script:SavedBoostInk = $false; Save-AppSettings })
$ChkIncludeHeaders.Add_Checked({ $script:SavedIncludeHeaders = $true; Save-AppSettings })
$ChkIncludeHeaders.Add_Unchecked({ $script:SavedIncludeHeaders = $false; Save-AppSettings })
if ($ChkScanQr) {
    $ChkScanQr.Add_Checked({ $script:SavedScanQr = $true; Save-AppSettings })
    $ChkScanQr.Add_Unchecked({ $script:SavedScanQr = $false; Save-AppSettings })
}
$BtnFmtNormal.Add_Click({ Set-OutputFormatMode -Mode "unicode" })
if ($BtnFmtMarkdown) { $BtnFmtMarkdown.Add_Click({ Set-OutputFormatMode -Mode "markdown" }) }
$BtnFmtTable.Add_Click({ Set-OutputFormatMode -Mode "table" })
$BtnFmtLatex.Add_Click({ Set-OutputFormatMode -Mode "latex" })
$BtnToggleAdvOpts.Add_Click({
    $isOpen = ($PanelAdvOptions.Visibility -eq [System.Windows.Visibility]::Visible)
    $PanelAdvOptions.Visibility = if ($isOpen) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }
    $BtnToggleAdvOpts.Content = if ($isOpen) { "More Options" } else { "Hide Options" }
    $BtnToggleAdvOpts.Style = if ($isOpen) { $window.Resources["BtnBase"] } else { $window.Resources["BtnSelected"] }
})
$BtnToggleCompare.Add_Click({
    $isOpen = ($PanelComparePhoto.Visibility -eq [System.Windows.Visibility]::Visible)
    $PanelComparePhoto.Visibility = if ($isOpen) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }
    $BtnToggleCompare.Style = if ($isOpen) { $window.Resources["BtnBase"] } else { $window.Resources["BtnSelected"] }
    Update-ComparePhotoUI
})
$BtnComparePrev.Add_Click({ $script:CompareIdx = [Math]::Max(0, $script:CompareIdx - 1); Update-ComparePhotoUI })
$BtnCompareNext.Add_Click({ $script:CompareIdx += 1; Update-ComparePhotoUI })

$BtnSetupVision.Add_Click({
    if (Show-AiVisionConfigDialog) {
        if ($CmbOcrEngine.SelectedIndex -eq 1) {
            $CmbOcrEngine.SelectedIndex = 0
            $script:SavedEngineMode = "SmartAuto"
        }
        Save-AppSettings
        Update-VisionStatusUI
        $kCnt = (Split-VisionApiKeys -RawKeys $script:VisionApiKey).Count
        $LblStatus.Text = "AI Vision saved ($kCnt key(s), auto-failover ready) under $($script:SavedEngineMode) mode."
    }
})

$BtnRunQueue.Add_Click({ Run-OcrOnQueue })

$BtnClearQueue.Add_Click({
    Clear-QueueInternal
    $LblStatus.Text = "Queue cleared."
})

function Invoke-SaveQueueImagesDialog {
    param([ValidateSet("png", "jpg")][string]$Format = "png")
    if ($script:Queue.Count -eq 0) {
        [System.Windows.MessageBox]::Show($window, "Queue is empty! Capture or add screenshots first.", "Nothing to Save", "OK", "Information") | Out-Null
        return
    }
    $fmtUpper = $Format.ToUpperInvariant()
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $fbd.Description = "Choose a folder to save $($script:Queue.Count) image(s) as $fmtUpper"
    $capDefault = $script:CapturesRoot
    if (Test-Path $capDefault) { $fbd.SelectedPath = $capDefault }
    if ($fbd.ShowDialog() -eq "OK") {
        $subDir = Join-Path $fbd.SelectedPath ("mlpocr-$Format-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
        $saved = Export-BitmapsToImages -Items $script:Queue.ToArray() -TargetDir $subDir -Format $Format
        $LblStatus.Text = "Saved $($saved.Count) $fmtUpper image(s) to $subDir"
    }
    $fbd.Dispose()
}

if ($BtnSaveImagesNow) {
    $BtnSaveImagesNow.Add_Click({
        $fmt = if ($script:SavedImageFormat -eq "jpg") { "jpg" } else { "png" }
        Invoke-SaveQueueImagesDialog -Format $fmt
    })
}
$BtnSaveQueuePng.Add_Click({ Invoke-SaveQueueImagesDialog -Format "png" })
if ($BtnSaveQueueJpg) { $BtnSaveQueueJpg.Add_Click({ Invoke-SaveQueueImagesDialog -Format "jpg" }) }

$BtnSaveQueuePdf.Add_Click({
    if ($script:Queue.Count -eq 0) {
        [System.Windows.MessageBox]::Show($window, "Queue is empty! Capture or add screenshots first.", "Nothing to Save", "OK", "Information") | Out-Null
        return
    }
    $sfd = New-Object System.Windows.Forms.SaveFileDialog
    $sfd.Filter = "PDF Document (*.pdf)|*.pdf"
    $sfd.FileName = "mlpocr-captures-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".pdf"
    if ($sfd.ShowDialog() -eq "OK") {
        try {
            $bmps = @($script:Queue | ForEach-Object { $_.Bitmap })
            Set-ExtractingProgressState -Active:$true -Indeterminate:$true -Status "Creating Searchable PDF ($($bmps.Count) page(s))..."
            Export-BitmapsToPdf -Bitmaps $bmps -OutputPath $sfd.FileName -OcrEngine $script:OcrEngine -Searchable $true -BoostInk ([bool]$ChkBoostInk.IsChecked)
            $LblStatus.Text = "Saved $($bmps.Count)-page Searchable PDF (Ctrl+F text layer): $($sfd.FileName)"
        } catch {
            [System.Windows.MessageBox]::Show($window, "Could not save PDF: $($_.Exception.Message)", "PDF Export Error", "OK", "Warning") | Out-Null
        } finally {
            Set-ExtractingProgressState -Active:$false
        }
    }
    $sfd.Dispose()
})

$BtnOpenCaptures.Add_Click({
    $capDir = $script:CapturesRoot
    if (-not (Test-Path $capDir)) { New-Item -ItemType Directory -Path $capDir -Force | Out-Null }
    Start-Process explorer.exe $capDir
})

$BtnCleanText.Add_Click({
    if (-not [string]::IsNullOrWhiteSpace($TxtOut.Text)) {
        $TxtOut.Text = Clean-ExtractedText -Text $TxtOut.Text
        Update-OutputStats
        $LblStatus.Text = "Cleaned extra spaces and blank lines."
    }
})

$BtnClearText.Add_Click({
    $TxtOut.Clear()
    Update-OutputStats
    Update-GuidedHighlight
    $LblStatus.Text = "Output cleared. Ready for next capture."
})

$BtnCopyAll.Add_Click({
    if (-not [string]::IsNullOrWhiteSpace($TxtOut.Text)) {
        if (Set-ClipboardSafe -Text $TxtOut.Text) {
            $LblStatus.Text = "Copied all extracted text to Clipboard!"
        } else {
            $LblStatus.Text = "Clipboard busy — please press Ctrl+A then Ctrl+C in the text box."
        }
    }
})

$BtnCopyExcel.Add_Click({
    if ([string]::IsNullOrWhiteSpace($TxtOut.Text)) { return }
    $tsv = Convert-TableTextToDelimited -Text $TxtOut.Text -Format "tsv"
    if (-not [string]::IsNullOrWhiteSpace($tsv) -and (Set-ClipboardSafe -Text $tsv)) {
        $LblStatus.Text = "Copied table columns (Excel/Sheets format) to Clipboard!"
    } else {
        $LblStatus.Text = "Could not copy table columns right now."
    }
})

$BtnSaveCsv.Add_Click({
    if ([string]::IsNullOrWhiteSpace($TxtOut.Text)) {
        [System.Windows.MessageBox]::Show($window, "Nothing to export yet! Run OCR first.", "Save CSV", "OK", "Information") | Out-Null
        return
    }
    $csv = Convert-TableTextToDelimited -Text $TxtOut.Text -Format "csv"
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = "CSV Spreadsheet (*.csv)|*.csv"
    $dlg.FileName = "mlpocr-table-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".csv"
    if ($dlg.ShowDialog() -eq "OK") {
        $utf8Bom = New-Object System.Text.UTF8Encoding($true)
        [System.IO.File]::WriteAllText($dlg.FileName, $csv, $utf8Bom)
        $LblStatus.Text = "Saved Excel-ready CSV to $($dlg.FileName)"
    }
    $dlg.Dispose()
})

if ($BtnSaveMd) {
    $BtnSaveMd.Add_Click({
        if ([string]::IsNullOrWhiteSpace($TxtOut.Text)) {
            [System.Windows.MessageBox]::Show($window, "Nothing to export yet! Run OCR first.", "Save Markdown", "OK", "Information") | Out-Null
            return
        }
        $md = Convert-TextToMarkdownNote -Text $TxtOut.Text
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.Filter = "Markdown Note (*.md)|*.md"
        $dlg.FileName = "mlpocr-note-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".md"
        if ($dlg.ShowDialog() -eq "OK") {
            [System.IO.File]::WriteAllText($dlg.FileName, $md, [System.Text.Encoding]::UTF8)
            $LblStatus.Text = "Saved Markdown note to $($dlg.FileName)"
        }
        $dlg.Dispose()
    })
}

if ($BtnSaveTextPdf) {
    $BtnSaveTextPdf.Add_Click({
        if ([string]::IsNullOrWhiteSpace($TxtOut.Text)) {
            [System.Windows.MessageBox]::Show($window, "Nothing in the editor yet! Extract or type text first.", "Save Text PDF", "OK", "Information") | Out-Null
            return
        }
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.Filter = "PDF Document (*.pdf)|*.pdf"
        $dlg.FileName = "mlpocr-edited-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".pdf"
        if ($dlg.ShowDialog() -eq "OK") {
            try {
                Export-EditedTextToPdf -Text $TxtOut.Text -OutputPath $dlg.FileName -Title "MLPocr Extracted Document"
                $LblStatus.Text = "Saved edited text directly as PDF: $($dlg.FileName)"
            } catch {
                [System.Windows.MessageBox]::Show($window, "Could not save Text PDF: $($_.Exception.Message)", "PDF Export Error", "OK", "Warning") | Out-Null
            }
        }
        $dlg.Dispose()
    })
}

$BtnSaveTxt.Add_Click({
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = "Text File (*.txt)|*.txt"
    $dlg.FileName = "extracted-pages.txt"
    if ($dlg.ShowDialog() -eq "OK") {
        [System.IO.File]::WriteAllText($dlg.FileName, $TxtOut.Text, [System.Text.Encoding]::UTF8)
        $LblStatus.Text = "Saved to $($dlg.FileName)"
    }
    $dlg.Dispose()
})

function Show-AboutDialog {
    Show-FormattedDialog -Title "About MLPocr" -Subtitle "Windows 10/11 Multi-Page, PDF & AI Vision OCR v$($script:AppVersion) (MIT License)" -Sections @(
        @{
            Heading = "Purpose"
            Body = "Built-in screen text extractors only read a single visible frame. MLPocr captures multi-page slides, scrolling web documents, PDFs, tables, equations, or handwritten notes in one batch and copies clean text straight to your Clipboard."
        },
        @{
            Heading = "Key Features"
            Body = "• Instant Offline Print OCR via Microsoft Windows.Media.Ocr + Built-in Windows.Data.Pdf renderer.`n• AI Vision Mode (Google Gemini Auto-Latest / Local Ollama) for cursive handwriting, Hindi/Tamil scripts, tables, Markdown, and LaTeX math.`n• Smart 'Boost faded ink' cleaner + Auto-EXIF orientation fix for phone photos.`n• Categorized Settings, System Tray Mode, Keep Awake, Completion Sound Alerts & Seamless Header Auto-Updater."
        },
        @{
            Heading = "Support & Reviews"
            Body = "• Website & Guides: https://rahool.me/guides/`n• Support: https://rahool.me/contact  (mlpocr-support@googlegroups.com)`n• Rate on Microsoft Store: https://apps.microsoft.com/detail/9pppq0kt4zn6 (also linked under Settings -> Application)"
        }
    )
}

function Show-UserGuideDialog {
    Show-FormattedDialog -Title "Complete Step-by-Step User Guide" -Subtitle "Every Feature Explained Simply (v$($script:AppVersion))" -Sections @(
        @{
            Heading = "1. Auto Multi-Page Capture (Browser PDFs, Slides & Books)"
            Body = "• Expand 'Auto-Capture scrolling slides & PDFs (advanced)' inside section 1.`n• Click 'Select Screen Area' (or 'Snap Window') and lock onto the page body.`n• Set Pages, Scroll key, and Wait (ms), then click 'Start Auto-Capture (3s)' and switch to your reader window."
        },
        @{
            Heading = "2. Unified Drop Zone, Clipboard & Local PDFs"
            Body = "• Click the large drop box to pick Images or a PDF (up to 50 pages), drag & drop files directly onto it, or press Ctrl+V to paste screenshots.`n• 'Snap Area' captures a screen region in 3 seconds.`n• 'Extract Text' (Ctrl+Enter) runs OCR and auto-copies text to your clipboard."
        },
        @{
            Heading = "3. Table Mode -> Excel / Google Sheets / CSV"
            Body = "• Select 'Table (CSV)' in Output (uses AI Vision for clean | Col 1 | Col 2 | tables).`n• Click 'Extract Text' (Ctrl+Enter).`n• Click 'Copy Excel' to paste straight into Excel/Sheets columns, or 'Save .csv' for UTF-8 CSV with Hindi/Tamil/currency preserved."
        },
        @{
            Heading = "4. Handwriting, Math Equations & Image Toggles"
            Body = "• Engine: Choose 'Standard (Offline Print)' for offline printed PDFs, or 'AI Vision (Gemini / Ollama)' for cursive handwriting & Hindi/Tamil notes.`n• 'LaTeX Math': Unchecked outputs pure Unicode math (x², ±, aligned matrices); checked outputs `$...$` and `\\begin{bmatrix}` for Word, Notion & Overleaf.`n• 'Boost faded ink': Brightens dim scans before OCR. 'Strip headers (3+)': Removes repeated page watermarks.`n• 'Save PNGs...' / 'Save PDF...': Export captured queue directly as PNG files or one multi-page PDF."
        },
        @{
            Heading = "5. Settings, System Tray & Background Updates"
            Body = "• Open 'Settings' (Ctrl+,) for categorized controls: General, Application (Keep Awake, System Tray, Auto-Update), Shortcuts (direct 1-click actions), and Notifications (work completion sound & volume).`n• When Auto-Update is ON, new releases download quietly in the background and show 'Install vX.Y.Z' right in the header."
        }
    )
}

function Show-WhatsNewDialog {
    Show-FormattedDialog -Title "What's New in MLPocr v$($script:AppVersion)" -Subtitle "Unified Frameless Header, Drop-Zone Extract Button, Crash Fix & Compare Cache" -Sections @(
        @{
            Heading = "1. Seamless 44px Frameless Header (Option B)"
            Body = "Merged the old solid Windows titlebar and app toolbar into ONE sleek frameless bar with a soft fading bottom hairline, Float Pill, Settings, and custom Min/Max/Close buttons — giving you 56px more workspace."
        },
        @{
            Heading = "2. Natural Drop-Zone Flow & Side-by-Side More Options"
            Body = "Click, drag-and-drop, or paste (Ctrl+V) images/PDFs in one unified zone with 'Extract Text ->' right beside your queue. More Options expands horizontally beside the drop zone with zero vertical jump."
        },
        @{
            Heading = "3. 1-Item Import/OCR Crash Fix & In-Memory Compare Cache"
            Body = "Fixed the PowerShell 5.1 single-item list unrolling bug causing null-valued expression errors on import/OCR. Compare Photo caches up to 40 snaps paired with their exact OCR output, and multi-page slides keep every heading intact."
        }
    )
}

function Show-PrivacyDialog {
    Show-FormattedDialog -Title "Privacy Policy, Copyright & Legal Disclaimer" -Subtitle "Privacy-First OCR • Zero Telemetry" -Sections @(
        @{
            Heading = "1. Privacy Policy"
            Body = "Standard Offline Print mode runs 100% locally on your Windows PC via Windows.Media.Ocr with zero internet calls. AI Vision mode sends images only to the endpoint you explicitly configure (Google Gemini API with your own free key, or your local Ollama instance). MLPocr collects zero analytics or telemetry."
        },
        @{
            Heading = "2. User Responsibility & Copyright"
            Body = "You are solely responsible for ensuring you hold the necessary rights or permissions to capture, extract text from, or store any documents, slides, or images processed with this tool. Do not circumvent DRM or redistribute copyrighted material without authorization."
        },
        @{
            Heading = "3. Disclaimer of Warranty (MIT License)"
            Body = "Provided 'AS IS', without warranty of any kind. OCR accuracy depends on screen DPI, handwriting clarity, and image quality. Authors and contributors are not liable for any claim or damages arising from use of this software."
        }
    )
}

function Show-HelpSupportDialog {
    Show-FormattedDialog -Title "Help, Troubleshooting & Support" -Subtitle "v$($script:AppVersion) • Support: mlpocr-support@googlegroups.com" -Sections @(
        @{
            Heading = "Contact & Support"
            Body = "Maintainer: Rahul Patel`nSupport Email: mlpocr-support@googlegroups.com`nWebsite: https://rahool.me`nGitHub: https://github.com/rawh00l/multi-page-screen-ocr`nVersion: v$($script:AppVersion) (MIT License)"
        },
        @{
            Heading = "Common Troubleshooting (FAQs)"
            Body = "• API key missing/error in AI Vision: Open Settings -> General -> Configure API Key / Ollama, or switch to 'Standard (Offline Print)'.`n• Pages not turning during Auto-Capture: Click inside your browser/PDF during the 3-second countdown, or switch Next-Page Action to Mouse Wheel Scroll Down.`n• Updates: Turn Auto-Update ON in Settings -> Application -> Advanced to download updates in background and install from the header."
        }
    )
}

function Set-HeaderUpdateState {
    param(
        [ValidateSet("Hidden","Downloading","Ready","Available")]
        [string]$State,
        [string]$Label = "",
        [string]$StatusDetail = ""
    )
    if ($StatusDetail) { $script:UpdateStatusText = $StatusDetail }
    if (-not $BtnHeaderUpdate) { return }
    try {
        $conv = [System.Windows.Media.BrushConverter]::new()
        switch ($State) {
            "Hidden" {
                $BtnHeaderUpdate.Visibility = [System.Windows.Visibility]::Collapsed
            }
            "Downloading" {
                $BtnHeaderUpdate.Visibility = [System.Windows.Visibility]::Visible
                $BtnHeaderUpdate.Content = $Label
                $BtnHeaderUpdate.Background = $conv.ConvertFromString("#181F30")
                $BtnHeaderUpdate.BorderBrush = $conv.ConvertFromString("#2A344B")
                $BtnHeaderUpdate.ToolTip = "Downloading update in background..."
            }
            "Ready" {
                $BtnHeaderUpdate.Visibility = [System.Windows.Visibility]::Visible
                $BtnHeaderUpdate.Content = $Label
                $BtnHeaderUpdate.Background = $conv.ConvertFromString("#0078D4")
                $BtnHeaderUpdate.BorderBrush = $conv.ConvertFromString("#0585E7")
                $BtnHeaderUpdate.ToolTip = "Update downloaded and ready — click to install & restart"
            }
            "Available" {
                $BtnHeaderUpdate.Visibility = [System.Windows.Visibility]::Visible
                $BtnHeaderUpdate.Content = $Label
                $BtnHeaderUpdate.Background = $conv.ConvertFromString("#0F2D52")
                $BtnHeaderUpdate.BorderBrush = $conv.ConvertFromString("#1E4B85")
                $BtnHeaderUpdate.ToolTip = "Click to download & install this update"
            }
        }
    } catch {}
}

function Invoke-InstallUpdate {
    param([Parameter(Mandatory)]$Release)
    if ($script:IsStorePackage) {
        [System.Windows.MessageBox]::Show($window, "This Microsoft Store edition updates automatically through the Microsoft Store app.", "Managed by Microsoft Store", "OK", "Information") | Out-Null
        return
    }
    $srcFolder = $null
    $tmpZip = Join-Path $env:TEMP "MultiPageOCR-update.zip"
    $tmpExtract = Join-Path $env:TEMP "MultiPageOCR-update-dir"
    $pulseTimer = $null
    $pendingExeDir = Join-Path $env:TEMP "mlpocr-pending-exe"
    $pendingExePath = ""
    $pendingSwapDir = Join-Path $env:TEMP "mlpocr-pending-swap"
    if (Test-Path $pendingSwapDir) { Remove-Item $pendingSwapDir -Recurse -Force -ErrorAction SilentlyContinue }
    $hasPendingSwap = $false

    $setStepState = {
        param([int]$StepIndex, [double]$Percent, [string]$Detail)
        $doneBrush = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.Color]::FromRgb(16, 185, 129)))
        $activeBrush = $window.Resources["TextPrimary"]
        $mutedBrush = $window.Resources["TextMuted"]
        $steps = @(
            @{ Ctrl = $LblInstStep1; Text = "1. Verifying & preparing update package" },
            @{ Ctrl = $LblInstStep2; Text = "2. Installing updated MLPocr modules" },
            @{ Ctrl = $LblInstStep3; Text = "3. Refreshing shortcuts & cleaning old updates" },
            @{ Ctrl = $LblInstStep4; Text = "4. Opening updated MLPocr" }
        )
        for ($si = 0; $si -lt $steps.Count; $si++) {
            $num = $si + 1
            $ctrl = $steps[$si].Ctrl
            if (-not $ctrl) { continue }
            if ($num -lt $StepIndex) {
                $ctrl.Text = "✓ " + $steps[$si].Text
                $ctrl.Foreground = $doneBrush
                $ctrl.FontWeight = [System.Windows.FontWeights]::SemiBold
            } elseif ($num -eq $StepIndex) {
                $ctrl.Text = "⏳ " + $steps[$si].Text
                $ctrl.Foreground = $activeBrush
                $ctrl.FontWeight = [System.Windows.FontWeights]::Bold
            } else {
                $ctrl.Text = "○ " + $steps[$si].Text
                $ctrl.Foreground = $mutedBrush
                $ctrl.FontWeight = [System.Windows.FontWeights]::Normal
            }
        }
        if ($PbInstallAnim) { $PbInstallAnim.Value = [Math]::Max(0, [Math]::Min(100, $Percent)) }
        if ($LblInstallDetail -and $Detail) { $LblInstallDetail.Text = $Detail }
        Pump-UI
    }

    try {
        Show-MainWindowFromTray
        if ($PanelSettingsOverlay) { $PanelSettingsOverlay.Visibility = [System.Windows.Visibility]::Collapsed }
        if ($LblInstallTitle) { $LblInstallTitle.Text = "Installing MLPocr $($Release.Version)..." }
        if ($LblInstallSub) { $LblInstallSub.Text = "Taskbar icon stays active — your updated workspace will appear automatically." }
        if ($PanelInstallingOverlay) { $PanelInstallingOverlay.Visibility = [System.Windows.Visibility]::Visible }

        $pulseDir = 1
        $pulseVal = 0.25
        $pulseTimer = New-Object System.Windows.Threading.DispatcherTimer
        $pulseTimer.Interval = [TimeSpan]::FromMilliseconds(45)
        $pulseTimer.Add_Tick({
            $pulseVal += (0.04 * $pulseDir)
            if ($pulseVal -ge 0.65) { $pulseVal = 0.65; $pulseDir = -1 }
            elseif ($pulseVal -le 0.18) { $pulseVal = 0.18; $pulseDir = 1 }
            if ($ElInstallPulse) { $ElInstallPulse.Opacity = $pulseVal }
            if ($PbInstallAnim -and $PbInstallAnim.Value -lt 96) {
                $PbInstallAnim.Value = [Math]::Min(96, $PbInstallAnim.Value + 0.15)
            }
        }.GetNewClosure())
        $pulseTimer.Start()

        & $setStepState 1 12 "Preparing update package $($Release.Version)..."
        if ($Release.StagedDir -and (Test-Path (Join-Path $Release.StagedDir "MultiPageOCR.ps1"))) {
            $srcFolder = $Release.StagedDir
            Set-HeaderUpdateState -State "Downloading" -Label "Installing $($Release.Version)..."
        } else {
            if (-not $Release -or -not $Release.ZipUrl) {
                throw "Could not find the Windows package in release $($Release.Version). Please download it from GitHub Releases."
            }
            Set-HeaderUpdateState -State "Downloading" -Label "Downloading $($Release.Version)..."
            & $setStepState 1 18 "Downloading MLPocr $($Release.Version)..."
            if (Test-Path $tmpExtract) { Remove-Item $tmpExtract -Recurse -Force -ErrorAction SilentlyContinue }
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $Release.ZipUrl -OutFile $tmpZip -UseBasicParsing
            & $setStepState 1 30 "Extracting update archive..."
            Expand-Archive -Path $tmpZip -DestinationPath $tmpExtract -Force
            $srcFolder = Get-ChildItem -Path $tmpExtract -Filter "MultiPageOCR.ps1" -Recurse | Select-Object -First 1 | ForEach-Object { $_.Directory.FullName }
        }
        if (-not $srcFolder) { throw "Update package was incomplete. Please try again." }

        & $setStepState 2 42 "Copying updated scripts and app resources..."
        $targetDir = $PSScriptRoot
        $payloadFiles = @(Get-ChildItem -Path $srcFolder -File -Recurse)
        $totalFiles = [Math]::Max(1, $payloadFiles.Count)
        $doneCount = 0
        foreach ($pf in $payloadFiles) {
            $relSub = $pf.FullName.Substring($srcFolder.Length).TrimStart('\','/')
            $dstFile = Join-Path $targetDir $relSub
            $dstParent = Split-Path -Parent $dstFile
            if (-not (Test-Path $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }
            $isSameFile = $false
            if (Test-Path $dstFile) {
                try {
                    $hNew = (Get-FileHash $pf.FullName -Algorithm SHA256).Hash
                    $hOld = (Get-FileHash $dstFile -Algorithm SHA256).Hash
                    if ($hNew -eq $hOld) { $isSameFile = $true }
                } catch {}
            }
            if (-not $isSameFile) {
                if ($pf.Name -ieq "MLPocr.exe") {
                    if (-not (Test-Path $pendingExeDir)) { New-Item -ItemType Directory -Path $pendingExeDir -Force | Out-Null }
                    $pendingExePath = Join-Path $pendingExeDir "MLPocr.exe"
                    Copy-Item -Path $pf.FullName -Destination $pendingExePath -Force
                } else {
                    try {
                        Copy-Item -Path $pf.FullName -Destination $dstFile -Force -ErrorAction Stop
                    } catch {
                        # File currently locked by running process (e.g. app-icon.ico / loaded DLL) -> swap post-exit
                        $swapFile = Join-Path $pendingSwapDir $relSub
                        $swapParent = Split-Path -Parent $swapFile
                        if (-not (Test-Path $swapParent)) { New-Item -ItemType Directory -Path $swapParent -Force | Out-Null }
                        Copy-Item -Path $pf.FullName -Destination $swapFile -Force
                        $hasPendingSwap = $true
                    }
                }
            }
            $doneCount++
            $stepPct = 42 + [Math]::Round(($doneCount / [double]$totalFiles) * 30)
            & $setStepState 2 $stepPct "Installed $relSub ($doneCount/$totalFiles)..."
        }

        & $setStepState 3 78 "Refreshing Desktop/Start shortcuts & cleaning old updates..."
        $updatesRoot = Join-Path $script:ConfigDir "updates"
        $null = Update-WindowsAppShortcuts -TargetDir $targetDir -Version ([string]$Release.Version)
        $null = Remove-OldUpdateArtifacts -UpdatesRoot $updatesRoot -CurrentVersion ([string]$Release.Version)
        foreach ($tmpItem in @($tmpZip, $tmpExtract)) {
            if (Test-Path $tmpItem) { Remove-Item $tmpItem -Recurse -Force -ErrorAction SilentlyContinue }
        }
        if (Test-Path $updatesRoot) { Remove-Item $updatesRoot -Recurse -Force -ErrorAction SilentlyContinue }

        & $setStepState 4 100 "Installed $($Release.Version)! Opening updated MLPocr..."
        if ($pulseTimer) { $pulseTimer.Stop(); $pulseTimer = $null }
        if ($ElInstallPulse) { $ElInstallPulse.Opacity = 0.5 }
        Pump-UI
        Start-Sleep -Milliseconds 320

        $updLog = Join-Path $script:ConfigDir "updater.log"
        $swapArg = if ($hasPendingSwap) { $pendingSwapDir } else { "" }
        $updaterScript = New-UpdateInstallScript -SourceDir $targetDir -TargetDir $targetDir -UpdatesRoot "" -TempZip "" -TempDir $(if ($pendingExePath) { $pendingExeDir } else { "" }) -NewVersion ([string]$Release.Version) -WaitProcessId $PID -LogPath $updLog -PendingExePath $pendingExePath -PendingSwapDir $swapArg -FilesAlreadyCopied
        $encodedCmd = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($updaterScript))

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "powershell.exe"
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $encodedCmd"
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
        [void][System.Diagnostics.Process]::Start($psi)

        $script:IsExitRequested = $true
        $window.Close()
    } catch {
        if ($pulseTimer) { try { $pulseTimer.Stop() } catch {} }
        if ($PanelInstallingOverlay) { $PanelInstallingOverlay.Visibility = [System.Windows.Visibility]::Collapsed }
        Set-HeaderUpdateState -State "Available" -Label "Update $($Release.Version)"
        throw
    }
}

function Show-WindowsUpdatePushToast {
    param([Parameter(Mandatory)]$Release, [switch]$ReadyToInstall)
    try {
        $title = if ($ReadyToInstall) { "MLPocr $($Release.Version) Ready to Install" } else { "MLPocr Update Available ($($Release.Version))" }
        $body = if ($ReadyToInstall) { "Downloaded in the background! Click 'Install $($Release.Version)' in the header to update now." } else { "A new version of MLPocr is available (current: v$($script:AppVersion))." }
        if ($script:TrayIcon -and $script:TrayIcon.Visible) {
            $script:TrayIcon.ShowBalloonTip(8000, $title, $body, [System.Windows.Forms.ToolTipIcon]::Info)
            return
        }
        $ni = New-Object System.Windows.Forms.NotifyIcon
        $icoPath = Join-Path $PSScriptRoot "app-icon.ico"
        $memUpdIco = New-MemoryDrawingIcon -Path $icoPath
        $ni.Icon = if ($memUpdIco) { $memUpdIco } else { [System.Drawing.SystemIcons]::Information }
        $ni.Visible = $true
        $cleanup = New-Object System.Windows.Threading.DispatcherTimer
        $cleanup.Interval = [TimeSpan]::FromSeconds(10)
        $cleanup.Tag = $ni
        $ni.Tag = $cleanup
        $cleanup.Add_Tick({
            param($s, $e)
            if ($s) {
                try { $s.Stop() } catch {}
                if ($s.Tag) {
                    try { $s.Tag.Visible = $false; $s.Tag.Dispose() } catch {}
                    $s.Tag = $null
                }
            }
        })
        $ni.Add_BalloonTipClicked({
            param($s, $e)
            if ($s) {
                if ($s.Tag) { try { $s.Tag.Stop() } catch {}; $s.Tag = $null }
                try { $s.Visible = $false; $s.Dispose() } catch {}
            }
            Show-MainWindowFromTray
            $relObj = if ($script:StagedUpdate) { $script:StagedUpdate } else { $script:PendingUpdateRelease }
            if ($relObj) {
                $ans = [System.Windows.MessageBox]::Show($window, "Install MLPocr $($relObj.Version) now?", "Install Update", "YesNo", "Information")
                if ($ans -eq "Yes") {
                    try { Invoke-InstallUpdate -Release $relObj } catch {
                        [System.Windows.MessageBox]::Show($window, "Could not install update automatically: $($_.Exception.Message)", "Update Error", "OK", "Warning") | Out-Null
                    }
                }
            }
        })
        $ni.ShowBalloonTip(8000, $title, $body, [System.Windows.Forms.ToolTipIcon]::Info)
        $cleanup.Start()
    } catch {}
}

function Show-UpdateBannerForRelease {
    param([Parameter(Mandatory)]$Release, [switch]$PushToast, [switch]$ReadyToInstall)
    $script:PendingUpdateRelease = $Release
    # Show update state cleanly inside the top header pill (avoid duplicate below-header banner)
    $PanelUpdateBanner.Visibility = [System.Windows.Visibility]::Collapsed
    if ($ReadyToInstall) {
        Set-HeaderUpdateState -State "Ready" -Label "Install $($Release.Version) ↻" -StatusDetail "Downloaded $($Release.Version) — ready to install"
    } else {
        Set-HeaderUpdateState -State "Available" -Label "Update $($Release.Version)" -StatusDetail "Update available: $($Release.Version)"
    }
    if ($PushToast -and $script:UpdateNotifyEnabled -and ($script:LastNotifiedVersion -ne $Release.Version)) {
        $script:LastNotifiedVersion = $Release.Version
        Save-AppSettings
        Show-WindowsUpdatePushToast -Release $Release -ReadyToInstall:$ReadyToInstall
    }
}

function Start-BackgroundUpdateDownload {
    param([Parameter(Mandatory)]$Release)
    if ($script:UpdateDownloadInProgress -or -not $Release.ZipUrl) { return }
    $verClean = $Release.Version.TrimStart("v", "V")
    $updatesRoot = Join-Path $script:ConfigDir "updates"
    if (-not (Test-Path $updatesRoot)) { New-Item -ItemType Directory -Path $updatesRoot -Force | Out-Null }
    $stagedDir = Join-Path $updatesRoot "staged-v$verClean"
    if (Test-Path (Join-Path $stagedDir "MultiPageOCR.ps1")) {
        $Release.StagedDir = $stagedDir
        $script:StagedUpdate = $Release
        Remove-OldUpdateArtifacts -UpdatesRoot $updatesRoot -KeepVersion $verClean -CurrentVersion $script:AppVersion | Out-Null
        Show-UpdateBannerForRelease -Release $Release -ReadyToInstall -PushToast
        return
    }

    $zipPath = Join-Path $updatesRoot "update-v$verClean.zip"
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force -ErrorAction SilentlyContinue }
    $script:UpdateDownloadInProgress = $true
    $script:PendingUpdateRelease = $Release
    Set-HeaderUpdateState -State "Downloading" -Label "Downloading $($Release.Version)..." -StatusDetail "Downloading $($Release.Version) in background..."

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $dl = New-Object System.Net.WebClient
        $dl.Headers.Add("User-Agent", "MultiPageScreenOCR-Win")
        $dl | Add-Member -NotePropertyName "_RelObj" -NotePropertyValue $Release
        $dl | Add-Member -NotePropertyName "_ZipPath" -NotePropertyValue $zipPath
        $dl | Add-Member -NotePropertyName "_StagedDir" -NotePropertyValue $stagedDir
        $dl | Add-Member -NotePropertyName "_UpdatesRoot" -NotePropertyValue $updatesRoot
        $dl | Add-Member -NotePropertyName "_VerClean" -NotePropertyValue $verClean

        $dl.add_DownloadFileCompleted({
            param($s, $e)
            $script:UpdateDownloadInProgress = $false
            try {
                if ($null -eq $e.Error -and -not $e.Cancelled -and (Test-Path $s._ZipPath)) {
                    $extractTmp = Join-Path $s._UpdatesRoot ("extract-tmp-" + $s._VerClean)
                    if (Test-Path $extractTmp) { Remove-Item $extractTmp -Recurse -Force -ErrorAction SilentlyContinue }
                    Expand-Archive -Path $s._ZipPath -DestinationPath $extractTmp -Force
                    $psHit = Get-ChildItem -Path $extractTmp -Filter "MultiPageOCR.ps1" -Recurse | Select-Object -First 1
                    if ($psHit) {
                        if (Test-Path $s._StagedDir) { Remove-Item $s._StagedDir -Recurse -Force -ErrorAction SilentlyContinue }
                        Move-Item -Path $psHit.Directory.FullName -Destination $s._StagedDir -Force
                    }
                    Remove-Item $extractTmp -Recurse -Force -ErrorAction SilentlyContinue
                    Remove-Item $s._ZipPath -Force -ErrorAction SilentlyContinue
                    Remove-OldUpdateArtifacts -UpdatesRoot $s._UpdatesRoot -KeepVersion $s._VerClean -CurrentVersion $script:AppVersion | Out-Null

                    if (Test-Path (Join-Path $s._StagedDir "MultiPageOCR.ps1")) {
                        $s._RelObj.StagedDir = $s._StagedDir
                        $script:StagedUpdate = $s._RelObj
                        Show-UpdateBannerForRelease -Release $s._RelObj -ReadyToInstall -PushToast
                    } else {
                        Show-UpdateBannerForRelease -Release $s._RelObj -PushToast
                    }
                } else {
                    Set-HeaderUpdateState -State "Available" -Label "Update $($s._RelObj.Version)" -StatusDetail "Update available: $($s._RelObj.Version)"
                }
            } catch {
                Set-HeaderUpdateState -State "Available" -Label "Update $($s._RelObj.Version)" -StatusDetail "Update available: $($s._RelObj.Version)"
            } finally {
                try { $s.Dispose() } catch {}
            }
        })
        $dl.DownloadFileAsync([Uri]::new($Release.ZipUrl), $zipPath)
    } catch {
        $script:UpdateDownloadInProgress = $false
        Show-UpdateBannerForRelease -Release $Release -PushToast
    }
}

function Invoke-ManualUpdateCheck {
    param([switch]$ShowUpToDateBox)
    if ($script:IsStorePackage) {
        if ($ShowUpToDateBox) {
            [System.Windows.MessageBox]::Show($window, "Updates for this app are managed automatically by Microsoft Store.", "Microsoft Store Edition", "OK", "Information") | Out-Null
        }
        return $null
    }
    $LblStatus.Text = "Checking GitHub Releases for updates..."
    Pump-UI
    $rel = Get-LatestGitHubRelease
    $script:LastUpdateCheckUtc = [DateTime]::UtcNow.ToString("o")
    Save-AppSettings
    if (Test-IsNewerVersion -Current $script:AppVersion -Latest $rel.Version) {
        if ($script:AutoUpdateEnabled) {
            Start-BackgroundUpdateDownload -Release $rel
            $LblStatus.Text = "Found $($rel.Version) — downloading in background (see header)."
        } else {
            Show-UpdateBannerForRelease -Release $rel
            $ans = [System.Windows.MessageBox]::Show($window, "New version $($rel.Version) is available (current: v$($script:AppVersion)).`n`nDownload and update automatically now?", "Update Available", "YesNo", "Information")
            if ($ans -eq "Yes") { Invoke-InstallUpdate -Release $rel }
        }
        return $rel
    } else {
        Set-HeaderUpdateState -State "Hidden" -StatusDetail "Up to date (v$($script:AppVersion))"
        $PanelUpdateBanner.Visibility = [System.Windows.Visibility]::Collapsed
        $LblStatus.Text = "You are on the latest version (v$($script:AppVersion))."
        if ($ShowUpToDateBox) {
            [System.Windows.MessageBox]::Show($window, "You are already on the latest version (v$($script:AppVersion)).", "Up to Date", "OK", "Information") | Out-Null
        }
        return $null
    }
}

function Invoke-AppShortcutAction {
    param([string]$ActionId)
    $window.Dispatcher.BeginInvoke([Action]{
        try {
            switch ($ActionId) {
                "QuickSnap" { Invoke-GlobalQuickSnap }
                "TogglePill" { Toggle-FloatingCapturePill }
                "Snap" { $BtnSnapAdd.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent)) }
                "Paste" { Invoke-PasteFromClipboard }
                "RunOcr" { Run-OcrOnQueue }
                "AutoCapture" { $BtnAutoCapture.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent)) }
                "SelectRegion" { $BtnRegion.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent)) }
                "AddImages" { $BtnLoadFiles.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent)) }
                "AddPdf" { $BtnLoadPdf.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent)) }
                "CycleFormat" {
                    $nextFmt = if (-not $script:SavedMarkdownMode -and -not $script:SavedTableMode -and -not $script:SavedMathLatex) { "markdown" } elseif ($script:SavedMarkdownMode) { "table" } elseif ($script:SavedTableMode) { "latex" } else { "unicode" }
                    Set-OutputFormatMode -Mode $nextFmt
                    $LblStatus.Text = "Switched output format to: $nextFmt"
                }
                "ToggleEngine" {
                    $CmbOcrEngine.SelectedIndex = ($CmbOcrEngine.SelectedIndex + 1) % 3
                    $LblStatus.Text = "Switched OCR engine to: $($script:SavedEngineMode)"
                }
                "CopyOut" {
                    if (-not [string]::IsNullOrWhiteSpace($TxtOut.Text) -and (Set-ClipboardSafe -Text $TxtOut.Text)) {
                        $LblStatus.Text = "Copied extracted text to Clipboard!"
                    }
                }
                "SaveOut" {
                    if ($script:SavedMarkdownMode -and $BtnSaveMd) {
                        $BtnSaveMd.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
                    } else {
                        $BtnSaveTxt.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
                    }
                }
                "ClearAll" {
                    Clear-QueueInternal
                    $TxtOut.Clear()
                    Update-OutputStats
                    Update-GuidedHighlight
                    $LblStatus.Text = "Cleared queue and extracted output."
                }
                "Guide" { Show-UserGuideDialog }
            }
        } catch {}
    }) | Out-Null
}

$PanelSettingsOverlay = $window.FindName("PanelSettingsOverlay")
$SettingsBackdrop     = $window.FindName("SettingsBackdrop")
$script:SettingsSubPageInitialized = $false
$script:ActiveSettingsTab = "General"

function Close-SettingsSubPage {
    if ($PanelSettingsOverlay) {
        $PanelSettingsOverlay.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

function Refresh-SettingsSubPageState {
    if (-not $PanelSettingsOverlay) { return }
    try {
        $window.FindName("CmbSetEngine").SelectedIndex = $CmbOcrEngine.SelectedIndex
        $window.FindName("CmbSetFormat").SelectedIndex = if ($script:SavedMarkdownMode) { 1 } elseif ($script:SavedTableMode) { 2 } elseif ($script:SavedMathLatex) { 3 } else { 0 }
        $window.FindName("ChkSetBoostInk").IsChecked = [bool]$ChkBoostInk.IsChecked
        $window.FindName("ChkSetHeaders").IsChecked = [bool]$ChkIncludeHeaders.IsChecked
        $window.FindName("ChkSetStripWm").IsChecked = [bool]$ChkStripWatermarks.IsChecked
        $window.FindName("ChkSetSavePngs").IsChecked = [bool]$ChkSavePngs.IsChecked
        $window.FindName("ChkSetAutoReset").IsChecked = [bool]$ChkAutoResetQueue.IsChecked
        $window.FindName("ChkSetAppend").IsChecked = [bool]$ChkAppendMode.IsChecked

        $window.FindName("CmbSetTheme").SelectedIndex = switch ($script:ThemeMode) { "Light" { 1 } "Dark" { 2 } default { 0 } }
        $window.FindName("CmbSetFontSize").SelectedIndex = if ($script:EditorFontSize -le 12.5) { 0 } elseif ($script:EditorFontSize -le 14.0) { 1 } elseif ($script:EditorFontSize -le 16.0) { 2 } else { 3 }
        $window.FindName("ChkSetGuided").IsChecked = [bool]$script:ShowGuidedHighlights
        $window.FindName("ChkSetTopmost").IsChecked = [bool]$script:AlwaysOnTop

        $window.FindName("LblSetAppVersion").Text = "MLPocr Desktop v$($script:AppVersion) • MIT Open Source • rahool.me"
        $window.FindName("ChkSetPreventSleep").IsChecked = [bool]$script:PreventSleep
        $window.FindName("ChkSetKeepTray").IsChecked = [bool]$script:KeepInTray
        $window.FindName("ChkSetGlobalHotkey").IsChecked = [bool]$script:GlobalHotkeyEnabled
        $window.FindName("ChkSetAppNotify").IsChecked = [bool]$script:UpdateNotifyEnabled
        $window.FindName("ChkSetAutoUpdate").IsChecked = [bool]$script:AutoUpdateEnabled
        if ($script:IsStorePackage) {
            $window.FindName("ChkSetAutoUpdate").IsEnabled = $false
            $window.FindName("BtnSetCheckUpd").IsEnabled = $false
            $window.FindName("BtnSetCreateLinks").IsEnabled = $false
            $window.FindName("LblSetUpdStatus").Text = "Status: Managed automatically via Microsoft Store"
        } else {
            $window.FindName("LblSetUpdStatus").Text = "Status: $($script:UpdateStatusText)"
        }
        $window.FindName("BtnSetInstallNow").Visibility = if (-not $script:IsStorePackage -and $script:StagedUpdate) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }

        $window.FindName("ChkSetWorkNotify").IsChecked = [bool]$script:WorkNotifyEnabled
        $window.FindName("ChkSetUpdateNotify2").IsChecked = [bool]$script:UpdateNotifyEnabled
        $window.FindName("ChkSetWorkSound").IsChecked = [bool]$script:WorkSoundEnabled
        $sldVol = $window.FindName("SldSetVolume")
        $sldVol.Value = $script:WorkSoundVolume
        $sldVol.IsEnabled = [bool]$script:WorkSoundEnabled
        $window.FindName("LblSetVolumePct").Text = "$($script:WorkSoundVolume)%"
    } catch {}
}

function Select-SettingsTab {
    param([string]$TabName = "General")
    $script:ActiveSettingsTab = $TabName
    $tabs = @{
        General       = @{ Btn = $window.FindName("TabGeneral");       Panel = $window.FindName("PanelGeneral") }
        Appearance    = @{ Btn = $window.FindName("TabAppearance");    Panel = $window.FindName("PanelAppearance") }
        Application   = @{ Btn = $window.FindName("TabApplication");   Panel = $window.FindName("PanelApplication") }
        Shortcuts     = @{ Btn = $window.FindName("TabShortcuts");     Panel = $window.FindName("PanelShortcuts") }
        Notifications = @{ Btn = $window.FindName("TabNotifications"); Panel = $window.FindName("PanelNotifications") }
    }
    foreach ($k in $tabs.Keys) {
        $active = ($k -eq $TabName)
        if ($tabs[$k].Panel) { $tabs[$k].Panel.Visibility = if ($active) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed } }
        if ($tabs[$k].Btn) { $tabs[$k].Btn.Style = if ($active) { $window.Resources["BtnPrimary"] } else { $window.Resources["BtnBase"] } }
    }
}

function Initialize-SettingsSubPage {
    if ($script:SettingsSubPageInitialized -or -not $PanelSettingsOverlay) { return }
    $script:SettingsSubPageInitialized = $true

    if ($SettingsBackdrop) {
        $SettingsBackdrop.Add_MouseLeftButtonUp({ Close-SettingsSubPage })
    }
    $window.FindName("BtnSetBack").Add_Click({ Close-SettingsSubPage })
    $window.FindName("BtnSetCloseX").Add_Click({ Close-SettingsSubPage })
    $window.FindName("BtnSetDone").Add_Click({ Close-SettingsSubPage })

    foreach ($tName in @("General","Appearance","Application","Shortcuts","Notifications")) {
        $btn = $window.FindName("Tab$tName")
        if ($btn) {
            $btn.Tag = $tName
            $btn.Add_Click({ param($s,$e) Select-SettingsTab -TabName ([string]$s.Tag) })
        }
    }

    # --- Tab 1: General (all handlers use $s / $window.FindName to remain valid after Initialize-SettingsSubPage returns) ---
    $window.FindName("CmbSetEngine").Add_SelectionChanged({
        param($s, $e)
        if ($PanelSettingsOverlay.Visibility -ne [System.Windows.Visibility]::Visible) { return }
        if ($s.SelectedIndex -ge 0) { $CmbOcrEngine.SelectedIndex = $s.SelectedIndex }
    })
    $window.FindName("CmbSetFormat").Add_SelectionChanged({
        param($s, $e)
        if ($PanelSettingsOverlay.Visibility -ne [System.Windows.Visibility]::Visible) { return }
        $f = switch ($s.SelectedIndex) { 1 { "markdown" } 2 { "table" } 3 { "latex" } default { "unicode" } }
        Set-OutputFormatMode -Mode $f
    })
    $window.FindName("BtnSetVisionCfg").Add_Click({
        if (Show-AiVisionConfigDialog) {
            if ($CmbOcrEngine.SelectedIndex -eq 1) {
                $window.FindName("CmbSetEngine").SelectedIndex = 0
                $CmbOcrEngine.SelectedIndex = 0
            }
            Update-VisionStatusUI
        }
    })

    $window.FindName("ChkSetBoostInk").Add_Click({ param($s,$e) $ChkBoostInk.IsChecked = [bool]$s.IsChecked })
    $window.FindName("ChkSetHeaders").Add_Click({ param($s,$e) $ChkIncludeHeaders.IsChecked = [bool]$s.IsChecked })
    $window.FindName("ChkSetStripWm").Add_Click({ param($s,$e) $ChkStripWatermarks.IsChecked = [bool]$s.IsChecked })
    $window.FindName("ChkSetSavePngs").Add_Click({ param($s,$e) $ChkSavePngs.IsChecked = [bool]$s.IsChecked })
    $window.FindName("ChkSetAutoReset").Add_Click({ param($s,$e) $ChkAutoResetQueue.IsChecked = [bool]$s.IsChecked })
    $window.FindName("ChkSetAppend").Add_Click({ param($s,$e) $ChkAppendMode.IsChecked = [bool]$s.IsChecked })

    $window.FindName("BtnSetGuide").Add_Click({ Show-UserGuideDialog })
    $window.FindName("BtnSetWhatsNew").Add_Click({ Show-WhatsNewDialog })
    $window.FindName("BtnSetHelp").Add_Click({ Show-HelpSupportDialog })
    $window.FindName("BtnSetPrivacy").Add_Click({ Show-PrivacyDialog })

    # --- Tab 2: Appearance ---
    $window.FindName("CmbSetTheme").Add_SelectionChanged({
        param($s, $e)
        if ($PanelSettingsOverlay.Visibility -ne [System.Windows.Visibility]::Visible) { return }
        $m = switch ($s.SelectedIndex) { 1 { "Light" } 2 { "Dark" } default { "Auto" } }
        Apply-Theme $m
    })
    $window.FindName("BtnSetThemeAuto").Add_Click({ $window.FindName("CmbSetTheme").SelectedIndex = 0; Apply-Theme "Auto" })
    $window.FindName("BtnSetThemeLight").Add_Click({ $window.FindName("CmbSetTheme").SelectedIndex = 1; Apply-Theme "Light" })
    $window.FindName("BtnSetThemeDark").Add_Click({ $window.FindName("CmbSetTheme").SelectedIndex = 2; Apply-Theme "Dark" })

    $window.FindName("CmbSetFontSize").Add_SelectionChanged({
        param($s, $e)
        if ($PanelSettingsOverlay.Visibility -ne [System.Windows.Visibility]::Visible) { return }
        $script:EditorFontSize = switch ($s.SelectedIndex) { 0 { 12.0 } 2 { 15.0 } 3 { 17.0 } default { 13.5 } }
        Sync-AppearanceSettings
        Save-AppSettings
    })
    $window.FindName("ChkSetGuided").Add_Click({
        param($s, $e)
        $script:ShowGuidedHighlights = [bool]$s.IsChecked
        Sync-AppearanceSettings
        Save-AppSettings
    })
    $window.FindName("ChkSetTopmost").Add_Click({
        param($s, $e)
        $script:AlwaysOnTop = [bool]$s.IsChecked
        Sync-AppearanceSettings
        Save-AppSettings
    })

    # --- Tab 3: Application ---
    $window.FindName("BtnSetAbout").Add_Click({ Show-AboutDialog })
    $window.FindName("BtnSetReleases").Add_Click({ Start-Process "https://github.com/rawh00l/multi-page-screen-ocr/blob/main/DOWNLOADS.md" })
    $btnRateStore = $window.FindName("BtnSetRateStore")
    if ($btnRateStore) {
        $btnRateStore.Add_Click({
            try { Start-Process "ms-windows-store://review/?ProductId=9pppq0kt4zn6" }
            catch { try { Start-Process "https://apps.microsoft.com/detail/9pppq0kt4zn6" } catch {} }
        })
    }

    $window.FindName("ChkSetPreventSleep").Add_Click({ param($s,$e) $script:PreventSleep = [bool]$s.IsChecked; Sync-KeepAwakeState; Save-AppSettings })
    $window.FindName("ChkSetKeepTray").Add_Click({ param($s,$e) $script:KeepInTray = [bool]$s.IsChecked; Sync-SystemTrayIcon; Save-AppSettings })
    $window.FindName("ChkSetGlobalHotkey").Add_Click({
        param($s, $e)
        $script:GlobalHotkeyEnabled = [bool]$s.IsChecked
        Sync-GlobalQuickSnapHotkey
        Save-AppSettings
    })
    $window.FindName("ChkSetAutoUpdate").Add_Click({ param($s,$e) $script:AutoUpdateEnabled = [bool]$s.IsChecked; Save-AppSettings })

    $window.FindName("BtnSetCheckUpd").Add_Click({
        try {
            $null = Invoke-ManualUpdateCheck -ShowUpToDateBox
            Refresh-SettingsSubPageState
        } catch {
            $lbl = $window.FindName("LblSetUpdStatus")
            if ($lbl) { $lbl.Text = "Status: Could not check for updates right now." }
        }
    })
    $window.FindName("BtnSetInstallNow").Add_Click({
        $rel = if ($script:StagedUpdate) { $script:StagedUpdate } else { $script:PendingUpdateRelease }
        if ($rel) {
            Close-SettingsSubPage
            Invoke-InstallUpdate -Release $rel
        }
    })
    $window.FindName("BtnSetCleanUpd").Add_Click({
        $count = Remove-OldUpdateArtifacts -CurrentVersion $script:AppVersion
        $script:StagedUpdate = $null
        Set-HeaderUpdateState -State "Hidden" -StatusDetail "Up to date (cleaned $count item(s))"
        Refresh-SettingsSubPageState
        [System.Windows.MessageBox]::Show($window, "Removed $count cached update file(s)/folder(s) from your PC.", "Update Cache Cleaned", "OK", "Information") | Out-Null
    })

    # --- Tab 4: Shortcuts ---
    $pnlRows = $window.FindName("PanelShortcutRows")
    $shortcutList = @(
        @{ Id="QuickSnap";    Key="Ctrl + Shift + O"; Title="Global Quick-Snap & Copy";   Desc="Works anywhere on Windows — crop, OCR & copy silently" },
        @{ Id="TogglePill";   Key="Ctrl + Shift + F"; Title="Toggle Floating Capture Pill"; Desc="Always-on-top mini bar for manual repeat area snaps" },
        @{ Id="Snap";         Key="Ctrl + Shift + S"; Title="Snap Screen Area (3s)";      Desc="Capture a single screen shot into queue" },
        @{ Id="Paste";        Key="Ctrl + V";         Title="Paste Clipboard Image";      Desc="Import screenshot(s) from Windows clipboard" },
        @{ Id="RunOcr";       Key="Ctrl + Enter";     Title="Extract Text";               Desc="Extract text from queued items & copy" },
        @{ Id="AutoCapture";  Key="Ctrl + Shift + A"; Title="Start Auto-Capture Slides";  Desc="Auto-turn pages & extract multi-page slides" },
        @{ Id="SelectRegion"; Key="Ctrl + Shift + R"; Title="Select Slide / PDF Region";  Desc="Draw custom screen capture rectangle" },
        @{ Id="AddImages";    Key="Ctrl + O";         Title="Add Image Files...";         Desc="Pick PNG, JPG, or WebP files into queue" },
        @{ Id="AddPdf";       Key="Ctrl + Shift + P"; Title="Add Local PDF File...";      Desc="Render & queue multi-page PDF locally" },
        @{ Id="CycleFormat";  Key="Ctrl + M";         Title="Switch Output Format";       Desc="Cycle Normal / Markdown / Table / LaTeX" },
        @{ Id="ToggleEngine"; Key="Ctrl + E";         Title="Switch OCR Engine";          Desc="Cycle Smart Auto / Local Hardware / AI Vision" },
        @{ Id="CopyOut";      Key="Ctrl + Shift + C"; Title="Copy Extracted Output";      Desc="Copy all extracted text to clipboard" },
        @{ Id="SaveOut";      Key="Ctrl + S";         Title="Save Output (.md / .txt)";   Desc="Export output file immediately" },
        @{ Id="ClearAll";     Key="Ctrl + Shift + L"; Title="Clear Queue & Output";       Desc="Reset queue and text area" },
        @{ Id="Guide";        Key="F1";               Title="Open Complete User Guide";   Desc="Read step-by-step instructions" }
    )
    foreach ($sc in $shortcutList) {
        $rowCard = New-Object System.Windows.Controls.Border
        $rowCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SubBg")
        $rowCard.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrushCol")
        $rowCard.BorderThickness = New-Object System.Windows.Thickness(1)
        $rowCard.CornerRadius = New-Object System.Windows.CornerRadius(9)
        $rowCard.Padding = New-Object System.Windows.Thickness(11, 7, 11, 7)
        $rowCard.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)

        $g = New-Object System.Windows.Controls.Grid
        $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = New-Object System.Windows.GridLength(140)
        $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = [System.Windows.GridLength]::Auto
        $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)

        $kb = New-Object System.Windows.Controls.Border
        $kb.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "BadgeBg")
        $kb.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrushCol")
        $kb.BorderThickness = New-Object System.Windows.Thickness(1)
        $kb.CornerRadius = New-Object System.Windows.CornerRadius(6)
        $kb.Padding = New-Object System.Windows.Thickness(8, 3, 8, 3)
        $kb.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
        $kb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $kt = New-Object System.Windows.Controls.TextBlock
        $kt.Text = $sc.Key; $kt.FontWeight = [System.Windows.FontWeights]::Bold; $kt.FontSize = 11
        $kt.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "BadgeFg")
        $kb.Child = $kt
        [System.Windows.Controls.Grid]::SetColumn($kb, 0)
        $g.Children.Add($kb) | Out-Null

        $infoSp = New-Object System.Windows.Controls.StackPanel
        $infoSp.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $infoSp.Margin = New-Object System.Windows.Thickness(8, 0, 10, 0)
        $t1 = New-Object System.Windows.Controls.TextBlock; $t1.Text = $sc.Title; $t1.FontWeight = [System.Windows.FontWeights]::SemiBold; $t1.FontSize = 12.5
        $t2 = New-Object System.Windows.Controls.TextBlock; $t2.Text = $sc.Desc; $t2.FontSize = 11
        $t2.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "TextMuted")
        $infoSp.Children.Add($t1) | Out-Null; $infoSp.Children.Add($t2) | Out-Null
        [System.Windows.Controls.Grid]::SetColumn($infoSp, 1)
        $g.Children.Add($infoSp) | Out-Null

        $runBtn = New-Object System.Windows.Controls.Button
        $runBtn.Content = "Run ▸"
        $runBtn.Style = $window.Resources["BtnBase"]
        $runBtn.Padding = New-Object System.Windows.Thickness(12, 4, 12, 4)
        $runBtn.Tag = $sc.Id
        $runBtn.Add_Click({
            param($s,$e)
            $actId = [string]$s.Tag
            Close-SettingsSubPage
            Invoke-AppShortcutAction -ActionId $actId
        })
        [System.Windows.Controls.Grid]::SetColumn($runBtn, 2)
        $g.Children.Add($runBtn) | Out-Null

        $rowCard.Child = $g
        $pnlRows.Children.Add($rowCard) | Out-Null
    }

    $window.FindName("BtnSetCreateLinks").Add_Click({
        $ok = Update-WindowsAppShortcuts -TargetDir $PSScriptRoot -Version $script:AppVersion
        if ($ok) {
            [System.Windows.MessageBox]::Show($window, "Desktop and Start Menu shortcuts for MLPocr.exe updated successfully.", "Shortcuts Created", "OK", "Information") | Out-Null
        } else {
            [System.Windows.MessageBox]::Show($window, "Could not update Desktop/Start Menu shortcuts.", "Shortcut Error", "OK", "Warning") | Out-Null
        }
    })
    $window.FindName("BtnSetOpenCaptures").Add_Click({
        $capDir = $script:CapturesRoot
        if (-not (Test-Path $capDir)) { New-Item -ItemType Directory -Path $capDir -Force | Out-Null }
        Start-Process explorer.exe $capDir
    })
    $window.FindName("BtnSetOpenConfig").Add_Click({
        if (-not (Test-Path $script:ConfigDir)) { New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null }
        Start-Process explorer.exe $script:ConfigDir
    })

    # --- Tab 5: Notifications & Sound ---
    $window.FindName("ChkSetWorkNotify").Add_Click({
        param($s, $e)
        $script:WorkNotifyEnabled = [bool]$s.IsChecked
        Save-AppSettings
    })
    $window.FindName("ChkSetAppNotify").Add_Click({
        param($s, $e)
        $script:UpdateNotifyEnabled = [bool]$s.IsChecked
        $c2 = $window.FindName("ChkSetUpdateNotify2")
        if ($c2) { $c2.IsChecked = $script:UpdateNotifyEnabled }
        Save-AppSettings
    })
    $window.FindName("ChkSetUpdateNotify2").Add_Click({
        param($s, $e)
        $script:UpdateNotifyEnabled = [bool]$s.IsChecked
        $c1 = $window.FindName("ChkSetAppNotify")
        if ($c1) { $c1.IsChecked = $script:UpdateNotifyEnabled }
        Save-AppSettings
    })
    $window.FindName("ChkSetWorkSound").Add_Click({
        param($s, $e)
        $script:WorkSoundEnabled = [bool]$s.IsChecked
        $sv = $window.FindName("SldSetVolume")
        if ($sv) { $sv.IsEnabled = $script:WorkSoundEnabled }
        Save-AppSettings
    })
    $window.FindName("SldSetVolume").Add_ValueChanged({
        param($s, $e)
        if ($PanelSettingsOverlay.Visibility -ne [System.Windows.Visibility]::Visible) { return }
        $v = [int][Math]::Round($s.Value)
        $script:WorkSoundVolume = $v
        $lv = $window.FindName("LblSetVolumePct")
        if ($lv) { $lv.Text = "$v%" }
        Save-AppSettings
    })
    $window.FindName("BtnSetTestSound").Add_Click({
        if ($script:WorkSoundEnabled -and $script:WorkSoundVolume -gt 0) {
            Invoke-PlayNotificationChime -VolumePercent $script:WorkSoundVolume
        }
        Invoke-WorkCompleteNotify -CustomTitle "MLPocr — Test Notification" -CustomBody "Completion alerts & volume ($($script:WorkSoundVolume)%) are active!"
    })
}

function Show-SettingsDialog {
    param([ValidateSet("General","Appearance","Application","Shortcuts","Notifications")][string]$InitialTab = "General")
    Initialize-SettingsSubPage
    Refresh-SettingsSubPageState
    Select-SettingsTab -TabName $InitialTab
    if ($PanelSettingsOverlay) {
        $PanelSettingsOverlay.Visibility = [System.Windows.Visibility]::Visible
    }
}

Sync-AppearanceSettings

$BtnWhatsNew.Add_Click({ Show-WhatsNewDialog })
$BtnSettings.Add_Click({ Show-SettingsDialog -InitialTab "General" })

if ($BtnHeaderUpdate) {
    $BtnHeaderUpdate.Add_Click({
        if ($script:UpdateDownloadInProgress) {
            $LblStatus.Text = "Background update download in progress — 'Install' will appear once finished."
            return
        }
        $rel = if ($script:StagedUpdate) { $script:StagedUpdate } else { $script:PendingUpdateRelease }
        if ($rel) {
            try {
                Invoke-InstallUpdate -Release $rel
            } catch {
                [System.Windows.MessageBox]::Show($window, "Could not install update: $($_.Exception.Message)", "Update Error", "OK", "Warning") | Out-Null
            }
        }
    })
}

$BtnUpdateBannerNow.Add_Click({
    $rel = if ($script:StagedUpdate) { $script:StagedUpdate } else { $script:PendingUpdateRelease }
    if ($rel) {
        try {
            Invoke-InstallUpdate -Release $rel
        } catch {
            [System.Windows.MessageBox]::Show($window, "Could not install update: $($_.Exception.Message)", "Update Error", "OK", "Warning") | Out-Null
        }
    }
})

$BtnUpdateBannerDismiss.Add_Click({
    $PanelUpdateBanner.Visibility = [System.Windows.Visibility]::Collapsed
})

$window.Add_PreviewKeyDown({
    param($s, $e)
    $mods = [System.Windows.Input.Keyboard]::Modifiers
    $ctrl = ($mods -band [System.Windows.Input.ModifierKeys]::Control) -ne 0
    $shift = ($mods -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0
    $inText = ([System.Windows.Input.Keyboard]::FocusedElement -is [System.Windows.Controls.Primitives.TextBoxBase])

    if ($e.Key -eq [System.Windows.Input.Key]::Escape -and $PanelSettingsOverlay -and $PanelSettingsOverlay.Visibility -eq [System.Windows.Visibility]::Visible) {
        $e.Handled = $true; Close-SettingsSubPage; return
    }
    if ($e.Key -eq [System.Windows.Input.Key]::F1) {
        $e.Handled = $true; Show-UserGuideDialog
    } elseif ($ctrl -and $e.Key -eq [System.Windows.Input.Key]::OemComma) {
        $e.Handled = $true; Show-SettingsDialog -InitialTab "General"
    } elseif ($ctrl -and $e.Key -eq [System.Windows.Input.Key]::Enter) {
        if ($script:Queue.Count -gt 0) { $e.Handled = $true; Run-OcrOnQueue }
    } elseif ($ctrl -and $shift -and $e.Key -eq [System.Windows.Input.Key]::S) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "Snap"
    } elseif ($ctrl -and $shift -and $e.Key -eq [System.Windows.Input.Key]::F) {
        if (-not $script:PillHotkeyRegistered) {
            $e.Handled = $true; Toggle-FloatingCapturePill
        }
    } elseif ($ctrl -and $shift -and $e.Key -eq [System.Windows.Input.Key]::A) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "AutoCapture"
    } elseif ($ctrl -and $shift -and $e.Key -eq [System.Windows.Input.Key]::R) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "SelectRegion"
    } elseif ($ctrl -and $shift -and $e.Key -eq [System.Windows.Input.Key]::P) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "AddPdf"
    } elseif ($ctrl -and -not $shift -and $e.Key -eq [System.Windows.Input.Key]::O) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "AddImages"
    } elseif ($ctrl -and -not $shift -and $e.Key -eq [System.Windows.Input.Key]::M) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "CycleFormat"
    } elseif ($ctrl -and -not $shift -and $e.Key -eq [System.Windows.Input.Key]::E) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "ToggleEngine"
    } elseif ($ctrl -and $shift -and $e.Key -eq [System.Windows.Input.Key]::C) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "CopyOut"
    } elseif ($ctrl -and -not $shift -and $e.Key -eq [System.Windows.Input.Key]::S) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "SaveOut"
    } elseif ($ctrl -and $shift -and $e.Key -eq [System.Windows.Input.Key]::L) {
        $e.Handled = $true; Invoke-AppShortcutAction -ActionId "ClearAll"
    } elseif ($ctrl -and -not $shift -and $e.Key -eq [System.Windows.Input.Key]::V -and -not $inText) {
        $e.Handled = $true; Invoke-PasteFromClipboard
    }
})

# Startup: cleanup old updates, show What's New on upgrade, check & background-download updates if Auto-Update is ON
$window.Add_ContentRendered({
    Update-GuidedHighlight
    Remove-OldUpdateArtifacts -CurrentVersion $script:AppVersion | Out-Null
    if ($script:FloatingPillEnabled) {
        Show-FloatingCapturePill
    }

    if ($script:LastSeenVersion -ne $script:AppVersion) {
        $script:LastSeenVersion = $script:AppVersion
        Save-AppSettings
        $window.Dispatcher.BeginInvoke([Action]{
            try {
                if ([System.Windows.MessageBox]::Show($window, "MLPocr upgraded to v$($script:AppVersion)!`n`n• Native Searchable PDF Export (invisible Ctrl+F text layer)`n• Built-in Offline QR Code & Barcode Scanner`n• Android Compare Photo, Smart Edge Crop & Devanagari Pack`n`nOpen 'What's New' now?", "Welcome to MLPocr v$($script:AppVersion)", "YesNo", "Information") -eq "Yes") {
                    Show-WhatsNewDialog
                }
            } catch {}
        }) | Out-Null
    }

    if ($script:IsStorePackage -or -not ($script:AutoUpdateEnabled -or $script:UpdateNotifyEnabled)) { return }

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object System.Net.WebClient
        $wc.Headers.Add("Accept", "application/vnd.github+json")
        $wc.Headers.Add("User-Agent", "MultiPageScreenOCR-Win")
        $wc.add_DownloadStringCompleted({
            param($s, $e)
            try {
                if ($null -eq $e.Error -and -not $e.Cancelled -and -not [string]::IsNullOrWhiteSpace($e.Result)) {
                    $resp = $e.Result | ConvertFrom-Json
                    $zipAsset = Select-WindowsReleaseZipAsset -Assets $resp.assets
                    $rel = @{
                        Version = [string]$resp.tag_name
                        Notes   = [string]$resp.body
                        ZipUrl  = if ($zipAsset) { [string]$zipAsset.browser_download_url } else { $null }
                        HtmlUrl = [string]$resp.html_url
                    }
                    $script:LastUpdateCheckUtc = [DateTime]::UtcNow.ToString("o")
                    Save-AppSettings
                    if (-not [string]::IsNullOrWhiteSpace($rel.Version) -and (Test-IsNewerVersion -Current $script:AppVersion -Latest $rel.Version)) {
                        if ($script:AutoUpdateEnabled -and $rel.ZipUrl) {
                            Start-BackgroundUpdateDownload -Release $rel
                        } elseif ($script:UpdateNotifyEnabled) {
                            Show-UpdateBannerForRelease -Release $rel -PushToast
                        }
                    }
                }
            } catch {} finally {
                try { $s.Dispose() } catch {}
            }
        })
        $wc.DownloadStringAsync([Uri]::new("https://api.github.com/repos/rawh00l/multi-page-screen-ocr/releases/latest"))
    } catch {}
})

$window.Dispatcher.add_UnhandledException({
    param($sender, $e)
    $e.Handled = $true
    $rawMsg = if ($e.Exception) { $e.Exception.Message } else { "Unknown UI error" }
    $friendlyMsg = Format-FriendlyOcrError -RawMessage $rawMsg
    try {
        $LblStatus.Text = $friendlyMsg
        if (-not (Test-Path $script:ConfigDir)) { New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null }
        "[$(Get-Date -Format s)] DispatcherUnhandled: $($e.Exception.ToString())" | Add-Content -Path (Join-Path $script:ConfigDir "last-error.log") -Encoding UTF8
    } catch {}
    [System.Windows.MessageBox]::Show($window, $friendlyMsg, "Something Went Wrong", "OK", "Warning") | Out-Null
})

$window.Add_Closing({
    param($s, $e)
    if ($script:KeepInTray -and -not $script:IsExitRequested) {
        $e.Cancel = $true
        $window.Hide()
        if ($script:TrayIcon) {
            try {
                $script:TrayIcon.ShowBalloonTip(3500, "MLPocr is kept in System Tray", "Click the tray icon anytime for instant Snap, Paste, or Settings — right-click to Exit.", [System.Windows.Forms.ToolTipIcon]::Info)
            } catch {}
        }
    }
})

$window.Add_Closed({
    Unregister-GlobalQuickSnapHotkey
    Set-PreventSleepState -Enabled $false
    if ($script:FloatingPillWindow) {
        try { $script:FloatingPillWindow.Close() } catch {}
        $script:FloatingPillWindow = $null
    }
    if ($script:TrayIcon) {
        try {
            $script:TrayIcon.Visible = $false
            $script:TrayIcon.Dispose()
        } catch {}
        $script:TrayIcon = $null
    }
    Clear-QueueInternal
    Clear-LastSnapshots
    if ($script:UserPrefHandler) {
        try { [Microsoft.Win32.SystemEvents]::remove_UserPreferenceChanged($script:UserPrefHandler) } catch {}
        $script:UserPrefHandler = $null
    }
    if ($script:WindowBigIcon) { try { $script:WindowBigIcon.Dispose() } catch {}; $script:WindowBigIcon = $null }
    if ($script:WindowSmallIcon) { try { $script:WindowSmallIcon.Dispose() } catch {}; $script:WindowSmallIcon = $null }
})

$script:UserPrefHandler = [Microsoft.Win32.UserPreferenceChangedEventHandler]{
    param($s, $e)
    if ($script:ThemeMode -eq "Auto" -and $window) {
        try {
            $null = $window.Dispatcher.BeginInvoke([Action]{
                if ($script:ThemeMode -eq "Auto") { Apply-Theme "Auto" }
            })
        } catch {}
    }
}
try { [Microsoft.Win32.SystemEvents]::add_UserPreferenceChanged($script:UserPrefHandler) } catch {}

[void]$window.ShowDialog()
