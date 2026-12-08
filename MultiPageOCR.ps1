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

$script:AppVersion = "1.5.1"
$script:Queue = New-Object System.Collections.Generic.List[hashtable]
$script:SelectedRegion = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds

# Persist lightweight preferences (Theme, OCR Engine, Handwriting Script, Boost Ink, Page Headers, Optional AI Vision)
$script:ConfigDir = Join-Path $env:LOCALAPPDATA "MultiPageScreenOCR"
$script:ConfigPath = Join-Path $script:ConfigDir "settings.json"
$script:ThemeMode = "Auto"
$script:SavedEngineMode = "Standard"
$script:SavedHwLang = "en"
$script:SavedBoostInk = $false
$script:SavedIncludeHeaders = $false
$script:VisionProvider = "Gemini"
$script:VisionApiKey = ""
$script:VisionEndpoint = "http://localhost:11434/v1/chat/completions"
$script:VisionModel = "llama3.2-vision"
if (Test-Path $script:ConfigPath) {
    try {
        $cfg = Get-Content -Raw $script:ConfigPath | ConvertFrom-Json
        if ($cfg.theme -in @("Auto", "Light", "Dark")) { $script:ThemeMode = $cfg.theme }
        if ($cfg.engine -in @("Standard", "Handwriting", "Vision")) { $script:SavedEngineMode = $cfg.engine }
        if ($cfg.hwLang -in @("en", "devanagari", "latin")) { $script:SavedHwLang = $cfg.hwLang }
        if ($null -ne $cfg.boostInk) { $script:SavedBoostInk = [bool]$cfg.boostInk }
        if ($null -ne $cfg.includeHeaders) { $script:SavedIncludeHeaders = [bool]$cfg.includeHeaders }
        if ($cfg.visionProvider -in @("Gemini", "Custom")) { $script:VisionProvider = $cfg.visionProvider }
        if ($null -ne $cfg.visionKey) { $script:VisionApiKey = [string]$cfg.visionKey }
        if (-not [string]::IsNullOrWhiteSpace($cfg.visionEndpoint)) { $script:VisionEndpoint = [string]$cfg.visionEndpoint }
        if (-not [string]::IsNullOrWhiteSpace($cfg.visionModel)) { $script:VisionModel = [string]$cfg.visionModel }
    } catch {}
}

function Save-AppSettings {
    try {
        if (-not (Test-Path $script:ConfigDir)) { New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null }
        @{
            theme          = $script:ThemeMode
            engine         = $script:SavedEngineMode
            hwLang         = $script:SavedHwLang
            boostInk       = $script:SavedBoostInk
            includeHeaders = $script:SavedIncludeHeaders
            visionProvider = $script:VisionProvider
            visionKey      = $script:VisionApiKey
            visionEndpoint = $script:VisionEndpoint
            visionModel    = $script:VisionModel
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
        FontFamily="Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
    <SolidColorBrush x:Key="AppBg" Color="#F1F5F9"/>
    <SolidColorBrush x:Key="CardBg" Color="#FFFFFF"/>
    <SolidColorBrush x:Key="SubBg" Color="#F8FAFC"/>
    <SolidColorBrush x:Key="InputBg" Color="#FAFAFA"/>
    <SolidColorBrush x:Key="BorderBrushCol" Color="#CBD5E1"/>
    <SolidColorBrush x:Key="TextPrimary" Color="#0F172A"/>
    <SolidColorBrush x:Key="TextHeading" Color="#1E3A5F"/>
    <SolidColorBrush x:Key="TextMuted" Color="#475569"/>
    <SolidColorBrush x:Key="BadgeBg" Color="#EFF6FF"/>
    <SolidColorBrush x:Key="BadgeFg" Color="#1E40AF"/>

    <Style x:Key="CardStyle" TargetType="Border">
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="8"/>
      <Setter Property="Padding" Value="16,12"/>
    </Style>
    <Style x:Key="BtnBase" TargetType="Button">
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="BorderBrush" Value="{DynamicResource BorderBrushCol}"/>
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Opacity" Value="0.88"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="bd" Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnPrimary" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#2563EB"/>
      <Setter Property="BorderBrush" Value="#1D4ED8"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="BtnSuccess" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#16A34A"/>
      <Setter Property="BorderBrush" Value="#15803D"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="BtnTeal" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#0F766E"/>
      <Setter Property="BorderBrush" Value="#0D5E57"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="BtnDark" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#1E3A5F"/>
      <Setter Property="BorderBrush" Value="#172E4D"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="BtnDanger" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="BorderBrush" Value="#FCA5A5"/>
      <Setter Property="Foreground" Value="#DC2626"/>
    </Style>
    <Style x:Key="BtnNav" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#334155"/>
      <Setter Property="BorderBrush" Value="#475569"/>
      <Setter Property="Foreground" Value="#F8FAFC"/>
      <Setter Property="Padding" Value="12,5"/>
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
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header Bar -->
    <Border Grid.Row="0" Background="#0F172A" Padding="20,12">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <Border Background="#0F766E" CornerRadius="6" Padding="10,4" Margin="0,0,12,0" VerticalAlignment="Center">
            <TextBlock Text="MLPocr" Foreground="White" FontWeight="Bold" FontSize="14"/>
          </Border>
          <StackPanel>
            <TextBlock Text="MLPocr" Foreground="White" FontSize="16" FontWeight="Bold"/>
            <TextBlock Text="Multi-Page Screen, PDF &amp; Handwriting OCR (Windows WinRT + PP-OCRv5)" Foreground="#94A3B8" FontSize="12"/>
          </StackPanel>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnTheme" Content="Theme: Auto" Style="{StaticResource BtnNav}" Margin="0,0,8,0"/>
          <Button x:Name="BtnMenu" Content="Menu  ▾" Style="{StaticResource BtnNav}" Padding="14,6">
            <Button.ContextMenu>
              <ContextMenu x:Name="HeaderContextMenu" FontFamily="Segoe UI" FontSize="13">
                <MenuItem x:Name="MenuAbout" Header="About"/>
                <MenuItem x:Name="MenuGuide" Header="How to Use"/>
                <MenuItem x:Name="MenuHelp" Header="Help &amp; Support"/>
                <MenuItem x:Name="MenuUpdate" Header="Check for Updates"/>
                <Separator/>
                <MenuItem x:Name="MenuPrivacy" Header="Privacy Policy &amp; Terms"/>
              </ContextMenu>
            </Button.ContextMenu>
          </Button>
        </StackPanel>
      </Grid>
    </Border>

    <!-- Card 1: Auto Multi-Page Capture -->
    <Border Grid.Row="1" Style="{StaticResource CardStyle}" Margin="16,12,16,8">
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
    <Border Grid.Row="2" Style="{StaticResource CardStyle}" Margin="16,0,16,8">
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
            <ColumnDefinition Width="230"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="160"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <TextBlock Grid.Column="0" Text="OCR Engine:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,8,0"/>
          <ComboBox x:Name="CmbOcrEngine" Grid.Column="1" SelectedIndex="0" FontSize="12.5" Padding="8,4" Margin="0,0,12,0">
            <ComboBoxItem Content="Standard (Windows Print OCR)"/>
            <ComboBoxItem Content="Handwriting AI (PP-OCRv5 Offline)"/>
            <ComboBoxItem Content="AI Vision (Free Gemini / Ollama)"/>
          </ComboBox>
          <TextBlock Grid.Column="2" Text="Script:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}" Margin="0,0,8,0"/>
          <ComboBox x:Name="CmbHwLang" Grid.Column="3" SelectedIndex="0" FontSize="12.5" Padding="8,4" Margin="0,0,10,0">
            <ComboBoxItem Content="English (Handwriting)"/>
            <ComboBoxItem Content="Hindi / Devanagari"/>
            <ComboBoxItem Content="Latin Multilingual"/>
          </ComboBox>
          <Button x:Name="BtnSetupHw" Grid.Column="4" Content="Enable Offline Handwriting (~25 MB)" Style="{StaticResource BtnPrimary}" Padding="10,4" FontSize="12"/>
        </Grid>

        <!-- Selected Image / PDF Visual Confirmation & Thumbnail Strip -->
        <Border x:Name="PanelQueuePreview" Visibility="Collapsed" Background="{DynamicResource SubBg}" BorderBrush="#10B981" BorderThickness="1.5" CornerRadius="8" Padding="10,8" Margin="0,0,0,8">
          <StackPanel>
            <TextBlock x:Name="LblSelectedBanner" Text="✓ Selected 0 item(s)" Foreground="#10B981" FontWeight="Bold" FontSize="12" Margin="0,0,0,6"/>
            <ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
              <StackPanel x:Name="PnlThumbnails" Orientation="Horizontal"/>
            </ScrollViewer>
          </StackPanel>
        </Border>

        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <WrapPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
            <CheckBox x:Name="ChkBoostInk" Content="Boost faded ink" IsChecked="False" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
            <CheckBox x:Name="ChkIncludeHeaders" Content="Include page labels" IsChecked="False" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
            <CheckBox x:Name="ChkStripWatermarks" Content="Strip headers (3+)" IsChecked="True" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
            <CheckBox x:Name="ChkSavePngs" Content="Save PNGs" IsChecked="True" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
            <CheckBox x:Name="ChkAutoResetQueue" Content="Auto-reset" IsChecked="True" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
            <CheckBox x:Name="ChkAppendMode" Content="Append" IsChecked="False" FontSize="12" Margin="0,2,14,2" VerticalAlignment="Center"/>
          </WrapPanel>
          <Button x:Name="BtnOpenCaptures" Grid.Column="1" Content="Open captures/" Style="{StaticResource BtnBase}" Padding="10,4" FontSize="12" VerticalAlignment="Center"/>
        </Grid>
      </StackPanel>
    </Border>

    <!-- Card 3: Output Text Box -->
    <Border Grid.Row="3" Style="{StaticResource CardStyle}" Margin="16,0,16,8" Padding="14,10">
      <Grid>
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>
        <DockPanel Grid.Row="0" Margin="0,0,0,6">
          <TextBlock Text="Extracted Text Output (Auto-copied to Clipboard)" FontWeight="Bold" FontSize="13" Foreground="{DynamicResource TextHeading}"/>
          <TextBlock x:Name="LblStats" Text="0 chars • 0 lines" HorizontalAlignment="Right" Foreground="{DynamicResource TextMuted}" FontSize="12"/>
        </DockPanel>
        <TextBox x:Name="TxtOut" Grid.Row="1" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                 HorizontalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="13" Padding="10"
                 Background="{DynamicResource InputBg}" Foreground="{DynamicResource TextPrimary}"
                 BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="1"/>
      </Grid>
    </Border>

    <!-- Bottom Status & Actions -->
    <Border Grid.Row="4" Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource BorderBrushCol}" BorderThickness="0,1,0,0" Padding="16,10">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <TextBlock x:Name="LblStatus" Text="Ready. Select your PDF/slide area, configure pages, and click Start Auto-Capture."
                   VerticalAlignment="Center" Foreground="{DynamicResource TextMuted}" FontSize="12.5" TextTrimming="CharacterEllipsis" Margin="0,0,12,0"/>
        <StackPanel Grid.Column="1" Orientation="Horizontal">
          <Button x:Name="BtnCleanText" Content="Clean Formatting" Style="{StaticResource BtnBase}" Margin="0,0,8,0"/>
          <Button x:Name="BtnClearText" Content="Clear Text" Style="{StaticResource BtnDanger}" Margin="0,0,8,0"/>
          <Button x:Name="BtnCopyAll" Content="Copy All Text" Style="{StaticResource BtnDark}" Margin="0,0,8,0"/>
          <Button x:Name="BtnSaveTxt" Content="Save .txt..." Style="{StaticResource BtnBase}"/>
        </StackPanel>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$iconFile = Join-Path $PSScriptRoot "app-icon.ico"
if (Test-Path $iconFile) {
    try {
        $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri]::new($iconFile))
    } catch {}
}

# Bind named elements
$BtnTheme         = $window.FindName("BtnTheme")
$BtnMenu          = $window.FindName("BtnMenu")
$HeaderMenu       = $BtnMenu.ContextMenu
$BtnAbout         = $HeaderMenu.Items[0]
$BtnGuide         = $HeaderMenu.Items[1]
$BtnHelp          = $HeaderMenu.Items[2]
$BtnUpdate        = $HeaderMenu.Items[3]
$BtnPrivacy       = $HeaderMenu.Items[5]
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
$CmbHwLang        = $window.FindName("CmbHwLang")
$BtnSetupHw       = $window.FindName("BtnSetupHw")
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
$BtnOpenCaptures  = $window.FindName("BtnOpenCaptures")
$LblStats         = $window.FindName("LblStats")
$TxtOut           = $window.FindName("TxtOut")
$LblStatus        = $window.FindName("LblStatus")
$BtnCleanText     = $window.FindName("BtnCleanText")
$BtnClearText     = $window.FindName("BtnClearText")
$BtnCopyAll       = $window.FindName("BtnCopyAll")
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
        Set-ThemeBrush "AppBg"          "#0B1120"
        Set-ThemeBrush "CardBg"         "#1E293B"
        Set-ThemeBrush "SubBg"          "#0F172A"
        Set-ThemeBrush "InputBg"        "#0F172A"
        Set-ThemeBrush "BorderBrushCol" "#334155"
        Set-ThemeBrush "TextPrimary"    "#F1F5F9"
        Set-ThemeBrush "TextHeading"    "#93C5FD"
        Set-ThemeBrush "TextMuted"      "#94A3B8"
        Set-ThemeBrush "BadgeBg"        "#1E3A8A"
        Set-ThemeBrush "BadgeFg"        "#DBEAFE"
    } else {
        Set-ThemeBrush "AppBg"          "#F1F5F9"
        Set-ThemeBrush "CardBg"         "#FFFFFF"
        Set-ThemeBrush "SubBg"          "#F8FAFC"
        Set-ThemeBrush "InputBg"        "#FAFAFA"
        Set-ThemeBrush "BorderBrushCol" "#CBD5E1"
        Set-ThemeBrush "TextPrimary"    "#0F172A"
        Set-ThemeBrush "TextHeading"    "#1E3A5F"
        Set-ThemeBrush "TextMuted"      "#475569"
        Set-ThemeBrush "BadgeBg"        "#EFF6FF"
        Set-ThemeBrush "BadgeFg"        "#1E40AF"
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
    <Border Grid.Row="0" Background="#0F172A" Padding="18,12">
      <StackPanel>
        <TextBlock x:Name="DlgTitle" Text="" Foreground="White" FontSize="15.5" FontWeight="Bold" TextWrapping="Wrap"/>
        <TextBlock x:Name="DlgSubtitle" Text="" Foreground="#94A3B8" FontSize="12" Margin="0,2,0,0" TextWrapping="Wrap"/>
      </StackPanel>
    </Border>
    <ScrollViewer x:Name="DlgScroll" Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="16">
      <StackPanel x:Name="ContentHost"/>
    </ScrollViewer>
    <Border x:Name="DlgFooter" Grid.Row="2" Background="#FFFFFF" BorderBrush="#CBD5E1" BorderThickness="0,1,0,0" Padding="16,10">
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
        $dlg.Background = $conv.ConvertFromString("#0B1120")
        $dlg.FindName("DlgFooter").Background = $conv.ConvertFromString("#1E293B")
        $dlg.FindName("DlgFooter").BorderBrush = $conv.ConvertFromString("#334155")
    }

    $hostPanel = $dlg.FindName("ContentHost")
    foreach ($sec in $Sections) {
        $card = New-Object System.Windows.Controls.Border
        $card.Background = $conv.ConvertFromString($(if ($isDark) { "#1E293B" } else { "#FFFFFF" }))
        $card.BorderBrush = $conv.ConvertFromString($(if ($isDark) { "#334155" } else { "#CBD5E1" }))
        $card.BorderThickness = New-Object System.Windows.Thickness(1)
        $card.CornerRadius = New-Object System.Windows.CornerRadius(6)
        $card.Padding = New-Object System.Windows.Thickness(14, 10, 14, 10)
        $card.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)

        $sp = New-Object System.Windows.Controls.StackPanel
        $hdr = New-Object System.Windows.Controls.TextBlock
        $hdr.Text = $sec.Heading
        $hdr.FontWeight = [System.Windows.FontWeights]::Bold
        $hdr.FontSize = 13.5
        $hdr.Foreground = $conv.ConvertFromString($(if ($isDark) { "#93C5FD" } else { "#1E3A5F" }))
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

function Update-QueueUI {
    $count = $script:Queue.Count
    $LblQueue.Text = "Queued: $count"
    if ($PnlThumbnails) { $PnlThumbnails.Children.Clear() }
    if ($count -le 0) {
        if ($PanelQueuePreview) { $PanelQueuePreview.Visibility = [System.Windows.Visibility]::Collapsed }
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

function Pump-UI {
    $frame = New-Object System.Windows.Threading.DispatcherFrame
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
        [System.Windows.Threading.DispatcherPriority]::Background,
        [System.Action[object]]{ param($f) $f.Continue = $false },
        $frame
    ) | Out-Null
    [System.Windows.Threading.Dispatcher]::PushFrame($frame)
}

function Get-SelectedHwLangId {
    switch ($CmbHwLang.SelectedIndex) {
        1 { return "devanagari" }
        2 { return "latin" }
        default { return "en" }
    }
}

function Update-HandwritingStatusUI {
    $idx = $CmbOcrEngine.SelectedIndex
    $isHw = ($idx -eq 1)
    $isVision = ($idx -eq 2)
    $CmbHwLang.IsEnabled = $isHw
    if ($isVision) {
        $hasCfg = ($script:VisionProvider -eq "Custom") -or (-not [string]::IsNullOrWhiteSpace($script:VisionApiKey))
        $BtnSetupHw.Content = if ($hasCfg) { "AI Vision Ready ($($script:VisionProvider)) ⚙" } else { "Configure Free Gemini / Ollama..." }
        $BtnSetupHw.IsEnabled = $true
        return
    }
    $langId = Get-SelectedHwLangId
    $ready = Test-HandwritingPackInstalled -LangId $langId
    if ($ready) {
        $BtnSetupHw.Content = "Offline AI Ready ✓"
        $BtnSetupHw.IsEnabled = $false
    } else {
        $BtnSetupHw.Content = if ($isHw) { "Download Offline Pack (~25 MB)" } else { "Enable Handwriting AI (~25 MB)" }
        $BtnSetupHw.IsEnabled = $true
    }
}

function Show-AiVisionConfigDialog {
    $isDark = Resolve-IsDarkTheme
    $bgHex = if ($isDark) { "#0F172A" } else { "#F8FAFC" }
    $fgHex = if ($isDark) { "#F1F5F9" } else { "#0F172A" }
    $boxHex = if ($isDark) { "#1E293B" } else { "#FFFFFF" }
    $footBgHex = if ($isDark) { "#1E293B" } else { "#FFFFFF" }
    $borderHex = if ($isDark) { "#334155" } else { "#CBD5E1" }
    [xml]$vx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI Vision Setup (Free Gemini / Vertex Key or Local Ollama)"
        Width="520" SizeToContent="Height" MinHeight="430" MaxHeight="680"
        WindowStartupLocation="CenterOwner" ResizeMode="CanResize"
        Background="$bgHex" Foreground="$fgHex" FontFamily="Segoe UI">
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
          <ComboBoxItem Content="Google Gemini 2.5 Flash (AI Studio / Vertex Express Key)"/>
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
        <Button x:Name="BtnVSave" Content="Save &amp; Activate" Padding="18,7" Background="#2563EB" Foreground="White" FontWeight="SemiBold" BorderThickness="0" IsDefault="True" Cursor="Hand"/>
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

function Ensure-HandwritingPackWithPrompt {
    $langId = Get-SelectedHwLangId
    if (Test-HandwritingPackInstalled -LangId $langId) { return $true }
    $cfg = Get-HandwritingLangConfig -LangId $langId
    $ans = [System.Windows.MessageBox]::Show(
        $window,
        "Download the free 100% offline PP-OCRv5 Handwriting AI pack ($($cfg.Label))?`n`n• Zero API keys, zero cloud uploads`n• Stored locally in AppData (~12–25 MB one-time download)",
        "Offline Handwriting AI Setup",
        "YesNo",
        "Information"
    )
    if ($ans -ne "Yes") { return $false }
    try {
        $BtnSetupHw.IsEnabled = $false
        Install-HandwritingPack -LangId $langId -OnProgress {
            param($m)
            $LblStatus.Text = $m
            Pump-UI
        }
        Update-HandwritingStatusUI
        return (Test-HandwritingPackInstalled -LangId $langId)
    } catch {
        Update-HandwritingStatusUI
        $LblStatus.Text = "Handwriting setup failed: $($_.Exception.Message)"
        [System.Windows.MessageBox]::Show($window, "Could not download offline pack: $($_.Exception.Message)", "Download Error", "OK", "Warning") | Out-Null
        return $false
    }
}

# Apply saved engine preferences
$CmbOcrEngine.SelectedIndex = switch ($script:SavedEngineMode) { "Handwriting" { 1 } "Vision" { 2 } default { 0 } }
$CmbHwLang.SelectedIndex = switch ($script:SavedHwLang) { "devanagari" { 1 } "latin" { 2 } default { 0 } }
$ChkBoostInk.IsChecked = $script:SavedBoostInk
$ChkIncludeHeaders.IsChecked = $script:SavedIncludeHeaders
Update-HandwritingStatusUI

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
    if ($script:Queue.Count -eq 0) { return }
    try {
        $total = $script:Queue.Count
        $rawPages = @()

        $useHw = ($CmbOcrEngine.SelectedIndex -eq 1)
        $useVision = ($CmbOcrEngine.SelectedIndex -eq 2)
        $langId = Get-SelectedHwLangId
        if ($useHw -and -not (Test-HandwritingPackInstalled -LangId $langId)) {
            if (-not (Ensure-HandwritingPackWithPrompt)) {
                $useHw = $false
                $CmbOcrEngine.SelectedIndex = 0
            }
        }
        if ($useVision -and $script:VisionProvider -eq "Gemini" -and [string]::IsNullOrWhiteSpace($script:VisionApiKey)) {
            if (-not (Show-AiVisionConfigDialog) -or [string]::IsNullOrWhiteSpace($script:VisionApiKey)) {
                $useVision = $false
                $CmbOcrEngine.SelectedIndex = 0
            }
        }

        $sessionDir = $null
        if ($ChkSavePngs.IsChecked) {
            $sessionDir = Join-Path $PSScriptRoot ("captures\session-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
            New-Item -ItemType Directory -Path $sessionDir -Force | Out-Null
        }

        $boost = [bool]$ChkBoostInk.IsChecked
        for ($i = 0; $i -lt $total; $i++) {
            $item = $script:Queue[$i]
            if ($useVision) {
                $LblStatus.Text = "Running AI Vision OCR on $($item.Label) ($($i + 1)/$total)..."
            } elseif ($useHw) {
                $LblStatus.Text = "Running PP-OCRv5 Handwriting AI on $($item.Label) ($($i + 1)/$total)..."
            } else {
                $LblStatus.Text = "Running 2x Smart OCR on $($item.Label) ($($i + 1)/$total)..."
            }
            Pump-UI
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
                $text = Invoke-VisionOcrOnBitmap -Bitmap $item.Bitmap -Provider $script:VisionProvider -ApiKey $script:VisionApiKey -CustomEndpoint $script:VisionEndpoint -CustomModel $script:VisionModel
            } elseif ($useHw) {
                $hwErr = $null
                try {
                    $text = Invoke-HandwritingOcrOnBitmap -Bitmap $item.Bitmap -LangId $langId -BoostInk:$boost
                } catch {
                    $hwErr = $_.Exception.Message
                    $text = ""
                }
                if ([string]::IsNullOrWhiteSpace($text)) {
                    $text = Invoke-OcrOnBitmap -Bitmap $item.Bitmap -OcrEngine $script:OcrEngine -Upscale2x $true -BoostInk:$boost
                    if ([string]::IsNullOrWhiteSpace($text) -and $hwErr) {
                        throw "Offline Handwriting AI failed: $hwErr"
                    }
                }
            } else {
                $text = Invoke-OcrOnBitmap -Bitmap $item.Bitmap -OcrEngine $script:OcrEngine -Upscale2x $true -BoostInk:$boost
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

        if ($ChkAutoResetQueue.IsChecked) {
            Clear-QueueInternal
        }

        if (-not [string]::IsNullOrWhiteSpace($TxtOut.Text)) {
            $copied = Set-ClipboardSafe -Text $TxtOut.Text
            $extra = if ($sessionDir) { " PNGs saved in captures/." } else { "" }
            $clipNote = if ($copied) { "copied ALL text to Clipboard." } else { "extracted text ready (click Copy All Text)." }
            $LblStatus.Text = "Done! Extracted $total page(s) and $clipNote$extra"
        } else {
            $LblStatus.Text = "Finished OCR on $total page(s), but no text was detected."
        }
    } catch {
        $errMsg = $_.Exception.Message
        $LblStatus.Text = "OCR error: $errMsg"
        try {
            if (-not (Test-Path $script:ConfigDir)) { New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null }
            "[$(Get-Date -Format s)] Run-OcrOnQueue: $($_.Exception.ToString())" | Add-Content -Path (Join-Path $script:ConfigDir "last-error.log") -Encoding UTF8
        } catch {}
        [System.Windows.MessageBox]::Show($window, "OCR failed cleanly without closing:`n$errMsg", "OCR Error", "OK", "Warning") | Out-Null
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

$TxtOut.Add_TextChanged({ Update-OutputStats })

$BtnRegion.Add_Click({
    $window.WindowState = "Minimized"
    Start-Sleep -Milliseconds 250
    $rect = Select-ScreenRegion
    $window.WindowState = "Normal"
    $null = $window.Activate()
    if ($rect) {
        $script:SelectedRegion = $rect
        $LblRegion.Text = "Area: X=$($rect.X), Y=$($rect.Y) ($($rect.Width)x$($rect.Height))"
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
            $LblStatus.Text = "Rendering PDF pages from $([System.IO.Path]::GetFileName($dlg.FileName))..."
            Pump-UI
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
        }
    }
    $dlg.Dispose()
})

$CmbOcrEngine.Add_SelectionChanged({
    $script:SavedEngineMode = switch ($CmbOcrEngine.SelectedIndex) { 1 { "Handwriting" } 2 { "Vision" } default { "Standard" } }
    if ($CmbOcrEngine.SelectedIndex -ne 1) {
        Unload-HandwritingOrtEngine
    }
    Save-AppSettings
    Update-HandwritingStatusUI
})

$CmbHwLang.Add_SelectionChanged({
    $script:SavedHwLang = Get-SelectedHwLangId
    Save-AppSettings
    Update-HandwritingStatusUI
})

$ChkBoostInk.Add_Checked({ $script:SavedBoostInk = $true; Save-AppSettings })
$ChkBoostInk.Add_Unchecked({ $script:SavedBoostInk = $false; Save-AppSettings })
$ChkIncludeHeaders.Add_Checked({ $script:SavedIncludeHeaders = $true; Save-AppSettings })
$ChkIncludeHeaders.Add_Unchecked({ $script:SavedIncludeHeaders = $false; Save-AppSettings })

$BtnSetupHw.Add_Click({
    if ($CmbOcrEngine.SelectedIndex -eq 2) {
        if (Show-AiVisionConfigDialog) {
            Update-HandwritingStatusUI
            $LblStatus.Text = "AI Vision ($($script:VisionProvider)) saved! Zero bloat, ready for cursive handwriting."
        }
    } elseif (Ensure-HandwritingPackWithPrompt) {
        $CmbOcrEngine.SelectedIndex = 1
        $script:SavedEngineMode = "Handwriting"
        Save-AppSettings
        $LblStatus.Text = "Handwriting AI (PP-OCRv5) active — 100% free, offline, zero API key!"
    }
})

$BtnRunQueue.Add_Click({ Run-OcrOnQueue })

$BtnClearQueue.Add_Click({
    Clear-QueueInternal
    $LblStatus.Text = "Queue cleared."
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
    Show-FormattedDialog -Title "About MLPocr" -Subtitle "Windows 10/11 Offline Batch & Handwriting OCR v$($script:AppVersion) (MIT License)" -Sections @(
        @{
            Heading = "Purpose"
            Body = "Built-in screen text extractors only read a single visible frame. This tool captures multi-page slides, scrolling web documents, or image queues in one batch and copies all extracted text to your Clipboard."
        },
        @{
            Heading = "Key Engineering Features"
            Body = "• Native Microsoft Windows.Media.Ocr engine (zero external downloads) + Built-in Windows.Data.Pdf renderer.`n• Optional PP-OCRv5 Mobile Handwriting AI via ONNX Runtime (100% free, zero API keys, runs locally in AppData).`n• Smart 'Boost faded ink' illumination cleaner for shadowed notebook scans.`n• Auto / Light / Dark themes synced with Windows personalization.`n• 2x High-Quality Bicubic upscaling + Coordinate-sorted (Y, X) layout reconstruction.`n• Auto-detect end mode + Automatic repeated-header/watermark filter + GitHub Release Updater."
        }
    )
})

$BtnGuide.Add_Click({
    Show-FormattedDialog -Title "How to Use — Step-by-Step Guide" -Subtitle "Auto-Capture for Online PDFs / Slides & Manual Image Queue" -Sections @(
        @{
            Heading = "Method A: Auto Multi-Page Capture (Browser PDFs & Slides)"
            Body = "1. Open your document/slides in Brave, Chrome, or Edge and zoom out slightly (Ctrl + -) so one full page fits comfortably.`n2. Click 'Select Slide / PDF Area' and drag a rectangle strictly over the content area.`n3. Set 'Pages' (or tick 'Auto-detect total pages') and choose 'Next-Page Action'.`n4. Click 'Start Auto-Capture + OCR (3s delay)' and switch to your browser within 3 seconds."
        },
        @{
            Heading = "Method B: Manual Queue, Clean & Append"
            Body = "• Use '+ Snap Area (3s delay)', '+ Paste Clipboard Image', or '+ Load Image Files...' to queue pages.`n• Use 'Clean Formatting' to tidy spacing, 'Clear Text' to wipe output, and 'Theme' to toggle Auto / Light / Dark."
        }
    )
})

$BtnPrivacy.Add_Click({
    Show-FormattedDialog -Title "Privacy Policy, Copyright & Legal Disclaimer" -Subtitle "100% Offline OCR • Zero Telemetry" -Sections @(
        @{
            Heading = "1. Privacy Policy"
            Body = "This application runs OCR strictly locally on your Windows computer using Microsoft's built-in Windows.Media.Ocr API (and optional PP-OCRv5 ONNX handwriting models stored locally in AppData). It never uploads screenshots, PDFs, or text and collects zero telemetry. Network access is used ONLY when you explicitly click 'Check for Updates' or 'Enable Handwriting AI'."
        },
        @{
            Heading = "2. User Responsibility & Copyright"
            Body = "You are solely responsible for ensuring you hold the necessary rights or permissions to capture, extract text from, or store any documents, slides, or images processed with this tool. Do not circumvent DRM or redistribute copyrighted material without authorization."
        },
        @{
            Heading = "3. Disclaimer of Warranty (MIT License)"
            Body = "Provided 'AS IS', without warranty of any kind. OCR accuracy depends on screen DPI, fonts, watermarks, and mathematical formatting. Authors and contributors are not liable for any claim or damages arising from use of this software."
        }
    )
})

$BtnHelp.Add_Click({
    Show-FormattedDialog -Title "Help, Troubleshooting & Support" -Subtitle "v$($script:AppVersion) • Support Contact: pr918120@gmail.com" -Sections @(
        @{
            Heading = "Contact & Support"
            Body = "Maintainer: Rahul Patel`nSupport Email: pr918120@gmail.com`nGitHub: https://github.com/rawh00l/multi-page-screen-ocr`nVersion: v$($script:AppVersion) (MIT License)`n`nFor bug reports or feature requests, email pr918120@gmail.com or open a GitHub Issue with your Windows version, browser/viewer name, and a brief description of the issue."
        },
        @{
            Heading = "Common Troubleshooting (FAQs)"
            Body = "• Pages are not turning automatically: Make sure you switch to your browser/PDF window during the 3-second countdown, or change 'Next-Page Action' from Page Down to Mouse Wheel Scroll Down.`n• Text lines or diagrams look incomplete: Increase Wait (ms) to 1800–2000 for slow pages, and check the high-res PNGs saved in captures/.`n• Updates: Use Menu -> Check for Updates to download and apply the latest release automatically."
        }
    )
})

$BtnUpdate.Add_Click({
    try {
        $LblStatus.Text = "Checking GitHub Releases for updates..."
        Pump-UI
        $rel = Get-LatestGitHubRelease
        if (Test-IsNewerVersion -Current $script:AppVersion -Latest $rel.Version) {
            $ans = [System.Windows.MessageBox]::Show(
                $window,
                "New version $($rel.Version) is available (current: v$($script:AppVersion)).`n`nDownload and update automatically now?",
                "Update Available",
                "YesNo",
                "Information"
            )
            if ($ans -eq "Yes" -and $rel.ZipUrl) {
                $LblStatus.Text = "Downloading $($rel.Version)..."
                Pump-UI
                $tmpZip = Join-Path $env:TEMP "MultiPageOCR-update.zip"
                $tmpExtract = Join-Path $env:TEMP "MultiPageOCR-update-dir"
                if (Test-Path $tmpExtract) { Remove-Item $tmpExtract -Recurse -Force }
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                Invoke-WebRequest -Uri $rel.ZipUrl -OutFile $tmpZip -UseBasicParsing
                Expand-Archive -Path $tmpZip -DestinationPath $tmpExtract -Force
                $srcFolder = Get-ChildItem -Path $tmpExtract -Filter "MultiPageOCR.ps1" -Recurse | Select-Object -First 1 | ForEach-Object { $_.Directory.FullName }
                if (-not $srcFolder) { throw "Downloaded archive did not contain MultiPageOCR.ps1." }

                $targetDir = $PSScriptRoot
                $escSrc = ($srcFolder -replace "'", "''")
                $escDst = ($targetDir -replace "'", "''")
                $updaterCmd = "Start-Sleep -Milliseconds 900; Copy-Item -Path '$escSrc\*' -Destination '$escDst' -Recurse -Force; Start-Process powershell.exe -ArgumentList '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$escDst\MultiPageOCR.ps1`"' -WindowStyle Hidden"
                Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command $updaterCmd" -WindowStyle Hidden
                $window.Close()
            } else {
                $LblStatus.Text = "Update available: $($rel.Version)"
            }
        } else {
            $LblStatus.Text = "You are on the latest version (v$($script:AppVersion))."
            [System.Windows.MessageBox]::Show($window, "You are already on the latest version (v$($script:AppVersion)).", "Up to Date", "OK", "Information") | Out-Null
        }
    } catch {
        $LblStatus.Text = "Update check failed: $($_.Exception.Message)"
        [System.Windows.MessageBox]::Show($window, "Could not check for updates: $($_.Exception.Message)", "Update Error", "OK", "Warning") | Out-Null
    }
})

$window.Dispatcher.add_UnhandledException({
    param($sender, $e)
    $e.Handled = $true
    $msg = if ($e.Exception) { $e.Exception.Message } else { "Unknown UI error" }
    try {
        $LblStatus.Text = "Recovered from error: $msg"
        if (-not (Test-Path $script:ConfigDir)) { New-Item -ItemType Directory -Path $script:ConfigDir -Force | Out-Null }
        "[$(Get-Date -Format s)] DispatcherUnhandled: $($e.Exception.ToString())" | Add-Content -Path (Join-Path $script:ConfigDir "last-error.log") -Encoding UTF8
    } catch {}
    [System.Windows.MessageBox]::Show($window, "An unexpected error was safely caught:`n$msg", "Recovered Error", "OK", "Warning") | Out-Null
})

$window.Add_Closed({
    Clear-QueueInternal
    Unload-HandwritingOrtEngine
})

[void]$window.ShowDialog()
