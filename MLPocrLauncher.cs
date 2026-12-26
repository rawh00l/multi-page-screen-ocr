using System;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows.Forms;

[assembly: AssemblyTitle("MLPocr")]
[assembly: AssemblyDescription("MLPocr - Multi-Page Screen, PDF & Handwriting OCR")]
[assembly: AssemblyProduct("MLPocr")]
[assembly: AssemblyCompany("rahool.me")]
[assembly: AssemblyVersion("1.10.5.0")]
[assembly: AssemblyFileVersion("1.10.5.0")]

namespace MlpOcrLauncher
{
    internal sealed class BypassAuthorizationManager : AuthorizationManager
    {
        public BypassAuthorizationManager() : base("MLPocr") { }

        protected override bool ShouldRun(CommandInfo commandInfo, CommandOrigin origin, System.Management.Automation.Host.PSHost host, out Exception reason)
        {
            reason = null;
            return true;
        }
    }

    internal static class Program
    {
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);

        [STAThread]
        private static int Main()
        {
            try { SetCurrentProcessExplicitAppUserModelID("com.rawh00l.mlpocr.desktop"); } catch { }

            string exeDir = AppDomain.CurrentDomain.BaseDirectory;
            string localScript = Path.Combine(exeDir, "MultiPageOCR.ps1");
            string installDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "MultiPageScreenOCR"
            );
            string installedScript = Path.Combine(installDir, "MultiPageOCR.ps1");

            string scriptPath = File.Exists(localScript)
                ? localScript
                : (File.Exists(installedScript) ? installedScript : null);

            if (scriptPath == null)
            {
                MessageBox.Show(
                    "Could not find MultiPageOCR.ps1.\n\nKeep MLPocr.exe inside the extracted folder or run Install-MultiPageOCR.bat first.",
                    "MLPocr",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Warning
                );
                return 1;
            }

            try
            {
                string scriptDir = Path.GetDirectoryName(scriptPath);
                if (!string.IsNullOrEmpty(scriptDir))
                {
                    Environment.CurrentDirectory = scriptDir;
                }

                InitialSessionState iss = InitialSessionState.CreateDefault();
                iss.AuthorizationManager = new BypassAuthorizationManager();
                iss.ThreadOptions = PSThreadOptions.UseCurrentThread;

                using (Runspace runspace = RunspaceFactory.CreateRunspace(iss))
                {
                    runspace.ApartmentState = System.Threading.ApartmentState.STA;
                    runspace.Open();
                    using (PowerShell ps = PowerShell.Create())
                    {
                        ps.Runspace = runspace;
                        ps.AddCommand(scriptPath);
                        ps.Invoke();

                        if (ps.HadErrors && ps.Streams.Error.Count > 0)
                        {
                            string errMsg = ps.Streams.Error[0].ToString();
                            LogStartupError(installDir, errMsg);
                            MessageBox.Show(
                                "MLPocr encountered a startup error:\n\n" + errMsg,
                                "MLPocr Error",
                                MessageBoxButtons.OK,
                                MessageBoxIcon.Warning
                            );
                            return 1;
                        }
                    }
                }
                return 0;
            }
            catch (Exception ex)
            {
                Exception root = ex.InnerException ?? ex;
                LogStartupError(installDir, ex.ToString());
                MessageBox.Show(
                    "Unable to start MLPocr:\n\n" + root.Message,
                    "MLPocr Launch Error",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
                return 1;
            }
        }

        private static void LogStartupError(string installDir, string details)
        {
            try
            {
                if (!Directory.Exists(installDir)) Directory.CreateDirectory(installDir);
                File.AppendAllText(
                    Path.Combine(installDir, "last-error.log"),
                    "[" + DateTime.Now.ToString("s") + "] Launcher: " + details + Environment.NewLine
                );
            }
            catch { }
        }
    }
}
