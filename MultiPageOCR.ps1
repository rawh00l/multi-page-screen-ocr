# Multi-Page Screen & Image OCR Extractor (Modern WPF Edition v1.1)
# DPI-safe, Auto/Light/Dark themed Windows 10/11 desktop app powered by Windows.Media.Ocr

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
. (Join-Path $PSScriptRoot "ocr-core.ps1")
if (Test-Path (Join-Path $PSScriptRoot "vision-ocr.ps1")) { . (Join-Path $PSScriptRoot "vision-ocr.ps1") }

[NativeInput]::SetProcessDPIAware() | Out-Null
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:OcrEngine = Get-WindowsOcrEngine
if (-not $script:OcrEngine) {
    [System.Windows.Forms.MessageBox]::Show("Windows OCR Engine could not be initialized on this system.", "Error", "OK", "Error") | Out-Null
    exit 1
}

$script:AppVersion = "1.8.1"
$script:Queue = New-Object System.Collections.Generic.List[hashtable]
$script:LastSnapshots = New-Object System.Collections.Generic.List[hashtable]
$script:CompareIdx = 0
$script:SelectedRegion = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$script:PendingUpdateRelease = $null

# Persist lightweight preferences (Theme, OCR Engine, Boost Ink, Page Headers, AI Vision, Update Notifications)
$script:ConfigDir = Join-Path $env:LOCALAPPDATA "MultiPageScreenOCR"
$script:ConfigPath = Join-Path $script:ConfigDir "settings.json"
$script:ThemeMode = "Auto"
$script:SavedEngineMode = "Standard"
$script:SavedBoostInk = $false
$script:SavedIncludeHeaders = $false
$script:SavedMathLatex = $false
$script:SavedTableMode = $false
$script:SavedMarkdownMode = $false
$script:VisionProvider = "Gemini"
$script:VisionApiKey = ""
$script:VisionEndpoint = "http://localhost:11434/v1/chat/completions"
$script:VisionModel = "llama3.2-vision"
$script:UpdateNotifyEnabled = $true
$script:LastUpdateCheckUtc = ""
$script:LastNotifiedVersion = ""
$script:LastSeenVersion = ""
$script:RegionPickedByUser = $false
if (Test-Path $script:ConfigPath) {
    try {
        $cfg = Get-Content -Raw $script:ConfigPath | ConvertFrom-Json
        if ($cfg.theme -in @("Auto", "Light", "Dark")) { $script:ThemeMode = $cfg.theme }
        if ($cfg.visionProvider -in @("Gemini", "Custom")) { $script:VisionProvider = $cfg.visionProvider }
        if ($null -ne $cfg.visionKey) { $script:VisionApiKey = [string]$cfg.visionKey }
        if ($cfg.engine -eq "Vision") {
            $script:SavedEngineMode = "Vision"
        } elseif ($cfg.engine -eq "Handwriting") {
            $script:SavedEngineMode = if (-not [string]::IsNullOrWhiteSpace($script:VisionApiKey)) { "Vision" } else { "Standard" }
        } else {
            $script:SavedEngineMode = "Standard"
        }
        if ($null -ne $cfg.boostInk) { $script:SavedBoostInk = [bool]$cfg.boostInk }
        if ($null -ne $cfg.includeHeaders) { $script:SavedIncludeHeaders = [bool]$cfg.includeHeaders }
        if ($null -ne $cfg.mathLatex) { $script:SavedMathLatex = [bool]$cfg.mathLatex }
        if ($null -ne $cfg.tableMode) { $script:SavedTableMode = [bool]$cfg.tableMode }
        if ($null -ne $cfg.markdownMode) { $script:SavedMarkdownMode = [bool]$cfg.markdownMode }
        if (-not [string]::IsNullOrWhiteSpace($cfg.visionEndpoint)) { $script:VisionEndpoint = [string]$cfg.visionEndpoint }
        if (-not [string]::IsNullOrWhiteSpace($cfg.visionModel)) { $script:VisionModel = [string]$cfg.visionModel }
        if ($null -ne $cfg.updateNotify) { $script:UpdateNotifyEnabled = [bool]$cfg.updateNotify }
        if (-not [string]::IsNullOrWhiteSpace($cfg.lastUpdateCheckUtc)) { $script:LastUpdateCheckUtc = [string]$cfg.lastUpdateCheckUtc }
        if (-not [string]::IsNullOrWhiteSpace($cfg.lastNotifiedVersion)) { $script:LastNotifiedVersion = [string]$cfg.lastNotifiedVersion }
        if (-not [string]::IsNullOrWhiteSpace($cfg.lastSeenVersion)) { $script:LastSeenVersion = [string]$cfg.lastSeenVersion }
    } catch {}
}

function Save-AppSettings {
    try {
        if (-not (Test-Path $script:ConfigDir)) { New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null }
        @{
            theme               = $script:ThemeMode
            engine              = $script:SavedEngineMode
            boostInk            = $script:SavedBoostInk
            includeHeaders      = $script:SavedIncludeHeaders
            mathLatex           = $script:SavedMathLatex
            tableMode           = $script:SavedTableMode
            markdownMode        = $script:SavedMarkdownMode
            visionProvider      = $script:VisionProvider
            visionKey           = $script:VisionApiKey
            visionEndpoint      = $script:VisionEndpoint
            visionModel         = $script:VisionModel
            updateNotify        = $script:UpdateNotifyEnabled
            lastUpdateCheckUtc  = $script:LastUpdateCheckUtc
            lastNotifiedVersion = $script:LastNotifiedVersion
            lastSeenVersion     = $script:LastSeenVersion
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
    $overlay.BackColor = [System.Drawing.Color]::Black
    $overlay.Opacity = 0.28
    $overlay.Cursor = [System.Windows.Forms.Cursors]::Cross
    $overlay.ShowInTaskbar = $false

    $script:dragStart = $null
    $script:dragRect = [System.Drawing.Rectangle]::Empty
    $script:picked = $null

    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = "Drag a rectangle over the Slide / PDF area (Press ESC to cancel)"
    $hint.ForeColor = [System.Drawing.Color]::Yellow
    $hint.BackColor = [System.Drawing.Color]::Black
    $hint.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
    $hint.AutoSize = $true
    $hint.Location = New-Object System.Drawing.Point(32, 32)
    $overlay.Controls.Add($hint)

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
            $now = [Environment]::TickCount
            if (($now - $script:lastPaintTick) -ge 28) {
                $script:lastPaintTick = $now
                $overlay.Invalidate()
            }
        }
    })
    $overlay.Add_Paint({
        param($s, $e)
        if ($script:dragRect.Width -gt 4 -and $script:dragRect.Height -gt 4) {
            $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::Lime, 3)
            $fill = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(70, 0, 255, 120))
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
        Width="1080" Height="780" MinWidth="920" MinHeight="660"
        WindowStartupLocation="CenterScreen"
        Background="{DynamicResource AppBg}" Foreground="{DynamicResource TextPrimary}"
        FontFamily="Segoe UI Variable, Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
    <SolidColorBrush x:Key="AppBg" Color="#F6F8FB"/>
    <SolidColorBrush x:Key="CardBg" Color="#FFFFFF"/>
    <SolidColorBrush x:Key="SubBg" Color="#F8FAFC"/>
    <SolidColorBrush x:Key="InputBg" Color="#FFFFFF"/>
    <SolidColorBrush x:Key="BorderBrushCol" Color="#D9E1EC"/>
    <SolidColorBrush x:Key="TextPrimary" Color="#111419"/>
    <SolidColorBrush x:Key="TextHeading" Color="#0067B8"/>
    <SolidColorBrush x:Key="TextMuted" Color="#526074"/>
    <SolidColorBrush x:Key="BadgeBg" Color="#EAF3FC"/>
    <SolidColorBrush x:Key="BadgeFg" Color="#0067B8"/>

    <Style x:Key="CardStyle" TargetType="Border">
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="14"/>
      <Setter Property="Padding" Value="18,14"/>
    </Style>
    <Style x:Key="BtnBase" TargetType="Button">
      <Setter Property="Padding" Value="16,7"/>
      <Setter Property="FontSize" Value="13"/>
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
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="15" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Opacity" Value="0.88"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="bd" Property="Opacity" Value="0.42"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnPrimary" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#0078D4"/>
      <Setter Property="BorderBrush" Value="#0067B8"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="BtnSuccess" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#0078D4"/>
      <Setter Property="BorderBrush" Value="#0585E7"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="BtnTeal" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#0078D4"/>
      <Setter Property="BorderBrush" Value="#0067B8"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="BtnDark" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#0F2D52"/>
      <Setter Property="BorderBrush" Value="#1E4B85"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="BtnDanger" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="{DynamicResource SubBg}"/>
      <Setter Property="BorderBrush" Value="#F87171"/>
      <Setter Property="Foreground" Value="#EF4444"/>
    </Style>
    <Style x:Key="BtnNav" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#181F30"/>
      <Setter Property="BorderBrush" Value="#2A344B"/>
      <Setter Property="Foreground" Value="#F3F5F8"/>
      <Setter Property="Padding" Value="13,5"/>
      <Setter Property="FontSize" Value="12.5"/>
    </Style>
    <Style x:Key="InputBox" TargetType="TextBox">
      <Setter Property="Padding" Value="8,5"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header Bar -->
    <Border Grid.Row="0" Background="#090B10" BorderBrush="#1F273B" BorderThickness="0,0,0,1" Padding="20,12">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <Border Background="#0078D4" CornerRadius="14" Padding="12,4" Margin="0,0,12,0" VerticalAlignment="Center">
            <TextBlock Text="MLPocr" Foreground="White" FontWeight="Bold" FontSize="13.5"/>
          </Border>
          <StackPanel>
            <TextBlock Text="MLPocr Desktop" Foreground="White" FontSize="15.5" FontWeight="SemiBold"/>
            <TextBlock Text="Multi-Page Screen, PDF &amp; AI Vision OCR • rahool.me" Foreground="#9CA3AF" FontSize="12"/>
          </StackPanel>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnWhatsNew" Content="What's New v1.8.1" Style="{StaticResource BtnNav}" Margin="0,0,8,0"/>
          <Button x:Name="BtnTheme" Content="Theme: Auto" Style="{StaticResource BtnNav}" Margin="0,0,8,0"/>
          <Button x:Name="BtnMenu" Content="Menu  ▾" Style="{StaticResource BtnNav}" Padding="14,6">
            <Button.ContextMenu>
              <ContextMenu x:Name="HeaderContextMenu" FontFamily="Segoe UI" FontSize="13">
                <MenuItem x:Name="MenuWhatsNew" Header="What's New in v1.8.1"/>
                <MenuItem x:Name="MenuGuide" Header="How to Use (All Features)  [F1]"/>
                <MenuItem x:Name="MenuShortcuts" Header="Keyboard Shortcuts"/>
                <MenuItem x:Name="MenuHelp" Header="Help &amp; Support"/>
                <Separator/>
                <MenuItem x:Name="MenuReleaseHistory" Header="Download &amp; Release History (GitHub)"/>
                <MenuItem x:Name="MenuUpdate" Header="Check for Updates"/>
                <MenuItem x:Name="MenuUpdateNotify" Header="Update Notifications: ON"/>
                <Separator/>
                <MenuItem x:Name="MenuAbout" Header="About MLPocr"/>
                <MenuItem x:Name="MenuPrivacy" Header="Privacy Policy &amp; Terms"/>
              </ContextMenu>
            </Button.ContextMenu>
          </Button>
        </StackPanel>
      </Grid>
    </Border>

    <!-- New Update Notification Banner -->
    <Border x:Name="PanelUpdateBanner" Grid.Row="1" Visibility="Collapsed" Background="{DynamicResource BadgeBg}" BorderBrush="#3B82F6" BorderThickness="0,0,0,1" Padding="20,8">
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

    <!-- Card 1: Auto Multi-Page Capture -->
    <Border Grid.Row="2" Style="{StaticResource CardStyle}" Margin="16,12,16,8">
      <StackPanel>
        <TextBlock Text="1. Auto Multi-Page Capture (Online PDFs, Slides &amp; Scrollable Pages)"
                   FontWeight="Bold" FontSize="13.5" Foreground="{DynamicResource TextHeading}" Margin="0,0,0,10"/>

        <Grid Margin="0,0,0,10">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <Button x:Name="BtnRegion" Grid.Column="0" Content="Select Slide / PDF Area" Style="{StaticResource BtnPrimary}"/>
          <Border Grid.Column="1" Background="{DynamicResource SubBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="6"
                  Padding="10,5" Margin="12,0" VerticalAlignment="Center">
            <TextBlock x:Name="LblRegion" Text="Area: Full Primary Screen" Foreground="{DynamicResource TextMuted}" FontSize="12.5" TextTrimming="CharacterEllipsis"/>
          </Border>
          <StackPanel Grid.Column="2" Orientation="Vertical" VerticalAlignment="Center">
            <CheckBox x:Name="ChkDuplicateStop" Content="Auto-stop when page stops changing" IsChecked="True" FontSize="12.5" Margin="0,0,0,3"/>
            <CheckBox x:Name="ChkAutoDetectEnd" Content="Auto-detect total pages (capture until end, max 50)" IsChecked="False" FontSize="12.5"/>
          </StackPanel>
        </Grid>

        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="70"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="220"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="80"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <TextBlock Grid.Column="0" Text="Pages:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,8,0"/>
          <TextBox x:Name="TxtPages" Grid.Column="1" Text="5" Style="{StaticResource InputBox}" Margin="0,0,16,0"/>

          <TextBlock Grid.Column="2" Text="Next-Page Action:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,8,0"/>
          <ComboBox x:Name="CmbAction" Grid.Column="3" SelectedIndex="0" FontSize="13" Padding="8,5" Margin="0,0,16,0">
            <ComboBoxItem Content="Page Down ({PGDN})"/>
            <ComboBoxItem Content="Right Arrow ({RIGHT})"/>
            <ComboBoxItem Content="Down Arrow ({DOWN})"/>
            <ComboBoxItem Content="Spacebar ( )"/>
            <ComboBoxItem Content="Mouse Wheel Scroll Down"/>
          </ComboBox>

          <TextBlock Grid.Column="4" Text="Wait (ms):" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,8,0"/>
          <TextBox x:Name="TxtDelay" Grid.Column="5" Text="1200" Style="{StaticResource InputBox}" Margin="0,0,16,0"/>

          <Button x:Name="BtnAutoCapture" Grid.Column="7" Content="Start Auto-Capture + OCR (3s delay)" Style="{StaticResource BtnSuccess}" Padding="18,8"/>
        </Grid>
      </StackPanel>
    </Border>

    <!-- Card 2: Manual Queue & Smart Processing -->
    <Border Grid.Row="3" Style="{StaticResource CardStyle}" Margin="16,0,16,8">
      <StackPanel>
        <TextBlock Text="2. Manual Multi-Snap, Clipboard, Images &amp; PDF Queue"
                   FontWeight="Bold" FontSize="13.5" Foreground="{DynamicResource TextHeading}" Margin="0,0,0,10"/>
        <Grid Margin="0,0,0,8">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <Button x:Name="BtnSnapAdd" Grid.Column="0" Content="+ Snap Area (3s)" Style="{StaticResource BtnBase}" Margin="0,0,6,0"/>
          <Button x:Name="BtnPasteAdd" Grid.Column="1" Content="+ Paste Image" Style="{StaticResource BtnBase}" Margin="0,0,6,0"/>
          <Button x:Name="BtnLoadFiles" Grid.Column="2" Content="+ Images..." Style="{StaticResource BtnBase}" Margin="0,0,6,0"/>
          <Button x:Name="BtnLoadPdf" Grid.Column="3" Content="+ PDF File..." Style="{StaticResource BtnBase}"/>

          <Border Grid.Column="5" Background="{DynamicResource BadgeBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1" CornerRadius="12" Padding="12,4" Margin="0,0,10,0" VerticalAlignment="Center">
            <TextBlock x:Name="LblQueue" Text="Queued: 0" FontWeight="Bold" Foreground="{DynamicResource BadgeFg}" FontSize="12.5"/>
          </Border>
          <Button x:Name="BtnRunQueue" Grid.Column="6" Content="OCR Queue &amp; Copy" Style="{StaticResource BtnTeal}" Margin="0,0,8,0"/>
          <Button x:Name="BtnClearQueue" Grid.Column="7" Content="Clear Queue" Style="{StaticResource BtnBase}"/>
        </Grid>

        <Grid Margin="0,0,0,8">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="265"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <TextBlock Grid.Column="0" Text="Engine:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,8,0"/>
          <ComboBox x:Name="CmbOcrEngine" Grid.Column="1" SelectedIndex="0" FontSize="12.5" Padding="8,4" Margin="0,0,10,0">
            <ComboBoxItem Content="Standard (Offline Print — Zero Key)"/>
            <ComboBoxItem Content="AI Vision (Handwriting — Gemini / Ollama)"/>
          </ComboBox>
          <Button x:Name="BtnSetupVision" Grid.Column="2" Content="Setup API Key / Ollama..." Style="{StaticResource BtnBase}" Padding="12,4" FontSize="12" Margin="0,0,12,0"/>
          <StackPanel Grid.Column="4" Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock Text="Output:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,8,0"/>
            <Border Background="{DynamicResource SubBg}" CornerRadius="16" Padding="3">
              <StackPanel Orientation="Horizontal">
                <Button x:Name="BtnFmtNormal" Content="Normal Text" Style="{StaticResource BtnPrimary}" Padding="12,4" FontSize="12"/>
                <Button x:Name="BtnFmtMarkdown" Content="Markdown (.md)" Style="{StaticResource BtnNav}" Padding="12,4" FontSize="12" Margin="3,0"/>
                <Button x:Name="BtnFmtTable" Content="Table (Excel/CSV)" Style="{StaticResource BtnNav}" Padding="12,4" FontSize="12" Margin="0,0,3,0"/>
                <Button x:Name="BtnFmtLatex" Content="LaTeX Math" Style="{StaticResource BtnNav}" Padding="12,4" FontSize="12"/>
              </StackPanel>
            </Border>
            <Button x:Name="BtnToggleAdvOpts" Content="Options ▾" Style="{StaticResource BtnNav}" Padding="12,4" FontSize="12" Margin="8,0,0,0"/>
          </StackPanel>
        </Grid>

        <!-- Selected Image / PDF Visual Confirmation & Thumbnail Strip -->
        <Border x:Name="PanelQueuePreview" Visibility="Collapsed" Background="{DynamicResource SubBg}" CornerRadius="10" Padding="10,8" Margin="0,0,0,8">
          <StackPanel>
            <TextBlock x:Name="LblSelectedBanner" Text="✓ Selected 0 item(s)" Foreground="#10B981" FontWeight="Bold" FontSize="12" Margin="0,0,0,6"/>
            <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
              <StackPanel x:Name="PnlThumbnails" Orientation="Horizontal"/>
            </ScrollViewer>
          </StackPanel>
        </Border>

        <!-- Progressive Disclosure: Rare Preferences & Image Save Tools -->
        <Border x:Name="PanelAdvOptions" Visibility="Collapsed" Background="{DynamicResource SubBg}" CornerRadius="10" Padding="12,8">
          <Grid>
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <WrapPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
              <CheckBox x:Name="ChkBoostInk" Content="Boost faded ink" IsChecked="False" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
              <CheckBox x:Name="ChkIncludeHeaders" Content="Include page labels" IsChecked="False" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
              <CheckBox x:Name="ChkStripWatermarks" Content="Strip headers (3+)" IsChecked="True" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
              <CheckBox x:Name="ChkSavePngs" Content="Auto-save PNGs" IsChecked="True" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
              <CheckBox x:Name="ChkAutoResetQueue" Content="Auto-reset" IsChecked="True" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
              <CheckBox x:Name="ChkAppendMode" Content="Append" IsChecked="False" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
            </WrapPanel>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
              <Button x:Name="BtnSaveQueuePng" Content="Save PNGs..." Style="{StaticResource BtnBase}" Padding="10,4" FontSize="12" Margin="0,0,6,0" ToolTip="Save all queued screenshots as PNG files"/>
              <Button x:Name="BtnSaveQueuePdf" Content="Save PDF..." Style="{StaticResource BtnBase}" Padding="10,4" FontSize="12" Margin="0,0,6,0" ToolTip="Combine all queued screenshots into one multi-page PDF"/>
              <Button x:Name="BtnOpenCaptures" Content="Open captures/" Style="{StaticResource BtnBase}" Padding="10,4" FontSize="12"/>
            </StackPanel>
          </Grid>
        </Border>
      </StackPanel>
    </Border>

    <!-- Card 3: Output Text Box + Collapsible Side-by-Side Photo Verify -->
    <Border Grid.Row="4" Style="{StaticResource CardStyle}" Margin="16,0,16,8" Padding="14,10">
      <Grid>
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>
        <DockPanel Grid.Row="0" Margin="0,0,0,6">
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock Text="Extracted Output" FontWeight="Bold" FontSize="13" Foreground="{DynamicResource TextHeading}" VerticalAlignment="Center"/>
            <Border Background="{DynamicResource BadgeBg}" CornerRadius="10" Padding="10,2" Margin="10,0,0,0" VerticalAlignment="Center">
              <TextBlock x:Name="LblNextStep" Text="Step 1 → Select Slide Area, + Snap, or add Images/PDF" Foreground="{DynamicResource BadgeFg}" FontWeight="SemiBold" FontSize="11.5"/>
            </Border>
            <Button x:Name="BtnToggleCompare" Content="Compare Photo" Style="{StaticResource BtnNav}" Padding="10,2" FontSize="11.5" Margin="8,0,0,0" Visibility="Collapsed"/>
          </StackPanel>
          <TextBlock x:Name="LblStats" Text="0 chars • 0 lines" HorizontalAlignment="Right" VerticalAlignment="Center" Foreground="{DynamicResource TextMuted}" FontSize="12"/>
        </DockPanel>
        <Grid Grid.Row="1">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <Border x:Name="PanelComparePhoto" Grid.Column="0" Width="330" Visibility="Collapsed" Background="{DynamicResource SubBg}" CornerRadius="10" Padding="10" Margin="0,0,10,0">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
              </Grid.RowDefinitions>
              <DockPanel Grid.Row="0" Margin="0,0,0,6">
                <TextBlock x:Name="LblComparePhoto" Text="Photo (1/1)" FontSize="11.5" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                  <Button x:Name="BtnComparePrev" Content="‹" Style="{StaticResource BtnBase}" Padding="8,2" FontSize="12" Margin="0,0,4,0"/>
                  <Button x:Name="BtnCompareNext" Content="›" Style="{StaticResource BtnBase}" Padding="8,2" FontSize="12"/>
                </StackPanel>
              </DockPanel>
              <Image x:Name="ImgComparePreview" Grid.Row="1" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality"/>
            </Grid>
          </Border>
          <TextBox x:Name="TxtOut" Grid.Column="1" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                   HorizontalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="13" Padding="10"
                   Background="{DynamicResource InputBg}" Foreground="{DynamicResource TextPrimary}"
                   BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1"/>
        </Grid>
      </Grid>
    </Border>

    <!-- Bottom Status, Animated Progress & Contextual Export Actions -->
    <Border Grid.Row="5" Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="0,1,0,0">
      <StackPanel>
        <ProgressBar x:Name="PbOcrProgress" Height="4" Minimum="0" Maximum="100" Value="0"
                     Foreground="#0078D4" Background="Transparent" BorderThickness="0" Visibility="Collapsed"/>
        <Grid Margin="16,10">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <TextBlock x:Name="LblStatus" Text="Ready. Select your PDF/slide area, paste (Ctrl+V), or load images above."
                     VerticalAlignment="Center" Foreground="{DynamicResource TextMuted}" FontSize="12.5" TextTrimming="CharacterEllipsis" Margin="0,0,12,0"/>
          <StackPanel x:Name="PanelOutputActions" Grid.Column="1" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="BtnCopyAll" Content="Copy All Text" Style="{StaticResource BtnPrimary}" Margin="0,0,8,0"/>
            <Button x:Name="BtnCopyExcel" Content="Copy Excel" Style="{StaticResource BtnBase}" Margin="0,0,8,0" ToolTip="Copy extracted tables as spreadsheet columns (TSV) to paste directly into Excel or Google Sheets"/>
            <Button x:Name="BtnSaveCsv" Content="Save .csv..." Style="{StaticResource BtnBase}" Margin="0,0,8,0"/>
            <Button x:Name="BtnSaveMd" Content="Save .md..." Style="{StaticResource BtnBase}" Margin="0,0,8,0" ToolTip="Save clean Markdown note (.md) for Notion or Obsidian"/>
            <Button x:Name="BtnSaveTxt" Content="Save .txt..." Style="{StaticResource BtnBase}" Margin="0,0,8,0"/>
            <Button x:Name="BtnCleanText" Content="Clean" Style="{StaticResource BtnBase}" Margin="0,0,8,0"/>
            <Button x:Name="BtnClearText" Content="Clear" Style="{StaticResource BtnDanger}"/>
          </StackPanel>
        </Grid>
      </StackPanel>
    </Border>
  </Grid>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$iconFile = Join-Path $PSScriptRoot "app-icon.ico"
if (Test-Path $iconFile) {
    try {
        $icoDecoder = [System.Windows.Media.Imaging.BitmapDecoder]::Create(
            [Uri]::new($iconFile),
            [System.Windows.Media.Imaging.BitmapCreateOptions]::DelayCreation,
            [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        )
        $bestFrame = $icoDecoder.Frames | Sort-Object PixelWidth -Descending | Where-Object { $_.PixelWidth -le 64 } | Select-Object -First 1
        if (-not $bestFrame) { $bestFrame = $icoDecoder.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1 }
        if ($bestFrame) { $window.Icon = $bestFrame }
    } catch {
        try { $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri]::new($iconFile)) } catch {}
    }
    $window.Add_SourceInitialized({
        try {
            $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
            if ($hwnd -ne [IntPtr]::Zero) {
                $bigIco = New-Object System.Drawing.Icon($iconFile, 48, 48)
                $smallIco = New-Object System.Drawing.Icon($iconFile, 16, 16)
                [void][NativeInput]::SendMessage($hwnd, [NativeInput]::WM_SETICON, [IntPtr]1, $bigIco.Handle)
                [void][NativeInput]::SendMessage($hwnd, [NativeInput]::WM_SETICON, [IntPtr]0, $smallIco.Handle)
            }
        } catch {}
    })
}

# Bind named elements
$BtnWhatsNew      = $window.FindName("BtnWhatsNew")
$BtnTheme         = $window.FindName("BtnTheme")
$BtnMenu          = $window.FindName("BtnMenu")
$HeaderMenu       = $BtnMenu.ContextMenu
$BtnAbout         = $window.FindName("MenuAbout")
$BtnWhatsNewMenu  = $window.FindName("MenuWhatsNew")
$BtnGuide         = $window.FindName("MenuGuide")
$BtnShortcuts     = $window.FindName("MenuShortcuts")
$BtnReleaseHist   = $window.FindName("MenuReleaseHistory")
$BtnHelp          = $window.FindName("MenuHelp")
$BtnUpdate        = $window.FindName("MenuUpdate")
$BtnUpdateNotify  = $window.FindName("MenuUpdateNotify")
$BtnPrivacy       = $window.FindName("MenuPrivacy")
$LblNextStep      = $window.FindName("LblNextStep")
$PanelUpdateBanner     = $window.FindName("PanelUpdateBanner")
$LblUpdateBanner       = $window.FindName("LblUpdateBanner")
$BtnUpdateBannerNow    = $window.FindName("BtnUpdateBannerNow")
$BtnUpdateBannerDismiss= $window.FindName("BtnUpdateBannerDismiss")
$BtnRegion        = $window.FindName("BtnRegion")
$LblRegion        = $window.FindName("LblRegion")
$ChkDuplicateStop = $window.FindName("ChkDuplicateStop")
$ChkAutoDetectEnd = $window.FindName("ChkAutoDetectEnd")
$TxtPages         = $window.FindName("TxtPages")
$CmbAction        = $window.FindName("CmbAction")
$TxtDelay         = $window.FindName("TxtDelay")
$BtnAutoCapture   = $window.FindName("BtnAutoCapture")
$BtnSnapAdd       = $window.FindName("BtnSnapAdd")
$BtnPasteAdd      = $window.FindName("BtnPasteAdd")
$BtnLoadFiles     = $window.FindName("BtnLoadFiles")
$BtnLoadPdf       = $window.FindName("BtnLoadPdf")
$CmbOcrEngine     = $window.FindName("CmbOcrEngine")
$BtnSetupVision   = $window.FindName("BtnSetupVision")
$BtnFmtNormal     = $window.FindName("BtnFmtNormal")
$BtnFmtMarkdown   = $window.FindName("BtnFmtMarkdown")
$BtnFmtTable      = $window.FindName("BtnFmtTable")
$BtnFmtLatex      = $window.FindName("BtnFmtLatex")
$BtnToggleAdvOpts = $window.FindName("BtnToggleAdvOpts")
$PanelAdvOptions  = $window.FindName("PanelAdvOptions")
$ChkBoostInk      = $window.FindName("ChkBoostInk")
$ChkIncludeHeaders = $window.FindName("ChkIncludeHeaders")
$PanelQueuePreview = $window.FindName("PanelQueuePreview")
$LblSelectedBanner = $window.FindName("LblSelectedBanner")
$PnlThumbnails     = $window.FindName("PnlThumbnails")
$LblQueue         = $window.FindName("LblQueue")
$BtnRunQueue      = $window.FindName("BtnRunQueue")
$BtnClearQueue    = $window.FindName("BtnClearQueue")
$ChkStripWatermarks = $window.FindName("ChkStripWatermarks")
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
    $BtnTheme.Content = "Theme: $Mode"
    $isDark = Resolve-IsDarkTheme -Mode $Mode
    if ($isDark) {
        Set-ThemeBrush "AppBg"          "#020202"
        Set-ThemeBrush "CardBg"         "#121622"
        Set-ThemeBrush "SubBg"          "#0B0E17"
        Set-ThemeBrush "InputBg"        "#090C14"
        Set-ThemeBrush "BorderBrushCol" "#273046"
        Set-ThemeBrush "TextPrimary"    "#FFFFFF"
        Set-ThemeBrush "TextHeading"    "#60B5FF"
        Set-ThemeBrush "TextMuted"      "#9CA3AF"
        Set-ThemeBrush "BadgeBg"        "#0F2544"
        Set-ThemeBrush "BadgeFg"        "#93C5FD"
    } else {
        Set-ThemeBrush "AppBg"          "#F6F8FB"
        Set-ThemeBrush "CardBg"         "#FFFFFF"
        Set-ThemeBrush "SubBg"          "#F8FAFC"
        Set-ThemeBrush "InputBg"        "#FFFFFF"
        Set-ThemeBrush "BorderBrushCol" "#D9E1EC"
        Set-ThemeBrush "TextPrimary"    "#111419"
        Set-ThemeBrush "TextHeading"    "#0067B8"
        Set-ThemeBrush "TextMuted"      "#526074"
        Set-ThemeBrush "BadgeBg"        "#EAF3FC"
        Set-ThemeBrush "BadgeFg"        "#0067B8"
    }
    Save-AppSettings
}

Apply-Theme $script:ThemeMode

$BtnTheme.Add_Click({
    $next = switch ($script:ThemeMode) {
        "Auto"  { "Light" }
        "Light" { "Dark" }
        default { "Auto" }
    }
    Apply-Theme $next
})

$BtnMenu.Add_Click({
    $HeaderMenu.PlacementTarget = $BtnMenu
    $HeaderMenu.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
    $HeaderMenu.IsOpen = $true
})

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

function Update-FormatPillsUI {
    $primaryStyle = $window.Resources["BtnPrimary"]
    $navStyle = $window.Resources["BtnNav"]
    if ($BtnFmtNormal)   { $BtnFmtNormal.Style   = if (-not $script:SavedTableMode -and -not $script:SavedMathLatex -and -not $script:SavedMarkdownMode) { $primaryStyle } else { $navStyle } }
    if ($BtnFmtMarkdown) { $BtnFmtMarkdown.Style = if ($script:SavedMarkdownMode) { $primaryStyle } else { $navStyle } }
    if ($BtnFmtTable)    { $BtnFmtTable.Style    = if ($script:SavedTableMode) { $primaryStyle } else { $navStyle } }
    if ($BtnFmtLatex)    { $BtnFmtLatex.Style    = if ($script:SavedMathLatex) { $primaryStyle } else { $navStyle } }
}

function Set-OutputFormatMode {
    param([ValidateSet("unicode", "markdown", "table", "latex")][string]$Mode)
    $script:SavedMarkdownMode = ($Mode -eq "markdown")
    $script:SavedTableMode = ($Mode -eq "table")
    $script:SavedMathLatex = ($Mode -eq "latex")
    if ($Mode -ne "unicode" -and $CmbOcrEngine.SelectedIndex -ne 1) {
        $CmbOcrEngine.SelectedIndex = 1
        $script:SavedEngineMode = "Vision"
        Update-VisionStatusUI
        $LblStatus.Text = switch ($Mode) {
            "table"    { "Table format active — switched to AI Vision." }
            "markdown" { "Markdown (.md) active — switched to AI Vision for Notion/Obsidian notes." }
            default    { "LaTeX Math active — switched to AI Vision." }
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
    $src = if ($script:Queue.Count -gt 0) { $script:Queue } else { $script:LastSnapshots }
    if ($BtnToggleCompare) {
        $BtnToggleCompare.Visibility = if ($src.Count -gt 0) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    }
    if ($src.Count -eq 0) {
        if ($PanelComparePhoto) { $PanelComparePhoto.Visibility = [System.Windows.Visibility]::Collapsed }
        return
    }
    $script:CompareIdx = [Math]::Max(0, [Math]::Min($script:CompareIdx, $src.Count - 1))
    $cur = $src[$script:CompareIdx]
    if ($LblComparePhoto) { $LblComparePhoto.Text = "Photo ($($script:CompareIdx + 1)/$($src.Count)): $($cur.Label)" }
    if ($ImgComparePreview -and $cur.Bitmap) {
        try { $ImgComparePreview.Source = ConvertTo-WpfThumb -Bitmap $cur.Bitmap } catch {}
    }
    if ($BtnComparePrev) { $BtnComparePrev.IsEnabled = ($script:CompareIdx -gt 0) }
    if ($BtnCompareNext) { $BtnCompareNext.IsEnabled = ($script:CompareIdx -lt ($src.Count - 1)) }
}

function Update-GuidedHighlight {
    $allTargets = @($BtnRegion, $BtnAutoCapture, $BtnSnapAdd, $BtnLoadFiles, $BtnSetupVision, $BtnRunQueue, $BtnCopyAll, $BtnCopyExcel, $BtnSaveCsv, $BtnSaveMd, $BtnSaveTxt)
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
    $useVision = ($CmbOcrEngine.SelectedIndex -eq 1)
    $needsVisionKey = ($useVision -and $script:VisionProvider -eq "Gemini" -and [string]::IsNullOrWhiteSpace($script:VisionApiKey))
    $isTableOut = ([bool]$script:SavedTableMode) -or (($outTxt -match '\|[^\r\n]+\|') -and ($outTxt -match '(?m)^\|?\s*-{2,}'))
    $isMarkdownOut = ([bool]$script:SavedMarkdownMode) -and (-not $isTableOut)

    # Contextual Output Action Bar + One Primary CTA
    if ($PanelOutputActions) {
        $PanelOutputActions.Visibility = if ([string]::IsNullOrWhiteSpace($outTxt)) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }
    }
    if ($BtnCopyAll -and $BtnCopyExcel) {
        $BtnCopyAll.Style = if ($isTableOut) { $window.Resources["BtnBase"] } else { $window.Resources["BtnPrimary"] }
        $BtnCopyExcel.Style = if ($isTableOut) { $window.Resources["BtnPrimary"] } else { $window.Resources["BtnBase"] }
    }
    if ($BtnSaveMd) {
        $BtnSaveMd.Style = if ($isMarkdownOut) { $window.Resources["BtnPrimary"] } else { $window.Resources["BtnBase"] }
    }

    if ($qCount -gt 0 -and $needsVisionKey) {
        & $applyGlow $BtnSetupVision
        if ($LblNextStep) { $LblNextStep.Text = "Next Step → Click 'Setup API Key / Ollama...' or switch to Offline Print" }
        return
    }
    if ($qCount -gt 0) {
        & $applyGlow $BtnRunQueue
        if ($LblNextStep) { $LblNextStep.Text = "Step 2/3 → Click 'OCR Queue & Copy' (Ctrl+Enter)" }
        return
    }
    if (-not [string]::IsNullOrWhiteSpace($outTxt)) {
        if ($isTableOut) {
            & $applyGlow $BtnCopyExcel
            if ($LblNextStep) { $LblNextStep.Text = "Step 3/3 → Click 'Copy Excel' (Ctrl+V into Sheets) or 'Save .csv...'" }
        } elseif ($isMarkdownOut) {
            & $applyGlow $BtnSaveMd
            if ($LblNextStep) { $LblNextStep.Text = "Step 3/3 → Markdown ready! Click 'Copy All Text' or 'Save .md...'" }
        } else {
            & $applyGlow $BtnCopyAll
            if ($LblNextStep) { $LblNextStep.Text = "Step 3/3 → Copied! Paste anywhere or click 'Save .txt...'" }
        }
        return
    }
    if ($script:RegionPickedByUser) {
        & $applyGlow $BtnAutoCapture
        if ($LblNextStep) { $LblNextStep.Text = "Area selected! Next Step → Click 'Start Auto-Capture + OCR'" }
        return
    }
    & $applyGlow $BtnRegion
    if ($LblNextStep) { $LblNextStep.Text = "Step 1/3 → Select Slide Area, Paste (Ctrl+V), or add Images/PDF" }
}

function Update-QueueUI {
    $count = $script:Queue.Count
    $LblQueue.Text = "Queued: $count"
    if ($PnlThumbnails) { $PnlThumbnails.Children.Clear() }
    if ($count -le 0) {
        if ($PanelQueuePreview) { $PanelQueuePreview.Visibility = [System.Windows.Visibility]::Collapsed }
        Update-ComparePhotoUI
        Update-GuidedHighlight
        return
    }

    if ($PanelQueuePreview) { $PanelQueuePreview.Visibility = [System.Windows.Visibility]::Visible }
    $names = ($script:Queue | ForEach-Object { $_.Label } | Select-Object -First 3) -join ", "
    if ($count -gt 3) { $names += " +$($count - 3) more" }
    $LblSelectedBanner.Text = "✓ Selected $count item(s): $names — Ready! Click 'OCR Queue & Copy'"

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
}

function Update-OutputStats {
    $txt = $TxtOut.Text
    $lines = if ([string]::IsNullOrEmpty($txt)) { 0 } else { ($txt -split "\r?\n").Count }
    $LblStats.Text = "$($txt.Length) chars • $lines lines"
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
    $BtnRunQueue.IsEnabled = (-not $Active)
    $BtnAutoCapture.IsEnabled = (-not $Active)
    $BtnClearQueue.IsEnabled = (-not $Active)
    $BtnRunQueue.Content = if ($Active) { "Extracting..." } else { "OCR Queue & Copy" }
    if (-not [string]::IsNullOrEmpty($Status)) { $LblStatus.Text = $Status }
    Pump-UI
}

function Invoke-VisionAsyncWithProgress {
    param(
        [System.Drawing.Bitmap]$Bitmap,
        [string]$Provider,
        [string]$ApiKey,
        [string]$CustomEndpoint,
        [string]$CustomModel,
        [string]$MathFormat = "unicode",
        [string]$StatusPrefix
    )
    $visionFile = Join-Path $PSScriptRoot "vision-ocr.ps1"
    $bmpClone = New-Object System.Drawing.Bitmap($Bitmap)
    $ps = [PowerShell]::Create()
    try {
        [void]$ps.AddScript({
            param($VisionPath, $Bmp, $Prov, $Key, $Ep, $Model, $MathFmt)
            try {
                . $VisionPath
                return (Invoke-VisionOcrOnBitmap -Bitmap $Bmp -Provider $Prov -ApiKey $Key -CustomEndpoint $Ep -CustomModel $Model -MathFormat $MathFmt)
            } finally {
                if ($Bmp) { $Bmp.Dispose() }
            }
        }).AddArgument($visionFile).AddArgument($bmpClone).AddArgument($Provider).AddArgument($ApiKey).AddArgument($CustomEndpoint).AddArgument($CustomModel).AddArgument($MathFormat)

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
        return ([string]($res | Select-Object -First 1))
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
    $hasCfg = ($script:VisionProvider -eq "Custom") -or (-not [string]::IsNullOrWhiteSpace($script:VisionApiKey))
    if ($hasCfg) {
        $BtnSetupVision.Content = "AI Vision Ready ($($script:VisionProvider)) ⚙"
    } else {
        $BtnSetupVision.Content = "Setup API Key / Ollama..."
    }
    $BtnSetupVision.IsEnabled = $true
}

function Update-NotifyMenuUI {
    $BtnUpdateNotify.Header = if ($script:UpdateNotifyEnabled) { "Update Notifications: ON" } else { "Update Notifications: OFF" }
}
Update-NotifyMenuUI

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
    $bgHex = if ($isDark) { "#020202" } else { "#F6F8FB" }
    $fgHex = if ($isDark) { "#FFFFFF" } else { "#111419" }
    $boxHex = if ($isDark) { "#121622" } else { "#FFFFFF" }
    $footBgHex = if ($isDark) { "#121622" } else { "#FFFFFF" }
    $borderHex = if ($isDark) { "#273046" } else { "#D9E1EC" }
    [xml]$vx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI Vision Setup (Free Gemini / Vertex Key or Local Ollama)"
        Width="520" SizeToContent="Height" MinHeight="430" MaxHeight="680"
        WindowStartupLocation="CenterOwner" ResizeMode="CanResize"
        Background="$bgHex" Foreground="$fgHex" FontFamily="Segoe UI Variable, Segoe UI">
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <ScrollViewer Grid.Row="0" VerticalScrollBarVisibility="Auto">
      <StackPanel Margin="18,16,18,12">
        <TextBlock Text="Pro AI Vision OCR (Best for Messy Cursive Handwriting)" FontWeight="Bold" FontSize="14.5" Margin="0,0,0,6"/>
        <TextBlock Text="Supports free Google AI Studio keys (AIza...), Google Vertex Express keys (AQ...), or local Ollama." TextWrapping="Wrap" FontSize="12" Opacity="0.85" Margin="0,0,0,12"/>
        <TextBlock Text="Provider:" FontWeight="SemiBold" FontSize="12" Margin="0,0,0,4"/>
        <ComboBox x:Name="CmbVp" SelectedIndex="0" Padding="8,4" Margin="0,0,0,10">
          <ComboBoxItem Content="Google Gemini (Auto-Latest Live Model)"/>
          <ComboBoxItem Content="Local Ollama / OpenAI-Compatible Endpoint"/>
        </ComboBox>
        <TextBlock Text="API Key (leave blank for Local Ollama):" FontWeight="SemiBold" FontSize="12" Margin="0,0,0,4"/>
        <TextBox x:Name="TxtVk" Padding="8,5" Background="$boxHex" Foreground="$fgHex" Margin="0,0,0,10"/>
        <TextBlock Text="Endpoint URL (for Ollama / Groq / Custom only):" FontWeight="SemiBold" FontSize="12" Margin="0,0,0,4"/>
        <TextBox x:Name="TxtVe" Padding="8,5" Background="$boxHex" Foreground="$fgHex" Margin="0,0,0,10"/>
        <TextBlock Text="Model Name (for Ollama / Custom only):" FontWeight="SemiBold" FontSize="12" Margin="0,0,0,4"/>
        <TextBox x:Name="TxtVm" Padding="8,5" Background="$boxHex" Foreground="$fgHex" Margin="0,0,0,4"/>
      </StackPanel>
    </ScrollViewer>
    <Border Grid.Row="1" Background="$footBgHex" BorderBrush="$borderHex" BorderThickness="0,1,0,0" Padding="18,12">
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
        <Button x:Name="BtnVCancel" Content="Cancel" Padding="14,7" Margin="0,0,10,0" IsCancel="True" Cursor="Hand"/>
        <Button x:Name="BtnVSave" Content="Save &amp; Activate" Padding="18,7" Background="#0078D4" Foreground="White" FontWeight="SemiBold" BorderThickness="0" IsDefault="True" Cursor="Hand"/>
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
    $cmbVp.SelectedIndex = if ($script:VisionProvider -eq "Custom") { 1 } else { 0 }
    $txtVk.Text = $script:VisionApiKey
    $txtVe.Text = $script:VisionEndpoint
    $txtVm.Text = $script:VisionModel

    $script:_vSaved = $false
    $vd.FindName("BtnVSave").Add_Click({
        $script:VisionProvider = if ($cmbVp.SelectedIndex -eq 1) { "Custom" } else { "Gemini" }
        $script:VisionApiKey = $txtVk.Text.Trim()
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

# Apply saved engine preferences
$CmbOcrEngine.SelectedIndex = if ($script:SavedEngineMode -eq "Vision") { 1 } else { 0 }
$ChkBoostInk.IsChecked = $script:SavedBoostInk
$ChkIncludeHeaders.IsChecked = $script:SavedIncludeHeaders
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

function Run-OcrOnQueue {
    if ($script:Queue.Count -eq 0) {
        [System.Windows.MessageBox]::Show($window, "Nothing is in the queue yet.`n`nAdd a screenshot or document using '+ Snap Area', '+ Paste Image', '+ Images...', or '+ PDF File...' first.", "Queue Empty", "OK", "Information") | Out-Null
        return
    }
    try {
        $total = $script:Queue.Count
        $rawPages = @()

        $useVision = ($CmbOcrEngine.SelectedIndex -eq 1)
        if ($useVision -and $script:VisionProvider -eq "Gemini" -and [string]::IsNullOrWhiteSpace($script:VisionApiKey)) {
            $choice = Show-MissingVisionKeyPrompt
            if ($choice -eq "Setup") {
                if (Show-AiVisionConfigDialog) {
                    Update-VisionStatusUI
                }
                if ($script:VisionProvider -eq "Gemini" -and [string]::IsNullOrWhiteSpace($script:VisionApiKey)) {
                    $LblStatus.Text = "Canceled OCR — enter a free Gemini API key or switch to Offline Print."
                    return
                }
            } elseif ($choice -eq "Offline") {
                $useVision = $false
                $CmbOcrEngine.SelectedIndex = 0
                $script:SavedEngineMode = "Standard"
                Save-AppSettings
            } else {
                $LblStatus.Text = "OCR canceled. Enter an API key or choose Offline Print to proceed."
                return
            }
        }

        $sessionDir = $null
        if ($ChkSavePngs.IsChecked) {
            $sessionDir = Join-Path $PSScriptRoot ("captures\session-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
            New-Item -ItemType Directory -Path $sessionDir -Force | Out-Null
        }

        Clear-LastSnapshots
        foreach ($qItem in $script:Queue) {
            if ($qItem.Bitmap) {
                $script:LastSnapshots.Add(@{ Label = $qItem.Label; Bitmap = (New-Object System.Drawing.Bitmap($qItem.Bitmap)) })
            }
        }
        $script:CompareIdx = 0
        Update-ComparePhotoUI

        $boost = [bool]$ChkBoostInk.IsChecked
        $mathFormat = if ($script:SavedTableMode) { "table" } elseif ($script:SavedMarkdownMode) { "markdown" } elseif ($script:SavedMathLatex) { "latex" } else { "unicode" }
        for ($i = 0; $i -lt $total; $i++) {
            $item = $script:Queue[$i]
            $pct = [Math]::Round(($i / [double][Math]::Max(1, $total)) * 100)
            if ($useVision) {
                $prefix = "Extracting with AI Vision ($($i + 1)/$total): $($item.Label)"
                Set-ExtractingProgressState -Active:$true -Indeterminate:$true -Status "$prefix..."
            } else {
                Set-ExtractingProgressState -Active:$true -Indeterminate:($total -eq 1) -Percent:$pct -Status "Extracting printed text ($($i + 1)/$total): $($item.Label)..."
            }
            if ($sessionDir) {
                $safeName = ($item.Label -replace "[^a-zA-Z0-9_-]", "_").Trim("_")
                if ([string]::IsNullOrEmpty($safeName)) { $safeName = "page" }
                if ($safeName.Length -gt 48) { $safeName = $safeName.Substring(0, 48) }
                $pngPath = Join-Path $sessionDir ("{0:D2}-{1}.png" -f ($i + 1), $safeName)
                try {
                    $item.Bitmap.Save($pngPath, [System.Drawing.Imaging.ImageFormat]::Png)
                } catch {}
            }
            if ($useVision) {
                $text = Invoke-VisionAsyncWithProgress -Bitmap $item.Bitmap -Provider $script:VisionProvider -ApiKey $script:VisionApiKey -CustomEndpoint $script:VisionEndpoint -CustomModel $script:VisionModel -MathFormat $mathFormat -StatusPrefix $prefix
            } else {
                $text = Invoke-OcrOnBitmap -Bitmap $item.Bitmap -OcrEngine $script:OcrEngine -Upscale2x $true -BoostInk:$boost
                Set-ExtractingProgressState -Active:$true -Indeterminate:$false -Percent:([Math]::Round((($i + 1) / [double]$total) * 100))
            }
            $rawPages += $text
        }

        if ($ChkStripWatermarks.IsChecked) {
            $rawPages = Remove-RepeatedWatermarks -PageTexts ([string[]]$rawPages) -MinPageOccurrences 3
        } else {
            $rawPages = @($rawPages)
        }

        $includeHdrs = [bool]$ChkIncludeHeaders.IsChecked
        $sb = New-Object System.Text.StringBuilder
        for ($i = 0; $i -lt $total; $i++) {
            [string]$body = if ($i -lt $rawPages.Count) { [string]$rawPages[$i] } else { "" }
            if ($includeHdrs) {
                $null = $sb.AppendLine("===== $($script:Queue[$i].Label) =====")
                if ([string]::IsNullOrWhiteSpace($body)) {
                    $null = $sb.AppendLine("[No text detected]")
                } else {
                    $null = $sb.AppendLine($body)
                }
                $null = $sb.AppendLine("")
            } else {
                if (-not [string]::IsNullOrWhiteSpace($body)) {
                    $null = $sb.AppendLine($body.Trim())
                    if ($i -lt ($total - 1)) { $null = $sb.AppendLine("") }
                }
            }
        }
        $newText = $sb.ToString().Trim()
        if ($ChkAppendMode.IsChecked -and -not [string]::IsNullOrWhiteSpace($TxtOut.Text)) {
            $TxtOut.Text = ($TxtOut.Text.TrimEnd() + [Environment]::NewLine + [Environment]::NewLine + $newText)
        } else {
            $TxtOut.Text = $newText
        }
        Update-OutputStats

        if (-not [string]::IsNullOrWhiteSpace($TxtOut.Text)) {
            $copied = Set-ClipboardSafe -Text $TxtOut.Text
            $extra = if ($sessionDir) { " PNGs saved in captures/." } else { "" }
            $clipNote = if ($copied) { "copied ALL text to Clipboard." } else { "extracted text ready (click Copy All Text)." }
            $LblStatus.Text = "Done! Extracted $total page(s) and $clipNote$extra"
            if (-not $useVision -and (Test-LikelyMathOrMatrixContent -Text $newText)) {
                Set-ExtractingProgressState -Active:$false
                $mathAction = Show-MathDetectedPrompt
                if ($mathAction -eq "Vision" -or $mathAction -eq "Latex") {
                    Set-OutputFormatMode -Mode $(if ($mathAction -eq "Latex") { "latex" } else { "unicode" })
                    $CmbOcrEngine.SelectedIndex = 1
                    $script:SavedEngineMode = "Vision"
                    Save-AppSettings
                    Update-VisionStatusUI
                    Run-OcrOnQueue
                    return
                }
            }
        } else {
            $hint = if ($useVision) { "No readable text was found in this image." } else { "No text found with Offline Print. Tip: For handwritten notes or math equations, choose 'AI Vision (Gemini / Ollama)'!" }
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

$BtnRegion.Add_Click({
    $window.WindowState = "Minimized"
    Start-Sleep -Milliseconds 250
    $rect = Select-ScreenRegion
    $window.WindowState = "Normal"
    $null = $window.Activate()
    if ($rect) {
        $script:SelectedRegion = $rect
        $script:RegionPickedByUser = $true
        $LblRegion.Text = "Area: X=$($rect.X), Y=$($rect.Y) ($($rect.Width)x$($rect.Height))"
        Update-GuidedHighlight
    }
})

$BtnAutoCapture.Add_Click({
    $parsedPages = 5
    if (-not [int]::TryParse($TxtPages.Text, [ref]$parsedPages) -or $parsedPages -lt 1) { $parsedPages = 5 }
    $pages = if ($ChkAutoDetectEnd.IsChecked) { 50 } else { [Math]::Min(100, $parsedPages) }

    $delayMs = 1200
    if (-not [int]::TryParse($TxtDelay.Text, [ref]$delayMs) -or $delayMs -lt 300) { $delayMs = 1200 }

    $mode = $CmbAction.SelectedIndex
    $rect = $script:SelectedRegion

    Clear-QueueInternal

    $window.WindowState = "Minimized"
    Start-Sleep -Seconds 3

    $cx = $rect.X + [int]($rect.Width / 2)
    $cy = $rect.Y + [int]($rect.Height / 2)
    [NativeInput]::ClickAt($cx, $cy)
    Start-Sleep -Milliseconds 250

    $prevSig = $null
    for ($p = 1; $p -le $pages; $p++) {
        $bmp = Capture-ScreenRegion -Rect $rect
        $sig = Get-BitmapSignature -Bitmap $bmp
        if ($ChkDuplicateStop.IsChecked -and $prevSig -and ($sig -eq $prevSig)) {
            $bmp.Dispose()
            break
        }
        $prevSig = $sig
        $script:Queue.Add(@{ Label = "Page $p"; Bitmap = $bmp })

        if ($p -lt $pages) {
            switch ($mode) {
                0 { [System.Windows.Forms.SendKeys]::SendWait("{PGDN}") }
                1 { [System.Windows.Forms.SendKeys]::SendWait("{RIGHT}") }
                2 { [System.Windows.Forms.SendKeys]::SendWait("{DOWN}") }
                3 { [System.Windows.Forms.SendKeys]::SendWait(" ") }
                4 { [NativeInput]::ScrollDown($cx, $cy, 6) }
            }
            Start-Sleep -Milliseconds $delayMs
        }
    }

    $window.WindowState = "Normal"
    $null = $window.Activate()
    Update-QueueUI
    Run-OcrOnQueue
})

$BtnSnapAdd.Add_Click({
    $window.WindowState = "Minimized"
    Start-Sleep -Seconds 3
    $bmp = Capture-ScreenRegion -Rect $script:SelectedRegion
    $window.WindowState = "Normal"
    $null = $window.Activate()
    $idx = $script:Queue.Count + 1
    $script:Queue.Add(@{ Label = "Snap $idx"; Bitmap = $bmp })
    Update-QueueUI
    $LblStatus.Text = "Added Snap $idx to queue. Scroll manually & snap again, or click 'OCR Queue & Copy'."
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

$window.Add_PreviewKeyDown({
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::V -and ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control)) {
        if ([System.Windows.Input.Keyboard]::FocusedElement -isnot [System.Windows.Controls.Primitives.TextBoxBase]) {
            $e.Handled = $true
            Invoke-PasteFromClipboard
        }
    }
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
            $LblStatus.Text = "Loaded $($dlg.FileNames.Count) image(s) into queue. Click 'OCR Queue & Copy'."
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
                $LblStatus.Text = "Rendered $($pages.Count) PDF page(s) into queue. Click 'OCR Queue & Copy'."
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
    $script:SavedEngineMode = if ($CmbOcrEngine.SelectedIndex -eq 1) { "Vision" } else { "Standard" }
    Save-AppSettings
    Update-VisionStatusUI
    Update-GuidedHighlight
})

$ChkBoostInk.Add_Checked({ $script:SavedBoostInk = $true; Save-AppSettings })
$ChkBoostInk.Add_Unchecked({ $script:SavedBoostInk = $false; Save-AppSettings })
$ChkIncludeHeaders.Add_Checked({ $script:SavedIncludeHeaders = $true; Save-AppSettings })
$ChkIncludeHeaders.Add_Unchecked({ $script:SavedIncludeHeaders = $false; Save-AppSettings })
$BtnFmtNormal.Add_Click({ Set-OutputFormatMode -Mode "unicode" })
if ($BtnFmtMarkdown) { $BtnFmtMarkdown.Add_Click({ Set-OutputFormatMode -Mode "markdown" }) }
$BtnFmtTable.Add_Click({ Set-OutputFormatMode -Mode "table" })
$BtnFmtLatex.Add_Click({ Set-OutputFormatMode -Mode "latex" })
$BtnToggleAdvOpts.Add_Click({
    $isOpen = ($PanelAdvOptions.Visibility -eq [System.Windows.Visibility]::Visible)
    $PanelAdvOptions.Visibility = if ($isOpen) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }
    $BtnToggleAdvOpts.Content = if ($isOpen) { "Options ▾" } else { "Options ▴" }
})
$BtnToggleCompare.Add_Click({
    $isOpen = ($PanelComparePhoto.Visibility -eq [System.Windows.Visibility]::Visible)
    $PanelComparePhoto.Visibility = if ($isOpen) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }
    Update-ComparePhotoUI
})
$BtnComparePrev.Add_Click({ $script:CompareIdx = [Math]::Max(0, $script:CompareIdx - 1); Update-ComparePhotoUI })
$BtnCompareNext.Add_Click({ $script:CompareIdx += 1; Update-ComparePhotoUI })

$BtnSetupVision.Add_Click({
    if (Show-AiVisionConfigDialog) {
        $CmbOcrEngine.SelectedIndex = 1
        $script:SavedEngineMode = "Vision"
        Save-AppSettings
        Update-VisionStatusUI
        $LblStatus.Text = "AI Vision ($($script:VisionProvider)) saved and activated! Ready for handwritten notes."
    }
})

$BtnRunQueue.Add_Click({ Run-OcrOnQueue })

$BtnClearQueue.Add_Click({
    Clear-QueueInternal
    $LblStatus.Text = "Queue cleared."
})

$BtnSaveQueuePng.Add_Click({
    if ($script:Queue.Count -eq 0) {
        [System.Windows.MessageBox]::Show($window, "Queue is empty! Capture or add screenshots first.", "Nothing to Save", "OK", "Information") | Out-Null
        return
    }
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $fbd.Description = "Choose a folder to save $($script:Queue.Count) screenshot(s) as PNG"
    $capDefault = Join-Path $PSScriptRoot "captures"
    if (Test-Path $capDefault) { $fbd.SelectedPath = $capDefault }
    if ($fbd.ShowDialog() -eq "OK") {
        $subDir = Join-Path $fbd.SelectedPath ("mlpocr-pngs-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
        New-Item -ItemType Directory -Path $subDir -Force | Out-Null
        for ($i = 0; $i -lt $script:Queue.Count; $i++) {
            $item = $script:Queue[$i]
            $safe = ($item.Label -replace "[^a-zA-Z0-9_-]", "_").Trim("_")
            if ([string]::IsNullOrEmpty($safe)) { $safe = "page" }
            if ($safe.Length -gt 48) { $safe = $safe.Substring(0, 48) }
            $item.Bitmap.Save((Join-Path $subDir ("{0:D2}-{1}.png" -f ($i + 1), $safe)), [System.Drawing.Imaging.ImageFormat]::Png)
        }
        $LblStatus.Text = "Saved $($script:Queue.Count) PNG(s) to $subDir"
    }
    $fbd.Dispose()
})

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
            Export-BitmapsToPdf -Bitmaps $bmps -OutputPath $sfd.FileName
            $LblStatus.Text = "Saved $($bmps.Count)-page PDF: $($sfd.FileName)"
        } catch {
            [System.Windows.MessageBox]::Show($window, "Could not save PDF: $($_.Exception.Message)", "PDF Export Error", "OK", "Warning") | Out-Null
        }
    }
    $sfd.Dispose()
})

$BtnOpenCaptures.Add_Click({
    $capDir = Join-Path $PSScriptRoot "captures"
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

$BtnAbout.Add_Click({
    Show-FormattedDialog -Title "About MLPocr" -Subtitle "Windows 10/11 Multi-Page, PDF & AI Vision OCR v$($script:AppVersion) (MIT License)" -Sections @(
        @{
            Heading = "Purpose"
            Body = "Built-in screen text extractors only read a single visible frame. MLPocr captures multi-page slides, scrolling web documents, PDFs, or handwritten notes in one batch and copies clean text straight to your Clipboard."
        },
        @{
            Heading = "Key Features"
            Body = "• Instant Offline Print OCR via Microsoft Windows.Media.Ocr + Built-in Windows.Data.Pdf renderer.`n• AI Vision Mode (Google Gemini Auto-Latest Model / Local Ollama) for pro-level cursive handwriting & math notes.`n• Smart 'Boost faded ink' cleaner + Auto-EXIF orientation fix for phone photos.`n• Auto / Light / Dark themes + GitHub Release update alerts & 1-click self-updater."
        }
    )
})

$BtnGuide.Add_Click({
    Show-FormattedDialog -Title "Complete Step-by-Step User Guide" -Subtitle "Every Feature Explained Simply (v$($script:AppVersion))" -Sections @(
        @{
            Heading = "1. Auto Multi-Page Capture (Browser PDFs, Slides & Books)"
            Body = "• Step 1: Open your browser/PDF viewer and zoom out cleanly (`Ctrl + -`) so a full slide fits.`n• Step 2: Click 'Select Slide / PDF Area' and drag over the page body (skip browser tabs).`n• Step 3: Set 'Pages' or tick 'Auto-detect total pages', choose 'Next-Page Action' (Page Down / Right Arrow / Mouse Wheel Scroll), then click 'Start Auto-Capture + OCR (3s delay)' and switch to your reader window."
        },
        @{
            Heading = "2. Manual Queue, Clipboard & Local PDFs"
            Body = "• '+ Snap Area (3s)': Manually snap scrolled screens one by one.`n• '+ Paste Image' or Ctrl+V: Paste screenshots straight from Windows Snipping Tool (Win+Shift+S).`n• '+ Images...' / '+ PDF File...': Queue up to 50 photos or render local multi-page PDFs offline.`n• 'OCR Queue & Copy' (Ctrl+Enter): Extracts all queued pages in order and copies text automatically."
        },
        @{
            Heading = "3. Table Mode -> Excel / Google Sheets / CSV"
            Body = "• Select 'Table (Excel/CSV)' in the Output pills (uses AI Vision for clean | Col 1 | Col 2 | Markdown tables).`n• Click 'OCR Queue & Copy' (Ctrl+Enter).`n• Click 'Copy Excel' to paste straight into Excel/Sheets columns, or click 'Save .csv...' for UTF-8 BOM CSV with Hindi/Tamil/currency preserved."
        },
        @{
            Heading = "4. Handwriting, Math Equations & Image Toggles"
            Body = "• Engine: Choose 'Standard (Offline Print)' for offline printed PDFs, or 'AI Vision (Gemini / Ollama)' for cursive handwriting & Hindi/Tamil notes.`n• 'LaTeX Math': Unchecked outputs pure Unicode math (x², ±, aligned matrices); checked outputs `$...$` and `\\begin{bmatrix}` for Word, Notion & Overleaf.`n• 'Boost faded ink': Brightens dim scans before OCR. 'Strip headers (3+)': Removes repeated page watermarks.`n• 'Save PNGs...' / 'Save PDF...': Export captured queue directly as PNG files or one multi-page PDF."
        },
        @{
            Heading = "5. Smart Highlighting & Shortcuts"
            Body = "• Watch the 'Next Step' pill and glowing button borders — MLPocr automatically highlights the next logical action after each step.`n• Keyboard: Ctrl+V (Paste screenshot) • Ctrl+Enter (Extract Queue) • F1 (Open this Guide)."
        }
    )
})

function Show-WhatsNewDialog {
    Show-FormattedDialog -Title "What's New in MLPocr v$($script:AppVersion)" -Subtitle "Latest Features & Improvements • rahool.me" -Sections @(
        @{
            Heading = "1. Markdown (.md) & Notion / Obsidian Formatter (New in v1.8.1)"
            Body = "Select 'Markdown (.md)' in Output format pills to extract notes with # headings, lists, code fences, tables, and `$...$` / `$$...$$` math — then click 'Save .md...'."
        },
        @{
            Heading = "2. Table Mode -> Copy Excel & Save .csv"
            Body = "Select 'Table (Excel/CSV)' to extract bills, marksheets, and grids as clean Markdown tables, then click 'Copy Excel' (TSV) or 'Save .csv...' (UTF-8 BOM)."
        },
        @{
            Heading = "3. Terminal-Free MLPocr.exe, Smart Highlights & Shortcuts"
            Body = "Direct WinGUI host with custom Taskbar icon, Windows Installed apps registration, glowing next-step buttons, Ctrl+Enter OCR, F1 Guide, and Menu -> Download & Release History."
        }
    )
}

$BtnWhatsNew.Add_Click({ Show-WhatsNewDialog })
$BtnWhatsNewMenu.Add_Click({ Show-WhatsNewDialog })

$BtnShortcuts.Add_Click({
    Show-FormattedDialog -Title "Keyboard Shortcuts" -Subtitle "Fast Navigation Inside MLPocr Desktop" -Sections @(
        @{
            Heading = "Available Shortcuts"
            Body = "• Ctrl + V : Paste image(s) from Windows Clipboard into Queue`n• Ctrl + Enter : Run 'OCR Queue & Copy' on queued items`n• F1 : Open Complete Step-by-Step User Guide"
        }
    )
})

$BtnReleaseHist.Add_Click({
    Start-Process "https://github.com/rawh00l/multi-page-screen-ocr/blob/main/DOWNLOADS.md"
})

$BtnPrivacy.Add_Click({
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
})

$BtnHelp.Add_Click({
    Show-FormattedDialog -Title "Help, Troubleshooting & Support" -Subtitle "v$($script:AppVersion) • Support Contact: pr918120@gmail.com" -Sections @(
        @{
            Heading = "Contact & Support"
            Body = "Maintainer: Rahul Patel`nSupport Email: pr918120@gmail.com`nGitHub: https://github.com/rawh00l/multi-page-screen-ocr`nVersion: v$($script:AppVersion) (MIT License)`n`nFor bug reports or feature requests, email pr918120@gmail.com or open a GitHub Issue."
        },
        @{
            Heading = "Common Troubleshooting (FAQs)"
            Body = "• API key missing/error in AI Vision: Click 'Setup API Key / Ollama...' and paste a free key from aistudio.google.com, or switch to 'Standard (Offline Print)' for printed documents.`n• Pages not turning during Auto-Capture: Click inside your browser/PDF during the 3-second countdown, or switch Next-Page Action to Mouse Wheel Scroll Down.`n• Updates: Turn 'Update Notifications' ON in Menu to receive push alerts when a new version drops."
        }
    )
})

function Invoke-InstallUpdate {
    param([Parameter(Mandatory)]$Release)
    if (-not $Release -or -not $Release.ZipUrl) {
        [System.Windows.MessageBox]::Show($window, "Could not find the Windows package in release $($Release.Version). Please download it from GitHub Releases.", "Update Unavailable", "OK", "Information") | Out-Null
        return
    }
    $LblStatus.Text = "Downloading $($Release.Version)..."
    Pump-UI
    $tmpZip = Join-Path $env:TEMP "MultiPageOCR-update.zip"
    $tmpExtract = Join-Path $env:TEMP "MultiPageOCR-update-dir"
    if (Test-Path $tmpExtract) { Remove-Item $tmpExtract -Recurse -Force }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $Release.ZipUrl -OutFile $tmpZip -UseBasicParsing
    Expand-Archive -Path $tmpZip -DestinationPath $tmpExtract -Force
    $srcFolder = Get-ChildItem -Path $tmpExtract -Filter "MultiPageOCR.ps1" -Recurse | Select-Object -First 1 | ForEach-Object { $_.Directory.FullName }
    if (-not $srcFolder) { throw "Downloaded archive was incomplete. Please try again." }

    $targetDir = $PSScriptRoot
    $escSrc = ($srcFolder -replace "'", "''")
    $escDst = ($targetDir -replace "'", "''")
    $escVer = ($($Release.Version) -replace "^[vV]", "" -replace "'", "''")
    $updaterCmd = "1..20 | ForEach-Object { if (-not (Get-Process MLPocr -ErrorAction SilentlyContinue)) { break }; Start-Sleep -Milliseconds 250 }; Get-Process MLPocr -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 200; Copy-Item -Path '$escSrc\*' -Destination '$escDst' -Recurse -Force; `$exe = Join-Path '$escDst' 'MLPocr.exe'; `$ico = Join-Path '$escDst' 'app-icon.ico'; if (Test-Path `$exe) { try { `$ws = New-Object -ComObject WScript.Shell; foreach (`$lnk in @((Join-Path ([Environment]::GetFolderPath('Desktop')) 'MLPocr.lnk'), (Join-Path (Join-Path ([Environment]::GetFolderPath('Programs')) 'MLPocr') 'MLPocr.lnk'))) { if (Test-Path `$lnk) { `$s = `$ws.CreateShortcut(`$lnk); `$s.TargetPath = `$exe; `$s.Arguments = ''; `$s.WorkingDirectory = '$escDst'; if (Test-Path `$ico) { `$s.IconLocation = `$ico }; `$s.Save() } }; `$reg = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiPageScreenOCR'; if (Test-Path `$reg) { Set-ItemProperty -Path `$reg -Name 'DisplayVersion' -Value '$escVer' -ErrorAction SilentlyContinue } } catch {}; Start-Process `$exe } else { Start-Process powershell.exe -ArgumentList '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$escDst\MultiPageOCR.ps1`"' -WindowStyle Hidden }"
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "powershell.exe"
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command $updaterCmd"
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    [void][System.Diagnostics.Process]::Start($psi)
    $window.Close()
}

function Show-WindowsUpdatePushToast {
    param([Parameter(Mandatory)]$Release)
    try {
        $ni = New-Object System.Windows.Forms.NotifyIcon
        $icoPath = Join-Path $PSScriptRoot "app-icon.ico"
        if (Test-Path $icoPath) {
            $ni.Icon = New-Object System.Drawing.Icon($icoPath)
        } else {
            $ni.Icon = [System.Drawing.SystemIcons]::Information
        }
        $ni.BalloonTipTitle = "MLPocr Update Available ($($Release.Version))"
        $ni.BalloonTipText = "A new version of MLPocr is ready (you have v$($script:AppVersion)). Click this notification or the top banner to update!"
        $ni.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info
        $ni.Visible = $true

        $cleanup = New-Object System.Windows.Threading.DispatcherTimer
        $cleanup.Interval = [TimeSpan]::FromSeconds(12)
        $cleanup.Add_Tick({
            $cleanup.Stop()
            try { $ni.Visible = $false; $ni.Dispose() } catch {}
        })
        $ni.Add_BalloonTipClicked({
            try {
                $cleanup.Stop()
                $ni.Visible = $false
                $ni.Dispose()
            } catch {}
            if ($script:PendingUpdateRelease) {
                $ans = [System.Windows.MessageBox]::Show($window, "Download and install MLPocr $($script:PendingUpdateRelease.Version) now?", "Install Update", "YesNo", "Information")
                if ($ans -eq "Yes") {
                    try { Invoke-InstallUpdate -Release $script:PendingUpdateRelease } catch {
                        [System.Windows.MessageBox]::Show($window, "Could not install update automatically: $($_.Exception.Message)", "Update Error", "OK", "Warning") | Out-Null
                    }
                }
            }
        })
        $ni.ShowBalloonTip(9000)
        $cleanup.Start()
    } catch {}
}

function Show-UpdateBannerForRelease {
    param([Parameter(Mandatory)]$Release, [switch]$PushToast)
    $script:PendingUpdateRelease = $Release
    $LblUpdateBanner.Text = "✨ MLPocr $($Release.Version) is available (current: v$($script:AppVersion)) — ready to update!"
    $PanelUpdateBanner.Visibility = [System.Windows.Visibility]::Visible
    if ($PushToast -and ($script:LastNotifiedVersion -ne $Release.Version)) {
        $script:LastNotifiedVersion = $Release.Version
        Save-AppSettings
        Show-WindowsUpdatePushToast -Release $Release
    }
}

$BtnUpdateBannerNow.Add_Click({
    if ($script:PendingUpdateRelease) {
        try {
            Invoke-InstallUpdate -Release $script:PendingUpdateRelease
        } catch {
            [System.Windows.MessageBox]::Show($window, "Could not install update: $($_.Exception.Message)", "Update Error", "OK", "Warning") | Out-Null
        }
    }
})

$BtnUpdateBannerDismiss.Add_Click({
    $PanelUpdateBanner.Visibility = [System.Windows.Visibility]::Collapsed
})

$BtnUpdateNotify.Add_Click({
    $script:UpdateNotifyEnabled = -not $script:UpdateNotifyEnabled
    Update-NotifyMenuUI
    Save-AppSettings
    $state = if ($script:UpdateNotifyEnabled) { "enabled" } else { "turned off" }
    $LblStatus.Text = "Update push notifications $state."
})

$BtnUpdate.Add_Click({
    try {
        $LblStatus.Text = "Checking GitHub Releases for updates..."
        Pump-UI
        $rel = Get-LatestGitHubRelease
        $script:LastUpdateCheckUtc = [DateTime]::UtcNow.ToString("o")
        Save-AppSettings
        if (Test-IsNewerVersion -Current $script:AppVersion -Latest $rel.Version) {
            Show-UpdateBannerForRelease -Release $rel
            $ans = [System.Windows.MessageBox]::Show(
                $window,
                "New version $($rel.Version) is available (current: v$($script:AppVersion)).`n`nDownload and update automatically now?",
                "Update Available",
                "YesNo",
                "Information"
            )
            if ($ans -eq "Yes") {
                Invoke-InstallUpdate -Release $rel
            } else {
                $LblStatus.Text = "Update available: $($rel.Version)"
            }
        } else {
            $PanelUpdateBanner.Visibility = [System.Windows.Visibility]::Collapsed
            $LblStatus.Text = "You are on the latest version (v$($script:AppVersion))."
            [System.Windows.MessageBox]::Show($window, "You are already on the latest version (v$($script:AppVersion)).", "Up to Date", "OK", "Information") | Out-Null
        }
    } catch {
        $LblStatus.Text = "Could not check for updates right now."
        [System.Windows.MessageBox]::Show($window, "Could not check for updates. Please check your internet connection and try again.", "Update Check Failed", "OK", "Warning") | Out-Null
    }
})

$window.Add_PreviewKeyDown({
    param($s, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::F1) {
        $e.Handled = $true
        $BtnGuide.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.MenuItem]::ClickEvent))
    } elseif ($e.Key -eq [System.Windows.Input.Key]::Enter -and ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control)) {
        if ($script:Queue.Count -gt 0) {
            $e.Handled = $true
            Run-OcrOnQueue
        }
    }
})

# Non-blocking, zero-battery startup update check (throttled to max once every 12 hours)
$window.Add_ContentRendered({
    Update-GuidedHighlight
    if ($script:LastSeenVersion -ne $script:AppVersion) {
        $script:LastSeenVersion = $script:AppVersion
        Save-AppSettings
        $window.Dispatcher.BeginInvoke([Action]{
            try {
                if ([System.Windows.MessageBox]::Show($window, "MLPocr upgraded to v$($script:AppVersion)!`n`n• Markdown (.md) Export & Notion/Obsidian Formatter`n• Table Mode -> Copy Excel & Save .csv`n• Terminal-free MLPocr.exe & Smart Next-Step Highlights`n`nOpen 'What's New' & Guide now?", "Welcome to MLPocr v$($script:AppVersion)", "YesNo", "Information") -eq "Yes") {
                    Show-WhatsNewDialog
                }
            } catch {}
        }) | Out-Null
    }
    if (-not $script:UpdateNotifyEnabled) { return }
    $shouldCheck = $true
    if (-not [string]::IsNullOrWhiteSpace($script:LastUpdateCheckUtc)) {
        try {
            $lastDt = [DateTime]::Parse($script:LastUpdateCheckUtc, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)
            if (([DateTime]::UtcNow - $lastDt).TotalHours -lt 12.0) { $shouldCheck = $false }
        } catch {}
    }
    if (-not $shouldCheck) { return }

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
                    $zipAsset = $resp.assets | Where-Object { $_.name -match '\.zip$' } | Select-Object -First 1
                    $rel = @{
                        Version = [string]$resp.tag_name
                        Notes   = [string]$resp.body
                        ZipUrl  = if ($zipAsset) { [string]$zipAsset.browser_download_url } else { $null }
                        HtmlUrl = [string]$resp.html_url
                    }
                    $script:LastUpdateCheckUtc = [DateTime]::UtcNow.ToString("o")
                    Save-AppSettings
                    if (-not [string]::IsNullOrWhiteSpace($rel.Version) -and (Test-IsNewerVersion -Current $script:AppVersion -Latest $rel.Version)) {
                        Show-UpdateBannerForRelease -Release $rel -PushToast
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

$window.Add_Closed({
    Clear-QueueInternal
    Clear-LastSnapshots
})

[void]$window.ShowDialog()
