// Lanzador de Optimizador PC: lleva el script dentro, lo copia a
// %LOCALAPPDATA%\OptimizadorPC y lo abre con Windows PowerShell sin consola.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("Optimizador PC")]
[assembly: AssemblyProduct("Optimizador PC")]
[assembly: AssemblyVersion("1.0.0.0")]

static class Lanzador {
    [STAThread]
    static void Main(string[] args) {
        try {
            string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OptimizadorPC");
            Directory.CreateDirectory(dir);
            string script = Path.Combine(dir, "OptimizadorPC.ps1");

            byte[] data;
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("OptimizadorPC.ps1"))
            using (var ms = new MemoryStream()) { s.CopyTo(ms); data = ms.ToArray(); }
            if (!File.Exists(script) || !Igual(File.ReadAllBytes(script), data)) File.WriteAllBytes(script, data);

            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
            var psi = new ProcessStartInfo(ps, "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\" " + string.Join(" ", args)) {
                UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = dir
            };
            Process.Start(psi);
        } catch (Exception e) {
            MessageBox.Show("No se pudo abrir Optimizador PC:\n\n" + e.Message, "Optimizador PC", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    static bool Igual(byte[] a, byte[] b) {
        if (a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }
}
