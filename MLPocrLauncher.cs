using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("MLPocr")]
[assembly: AssemblyDescription("MLPocr - Multi-Page Screen, PDF & Handwriting OCR")]
[assembly: AssemblyProduct("MLPocr")]
[assembly: AssemblyCompany("rahool.me")]
[assembly: AssemblyVersion("1.7.5.0")]
[assembly: AssemblyFileVersion("1.7.5.0")]

namespace MlpOcrLauncher
{
    internal static class Program
    {
        [STAThread]
        private static int Main()
        {
            string exeDir = AppDomain.CurrentDomain.BaseDirectory;
            string localScript = Path.Combine(exeDir, "MultiPageOCR.ps1");
            string installedScript = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "MultiPageScreenOCR",
                "MultiPageOCR.ps1"
            );

            string scriptPath = File.Exists(localScript)
                ? localScript
                : (File.Exists(installedScript) ? installedScript : null);

            if (scriptPath == null)
            {
                MessageBox.Show(
                    "Could not find MultiPageOCR.ps1.\n\nKeep MLPocr.exe in the extracted folder or run Install-MultiPageOCR.bat first.",
                    "MLPocr",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Warning
                );
                return 1;
            }

            string psPath = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.System),
                @"WindowsPowerShell\v1.0\powershell.exe"
            );
            if (!File.Exists(psPath))
            {
                psPath = "powershell.exe";
            }

            var psi = new ProcessStartInfo
            {
                FileName = psPath,
                Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + scriptPath + "\"",
                WorkingDirectory = Path.GetDirectoryName(scriptPath),
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden
            };

            try
            {
                Process.Start(psi);
                return 0;
            }
            catch (Exception ex)
            {
                MessageBox.Show(
                    "Unable to start MLPocr:\n\n" + ex.Message,
                    "MLPocr Launch Error",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
                return 1;
            }
        }
    }
}
