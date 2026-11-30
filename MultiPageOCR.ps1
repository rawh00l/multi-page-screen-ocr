# Multi-Page Screen & Image OCR Extractor (Modern WPF Edition)
# DPI-safe, responsive Windows 10/11 desktop app powered by Windows.Media.Ocr

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
. (Join-Path $PSScriptRoot "ocr-core.ps1")

[NativeInput]::SetProcessDPIAware() | Out-Null
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:OcrEngine = Get-WindowsOcrEngine
if (-not $script:OcrEngine) {
    [System.Windows.MessageBox]::Show("Windows OCR Engine could not be initialized on this system.", "Error", "OK", "Error") | Out-Null
    exit 1
}

$script:Queue = New-Object System.Collections.Generic.List[hashtable]
$script:SelectedRegion = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds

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
    $overlay.Add_MouseMove({
        param($s, $e)
        if ($script:dragStart) {
            $x = [Math]::Min($script:dragStart.X, $e.X)
            $y = [Math]::Min($script:dragStart.Y, $e.Y)
            $w = [Math]::Abs($e.X - $script:dragStart.X)
            $h = [Math]::Abs($e.Y - $script:dragStart.Y)
            $script:dragRect = New-Object System.Drawing.Rectangle($x, $y, $w, $h)
            $overlay.Invalidate()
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
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Multi-Page Screen &amp; Image OCR Extractor"
        Width="1060" Height="760" MinWidth="900" MinHeight="640"
        WindowStartupLocation="CenterScreen"
        Background="#F1F5F9" FontFamily="Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="CardStyle" TargetType="Border">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#CBD5E1"/>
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
      <Setter Property="BorderBrush" Value="#CBD5E1"/>
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="Foreground" Value="#0F172A"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Opacity" Value="0.9"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="bd" Property="Opacity" Value="0.5"/>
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
      <Setter Property="BorderBrush" Value="#CBD5E1"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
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
          <Border Background="#2563EB" CornerRadius="6" Padding="10,4" Margin="0,0,12,0" VerticalAlignment="Center">
            <TextBlock Text="OCR" Foreground="White" FontWeight="Bold" FontSize="14"/>
          </Border>
          <StackPanel>
            <TextBlock Text="Multi-Page Screen &amp; Image OCR Extractor" Foreground="White" FontSize="16" FontWeight="Bold"/>
            <TextBlock Text="Offline Windows WinRT OCR  •  2x Bicubic Upscale  •  Layout Reconstruction" Foreground="#94A3B8" FontSize="12"/>
          </StackPanel>
        </StackPanel>
        <Button x:Name="BtnMenu" Grid.Column="1" Content="Menu  ▾" Style="{StaticResource BtnNav}" VerticalAlignment="Center" Padding="14,6">
          <Button.ContextMenu>
            <ContextMenu x:Name="HeaderContextMenu" FontFamily="Segoe UI" FontSize="13">
              <MenuItem x:Name="MenuAbout" Header="About"/>
              <MenuItem x:Name="MenuGuide" Header="How to Use"/>
              <MenuItem x:Name="MenuHelp" Header="Help &amp; Support"/>
              <Separator/>
              <MenuItem x:Name="MenuPrivacy" Header="Privacy Policy &amp; Terms"/>
            </ContextMenu>
          </Button.ContextMenu>
        </Button>
      </Grid>
    </Border>

    <!-- Card 1: Auto Multi-Page Capture -->
    <Border Grid.Row="1" Style="{StaticResource CardStyle}" Margin="16,12,16,8">
      <StackPanel>
        <TextBlock Text="1. Auto Multi-Page Capture (Online PDFs, Slides &amp; Scrollable Pages)"
                   FontWeight="Bold" FontSize="13.5" Foreground="#1E3A5F" Margin="0,0,0,10"/>

        <Grid Margin="0,0,0,10">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <Button x:Name="BtnRegion" Grid.Column="0" Content="Select Slide / PDF Area" Style="{StaticResource BtnPrimary}"/>
          <Border Grid.Column="1" Background="#F8FAFC" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="6"
                  Padding="10,5" Margin="12,0" VerticalAlignment="Center">
            <TextBlock x:Name="LblRegion" Text="Area: Full Primary Screen" Foreground="#334155" FontSize="12.5" TextTrimming="CharacterEllipsis"/>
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
          <TextBlock Grid.Column="0" Text="Pages:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="#334155" Margin="0,0,8,0"/>
          <TextBox x:Name="TxtPages" Grid.Column="1" Text="5" Style="{StaticResource InputBox}" Margin="0,0,16,0"/>

          <TextBlock Grid.Column="2" Text="Next-Page Action:" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="#334155" Margin="0,0,8,0"/>
          <ComboBox x:Name="CmbAction" Grid.Column="3" SelectedIndex="0" FontSize="13" Padding="8,5" Margin="0,0,16,0">
            <ComboBoxItem Content="Page Down ({PGDN})"/>
            <ComboBoxItem Content="Right Arrow ({RIGHT})"/>
            <ComboBoxItem Content="Down Arrow ({DOWN})"/>
            <ComboBoxItem Content="Spacebar ( )"/>
            <ComboBoxItem Content="Mouse Wheel Scroll Down"/>
          </ComboBox>

          <TextBlock Grid.Column="4" Text="Wait (ms):" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="#334155" Margin="0,0,8,0"/>
          <TextBox x:Name="TxtDelay" Grid.Column="5" Text="1200" Style="{StaticResource InputBox}" Margin="0,0,16,0"/>

          <Button x:Name="BtnAutoCapture" Grid.Column="7" Content="Start Auto-Capture + OCR (3s delay)" Style="{StaticResource BtnSuccess}" Padding="18,8"/>
        </Grid>
      </StackPanel>
    </Border>

    <!-- Card 2: Manual Queue & Smart Processing -->
    <Border Grid.Row="2" Style="{StaticResource CardStyle}" Margin="16,0,16,8">
      <StackPanel>
        <TextBlock Text="2. Manual Multi-Snap, Clipboard &amp; Image Files Queue"
                   FontWeight="Bold" FontSize="13.5" Foreground="#1E3A5F" Margin="0,0,0,10"/>
        <Grid Margin="0,0,0,8">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <Button x:Name="BtnSnapAdd" Grid.Column="0" Content="+ Snap Area (3s delay)" Style="{StaticResource BtnBase}" Margin="0,0,8,0"/>
          <Button x:Name="BtnPasteAdd" Grid.Column="1" Content="+ Paste Clipboard Image" Style="{StaticResource BtnBase}" Margin="0,0,8,0"/>
          <Button x:Name="BtnLoadFiles" Grid.Column="2" Content="+ Load Image Files..." Style="{StaticResource BtnBase}"/>

          <Border Grid.Column="4" Background="#EFF6FF" BorderBrush="#BFDBFE" BorderThickness="1" CornerRadius="12" Padding="12,4" Margin="0,0,10,0" VerticalAlignment="Center">
            <TextBlock x:Name="LblQueue" Text="Queued: 0" FontWeight="Bold" Foreground="#1E40AF" FontSize="12.5"/>
          </Border>
          <Button x:Name="BtnRunQueue" Grid.Column="5" Content="OCR Queue &amp; Copy" Style="{StaticResource BtnTeal}" Margin="0,0,8,0"/>
          <Button x:Name="BtnClearQueue" Grid.Column="6" Content="Clear" Style="{StaticResource BtnBase}"/>
        </Grid>

        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <CheckBox x:Name="ChkStripWatermarks" Grid.Column="0" Content="Auto-remove repeated headers/watermarks across 3+ pages" IsChecked="True" FontSize="12.5" Margin="0,0,20,0" VerticalAlignment="Center"/>
          <CheckBox x:Name="ChkSavePngs" Grid.Column="1" Content="Save captured page PNGs in captures/ (for diagrams)" IsChecked="True" FontSize="12.5" VerticalAlignment="Center"/>
          <Button x:Name="BtnOpenCaptures" Grid.Column="3" Content="Open captures/ Folder" Style="{StaticResource BtnBase}" Padding="10,4" FontSize="12"/>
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
          <TextBlock Text="Extracted Text Output (Auto-copied to Clipboard)" FontWeight="Bold" FontSize="13" Foreground="#1E3A5F"/>
          <TextBlock x:Name="LblStats" Text="0 chars" HorizontalAlignment="Right" Foreground="#64748B" FontSize="12"/>
        </DockPanel>
        <TextBox x:Name="TxtOut" Grid.Row="1" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                 HorizontalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="13" Padding="10"
                 BorderBrush="#CBD5E1" BorderThickness="1" Background="#FAFAFA"/>
      </Grid>
    </Border>

    <!-- Bottom Status & Actions -->
    <Border Grid.Row="4" Background="#FFFFFF" BorderBrush="#CBD5E1" BorderThickness="0,1,0,0" Padding="16,10">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <TextBlock x:Name="LblStatus" Text="Ready. Select your PDF/slide area, configure pages, and click Start Auto-Capture."
                   VerticalAlignment="Center" Foreground="#475569" FontSize="12.5" TextTrimming="CharacterEllipsis" Margin="0,0,12,0"/>
        <StackPanel Grid.Column="1" Orientation="Horizontal">
          <Button x:Name="BtnCopyAll" Content="Copy All Text" Style="{StaticResource BtnDark}" Margin="0,0,8,0"/>
          <Button x:Name="BtnSaveTxt" Content="Save .txt..." Style="{StaticResource BtnBase}"/>
        </StackPanel>
      </Grid>
    </Border>
  </Grid>
</Window>
"@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))

# Bind named elements
$BtnMenu          = $window.FindName("BtnMenu")
$HeaderMenu       = $BtnMenu.ContextMenu
$BtnAbout         = $HeaderMenu.Items[0]
$BtnGuide         = $HeaderMenu.Items[1]
$BtnHelp          = $HeaderMenu.Items[2]
$BtnPrivacy       = $HeaderMenu.Items[4]

$BtnMenu.Add_Click({
    $HeaderMenu.PlacementTarget = $BtnMenu
    $HeaderMenu.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
    $HeaderMenu.IsOpen = $true
})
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
$LblQueue         = $window.FindName("LblQueue")
$BtnRunQueue      = $window.FindName("BtnRunQueue")
$BtnClearQueue    = $window.FindName("BtnClearQueue")
$ChkStripWatermarks = $window.FindName("ChkStripWatermarks")
$ChkSavePngs      = $window.FindName("ChkSavePngs")
$BtnOpenCaptures  = $window.FindName("BtnOpenCaptures")
$LblStats         = $window.FindName("LblStats")
$TxtOut           = $window.FindName("TxtOut")
$LblStatus        = $window.FindName("LblStatus")
$BtnCopyAll       = $window.FindName("BtnCopyAll")
$BtnSaveTxt       = $window.FindName("BtnSaveTxt")

$LblRegion.Text = "Area: Full Primary Screen ($($script:SelectedRegion.Width)x$($script:SelectedRegion.Height))"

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
    <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="16">
      <StackPanel x:Name="ContentHost"/>
    </ScrollViewer>
    <Border Grid.Row="2" Background="#FFFFFF" BorderBrush="#CBD5E1" BorderThickness="0,1,0,0" Padding="16,10">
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
    $hostPanel = $dlg.FindName("ContentHost")

    foreach ($sec in $Sections) {
        $card = New-Object System.Windows.Controls.Border
        $card.Background = [System.Windows.Media.Brushes]::White
        $card.BorderBrush = ([System.Windows.Media.BrushConverter]::new()).ConvertFromString("#CBD5E1")
        $card.BorderThickness = New-Object System.Windows.Thickness(1)
        $card.CornerRadius = New-Object System.Windows.CornerRadius(6)
        $card.Padding = New-Object System.Windows.Thickness(14, 10, 14, 10)
        $card.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)

        $sp = New-Object System.Windows.Controls.StackPanel
        $hdr = New-Object System.Windows.Controls.TextBlock
        $hdr.Text = $sec.Heading
        $hdr.FontWeight = [System.Windows.FontWeights]::Bold
        $hdr.FontSize = 13.5
        $hdr.Foreground = ([System.Windows.Media.BrushConverter]::new()).ConvertFromString("#1E3A5F")
        $hdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
        $sp.Children.Add($hdr) | Out-Null

        $body = New-Object System.Windows.Controls.TextBlock
        $body.Text = $sec.Body
        $body.TextWrapping = [System.Windows.TextWrapping]::Wrap
        $body.FontSize = 13
        $body.LineHeight = 20
        $body.Foreground = ([System.Windows.Media.BrushConverter]::new()).ConvertFromString("#334155")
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
function Update-QueueUI {
    $LblQueue.Text = "Queued: $($script:Queue.Count)"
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

function Run-OcrOnQueue {
    if ($script:Queue.Count -eq 0) { return }
    $total = $script:Queue.Count
    $rawPages = @()

    $sessionDir = $null
    if ($ChkSavePngs.IsChecked) {
        $sessionDir = Join-Path $PSScriptRoot ("captures\session-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
        New-Item -ItemType Directory -Path $sessionDir -Force | Out-Null
    }

    for ($i = 0; $i -lt $total; $i++) {
        $item = $script:Queue[$i]
        $LblStatus.Text = "Running 2x Smart OCR on $($item.Label) ($($i + 1)/$total)..."
        Pump-UI
        if ($sessionDir) {
            $safeName = ($item.Label -replace "[^a-zA-Z0-9_-]", "_")
            $item.Bitmap.Save((Join-Path $sessionDir ("{0:D2}-{1}.png" -f ($i + 1), $safeName)), [System.Drawing.Imaging.ImageFormat]::Png)
        }
        $text = Invoke-OcrOnBitmap -Bitmap $item.Bitmap -OcrEngine $script:OcrEngine -Upscale2x $true
        $rawPages += $text
    }

    if ($ChkStripWatermarks.IsChecked) {
        $rawPages = Remove-RepeatedWatermarks -PageTexts $rawPages -MinPageOccurrences 3
    }

    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $total; $i++) {
        $null = $sb.AppendLine("===== $($script:Queue[$i].Label) =====")
        if ([string]::IsNullOrWhiteSpace($rawPages[$i])) {
            $null = $sb.AppendLine("[No text detected]")
        } else {
            $null = $sb.AppendLine($rawPages[$i])
        }
        $null = $sb.AppendLine("")
    }
    $combined = $sb.ToString().Trim()
    $TxtOut.Text = $combined
    $LblStats.Text = "$($combined.Length) chars"
    if (-not [string]::IsNullOrWhiteSpace($combined)) {
        [System.Windows.Forms.Clipboard]::SetText($combined)
        $extra = if ($sessionDir) { " PNGs saved in captures/." } else { "" }
        $LblStatus.Text = "Done! Extracted $total page(s) and copied ALL text to Clipboard.$extra"
    } else {
        $LblStatus.Text = "Finished OCR on $total page(s), but no text was detected."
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

$TxtOut.Add_TextChanged({
    $LblStats.Text = "$($TxtOut.Text.Length) chars"
})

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

    foreach ($q in $script:Queue) { $q.Bitmap.Dispose() }
    $script:Queue.Clear()
    Update-QueueUI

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

$BtnPasteAdd.Add_Click({
    if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
        $img = [System.Windows.Forms.Clipboard]::GetImage()
        $bmp = New-Object System.Drawing.Bitmap($img)
        $img.Dispose()
        $idx = $script:Queue.Count + 1
        $script:Queue.Add(@{ Label = "Clipboard $idx"; Bitmap = $bmp })
        Update-QueueUI
        $LblStatus.Text = "Added Clipboard image #$idx to queue."
    } else {
        [System.Windows.MessageBox]::Show($window, "Clipboard does not currently contain an image.", "No Image", "OK", "Information") | Out-Null
    }
})

$BtnLoadFiles.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Multiselect = $true
    $dlg.Filter = "Images (*.png;*.jpg;*.jpeg;*.bmp;*.webp)|*.png;*.jpg;*.jpeg;*.bmp;*.webp"
    if ($dlg.ShowDialog() -eq "OK") {
        foreach ($file in ($dlg.FileNames | Sort-Object)) {
            $fs = [System.IO.File]::OpenRead($file)
            $img = [System.Drawing.Image]::FromStream($fs)
            $bmp = New-Object System.Drawing.Bitmap($img)
            $img.Dispose(); $fs.Dispose()
            $script:Queue.Add(@{ Label = [System.IO.Path]::GetFileName($file); Bitmap = $bmp })
        }
        Update-QueueUI
        $LblStatus.Text = "Loaded $($dlg.FileNames.Count) image(s) into queue. Click 'OCR Queue & Copy'."
    }
    $dlg.Dispose()
})

$BtnRunQueue.Add_Click({ Run-OcrOnQueue })

$BtnClearQueue.Add_Click({
    foreach ($q in $script:Queue) { $q.Bitmap.Dispose() }
    $script:Queue.Clear()
    Update-QueueUI
    $LblStatus.Text = "Queue cleared."
})

$BtnOpenCaptures.Add_Click({
    $capDir = Join-Path $PSScriptRoot "captures"
    if (-not (Test-Path $capDir)) { New-Item -ItemType Directory -Path $capDir -Force | Out-Null }
    Start-Process explorer.exe $capDir
})

$BtnCopyAll.Add_Click({
    if (-not [string]::IsNullOrWhiteSpace($TxtOut.Text)) {
        [System.Windows.Forms.Clipboard]::SetText($TxtOut.Text)
        $LblStatus.Text = "Copied all extracted text to Clipboard!"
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
    Show-FormattedDialog -Title "About Multi-Page Screen & Image OCR Extractor" -Subtitle "Windows 10/11 Offline Batch OCR Utility (MIT License)" -Sections @(
        @{
            Heading = "Purpose"
            Body = "Built-in screen text extractors only read a single visible frame. This tool captures multi-page slides, scrolling web documents, or image queues in one batch and copies all extracted text to your Clipboard."
        },
        @{
            Heading = "Key Engineering Features"
            Body = "• Native Microsoft Windows.Media.Ocr engine (zero external downloads).`n• 2x High-Quality Bicubic upscaling for sharper small options and symbols.`n• Coordinate-sorted (Y, X) layout reconstruction to preserve line alignment.`n• Auto-detect end mode (stops automatically when consecutive frames match).`n• Automatic repeated-header/watermark filter across 3+ pages.`n• Optional PNG archiving in captures/ for reviewing diagrams and equations."
        }
    )
})

$BtnGuide.Add_Click({
    Show-FormattedDialog -Title "How to Use — Step-by-Step Guide" -Subtitle "Auto-Capture for Online PDFs / Slides & Manual Image Queue" -Sections @(
        @{
            Heading = "Method A: Auto Multi-Page Capture (Browser PDFs & Slides)"
            Body = "1. Open your document/slides in Brave, Chrome, or Edge and zoom out slightly (Ctrl + -) so one full page fits comfortably.`n2. Click 'Select Slide / PDF Area' and drag a rectangle strictly over the content area.`n3. Set 'Pages' (or tick 'Auto-detect total pages') and choose 'Next-Page Action' (Page Down, Right Arrow, or Mouse Wheel Scroll Down).`n4. Click 'Start Auto-Capture + OCR (3s delay)' and switch to your browser within 3 seconds.`n5. When done, all pages are extracted and automatically copied to your Clipboard."
        },
        @{
            Heading = "Method B: Manual Multi-Snap & Image Files Queue"
            Body = "• Click '+ Snap Area (3s delay)' repeatedly while scrolling manually.`n• Or use '+ Paste Clipboard Image' / '+ Load Image Files...' to batch-OCR existing screenshots.`n• Click 'OCR Queue & Copy' to combine every page into Clipboard."
        }
    )
})

$BtnPrivacy.Add_Click({
    Show-FormattedDialog -Title "Privacy Policy, Copyright & Legal Disclaimer" -Subtitle "100% Offline Execution • Zero Telemetry" -Sections @(
        @{
            Heading = "1. Privacy Policy"
            Body = "This application runs strictly locally on your Windows computer using Microsoft's built-in Windows.Media.Ocr API. It makes zero network requests, collects zero telemetry or analytics, and never uploads screenshots or text. Saved PNGs (captures/) and .txt exports stay exclusively on your device."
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
    Show-FormattedDialog -Title "Help, Troubleshooting & Support" -Subtitle "v1.0.0 • Support Contact: pr918120@gmail.com" -Sections @(
        @{
            Heading = "Contact & Support"
            Body = "Maintainer: Rahul Patel`nSupport Email: pr918120@gmail.com`nGitHub: https://github.com/rawh00l/multi-page-screen-ocr`nVersion: v1.0.0 (MIT License)`n`nFor bug reports or feature requests, email pr918120@gmail.com or open a GitHub Issue with your Windows version, browser/viewer name, and a brief description of the issue."
        },
        @{
            Heading = "Common Troubleshooting (FAQs)"
            Body = "• Pages are not turning automatically: Make sure you switch to your browser/PDF window during the 3-second countdown, or change 'Next-Page Action' from Page Down to Mouse Wheel Scroll Down.`n• Text lines or diagrams look incomplete: Increase Wait (ms) to 1800–2000 for slow pages, and check the high-res PNGs saved in captures/.`n• OCR engine error on startup: Open Windows Settings -> Time & Language -> Language & Region and verify English (US) / OCR language features are installed."
        }
    )
})

$window.Add_Closed({
    foreach ($q in $script:Queue) { $q.Bitmap.Dispose() }
})

[void]$window.ShowDialog()
