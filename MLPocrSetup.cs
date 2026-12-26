using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("MLPocr Setup")]
[assembly: AssemblyDescription("MLPocr Desktop Installer (Multi-Page Screen, PDF & Handwriting OCR)")]
[assembly: AssemblyProduct("MLPocr")]
[assembly: AssemblyCompany("Rahul Patel (rahool.me)")]
[assembly: AssemblyVersion("1.10.5.0")]
[assembly: AssemblyFileVersion("1.10.5.0")]

namespace MlpOcrSetup
{
    internal static class Program
    {
        private const string AppDisplayName = "MLPocr";
        private const string RegistryUninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiPageScreenOCR";
        private const string PayloadResourceName = "MLPocr.payload.zip";

        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        [STAThread]
        private static int Main(string[] args)
        {
            try { SetProcessDPIAware(); } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            bool uninstall = false;
            bool silent = false;
            bool launchAfter = false;
            string customDir = null;

            foreach (string raw in args)
            {
                string a = (raw ?? "").Trim();
                if (a.Equals("--uninstall", StringComparison.OrdinalIgnoreCase) || a.Equals("/uninstall", StringComparison.OrdinalIgnoreCase))
                    uninstall = true;
                else if (a.Equals("--silent", StringComparison.OrdinalIgnoreCase) || a.Equals("/S", StringComparison.OrdinalIgnoreCase) || a.Equals("/silent", StringComparison.OrdinalIgnoreCase))
                    silent = true;
                else if (a.Equals("--launch", StringComparison.OrdinalIgnoreCase))
                    launchAfter = true;
                else if (a.StartsWith("--dir=", StringComparison.OrdinalIgnoreCase))
                    customDir = a.Substring(6).Trim().Trim('"');
            }

            string defaultDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "MultiPageScreenOCR"
            );
            string targetDir = string.IsNullOrWhiteSpace(customDir) ? defaultDir : customDir;
            bool isDefaultLocation = string.Equals(
                Path.GetFullPath(targetDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar),
                Path.GetFullPath(defaultDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar),
                StringComparison.OrdinalIgnoreCase
            );

            if (uninstall)
            {
                return RunUninstall(targetDir, silent, isDefaultLocation);
            }

            if (silent)
            {
                try
                {
                    PerformInstall(targetDir, createDesktop: isDefaultLocation, createStartMenu: isDefaultLocation, writeRegistry: isDefaultLocation, progress: null);
                    if (launchAfter)
                    {
                        LaunchInstalledApp(targetDir);
                    }
                    return 0;
                }
                catch (Exception ex)
                {
                    LogError(defaultDir, ex.ToString());
                    return 1;
                }
            }

            using (var form = new SetupForm(targetDir))
            {
                Application.Run(form);
            }
            return 0;
        }

        internal static string ReadEmbeddedVersion()
        {
            return typeof(Program).Assembly.GetName().Version.ToString(3);
        }

        internal static void PerformInstall(
            string targetDir,
            bool createDesktop,
            bool createStartMenu,
            bool writeRegistry,
            Action<int, string> progress)
        {
            if (progress != null) progress(10, "Stopping any running MLPocr instance...");
            StopRunningApp(targetDir);

            if (!Directory.Exists(targetDir))
                Directory.CreateDirectory(targetDir);

            if (progress != null) progress(35, "Extracting MLPocr application files...");
            using (Stream resStream = typeof(Program).Assembly.GetManifestResourceStream(PayloadResourceName))
            {
                if (resStream == null)
                    throw new InvalidOperationException("Installer payload is missing.");

                using (var archive = new ZipArchive(resStream, ZipArchiveMode.Read))
                {
                    int total = Math.Max(1, archive.Entries.Count);
                    int idx = 0;
                    foreach (ZipArchiveEntry entry in archive.Entries)
                    {
                        idx++;
                        if (string.IsNullOrEmpty(entry.Name)) continue;

                        string rel = entry.FullName.Replace('/', Path.DirectorySeparatorChar);
                        string destPath = Path.GetFullPath(Path.Combine(targetDir, rel));
                        string fullRoot = Path.GetFullPath(targetDir).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
                        if (!destPath.StartsWith(fullRoot, StringComparison.OrdinalIgnoreCase))
                            continue;

                        string parentDir = Path.GetDirectoryName(destPath);
                        if (!string.IsNullOrEmpty(parentDir) && !Directory.Exists(parentDir))
                            Directory.CreateDirectory(parentDir);

                        using (Stream entryStream = entry.Open())
                        using (FileStream fs = new FileStream(destPath, FileMode.Create, FileAccess.Write, FileShare.None))
                        {
                            entryStream.CopyTo(fs);
                        }

                        int pct = 35 + (int)Math.Round((idx / (double)total) * 45.0);
                        if (progress != null) progress(pct, "Installing " + entry.Name + "...");
                    }
                }
            }

            if (progress != null) progress(84, "Creating shortcuts & Windows uninstaller...");
            string uninstallerPath = Path.Combine(targetDir, "Uninstall.exe");
            string selfExe = Application.ExecutablePath;
            if (!string.Equals(Path.GetFullPath(selfExe), Path.GetFullPath(uninstallerPath), StringComparison.OrdinalIgnoreCase))
            {
                File.Copy(selfExe, uninstallerPath, true);
            }

            string exePath = Path.Combine(targetDir, "MLPocr.exe");
            string icoPath = Path.Combine(targetDir, "app-icon.ico");

            if (writeRegistry)
            {
                // Clean up legacy v1.0 shortcut names if present
                try
                {
                    string oldDesk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Multi-Page Screen OCR.lnk");
                    if (File.Exists(oldDesk)) File.Delete(oldDesk);
                    string oldSm = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Multi-Page Screen OCR");
                    if (Directory.Exists(oldSm)) Directory.Delete(oldSm, true);
                }
                catch { }

                if (createDesktop)
                {
                    string deskDir = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                    CreateShortcut(Path.Combine(deskDir, "MLPocr.lnk"), exePath, targetDir, icoPath);
                }
                if (createStartMenu)
                {
                    string smDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "MLPocr");
                    if (!Directory.Exists(smDir)) Directory.CreateDirectory(smDir);
                    CreateShortcut(Path.Combine(smDir, "MLPocr.lnk"), exePath, targetDir, icoPath);
                }

                string detectedVersion = DetectInstalledVersion(targetDir) ?? ReadEmbeddedVersion();
                long totalBytes = 0;
                foreach (string f in Directory.GetFiles(targetDir))
                {
                    try { totalBytes += new FileInfo(f).Length; } catch { }
                }
                int sizeKb = (int)Math.Max(200, Math.Ceiling(totalBytes / 1024.0));

                using (RegistryKey key = Registry.CurrentUser.CreateSubKey(RegistryUninstallKey))
                {
                    if (key != null)
                    {
                        key.SetValue("DisplayName", "MLPocr (Multi-Page Screen & PDF OCR)", RegistryValueKind.String);
                        key.SetValue("DisplayVersion", detectedVersion, RegistryValueKind.String);
                        key.SetValue("Publisher", "Rahul Patel (rahool.me)", RegistryValueKind.String);
                        key.SetValue("InstallLocation", targetDir, RegistryValueKind.String);
                        key.SetValue("URLInfoAbout", "https://rahool.me", RegistryValueKind.String);
                        key.SetValue("DisplayIcon", File.Exists(icoPath) ? icoPath : exePath, RegistryValueKind.String);
                        key.SetValue("UninstallString", "\"" + uninstallerPath + "\" --uninstall", RegistryValueKind.String);
                        key.SetValue("QuietUninstallString", "\"" + uninstallerPath + "\" --uninstall --silent", RegistryValueKind.String);
                        key.SetValue("InstallDate", DateTime.Now.ToString("yyyyMMdd"), RegistryValueKind.String);
                        key.SetValue("EstimatedSize", sizeKb, RegistryValueKind.DWord);
                        key.SetValue("NoModify", 1, RegistryValueKind.DWord);
                        key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
                    }
                }
            }

            if (progress != null) progress(100, "MLPocr installed successfully!");
        }

        private static string DetectInstalledVersion(string dir)
        {
            try
            {
                string psPath = Path.Combine(dir, "MultiPageOCR.ps1");
                if (File.Exists(psPath))
                {
                    string text = File.ReadAllText(psPath);
                    Match m = Regex.Match(text, @"\$script:AppVersion\s*=\s*""([^""]+)""");
                    if (m.Success) return m.Groups[1].Value;
                }
            }
            catch { }
            return null;
        }

        internal static void LaunchInstalledApp(string targetDir)
        {
            string exePath = Path.Combine(targetDir, "MLPocr.exe");
            if (File.Exists(exePath))
            {
                var psi = new ProcessStartInfo
                {
                    FileName = exePath,
                    WorkingDirectory = targetDir,
                    UseShellExecute = true
                };
                Process.Start(psi);
            }
        }

        private static void StopRunningApp(string targetDir)
        {
            foreach (Process p in Process.GetProcessesByName("MLPocr"))
            {
                try
                {
                    string pPath = "";
                    try { pPath = p.MainModule != null ? p.MainModule.FileName : ""; } catch { }
                    if (string.IsNullOrEmpty(pPath) || pPath.StartsWith(targetDir, StringComparison.OrdinalIgnoreCase))
                    {
                        p.Kill();
                        p.WaitForExit(3000);
                    }
                }
                catch { }
            }
        }

        private static void CreateShortcut(string shortcutPath, string targetPath, string workingDir, string iconPath)
        {
            Type shellType = Type.GetTypeFromProgID("WScript.Shell");
            if (shellType == null) return;
            object shell = Activator.CreateInstance(shellType);
            try
            {
                object shortcut = shellType.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { shortcutPath });
                if (shortcut != null)
                {
                    Type scType = shortcut.GetType();
                    scType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, shortcut, new object[] { targetPath });
                    scType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, shortcut, new object[] { workingDir });
                    scType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, shortcut, new object[] { File.Exists(iconPath) ? iconPath : (targetPath + ",0") });
                    scType.InvokeMember("Description", BindingFlags.SetProperty, null, shortcut, new object[] { "MLPocr - Multi-Page Screen, PDF & Handwriting OCR" });
                    scType.InvokeMember("Save", BindingFlags.InvokeMethod, null, shortcut, null);
                    Marshal.FinalReleaseComObject(shortcut);
                }
            }
            finally
            {
                Marshal.FinalReleaseComObject(shell);
            }
        }

        private static int RunUninstall(string targetDir, bool silent, bool removeSystemEntries)
        {
            if (!silent)
            {
                DialogResult ans = MessageBox.Show(
                    "Uninstall MLPocr from this PC?\n\nLocation: " + targetDir,
                    "Uninstall MLPocr",
                    MessageBoxButtons.YesNo,
                    MessageBoxIcon.Question
                );
                if (ans != DialogResult.Yes) return 0;
            }

            StopRunningApp(targetDir);

            if (removeSystemEntries)
            {
                try
                {
                    string deskLnk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "MLPocr.lnk");
                    if (File.Exists(deskLnk)) File.Delete(deskLnk);
                    string smDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "MLPocr");
                    if (Directory.Exists(smDir)) Directory.Delete(smDir, true);
                    Registry.CurrentUser.DeleteSubKeyTree(RegistryUninstallKey, false);
                }
                catch { }
            }

            string[] runtimeFiles = {
                "MLPocr.exe", "MultiPageOCR.ps1", "ocr-core.ps1", "ocr-tools.ps1", "vision-ocr.ps1",
                "app-icon.ico", "app-icon-dark.ico", "app-icon-light.ico", "LICENSE", "settings.json", "last-error.log", "updater.log"
            };
            foreach (string f in runtimeFiles)
            {
                try
                {
                    string p = Path.Combine(targetDir, f);
                    if (File.Exists(p)) File.Delete(p);
                }
                catch { }
            }
            try
            {
                string updDir = Path.Combine(targetDir, "updates");
                if (Directory.Exists(updDir)) Directory.Delete(updDir, true);
            }
            catch { }

            // Schedule self-cleanup for Uninstall.exe (and targetDir if empty)
            try
            {
                string selfExe = Path.Combine(targetDir, "Uninstall.exe");
                if (File.Exists(selfExe) && string.Equals(Path.GetFullPath(Application.ExecutablePath), Path.GetFullPath(selfExe), StringComparison.OrdinalIgnoreCase))
                {
                    Process.Start(new ProcessStartInfo
                    {
                        FileName = "cmd.exe",
                        Arguments = "/c ping -n 2 127.0.0.1 >nul & del /F /Q \"" + selfExe + "\" & rmdir \"" + targetDir + "\" 2>nul",
                        WindowStyle = ProcessWindowStyle.Hidden,
                        CreateNoWindow = true,
                        UseShellExecute = false
                    });
                }
                else
                {
                    string uninst = Path.Combine(targetDir, "Uninstall.exe");
                    if (File.Exists(uninst)) File.Delete(uninst);
                    if (Directory.Exists(targetDir) && Directory.GetFileSystemEntries(targetDir).Length == 0)
                        Directory.Delete(targetDir, false);
                }
            }
            catch { }

            if (!silent)
            {
                MessageBox.Show("MLPocr has been uninstalled.", "Uninstall Complete", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            return 0;
        }

        private static void LogError(string dir, string details)
        {
            try
            {
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                File.AppendAllText(Path.Combine(dir, "setup-error.log"), "[" + DateTime.Now.ToString("s") + "] " + details + Environment.NewLine);
            }
            catch { }
        }
    }

    internal sealed class SetupForm : Form
    {
        private readonly TextBox _txtDir;
        private readonly CheckBox _chkDesktop;
        private readonly CheckBox _chkStartMenu;
        private readonly CheckBox _chkLaunch;
        private readonly ProgressBar _progress;
        private readonly Label _lblStatus;
        private readonly Button _btnInstall;
        private readonly Button _btnBrowse;

        public SetupForm(string defaultDir)
        {
            Text = "MLPocr Setup (v" + Program.ReadEmbeddedVersion() + ")";
            ClientSize = new Size(540, 390);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(2, 2, 2);
            ForeColor = Color.White;
            Font = new Font("Segoe UI", 9.5f, FontStyle.Regular);
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            var header = new Panel
            {
                Dock = DockStyle.Top,
                Height = 76,
                BackColor = Color.FromArgb(9, 11, 16),
                Padding = new Padding(20, 14, 20, 12)
            };
            var lblTitle = new Label
            {
                Text = "Install MLPocr Desktop (v" + Program.ReadEmbeddedVersion() + ")",
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 13.5f, FontStyle.Bold),
                AutoSize = true,
                Location = new Point(20, 14)
            };
            var lblSub = new Label
            {
                Text = "Multi-Page Screen, PDF & Handwriting OCR • rahool.me",
                ForeColor = Color.FromArgb(156, 163, 175),
                Font = new Font("Segoe UI", 9f),
                AutoSize = true,
                Location = new Point(21, 42)
            };
            header.Controls.Add(lblTitle);
            header.Controls.Add(lblSub);
            Controls.Add(header);

            var card = new Panel
            {
                Location = new Point(20, 92),
                Size = new Size(500, 196),
                BackColor = Color.FromArgb(18, 22, 34),
                BorderStyle = BorderStyle.FixedSingle
            };

            var lblLoc = new Label
            {
                Text = "Install Folder (no administrator rights needed):",
                ForeColor = Color.FromArgb(226, 232, 240),
                Font = new Font("Segoe UI", 9f, FontStyle.Bold),
                AutoSize = true,
                Location = new Point(16, 14)
            };
            _txtDir = new TextBox
            {
                Text = defaultDir,
                Location = new Point(16, 38),
                Size = new Size(374, 26),
                BackColor = Color.FromArgb(9, 12, 20),
                ForeColor = Color.White,
                BorderStyle = BorderStyle.FixedSingle
            };
            _btnBrowse = new Button
            {
                Text = "Browse...",
                Location = new Point(398, 37),
                Size = new Size(86, 28),
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.FromArgb(24, 31, 48),
                ForeColor = Color.White,
                Cursor = Cursors.Hand
            };
            _btnBrowse.FlatAppearance.BorderColor = Color.FromArgb(42, 52, 75);
            _btnBrowse.Click += delegate
            {
                using (var fbd = new FolderBrowserDialog { SelectedPath = _txtDir.Text, Description = "Select install folder for MLPocr" })
                {
                    if (fbd.ShowDialog(this) == DialogResult.OK) _txtDir.Text = fbd.SelectedPath;
                }
            };

            _chkDesktop = new CheckBox
            {
                Text = "Create Desktop shortcut (MLPocr)",
                Checked = true,
                AutoSize = true,
                ForeColor = Color.White,
                Location = new Point(16, 82)
            };
            _chkStartMenu = new CheckBox
            {
                Text = "Add Start Menu shortcut & Windows Installed apps entry",
                Checked = true,
                AutoSize = true,
                ForeColor = Color.White,
                Location = new Point(16, 110)
            };
            _chkLaunch = new CheckBox
            {
                Text = "Launch MLPocr immediately after setup completes",
                Checked = true,
                AutoSize = true,
                ForeColor = Color.White,
                Location = new Point(16, 138)
            };

            card.Controls.Add(lblLoc);
            card.Controls.Add(_txtDir);
            card.Controls.Add(_btnBrowse);
            card.Controls.Add(_chkDesktop);
            card.Controls.Add(_chkStartMenu);
            card.Controls.Add(_chkLaunch);
            Controls.Add(card);

            _lblStatus = new Label
            {
                Text = "Ready to install. Single-file setup — zero .bat scripts or clutter.",
                ForeColor = Color.FromArgb(156, 163, 175),
                Location = new Point(20, 300),
                Size = new Size(500, 20)
            };
            _progress = new ProgressBar
            {
                Location = new Point(20, 324),
                Size = new Size(340, 12),
                Minimum = 0,
                Maximum = 100,
                Value = 0
            };
            _btnInstall = new Button
            {
                Text = "Install MLPocr",
                Location = new Point(374, 322),
                Size = new Size(146, 36),
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.FromArgb(0, 120, 212),
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                Cursor = Cursors.Hand
            };
            _btnInstall.FlatAppearance.BorderSize = 0;
            _btnInstall.Click += OnInstallClick;

            Controls.Add(_lblStatus);
            Controls.Add(_progress);
            Controls.Add(_btnInstall);
            AcceptButton = _btnInstall;
        }

        private void OnInstallClick(object sender, EventArgs e)
        {
            string dir = (_txtDir.Text ?? "").Trim();
            if (string.IsNullOrEmpty(dir))
            {
                MessageBox.Show(this, "Please choose a valid install folder.", "MLPocr Setup", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            _btnInstall.Enabled = false;
            _btnBrowse.Enabled = false;
            _txtDir.Enabled = false;

            try
            {
                Program.PerformInstall(
                    dir,
                    _chkDesktop.Checked,
                    _chkStartMenu.Checked,
                    true,
                    delegate (int pct, string msg)
                    {
                        _progress.Value = Math.Max(0, Math.Min(100, pct));
                        _lblStatus.Text = msg;
                        Application.DoEvents();
                    }
                );

                if (_chkLaunch.Checked)
                {
                    Program.LaunchInstalledApp(dir);
                }
                else
                {
                    MessageBox.Show(this, "MLPocr has been installed successfully!", "Setup Complete", MessageBoxButtons.OK, MessageBoxIcon.Information);
                }
                Close();
            }
            catch (Exception ex)
            {
                _btnInstall.Enabled = true;
                _btnBrowse.Enabled = true;
                _txtDir.Enabled = true;
                _lblStatus.Text = "Installation failed: " + ex.Message;
                MessageBox.Show(this, "Could not complete installation:\n\n" + ex.Message, "Setup Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }
    }
}
