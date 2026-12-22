using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("Optimizador PC")]
[assembly: AssemblyProduct("Optimizador PC")]
[assembly: AssemblyVersion("1.1.0.0")]
[assembly: AssemblyInformationalVersion("1.1.0-rc.1")]

static class Lanzador {
    [STAThread]
    static int Main(string[] args) {
        try {
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string dir = Path.Combine(local, "OptimizadorPC", "1.1.0-rc.1");
            Directory.CreateDirectory(dir);
            string script = Path.Combine(dir, "OptimizadorPC.ps1");

            byte[] data;
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("OptimizadorPC.ps1"))
            using (var ms = new MemoryStream()) {
                s.CopyTo(ms);
                data = ms.ToArray();
            }
            if (!File.Exists(script) || !Igual(File.ReadAllBytes(script), data)) {
                string temporal = Path.Combine(dir, Guid.NewGuid().ToString("N") + ".tmp");
                try {
                    File.WriteAllBytes(temporal, data);
                    try { File.Move(temporal, script); }
                    catch (IOException) {
                        if (!File.Exists(script)) throw;
                        File.Replace(temporal, script, null);
                    }
                } finally {
                    File.Delete(temporal);
                }
            }

            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
            string comandos = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File " + Citar(script);
            foreach (string arg in args) comandos += " " + Citar(arg);
            var psi = new ProcessStartInfo(ps, comandos) {
                UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = dir
            };
            using (var child = Process.Start(psi)) {
                if (args.Length == 0) return 0;
                child.WaitForExit();
                return child.ExitCode;
            }
        } catch (Exception e) {
            MessageBox.Show("No se pudo abrir Optimizador PC:\n\n" + e.Message,
                "Optimizador PC", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    // Reglas de argumentos de Windows. Las barras antes de comillas se duplican.
    static string Citar(string arg) {
        var s = new StringBuilder("\"");
        int barras = 0;
        foreach (char c in arg) {
            if (c == '\\') { barras++; continue; }
            s.Append('\\', c == '"' ? barras * 2 + 1 : barras);
            s.Append(c);
            barras = 0;
        }
        s.Append('\\', barras * 2);
        s.Append('"');
        return s.ToString();
    }

    static bool Igual(byte[] a, byte[] b) {
        if (a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }
}
