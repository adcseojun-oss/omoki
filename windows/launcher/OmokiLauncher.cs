// Omoki.exe launcher - starts Omoki.ps1 without any console window.
// Built automatically by Omoki.ps1 with the csc.exe that ships with Windows (.NET Framework 4).
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("오목이")]
[assembly: AssemblyProduct("오목이 데스크탑 비서")]
[assembly: AssemblyDescription("오목이 데스크탑 비서")]
[assembly: AssemblyVersion("3.1.0.0")]
[assembly: AssemblyFileVersion("3.1.0.0")]

static class OmokiLauncher
{
    [STAThread]
    static void Main()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string ps1 = Path.Combine(dir, "Omoki.ps1");
        if (!File.Exists(ps1))
        {
            MessageBox.Show("Omoki.ps1 파일을 찾을 수 없어요.\n" + dir, "오목이");
            return;
        }
        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        ProcessStartInfo psi = new ProcessStartInfo(ps,
            "-NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + ps1 + "\"");
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = dir;
        try { Process.Start(psi); }
        catch (Exception ex) { MessageBox.Show(ex.Message, "오목이"); }
    }
}
