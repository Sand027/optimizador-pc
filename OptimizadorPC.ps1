#Requires -Version 5.1
<#
  Optimizador PC
  Limpieza de basura y caché, archivos grandes y duplicados, procesos,
  modo enfoque y apps de inicio. Todo lo que borra pide confirmación y
  queda anotado en %LOCALAPPDATA%\OptimizadorPC\registro.log

  Uso:
    powershell -STA -ExecutionPolicy Bypass -File OptimizadorPC.ps1            (ventana)
    powershell -ExecutionPolicy Bypass -File OptimizadorPC.ps1 -Analizar       (solo reporte en consola, no borra nada)
    powershell -STA -ExecutionPolicy Bypass -File OptimizadorPC.ps1 -Capturas docs\capturas   (capturas para la documentación; no borra nada)
#>
param([switch]$Analizar, [switch]$Prueba, [string]$Capturas)

$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic

# ---------------------------------------------------------------- Código nativo
if (-not ('OPC.Scan' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading.Tasks;

namespace OPC {
  public class Entry {
    public string Path; public string Name; public long Bytes; public int Files;
    public DateTime Modified; public bool IsDir; public int Group;
  }

  public static class Native {
    [DllImport("psapi.dll")] public static extern bool EmptyWorkingSet(IntPtr hProcess);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("powrprof.dll")] public static extern uint PowerGetEffectiveOverlayScheme(out Guid g);
    [DllImport("powrprof.dll")] public static extern uint PowerSetActiveOverlayScheme(Guid g);
    [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
    static long pi, pk, pu;
    public static double CpuPercent() {
      long i, k, u; GetSystemTimes(out i, out k, out u);
      long di = i - pi, tot = (k - pk) + (u - pu); pi = i; pk = k; pu = u;
      return tot <= 0 ? 0 : Math.Max(0, Math.Min(100, (tot - di) * 100.0 / tot));
    }
  }

  public static class Scan {
    public static volatile int Count;
    public static volatile bool Cancel;

    // Recorre sin seguir uniones/enlaces y sin detenerse en carpetas sin permiso
    public static List<FileInfo> Files(string root, long minBytes, double minAgeHours, string pattern) {
      var list = new List<FileInfo>();
      if (!Directory.Exists(root)) return list;
      DateTime cut = DateTime.Now.AddHours(-minAgeHours);
      if (!string.IsNullOrEmpty(pattern)) {
        foreach (var p in pattern.Split(';')) {
          try { foreach (var f in new DirectoryInfo(root).EnumerateFiles(p)) { Count++; if (minAgeHours <= 0 || f.LastWriteTime < cut) list.Add(f); } } catch { }
        }
        return list;
      }
      var st = new List<DirectoryInfo>(); st.Add(new DirectoryInfo(root));
      while (st.Count > 0 && !Cancel) {
        var d = st[st.Count - 1]; st.RemoveAt(st.Count - 1);
        try {
          foreach (var f in d.EnumerateFiles()) {
            Count++;
            try { if (f.Length >= minBytes && (minAgeHours <= 0 || f.LastWriteTime < cut)) list.Add(f); } catch { }
          }
        } catch { }
        try { foreach (var s in d.EnumerateDirectories()) if ((s.Attributes & FileAttributes.ReparsePoint) == 0) st.Add(s); } catch { }
      }
      return list;
    }

    public static long[] Measure(string root, double minAgeHours, string pattern) {
      long b = 0, n = 0;
      foreach (var f in Files(root, 0, minAgeHours, pattern)) { try { b += f.Length; n++; } catch { } }
      return new long[] { b, n };
    }
    public static Task<long[]> MeasureAsync(string root, double h, string pattern) { Count = 0; Cancel = false; return Task.Run(() => Measure(root, h, pattern)); }

    public static long[] Clean(string root, double minAgeHours, string pattern) {
      long freed = 0, n = 0, fail = 0;
      foreach (var f in Files(root, 0, minAgeHours, pattern)) {
        if (Cancel) break;
        try {
          long len = f.Length;
          if ((f.Attributes & FileAttributes.ReadOnly) != 0) f.Attributes = FileAttributes.Normal;
          f.Delete(); freed += len; n++;
        } catch { fail++; }
      }
      if (string.IsNullOrEmpty(pattern) && Directory.Exists(root)) RemoveEmptyDirs(new DirectoryInfo(root), true);
      return new long[] { freed, n, fail };
    }
    public static Task<long[]> CleanAsync(string root, double h, string pattern) { Count = 0; Cancel = false; return Task.Run(() => Clean(root, h, pattern)); }

    static void RemoveEmptyDirs(DirectoryInfo d, bool isRoot) {
      DirectoryInfo[] subs;
      try { subs = d.GetDirectories(); } catch { return; }
      foreach (var s in subs) if ((s.Attributes & FileAttributes.ReparsePoint) == 0) RemoveEmptyDirs(s, false);
      if (!isRoot) { try { if (d.GetFileSystemInfos().Length == 0) d.Delete(); } catch { } }
    }

    // Tamaño de cada subcarpeta (un nivel) más los archivos sueltos
    public static List<Entry> FolderSizes(string root) {
      var res = new List<Entry>();
      var di = new DirectoryInfo(root);
      try {
        foreach (var s in di.EnumerateDirectories()) {
          if (Cancel) break;
          if ((s.Attributes & FileAttributes.ReparsePoint) != 0) continue;
          long b = 0; int n = 0;
          foreach (var f in Files(s.FullName, 0, 0, null)) { try { b += f.Length; n++; } catch { } }
          res.Add(new Entry { Path = s.FullName, Name = s.Name, Bytes = b, Files = n, Modified = s.LastWriteTime, IsDir = true });
        }
      } catch { }
      try {
        foreach (var f in di.EnumerateFiles()) {
          Count++;
          res.Add(new Entry { Path = f.FullName, Name = f.Name, Bytes = f.Length, Files = 1, Modified = f.LastWriteTime });
        }
      } catch { }
      res.Sort((a, b) => b.Bytes.CompareTo(a.Bytes));
      return res;
    }
    public static Task<List<Entry>> FolderSizesAsync(string root) { Count = 0; Cancel = false; return Task.Run(() => FolderSizes(root)); }

    public static List<Entry> LargeFiles(string root, long minBytes, int max) {
      var fs = Files(root, minBytes, 0, null);
      fs.Sort((a, b) => b.Length.CompareTo(a.Length));
      var res = new List<Entry>();
      foreach (var f in fs) {
        if (res.Count >= max) break;
        res.Add(new Entry { Path = f.FullName, Name = f.Name, Bytes = f.Length, Files = 1, Modified = f.LastWriteTime });
      }
      return res;
    }
    public static Task<List<Entry>> LargeFilesAsync(string root, long minBytes, int max) { Count = 0; Cancel = false; return Task.Run(() => LargeFiles(root, minBytes, max)); }

    // Mismo tamaño -> hash del primer MB -> hash completo
    public static List<Entry> Duplicates(string root, long minBytes) {
      var bySize = new Dictionary<long, List<FileInfo>>();
      foreach (var f in Files(root, minBytes, 0, null)) {
        List<FileInfo> l;
        if (!bySize.TryGetValue(f.Length, out l)) { l = new List<FileInfo>(); bySize[f.Length] = l; }
        l.Add(f);
      }
      var res = new List<Entry>(); int g = 0;
      foreach (var kv in bySize) {
        if (kv.Value.Count < 2 || Cancel) continue;
        var byPartial = Bucket(kv.Value, 1 << 20);
        foreach (var cand in byPartial.Values) {
          if (cand.Count < 2) continue;
          var groups = kv.Key <= (1 << 20) ? new List<List<FileInfo>> { cand } : new List<List<FileInfo>>(Bucket(cand, -1).Values);
          foreach (var grp in groups) {
            if (grp.Count < 2) continue;
            g++;
            grp.Sort((a, b) => a.LastWriteTime.CompareTo(b.LastWriteTime));
            foreach (var f in grp) res.Add(new Entry { Path = f.FullName, Name = f.Name, Bytes = f.Length, Files = 1, Modified = f.LastWriteTime, Group = g });
          }
        }
      }
      return res;
    }
    public static Task<List<Entry>> DuplicatesAsync(string root, long minBytes) { Count = 0; Cancel = false; return Task.Run(() => Duplicates(root, minBytes)); }

    static Dictionary<string, List<FileInfo>> Bucket(List<FileInfo> files, int limit) {
      var d = new Dictionary<string, List<FileInfo>>();
      foreach (var f in files) {
        if (Cancel) break;
        string h = Hash(f.FullName, limit); if (h == null) continue;
        List<FileInfo> l;
        if (!d.TryGetValue(h, out l)) { l = new List<FileInfo>(); d[h] = l; }
        l.Add(f);
      }
      return d;
    }
    static string Hash(string path, int limit) {
      try {
        using (var sha = SHA256.Create())
        using (var s = File.OpenRead(path)) {
          if (limit < 0) return BitConverter.ToString(sha.ComputeHash(s));
          var buf = new byte[limit]; int read = 0, r;
          while (read < limit && (r = s.Read(buf, read, limit - read)) > 0) read += r;
          return BitConverter.ToString(sha.ComputeHash(buf, 0, read));
        }
      } catch { return null; }
    }
  }
}
'@
}

# ---------------------------------------------------------------- Utilidades
$script:EsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$script:LogDir  = Join-Path $env:LOCALAPPDATA 'OptimizadorPC'
New-Item -ItemType Directory -Force -Path $script:LogDir | Out-Null
$script:LogFile = Join-Path $script:LogDir 'registro.log'

function Write-Log([string]$msg) {
    try { Add-Content -LiteralPath $script:LogFile -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg) -Encoding UTF8 } catch {}
}

function Format-Size([double]$b) {
    if ($b -ge 1GB) { '{0:N2} GB' -f ($b / 1GB) }
    elseif ($b -ge 1MB) { '{0:N1} MB' -f ($b / 1MB) }
    elseif ($b -ge 1KB) { '{0:N0} KB' -f ($b / 1KB) }
    else { '{0:N0} B' -f $b }
}

$script:StatusLabel = $null
function Set-Status([string]$t) {
    if ($script:StatusLabel) { $script:StatusLabel.Text = $t; [System.Windows.Forms.Application]::DoEvents() }
    elseif ($Analizar) { Write-Host $t }
}

# Espera una tarea de C# sin congelar la ventana
function Wait-Task($task, [string]$msg) {

    while (-not $task.IsCompleted) {
        if ($script:StatusLabel) {
            $script:StatusLabel.Text = '{0}  ({1:N0} archivos revisados)' -f $msg, [OPC.Scan]::Count
            [System.Windows.Forms.Application]::DoEvents()
        }
        Start-Sleep -Milliseconds 60
    }
    if ($task.IsFaulted) { throw $task.Exception.InnerException }
    $task.Result
}

function Confirm-Action([string]$text, [string]$title = 'Confirmar') {
    [System.Windows.Forms.MessageBox]::Show($text, $title, 'YesNo', 'Warning') -eq 'Yes'
}

function Show-Info([string]$text, [string]$title = 'Optimizador PC') {
    [void][System.Windows.Forms.MessageBox]::Show($text, $title, 'OK', 'Information')
}

function Get-RecycleBinRoots {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } |
        ForEach-Object { Join-Path $_.RootDirectory.FullName "`$Recycle.Bin\$sid" } |
        Where-Object { Test-Path -LiteralPath $_ }
}

# Envía a la papelera (recuperable). Windows muestra su propio aviso si no cabe.
$script:NoBorrar = @($env:windir, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:USERPROFILE, $env:APPDATA, $env:LOCALAPPDATA,
    [Environment]::GetFolderPath('MyDocuments'), [Environment]::GetFolderPath('Desktop'), $env:SystemDrive) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }

function Remove-ToRecycleBin([string]$path) {
    $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
    if ($script:NoBorrar -contains $path.TrimEnd('\') -or ($item.Attributes -band [IO.FileAttributes]::System) -or $item.Name -like 'NTUSER*') {
        throw 'Protegido: es una carpeta o archivo del sistema'
    }
    $ui = [Microsoft.VisualBasic.FileIO.UIOption]::AllDialogs
    $rb = [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
    if ([IO.Directory]::Exists($path)) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($path, $ui, $rb) }
    elseif ([IO.File]::Exists($path)) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, $ui, $rb) }
}

# ---------------------------------------------------------------- Categorías de limpieza
$L = $env:LOCALAPPDATA; $R = $env:APPDATA

function Get-BrowserCaches([string]$userData) {
    if (-not (Test-Path -LiteralPath $userData)) { return @() }
    Get-ChildItem -LiteralPath $userData -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' } |
        ForEach-Object { foreach ($c in 'Cache', 'Code Cache', 'GPUCache') { Join-Path $_.FullName $c } }
}

$script:Categorias = @(
    [pscustomobject]@{ Nombre = 'Temporales del usuario';         Rutas = { $env:TEMP };  Horas = 24; Def = $true;  Admin = $false; Procesos = @(); Patron = $null; Nota = 'Conserva lo de las últimas 24 h' }
    [pscustomobject]@{ Nombre = 'Temporales de Windows';          Rutas = { "$env:windir\Temp" }; Horas = 24; Def = $true; Admin = $true; Procesos = @(); Patron = $null; Nota = 'Conserva lo de las últimas 24 h' }
    [pscustomobject]@{ Nombre = 'Miniaturas e íconos';            Rutas = { "$L\Microsoft\Windows\Explorer" }; Horas = 0; Def = $true; Admin = $false; Procesos = @(); Patron = 'thumbcache_*.db;iconcache_*.db'; Nota = 'Se regeneran solos' }
    [pscustomobject]@{ Nombre = 'Volcados e informes de errores'; Rutas = { "$L\CrashDumps"; "$L\Microsoft\Windows\WER"; "$env:ProgramData\Microsoft\Windows\WER" }; Horas = 0; Def = $true; Admin = $false; Procesos = @(); Patron = $null; Nota = '' }
    [pscustomobject]@{ Nombre = 'Caché de Internet de Windows';   Rutas = { "$L\Microsoft\Windows\INetCache" }; Horas = 0; Def = $true; Admin = $false; Procesos = @(); Patron = $null; Nota = '' }
    [pscustomobject]@{ Nombre = 'Caché de Chrome';                Rutas = { Get-BrowserCaches "$L\Google\Chrome\User Data" }; Horas = 0; Def = $true; Admin = $false; Procesos = @('chrome'); Patron = $null; Nota = 'No borra historial, contraseñas ni sesiones' }
    [pscustomobject]@{ Nombre = 'Caché de Edge';                  Rutas = { Get-BrowserCaches "$L\Microsoft\Edge\User Data" }; Horas = 0; Def = $true; Admin = $false; Procesos = @('msedge'); Patron = $null; Nota = 'No borra historial, contraseñas ni sesiones' }
    [pscustomobject]@{ Nombre = 'Caché de Brave';                 Rutas = { Get-BrowserCaches "$L\BraveSoftware\Brave-Browser\User Data" }; Horas = 0; Def = $true; Admin = $false; Procesos = @('brave'); Patron = $null; Nota = 'No borra historial, contraseñas ni sesiones' }
    [pscustomobject]@{ Nombre = 'Caché de Microsoft Teams';       Rutas = { "$L\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams" }; Horas = 0; Def = $true; Admin = $false; Procesos = @('ms-teams'); Patron = $null; Nota = 'Procedimiento oficial de Microsoft' }
    [pscustomobject]@{ Nombre = 'Caché de Discord';               Rutas = { "$R\discord\Cache"; "$R\discord\Code Cache"; "$R\discord\GPUCache" }; Horas = 0; Def = $true; Admin = $false; Procesos = @('Discord'); Patron = $null; Nota = '' }
    [pscustomobject]@{ Nombre = 'Caché de música de Spotify';     Rutas = { "$L\Spotify\Data" }; Horas = 0; Def = $false; Admin = $false; Procesos = @('Spotify'); Patron = $null; Nota = 'Las canciones descargadas no se tocan' }
    [pscustomobject]@{ Nombre = 'Caché de gráficos (shaders)';    Rutas = { "$L\D3DSCache"; "$L\NVIDIA\DXCache"; "$L\NVIDIA\GLCache"; "$L\NVIDIA Corporation\NV_Cache" }; Horas = 0; Def = $false; Admin = $false; Procesos = @(); Patron = $null; Nota = 'Los juegos tardan un poco más la 1a vez' }
    [pscustomobject]@{ Nombre = 'Cachés de programación (npm, pip)'; Rutas = { "$L\npm-cache"; "$L\pip\Cache"; "$L\Yarn\Cache" }; Horas = 0; Def = $false; Admin = $false; Procesos = @(); Patron = $null; Nota = 'Se vuelven a descargar si se necesitan' }
    [pscustomobject]@{ Nombre = 'Descargas de Windows Update';    Rutas = { "$env:windir\SoftwareDistribution\Download" }; Horas = 72; Def = $true; Admin = $true; Procesos = @(); Patron = $null; Nota = 'Instaladores ya usados' }
    [pscustomobject]@{ Nombre = 'Papelera de reciclaje';          Rutas = { Get-RecycleBinRoots }; Horas = 0; Def = $false; Admin = $false; Procesos = @(); Patron = $null; Nota = 'Borra para siempre lo que hay en la papelera'; Especial = 'papelera' }
)

function Measure-Category($cat) {
    $bytes = [int64]0; $files = [int64]0
    foreach ($p in @(& $cat.Rutas)) {
        if (-not $p) { continue }
        $r = Wait-Task ([OPC.Scan]::MeasureAsync($p, $cat.Horas, $cat.Patron)) "Midiendo $($cat.Nombre)"
        $bytes += $r[0]; $files += $r[1]
    }
    [pscustomobject]@{ Bytes = $bytes; Files = $files }
}

function Invoke-CleanCategory($cat) {
    if ($cat.Especial -eq 'papelera') {
        $m = Measure-Category $cat
        try { Clear-RecycleBin -Force -ErrorAction Stop; Write-Log "Papelera vaciada ($(Format-Size $m.Bytes))"; return [pscustomobject]@{ Bytes = $m.Bytes; Files = $m.Files; Fail = 0 } }
        catch { return [pscustomobject]@{ Bytes = 0; Files = 0; Fail = 1 } }
    }
    $freed = [int64]0; $n = [int64]0; $fail = [int64]0
    foreach ($p in @(& $cat.Rutas)) {
        if (-not $p) { continue }
        # Defensa extra: nunca vaciar una carpeta raíz del sistema o del usuario (p. ej. si %TEMP% apunta mal)
        $full = try { [IO.Path]::GetFullPath($p).TrimEnd('\') } catch { $p }
        if ($script:NoBorrar -contains $full -or $full.Length -le 3) { Write-Log "Omitido por seguridad: $p"; $fail++; continue }
        $r = Wait-Task ([OPC.Scan]::CleanAsync($p, $cat.Horas, $cat.Patron)) "Limpiando $($cat.Nombre)"
        $freed += $r[0]; $n += $r[1]; $fail += $r[2]
    }
    Write-Log ("Limpieza '{0}': {1} liberados, {2} archivos, {3} en uso/omitidos" -f $cat.Nombre, (Format-Size $freed), $n, $fail)
    [pscustomobject]@{ Bytes = $freed; Files = $n; Fail = $fail }
}

# Cierra una app con amabilidad y, si no responde, la fuerza
function Stop-AppGracefully([string[]]$names, [int]$waitMs = 3000) {
    $procs = @(Get-Process -Name $names -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $PID })
    foreach ($p in $procs) { try { [void]$p.CloseMainWindow() } catch {} }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $waitMs -and @(Get-Process -Name $names -ErrorAction SilentlyContinue).Count) {
        [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 150
    }
    Get-Process -Name $names -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $PID } | Stop-Process -Force -ErrorAction SilentlyContinue
    Write-Log "Cerrado: $($names -join ', ')"
}

# ---------------------------------------------------------------- Procesos
$script:Protegidos = @('Idle','System','Registry','smss','csrss','wininit','winlogon','services','lsass','LsaIso','svchost','dwm',
    'fontdrvhost','Memory Compression','MsMpEng','NisSrv','SecurityHealthService','SecurityHealthSystray','explorer','sihost','ctfmon',
    'conhost','audiodg','spoolsv','WUDFHost','smartscreen','StartMenuExperienceHost','SearchHost','ShellExperienceHost',
    'TextInputHost','taskhostw','dllhost','RuntimeBroker','WmiPrvSE','SgrmBroker','MpDefenderCoreService','Secure System','wlanext',
    'ApplicationFrameHost','SystemSettings','LockApp','UserOOBEBroker','dasHost','csrss','powershell','pwsh')

$script:PrevCpu = @{}; $script:PrevCpuTime = $null; $script:DescCache = @{}
$script:Cores = [Environment]::ProcessorCount

function Get-AppProcesses {
    $now = Get-Date
    $elapsed = if ($script:PrevCpuTime) { ($now - $script:PrevCpuTime).TotalMilliseconds } else { 0 }
    $newPrev = @{}
    $rows = foreach ($g in (Get-Process | Group-Object ProcessName)) {
        $ram = [int64]0; $cpuMs = 0.0; $prio = ''; $path = $null
        foreach ($p in $g.Group) {
            $ram += $p.WorkingSet64
            try {
                $t = $p.TotalProcessorTime.TotalMilliseconds; $newPrev[$p.Id] = $t
                if ($elapsed -gt 0 -and $script:PrevCpu.ContainsKey($p.Id)) { $cpuMs += $t - $script:PrevCpu[$p.Id] }
            } catch {}
            if (-not $prio) { try { $prio = [string]$p.PriorityClass } catch {} }
            if (-not $path) { try { $path = $p.Path } catch {} }
        }
        if (-not $script:DescCache.ContainsKey($g.Name)) {
            $d = ''
            if ($path) { try { $d = [Diagnostics.FileVersionInfo]::GetVersionInfo($path).FileDescription } catch {} }
            $script:DescCache[$g.Name] = $d
        }
        [pscustomobject]@{
            Nombre = $g.Name; Instancias = $g.Count; RAM = $ram
            CPU = if ($elapsed -gt 0) { [math]::Round($cpuMs / $elapsed / $script:Cores * 100, 1) } else { 0 }
            Prioridad = $prio; Ruta = $path; Desc = $script:DescCache[$g.Name]
            Protegido = ($script:Protegidos -contains $g.Name) -or ($g.Group.Id -contains $PID)
        }
    }
    $script:PrevCpu = $newPrev; $script:PrevCpuTime = $now
    $rows | Sort-Object RAM -Descending
}

function Optimize-Memory([string[]]$names) {
    $before = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1KB
    $procs = if ($names) { Get-Process -Name $names -ErrorAction SilentlyContinue } else { Get-Process }
    foreach ($p in $procs) { try { [void][OPC.Native]::EmptyWorkingSet($p.Handle) } catch {} }
    Start-Sleep -Milliseconds 500
    $after = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1KB
    Write-Log "Memoria recortada: $(Format-Size ($after - $before)) liberados"
    [math]::Max(0, $after - $before)
}

# ---------------------------------------------------------------- Inicio automático
$script:RunKeys = @(
    @{ Key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run';             Approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run';   Donde = 'Usuario';  Admin = $false }
    @{ Key = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run';             Approved = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run';   Donde = 'Equipo';   Admin = $true }
    @{ Key = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'; Donde = 'Equipo';   Admin = $true }
)
$script:StartupFolders = @(
    @{ Dir = [Environment]::GetFolderPath('Startup');       Approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Donde = 'Carpeta Inicio'; Admin = $false }
    @{ Dir = [Environment]::GetFolderPath('CommonStartup'); Approved = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Donde = 'Carpeta Inicio (todos)'; Admin = $true }
)

function Test-StartupEnabled([string]$approvedKey, [string]$name) {
    try { $v = (Get-ItemProperty -LiteralPath $approvedKey -Name $name -ErrorAction Stop).$name; return -not ($v[0] -band 1) } catch { return $true }
}

function Get-StartupItems {
    foreach ($k in $script:RunKeys) {
        if (-not (Test-Path $k.Key)) { continue }
        $props = Get-ItemProperty -LiteralPath $k.Key
        foreach ($pr in $props.PSObject.Properties) {
            if ($pr.Name -like 'PS*' -or $pr.Name -eq '(default)' -or -not [string]$pr.Value) { continue }
            [pscustomobject]@{ Nombre = $pr.Name; Comando = [string]$pr.Value; Donde = $k.Donde; Approved = $k.Approved; Admin = $k.Admin; Activo = (Test-StartupEnabled $k.Approved $pr.Name) }
        }
    }
    foreach ($f in $script:StartupFolders) {
        if (-not $f.Dir -or -not (Test-Path -LiteralPath $f.Dir)) { continue }
        foreach ($i in Get-ChildItem -LiteralPath $f.Dir -File -ErrorAction SilentlyContinue | Where-Object Name -ne 'desktop.ini') {
            [pscustomobject]@{ Nombre = $i.Name; Comando = $i.FullName; Donde = $f.Donde; Approved = $f.Approved; Admin = $f.Admin; Activo = (Test-StartupEnabled $f.Approved $i.Name) }
        }
    }
}

# Mismo mecanismo que usa el Administrador de tareas (reversible)
function Set-StartupEnabled($item, [bool]$enabled) {
    if (-not (Test-Path $item.Approved)) { New-Item -Path $item.Approved -Force | Out-Null }
    if ($enabled) { $bytes = [byte[]](2,0,0,0,0,0,0,0,0,0,0,0) }
    else { $bytes = [byte[]](3,0,0,0) + [BitConverter]::GetBytes((Get-Date).ToFileTime()) }
    Set-ItemProperty -LiteralPath $item.Approved -Name $item.Nombre -Value $bytes -Type Binary
    Write-Log ("Inicio '{0}': {1}" -f $item.Nombre, $(if ($enabled) { 'activado' } else { 'desactivado' }))
}

# ---------------------------------------------------------------- Modo análisis (consola)
if ($Analizar) {
    $os = Get-CimInstance Win32_OperatingSystem; $cpu = Get-CimInstance Win32_Processor
    Write-Host "`n=== EQUIPO ===" -ForegroundColor Cyan
    Write-Host ("CPU: {0} ({1} núcleos / {2} hilos)" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
    Write-Host ("RAM: {0:N1} GB libres de {1:N1} GB" -f ($os.FreePhysicalMemory / 1MB), ($os.TotalVisibleMemorySize / 1MB))
    Get-PSDrive -PSProvider FileSystem | Where-Object Used | ForEach-Object { Write-Host ("Disco {0}: {1} libres de {2}" -f $_.Name, (Format-Size $_.Free), (Format-Size ($_.Used + $_.Free))) }
    Write-Host "`n=== BASURA RECUPERABLE (no se borró nada) ===" -ForegroundColor Cyan
    $total = 0
    foreach ($c in $script:Categorias) {
        $m = Measure-Category $c; $total += $m.Bytes
        Write-Host ("{0,-36} {1,12}  {2,8:N0} archivos{3}" -f $c.Nombre, (Format-Size $m.Bytes), $m.Files, $(if ($c.Admin -and -not $script:EsAdmin) { '  (requiere admin)' } else { '' }))
    }
    Write-Host ("{0,-36} {1,12}" -f 'TOTAL', (Format-Size $total)) -ForegroundColor Green
    Write-Host "`n=== INICIO AUTOMÁTICO ===" -ForegroundColor Cyan
    Get-StartupItems | ForEach-Object { Write-Host ("[{0}] {1}  ({2})" -f $(if ($_.Activo) { 'ON ' } else { 'OFF' }), $_.Nombre, $_.Donde) }
    Write-Host "`n=== APPS QUE MÁS RAM USAN ===" -ForegroundColor Cyan
    Get-AppProcesses | Select-Object -First 12 | ForEach-Object { Write-Host ("{0,-28} {1,10}  x{2}" -f $_.Nombre, (Format-Size $_.RAM), $_.Instancias) }
    return
}

# ================================================================ INTERFAZ
try { [void][OPC.Native]::SetProcessDPIAware() } catch {}
[System.Windows.Forms.Application]::EnableVisualStyles()

$Accent = [Drawing.Color]::FromArgb(0, 103, 192)
$FontUI = New-Object Drawing.Font('Segoe UI', 9.5)
$FontBig = New-Object Drawing.Font('Segoe UI Semibold', 13)
$FontTitle = New-Object Drawing.Font('Segoe UI Semibold', 10.5)

function New-Button([string]$text, [scriptblock]$onClick, [bool]$primary = $false) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.AutoSize = $true; $b.AutoSizeMode = 'GrowAndShrink'
    $b.Padding = New-Object Windows.Forms.Padding(8, 3, 8, 3); $b.Margin = New-Object Windows.Forms.Padding(0, 0, 6, 6)
    if ($primary) { $b.BackColor = $Accent; $b.ForeColor = [Drawing.Color]::White; $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0 }
    if ($onClick) { $b.Add_Click($onClick) }
    $b
}

function New-Bar {
    $f = New-Object Windows.Forms.FlowLayoutPanel
    $f.Dock = 'Top'; $f.AutoSize = $true; $f.WrapContents = $true; $f.Padding = New-Object Windows.Forms.Padding(0, 6, 0, 0)
    $f
}

function New-ListView([string[]]$cols, [int[]]$widths, [bool]$checks = $false) {
    $lv = New-Object Windows.Forms.ListView
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.GridLines = $false; $lv.Dock = 'Fill'
    $lv.CheckBoxes = $checks; $lv.HideSelection = $false
    for ($i = 0; $i -lt $cols.Count; $i++) { [void]$lv.Columns.Add($cols[$i], $widths[$i]) }
    $lv.Add_ColumnClick({
        param($s, $e)
        $prev = $s.Tag
        $desc = -not ($prev -and $prev.Col -eq $e.Column -and $prev.Desc)
        $s.Tag = @{ Col = $e.Column; Desc = $desc }
        $items = @($s.Items | ForEach-Object { $_ })
        $c = $e.Column
        $sorted = $items | Sort-Object -Descending:$desc -Property @{ Expression = { $si = $_.SubItems[$c]; if ($null -ne $si.Tag) { $si.Tag } else { $si.Text } } }
        $script:LoadingStart = $true; $s.BeginUpdate(); $s.Items.Clear(); foreach ($it in $sorted) { [void]$s.Items.Add($it) }; $s.EndUpdate(); $script:LoadingStart = $false
    })
    $lv
}

function Add-Row($lv, [object[]]$cells, $tag) {
    $it = New-Object Windows.Forms.ListViewItem([string]$cells[0])
    $it.SubItems[0].Tag = $null
    for ($i = 1; $i -lt $cells.Count; $i++) {
        $c = $cells[$i]
        if ($c -is [hashtable]) { $si = $it.SubItems.Add([string]$c.T); $si.Tag = $c.S }
        else { [void]$it.SubItems.Add([string]$c) }
    }
    $it.Tag = $tag
    [void]$lv.Items.Add($it)
    $it
}

function New-Hint([string]$text) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.Dock = 'Top'; $l.AutoSize = $false; $l.Height = 44; $l.ForeColor = [Drawing.Color]::DimGray
    $l.Padding = New-Object Windows.Forms.Padding(0, 4, 0, 0)
    $l
}

$form = New-Object Windows.Forms.Form
$form.AutoScaleDimensions = New-Object Drawing.SizeF(96, 96)
$form.AutoScaleMode = 'Dpi'
$form.Text = 'Optimizador PC' + $(if ($script:EsAdmin) { '  —  Administrador' } else { '' })
$form.Size = New-Object Drawing.Size(1060, 720)
$form.MinimumSize = New-Object Drawing.Size(820, 560)
$form.StartPosition = 'CenterScreen'
$form.Font = $FontUI
try { $form.Icon = [Drawing.Icon]::ExtractAssociatedIcon("$env:windir\System32\cleanmgr.exe") } catch {}

$status = New-Object Windows.Forms.StatusStrip
$statusLbl = New-Object Windows.Forms.ToolStripStatusLabel
$statusLbl.Spring = $true; $statusLbl.TextAlign = 'MiddleLeft'; $statusLbl.Text = 'Listo'
[void]$status.Items.Add($statusLbl)
$script:StatusLabel = $statusLbl
$cancelBtn = New-Object Windows.Forms.ToolStripButton('Detener')
$cancelBtn.Add_Click({ [OPC.Scan]::Cancel = $true })
[void]$status.Items.Add($cancelBtn)

$tabs = New-Object Windows.Forms.TabControl
$tabs.Dock = 'Fill'; $tabs.Padding = New-Object Drawing.Point(14, 5)

function New-Tab([string]$name) {
    $t = New-Object Windows.Forms.TabPage($name)
    $t.Padding = New-Object Windows.Forms.Padding(12); $t.UseVisualStyleBackColor = $true
    [void]$tabs.TabPages.Add($t); $t
}

# ================================================================ Pestaña: Resumen
$tabRes = New-Tab 'Resumen'
$resGrid = New-Object Windows.Forms.TableLayoutPanel
$resGrid.Dock = 'Top'; $resGrid.AutoSize = $true; $resGrid.ColumnCount = 3
foreach ($i in 1..3) { [void]$resGrid.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 33.3))) }

function New-Meter([string]$title) {
    $p = New-Object Windows.Forms.Panel; $p.Anchor = 'Left,Right'; $p.Height = 96; $p.Margin = New-Object Windows.Forms.Padding(0, 0, 12, 8)
    $t = New-Object Windows.Forms.Label; $t.Text = $title; $t.Font = $FontTitle; $t.Dock = 'Top'; $t.Height = 24
    $v = New-Object Windows.Forms.Label; $v.Font = $FontBig; $v.Dock = 'Top'; $v.Height = 32; $v.ForeColor = $Accent
    $bar = New-Object Windows.Forms.ProgressBar; $bar.Dock = 'Top'; $bar.Height = 14; $bar.Maximum = 100
    $d = New-Object Windows.Forms.Label; $d.Dock = 'Top'; $d.Height = 22; $d.ForeColor = [Drawing.Color]::DimGray
    $p.Controls.AddRange(@($d, $bar, $v, $t))
    $resGrid.Controls.Add($p)
    @{ Val = $v; Bar = $bar; Det = $d }
}
$mCpu = New-Meter 'Procesador'; $mRam = New-Meter 'Memoria RAM'; $mDisk = New-Meter 'Disco C:'

$os0 = Get-CimInstance Win32_OperatingSystem; $cpu0 = Get-CimInstance Win32_Processor; $cs0 = Get-CimInstance Win32_ComputerSystem
$disk0 = Get-PhysicalDisk -ErrorAction SilentlyContinue | Select-Object -First 1
$gpu0 = (Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name) -join ', '
$script:TotalRam = $os0.TotalVisibleMemorySize * 1KB
$uptime = (Get-Date) - $os0.LastBootUpTime

$info = New-Object Windows.Forms.TextBox
$info.Multiline = $true; $info.ReadOnly = $true; $info.Dock = 'Fill'; $info.ScrollBars = 'Vertical'; $info.BorderStyle = 'None'
$info.BackColor = [Drawing.SystemColors]::Window; $info.Font = New-Object Drawing.Font('Segoe UI', 10)
$infoBase = @(
    "EQUIPO:  $($cs0.Manufacturer) $($cs0.Model)  ·  $($os0.Caption)"
    "CPU:  $($cpu0.Name.Trim())  ·  $($cpu0.NumberOfCores) núcleos / $($cpu0.NumberOfLogicalProcessors) hilos"
    "RAM:  $(Format-Size $script:TotalRam)   ·   GPU:  $gpu0"
    "DISCO:  $($disk0.FriendlyName)  ($($disk0.MediaType), $($disk0.BusType), salud: $($disk0.HealthStatus))"
    "ENCENDIDO DESDE HACE:  $($uptime.Days) días, $($uptime.Hours) h" + $(if ($uptime.Days -ge 5) { '   ← reiniciar de vez en cuando libera RAM y aplica actualizaciones' } else { '' })
    ''
) -join "`r`n"
$info.Text = $infoBase + "Pulsa «Buscar recomendaciones» para revisar en qué se te va el espacio y la memoria."

$resBar = New-Bar
$resBar.Controls.Add((New-Button 'Buscar recomendaciones' { Find-Recommendations } $true))
$resBar.Controls.Add((New-Button 'Limpieza rápida (lo seguro)' { $tabs.SelectedTab = $tabClean; Invoke-Analyze; Invoke-Clean }))
$resBar.Controls.Add((New-Button 'Liberar RAM ahora' {
    Set-Status 'Recortando memoria de las apps...'
    $f = Optimize-Memory $null
    Set-Status "Listo: $(Format-Size $f) de RAM liberados"
}))
if (-not $script:EsAdmin) {
    $resBar.Controls.Add((New-Button 'Reiniciar como administrador' {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
        $form.Close()
    }))
}
$resBar.Controls.Add((New-Button 'Ver registro' { Start-Process notepad.exe $script:LogFile }))

$tabRes.Controls.Add($info); $tabRes.Controls.Add($resBar); $tabRes.Controls.Add($resGrid)

function Update-Meters {
    $c = [OPC.Native]::CpuPercent()
    $mCpu.Val.Text = '{0:N0} %' -f $c; $mCpu.Bar.Value = [int][math]::Min(100, $c)
    $mCpu.Det.Text = "$((Get-Process).Count) procesos en ejecución"
    $ci = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
    $used = $ci.TotalPhysicalMemory - $ci.AvailablePhysicalMemory
    $pct = $used * 100.0 / $ci.TotalPhysicalMemory
    $mRam.Val.Text = '{0:N0} %' -f $pct; $mRam.Bar.Value = [int]$pct
    $mRam.Det.Text = "$(Format-Size $used) usados · $(Format-Size $ci.AvailablePhysicalMemory) libres"
    $d = New-Object IO.DriveInfo('C')
    $dp = ($d.TotalSize - $d.AvailableFreeSpace) * 100.0 / $d.TotalSize
    $mDisk.Val.Text = '{0} libres' -f (Format-Size $d.AvailableFreeSpace); $mDisk.Bar.Value = [int]$dp
    $mDisk.Det.Text = '{0:N0} % ocupado de {1}' -f $dp, (Format-Size $d.TotalSize)
}

function Find-Recommendations {
    $recs = New-Object Collections.Generic.List[string]
    Set-Status 'Revisando...'
    $junk = 0
    foreach ($c in $script:Categorias | Where-Object { $_.Def -and -not ($_.Admin -and -not $script:EsAdmin) }) { $junk += (Measure-Category $c).Bytes }
    if ($junk -gt 50MB) { $recs.Add("• Hay $(Format-Size $junk) de basura y caché que se pueden borrar sin riesgo  →  pestaña Limpieza.") }

    $rb = 0; foreach ($p in Get-RecycleBinRoots) { $rb += (Wait-Task ([OPC.Scan]::MeasureAsync($p, 0, $null)) 'Midiendo papelera')[0] }
    if ($rb -gt 500MB) { $recs.Add("• La Papelera de reciclaje ocupa $(Format-Size $rb). Revísala y vacíala  →  pestaña Limpieza.") }

    $bk = "$env:USERPROFILE\Apple\MobileSync\Backup"
    if (Test-Path -LiteralPath $bk) {
        $sets = @(Get-ChildItem -LiteralPath $bk -Directory -ErrorAction SilentlyContinue)
        $bb = 0; foreach ($s in $sets) { $bb += (Wait-Task ([OPC.Scan]::MeasureAsync($s.FullName, 0, $null)) 'Midiendo respaldos de iPhone')[0] }
        if ($sets.Count -gt 1) {
            $last = ($sets | Sort-Object LastWriteTime -Descending | Select-Object -First 1).LastWriteTime
            $recs.Add("• Tienes $($sets.Count) respaldos de iPhone/iPad que suman $(Format-Size $bb) (el más reciente es de $($last.ToString('dd/MM/yyyy'))). Si tu iPhone ya respalda en iCloud o solo necesitas el último, los demás se pueden borrar  →  pestaña Archivos, carpeta Apple\MobileSync\Backup.")
        }
    }

    $vmDirs = Get-ChildItem 'C:\Program Files' -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(ubuntu|windows server|debian|kali|fedora|centos)' }
    if ($vmDirs) {
        $vb = 0; foreach ($v in $vmDirs) { $vb += (Wait-Task ([OPC.Scan]::MeasureAsync($v.FullName, 0, $null)) 'Midiendo máquinas virtuales')[0] }
        if ($vb -gt 5GB) { $recs.Add("• En C:\Program Files hay carpetas que parecen máquinas virtuales ($(($vmDirs.Name) -join ', ')) que suman $(Format-Size $vb). Si alguna ya no la usas, bórrala desde VirtualBox/VMware/Hyper-V para no dejar restos.") }
    }

    $dl = [Environment]::GetFolderPath('UserProfile') + '\Downloads'
    if (Test-Path $dl) {
        $old = Wait-Task ([OPC.Scan]::MeasureAsync($dl, 24 * 90, $null)) 'Midiendo Descargas'
        if ($old[0] -gt 200MB) { $recs.Add("• En Descargas hay $(Format-Size $old[0]) en archivos de hace más de 3 meses ($($old[1]) archivos)  →  pestaña Archivos.") }
    }

    $st = @(Get-StartupItems | Where-Object Activo)
    if ($st.Count -gt 6) { $recs.Add("• $($st.Count) programas arrancan solos con Windows ($((($st | Select-Object -First 8).Nombre) -join ', ')...). Desactivar los que no uses a diario hace que el equipo encienda y responda más rápido  →  pestaña Inicio.") }

    $top = Get-AppProcesses | Where-Object { -not $_.Protegido } | Select-Object -First 3
    $recs.Add("• Las apps que más RAM usan ahora: $(($top | ForEach-Object { "$($_.Nombre) ($(Format-Size $_.RAM))" }) -join ', ')  →  pestaña Procesos.")
    if ($uptime.Days -ge 5) { $recs.Add("• El equipo lleva $($uptime.Days) días sin reiniciar. Un reinicio limpia la memoria mejor que cualquier optimizador.") }

    $info.Text = $infoBase + "`r`nRECOMENDACIONES`r`n`r`n" + ($recs -join "`r`n`r`n")
    Set-Status 'Recomendaciones listas'
}

# ================================================================ Pestaña: Limpieza
$tabClean = New-Tab 'Limpieza'
$lvClean = New-ListView @('Categoría', 'Tamaño', 'Archivos', 'Notas') @(290, 110, 90, 420) $true
foreach ($c in $script:Categorias) {
    $nota = $c.Nota
    if ($c.Admin -and -not $script:EsAdmin) { $nota = 'Requiere abrir como administrador' }
    if ($c.Procesos.Count) { $nota = ($nota, "Se cierra $($c.Procesos -join ', ') si está abierto" | Where-Object { $_ }) -join ' · ' }
    $it = Add-Row $lvClean @($c.Nombre, @{ T = '—'; S = [int64]-1 }, @{ T = ''; S = [int64]-1 }, $nota) $c
    $it.Checked = $c.Def -and -not ($c.Admin -and -not $script:EsAdmin)
    if ($c.Admin -and -not $script:EsAdmin) { $it.ForeColor = [Drawing.Color]::Gray }
}
$cleanTotal = New-Object Windows.Forms.Label
$cleanTotal.Dock = 'Bottom'; $cleanTotal.Height = 30; $cleanTotal.Font = $FontTitle; $cleanTotal.TextAlign = 'MiddleLeft'

function Invoke-Analyze {
    $total = 0
    foreach ($it in $lvClean.Items) {
        $c = $it.Tag
        if ($c.Admin -and -not $script:EsAdmin) { $it.SubItems[1].Text = 'n/d'; continue }
        $m = Measure-Category $c
        $it.SubItems[1].Text = Format-Size $m.Bytes; $it.SubItems[1].Tag = [int64]$m.Bytes
        $it.SubItems[2].Text = '{0:N0}' -f $m.Files; $it.SubItems[2].Tag = [int64]$m.Files
        if ($it.Checked) { $total += $m.Bytes }
    }
    $cleanTotal.Text = "Seleccionado para limpiar: $(Format-Size $total)"
    Set-Status 'Análisis terminado. No se borró nada.'
}

function Invoke-Clean {
    $sel = @($lvClean.Items | Where-Object Checked)
    if (-not $sel) { Show-Info 'Marca al menos una categoría.'; return }
    $blocked = @($sel | Where-Object { $_.Tag.Admin -and -not $script:EsAdmin })
    if ($blocked) { Show-Info "Estas categorías necesitan abrir la app como administrador y se van a omitir:`n`n$(($blocked | ForEach-Object { $_.Tag.Nombre }) -join "`n")" }
    $sel = @($sel | Where-Object { -not ($_.Tag.Admin -and -not $script:EsAdmin) })
    if (-not $sel) { return }
    if (-not (Confirm-Action "Se borrarán los archivos de:`n`n$(($sel | ForEach-Object { '• ' + $_.Tag.Nombre }) -join "`n")`n`nEstos archivos son temporales o de caché y no van a la papelera. ¿Continuar?" 'Limpiar')) { return }

    $freed = 0; $skipped = @()
    foreach ($it in $sel) {
        $c = $it.Tag
        $running = @($c.Procesos | Where-Object { Get-Process -Name $_ -ErrorAction SilentlyContinue })
        if ($running) {
            $ans = [System.Windows.Forms.MessageBox]::Show("$($running -join ', ') está abierto. Para limpiar «$($c.Nombre)» hay que cerrarlo.`n`n¿Cerrarlo ahora? (Chrome/Edge restauran tus pestañas al abrir)", 'App abierta', 'YesNo', 'Question')
            if ($ans -ne 'Yes') { $skipped += $c.Nombre; continue }
            Set-Status "Cerrando $($running -join ', ')..."
            Stop-AppGracefully $running
        }
        $r = Invoke-CleanCategory $c
        $freed += $r.Bytes
        $it.SubItems[1].Text = "−$(Format-Size $r.Bytes)"; $it.SubItems[1].Tag = [int64]0
        $it.SubItems[2].Text = if ($r.Fail) { "$($r.Fail) en uso" } else { '0' }
    }
    $cleanTotal.Text = "Liberado: $(Format-Size $freed)" + $(if ($skipped) { "   ·   Omitido: $($skipped -join ', ')" } else { '' })
    Set-Status "Limpieza terminada: $(Format-Size $freed) liberados. Los archivos «en uso» los tiene abiertos alguna app; se pueden borrar otro día."
    Update-Meters
}

$cleanBar = New-Bar
$cleanBar.Controls.Add((New-Button '1. Analizar' { Invoke-Analyze } $true))
$cleanBar.Controls.Add((New-Button '2. Limpiar seleccionado' { Invoke-Clean } $true))
$cleanBar.Controls.Add((New-Button 'Marcar todo' { foreach ($i in $lvClean.Items) { if (-not ($i.Tag.Admin -and -not $script:EsAdmin)) { $i.Checked = $true } } }))
$cleanBar.Controls.Add((New-Button 'Desmarcar todo' { foreach ($i in $lvClean.Items) { $i.Checked = $false } }))
$cleanBar.Controls.Add((New-Button 'Liberador de espacio de Windows' { Start-Process cleanmgr.exe }))
$tabClean.Controls.Add($lvClean); $tabClean.Controls.Add($cleanTotal); $tabClean.Controls.Add($cleanBar)
$tabClean.Controls.Add((New-Hint 'Analizar solo mide; no borra nada. Lo que limpia aquí son temporales y cachés que Windows y las apps vuelven a crear solas. Tus documentos, fotos y contraseñas no se tocan.'))

# ================================================================ Pestaña: Archivos
$tabFiles = New-Tab 'Archivos'
$script:FilesRoot = $env:USERPROFILE
$script:FilesMode = 'carpetas'

$pathBar = New-Object Windows.Forms.TableLayoutPanel
$pathBar.Dock = 'Top'; $pathBar.Height = 34; $pathBar.ColumnCount = 4
[void]$pathBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))
[void]$pathBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
[void]$pathBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))
[void]$pathBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))
$lblPath = New-Object Windows.Forms.Label; $lblPath.Text = 'Carpeta:'; $lblPath.AutoSize = $true; $lblPath.Anchor = 'Left'
$txtPath = New-Object Windows.Forms.TextBox; $txtPath.Dock = 'Fill'; $txtPath.Text = $script:FilesRoot
$btnBrowse = New-Button 'Elegir…' {
    $dlg = New-Object Windows.Forms.FolderBrowserDialog; $dlg.SelectedPath = $txtPath.Text
    if ($dlg.ShowDialog() -eq 'OK') { $txtPath.Text = $dlg.SelectedPath; Invoke-FolderSizes }
}
$btnUp = New-Button '↑ Subir' { $p = Split-Path $txtPath.Text -Parent; if ($p) { $txtPath.Text = $p; Invoke-FolderSizes } }
$pathBar.Controls.Add($lblPath, 0, 0); $pathBar.Controls.Add($txtPath, 1, 0); $pathBar.Controls.Add($btnBrowse, 2, 0); $pathBar.Controls.Add($btnUp, 3, 0)

$lvFiles = New-ListView @('Nombre', 'Tamaño', 'Archivos', 'Modificado', 'Grupo', 'Ruta') @(300, 100, 80, 120, 60, 420) $true
$filesTotal = New-Object Windows.Forms.Label; $filesTotal.Dock = 'Bottom'; $filesTotal.Height = 28; $filesTotal.TextAlign = 'MiddleLeft'

function Show-Entries($entries, [string]$summary) {
    $lvFiles.BeginUpdate(); $lvFiles.Items.Clear()
    foreach ($e in $entries) {
        $it = Add-Row $lvFiles @(
            $(if ($e.IsDir) { "$($e.Name)\" } else { $e.Name }),
            @{ T = (Format-Size $e.Bytes); S = [int64]$e.Bytes },
            @{ T = ('{0:N0}' -f $e.Files); S = [int64]$e.Files },
            @{ T = $e.Modified.ToString('yyyy-MM-dd'); S = $e.Modified },
            @{ T = $(if ($e.Group) { $e.Group } else { '' }); S = [int64]$e.Group },
            $e.Path) $e
        if ($e.Group -and ($e.Group % 2 -eq 0)) { $it.BackColor = [Drawing.Color]::FromArgb(240, 245, 255) }
    }
    $lvFiles.EndUpdate()
    $filesTotal.Text = $summary
}

function Invoke-FolderSizes {
    if (-not (Test-Path -LiteralPath $txtPath.Text)) { Show-Info 'Esa carpeta no existe.'; return }
    $script:FilesMode = 'carpetas'
    $r = Wait-Task ([OPC.Scan]::FolderSizesAsync($txtPath.Text)) "Midiendo $($txtPath.Text)"
    $sum = 0; foreach ($e in $r) { $sum += $e.Bytes }
    Show-Entries $r "$($r.Count) elementos · $(Format-Size $sum) en total. Doble clic en una carpeta para entrar."
    Set-Status 'Listo'
}
function Invoke-LargeFiles {
    $script:FilesMode = 'grandes'
    $min = [int64]$numMin.Value * 1MB
    $r = Wait-Task ([OPC.Scan]::LargeFilesAsync($txtPath.Text, $min, 500)) 'Buscando archivos grandes'
    $sum = 0; foreach ($e in $r) { $sum += $e.Bytes }
    Show-Entries $r "$($r.Count) archivos de $($numMin.Value) MB o más · $(Format-Size $sum)"
    Set-Status 'Listo'
}
function Invoke-Duplicates {
    $script:FilesMode = 'duplicados'
    $min = [int64]$numMin.Value * 1MB
    $r = Wait-Task ([OPC.Scan]::DuplicatesAsync($txtPath.Text, $min)) 'Buscando duplicados (comparando contenido)'
    $waste = 0; $seen = @{}
    foreach ($e in $r) { if ($seen.ContainsKey($e.Group)) { $waste += $e.Bytes } else { $seen[$e.Group] = 1 } }
    Show-Entries $r "$($seen.Count) grupos de archivos idénticos · se pueden recuperar $(Format-Size $waste). Usa «Marcar copias» para dejar solo el más antiguo de cada grupo."
    Set-Status 'Listo'
}

$lvFiles.Add_DoubleClick({
    if ($lvFiles.SelectedItems.Count -eq 0) { return }; $e = $lvFiles.SelectedItems[0].Tag
    if ($e.IsDir) { $txtPath.Text = $e.Path; Invoke-FolderSizes } else { Start-Process explorer.exe "/select,`"$($e.Path)`"" }
})

$numMin = New-Object Windows.Forms.NumericUpDown; $numMin.Minimum = 1; $numMin.Maximum = 100000; $numMin.Value = 100; $numMin.Width = 80
$lblMin = New-Object Windows.Forms.Label; $lblMin.Text = 'Tamaño mínimo (MB):'; $lblMin.AutoSize = $true; $lblMin.Margin = New-Object Windows.Forms.Padding(8, 7, 2, 0)

$filesBar = New-Bar
$filesBar.Controls.Add((New-Button 'Tamaño de carpetas' { Invoke-FolderSizes } $true))
$filesBar.Controls.Add((New-Button 'Archivos grandes' { Invoke-LargeFiles } $true))
$filesBar.Controls.Add((New-Button 'Duplicados' { Invoke-Duplicates } $true))
$filesBar.Controls.Add($lblMin); $filesBar.Controls.Add($numMin)

$filesBar2 = New-Bar
function Set-DuplicateChecks {
    $oldest = @{}
    foreach ($item in $lvFiles.Items) {
        $group = $item.Tag.Group
        if (-not $group) { continue }
        $keep = $oldest[$group]
        if ($null -eq $keep -or $item.Tag.Modified -lt $keep.Tag.Modified -or
            ($item.Tag.Modified -eq $keep.Tag.Modified -and $item.Tag.Path -clt $keep.Tag.Path)) {
            $oldest[$group] = $item
        }
    }
    foreach ($item in $lvFiles.Items) {
        $group = $item.Tag.Group
        if ($group) { $item.Checked = -not [object]::ReferenceEquals($item, $oldest[$group]) }
    }
}
$filesBar2.Controls.Add((New-Button 'Marcar copias (deja el más antiguo)' {
    Set-DuplicateChecks
}))
$filesBar2.Controls.Add((New-Button 'Abrir ubicación' {
    $i = @($lvFiles.SelectedItems) + @($lvFiles.CheckedItems) | Select-Object -First 1
    if ($i) { Start-Process explorer.exe "/select,`"$($i.Tag.Path)`"" }
}))
$filesBar2.Controls.Add((New-Button 'Enviar marcados a la papelera' {
    $sel = @($lvFiles.CheckedItems)
    if (-not $sel) { Show-Info 'Marca con la casilla lo que quieras borrar.'; return }
    $sum = 0; foreach ($i in $sel) { $sum += $i.Tag.Bytes }
    $lista = ($sel | Select-Object -First 15 | ForEach-Object { '• ' + $_.Tag.Path }) -join "`n"
    if ($sel.Count -gt 15) { $lista += "`n… y $($sel.Count - 15) más" }
    if (-not (Confirm-Action "Enviar $($sel.Count) elemento(s) ($(Format-Size $sum)) a la papelera?`n`n$lista`n`nPodrás recuperarlos desde la papelera mientras no la vacíes." 'Enviar a la papelera')) { return }
    $ok = 0; $errores = @()
    foreach ($i in $sel) {
        Set-Status "Enviando a la papelera: $($i.Tag.Name)"
        try { Remove-ToRecycleBin $i.Tag.Path; Write-Log "A la papelera: $($i.Tag.Path) ($(Format-Size $i.Tag.Bytes))"; $lvFiles.Items.Remove($i); $ok++ }
        catch { Write-Log "No se pudo borrar $($i.Tag.Path): $($_.Exception.Message)"; $errores += "$($i.Tag.Name): $($_.Exception.Message)" }
    }
    Set-Status "$ok de $($sel.Count) elementos enviados a la papelera"
    if ($errores) { Show-Info ("No se borraron:`n`n" + (($errores | Select-Object -First 10) -join "`n")) }
} $true))

$tabFiles.Controls.Add($lvFiles); $tabFiles.Controls.Add($filesTotal); $tabFiles.Controls.Add($filesBar2); $tabFiles.Controls.Add($filesBar); $tabFiles.Controls.Add($pathBar)
$tabFiles.Controls.Add((New-Hint 'Encuentra qué ocupa espacio. Nada se borra para siempre: lo que marques va a la papelera de reciclaje. Revisa antes de borrar archivos dentro de Archivos de programa o AppData.'))

# ================================================================ Pestaña: Procesos
$tabProc = New-Tab 'Procesos'
$lvProc = New-ListView @('Aplicación', 'Procesos', 'RAM', 'CPU %', 'Prioridad', 'Descripción') @(200, 80, 100, 70, 110, 380)
$lvProc.CheckBoxes = $false; $lvProc.MultiSelect = $true

function Update-Processes {
    $selNames = @($lvProc.SelectedItems | ForEach-Object { $_.Tag.Nombre })
    $top = $lvProc.TopItem; $topIdx = if ($top) { $top.Index } else { 0 }
    $rows = Get-AppProcesses
    $lvProc.BeginUpdate(); $lvProc.Items.Clear()
    foreach ($r in $rows) {
        $it = Add-Row $lvProc @($r.Nombre, @{ T = $r.Instancias; S = [int64]$r.Instancias }, @{ T = (Format-Size $r.RAM); S = [int64]$r.RAM },
            @{ T = ('{0:N1}' -f $r.CPU); S = [double]$r.CPU }, $r.Prioridad, $(if ($r.Protegido) { "[Sistema] $($r.Desc)" } else { $r.Desc })) $r
        if ($r.Protegido) { $it.ForeColor = [Drawing.Color]::Gray }
        if ($selNames -contains $r.Nombre) { $it.Selected = $true }
    }
    $lvProc.EndUpdate()
    if ($lvProc.Items.Count -gt $topIdx) { try { $lvProc.TopItem = $lvProc.Items[$topIdx] } catch {} }

}

function Get-SelectedApps([bool]$allowProtected = $false) {
    $sel = @($lvProc.SelectedItems | ForEach-Object { $_.Tag })
    if (-not $sel) { Show-Info 'Selecciona una o más apps en la lista.'; return @() }
    $prot = @($sel | Where-Object Protegido)
    if ($prot -and -not $allowProtected) { Show-Info "Estos son procesos de Windows y no conviene cerrarlos: $(($prot.Nombre) -join ', ')"; $sel = @($sel | Where-Object { -not $_.Protegido }) }
    $sel
}

function Set-AppPriority([string]$prio) {
    $sel = Get-SelectedApps
    foreach ($a in $sel) {
        foreach ($p in Get-Process -Name $a.Nombre -ErrorAction SilentlyContinue) { try { $p.PriorityClass = $prio } catch {} }
        Write-Log "Prioridad de $($a.Nombre): $prio"
    }
    Update-Processes
}

$procBar = New-Bar
$procBar.Controls.Add((New-Button 'Actualizar' { Update-Processes } $true))
$chkAuto = New-Object Windows.Forms.CheckBox; $chkAuto.Text = 'Auto (cada 5 s)'; $chkAuto.AutoSize = $true; $chkAuto.Margin = New-Object Windows.Forms.Padding(4, 6, 12, 0)
$procBar.Controls.Add($chkAuto)
$procBar.Controls.Add((New-Button 'Cerrar app' {
    $sel = Get-SelectedApps; if (-not $sel) { return }
    if (Confirm-Action "¿Cerrar $(($sel.Nombre) -join ', ')? Si tienen algo sin guardar, se pedirá guardar; si no responden en 3 s se forzará el cierre." 'Cerrar') { Stop-AppGracefully $sel.Nombre; Update-Processes }
}))
$procBar.Controls.Add((New-Button 'Liberar RAM de selección' {
    $sel = Get-SelectedApps $true; if (-not $sel) { return }
    $f = Optimize-Memory $sel.Nombre; Set-Status "Liberados $(Format-Size $f)"; Update-Processes
}))
$procBar.Controls.Add((New-Button 'Prioridad alta' { Set-AppPriority 'High' }))
$procBar.Controls.Add((New-Button 'Normal' { Set-AppPriority 'Normal' }))
$procBar.Controls.Add((New-Button 'Baja' { Set-AppPriority 'BelowNormal' }))
$procBar.Controls.Add((New-Button 'Abrir ubicación' { $a = @(Get-SelectedApps $true) | Select-Object -First 1; if ($a.Ruta) { Start-Process explorer.exe "/select,`"$($a.Ruta)`"" } }))

$tabProc.Controls.Add($lvProc); $tabProc.Controls.Add($procBar)
$tabProc.Controls.Add((New-Hint 'Apps agrupadas (Chrome, Claude, etc. abren muchos procesos). Las grises son de Windows y están protegidas. «Liberar RAM» saca de memoria lo que la app no está usando; Windows lo recupera si hace falta.'))

# ================================================================ Pestaña: Modo enfoque
$tabFocus = New-Tab 'Modo enfoque'
$focusSplit = New-Object Windows.Forms.TableLayoutPanel
$focusSplit.Dock = 'Fill'; $focusSplit.ColumnCount = 2; $focusSplit.RowCount = 2
[void]$focusSplit.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 50)))
[void]$focusSplit.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 50)))
[void]$focusSplit.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
[void]$focusSplit.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))

$lbl1 = New-Object Windows.Forms.Label; $lbl1.Text = '1. App en la que te vas a enfocar'; $lbl1.Font = $FontTitle; $lbl1.AutoSize = $true
$lbl2 = New-Object Windows.Forms.Label; $lbl2.Text = '2. Distracciones a cerrar'; $lbl2.Font = $FontTitle; $lbl2.AutoSize = $true
$lstFocus = New-Object Windows.Forms.ListBox; $lstFocus.Dock = 'Fill'; $lstFocus.IntegralHeight = $false
$clbDistract = New-Object Windows.Forms.CheckedListBox; $clbDistract.Dock = 'Fill'; $clbDistract.CheckOnClick = $true; $clbDistract.IntegralHeight = $false
$focusSplit.Controls.Add($lbl1, 0, 0); $focusSplit.Controls.Add($lbl2, 1, 0)
$focusSplit.Controls.Add($lstFocus, 0, 1); $focusSplit.Controls.Add($clbDistract, 1, 1)

$script:Distracciones = @('Discord', 'Spotify', 'steam', 'steamwebhelper', 'EpicGamesLauncher', 'RiotClientServices', 'RiotClientUx', 'RobloxPlayerBeta',
    'WhatsApp', 'WhatsApp.Root', 'Telegram', 'wallpaper32', 'wallpaper64', 'XboxPcApp', 'MuseHub', 'ms-teams', 'OneDrive', 'Messenger', 'Instagram', 'TikTok', 'Netflix')

function Update-FocusLists {
    $lstFocus.Items.Clear(); $clbDistract.Items.Clear()
    $win = Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $_.MainWindowTitle -and $_.Id -ne $PID -and $script:Protegidos -notcontains $_.ProcessName } |
        Sort-Object ProcessName -Unique
    foreach ($p in $win) { [void]$lstFocus.Items.Add("$($p.ProcessName)  —  $($p.MainWindowTitle)") }
    $names = @(Get-Process | Where-Object { $_.Id -ne $PID -and $script:Protegidos -notcontains $_.ProcessName -and ($_.MainWindowHandle -ne 0 -or $script:Distracciones -contains $_.ProcessName) } |
        Select-Object -ExpandProperty ProcessName -Unique | Sort-Object)
    foreach ($n in $names) { $i = $clbDistract.Items.Add($n); $clbDistract.SetItemChecked($i, ($script:Distracciones -contains $n)) }
}

$chkClose = New-Object Windows.Forms.CheckBox; $chkClose.Text = 'Cerrar las distracciones marcadas'; $chkClose.Checked = $true; $chkClose.AutoSize = $true
$chkLower = New-Object Windows.Forms.CheckBox; $chkLower.Text = 'Bajar la prioridad de las demás apps abiertas'; $chkLower.Checked = $true; $chkLower.AutoSize = $true
$chkTrim  = New-Object Windows.Forms.CheckBox; $chkTrim.Text = 'Liberar RAM de las apps en segundo plano'; $chkTrim.Checked = $true; $chkTrim.AutoSize = $true
$chkPower = New-Object Windows.Forms.CheckBox; $chkPower.Text = 'Modo de energía: mejor rendimiento (se restaura al salir)'; $chkPower.Checked = $true; $chkPower.AutoSize = $true
$focusOpts = New-Object Windows.Forms.FlowLayoutPanel; $focusOpts.Dock = 'Bottom'; $focusOpts.AutoSize = $true; $focusOpts.FlowDirection = 'TopDown'; $focusOpts.WrapContents = $false
$focusOpts.Padding = New-Object Windows.Forms.Padding(0, 8, 0, 0)
$focusState = New-Object Windows.Forms.Label; $focusState.AutoSize = $true; $focusState.Font = $FontTitle; $focusState.Text = 'Modo enfoque: apagado'

$script:FocusSaved = $null
$GuidBestPerf = [Guid]'ded574b5-45a0-4f42-8737-46345c09c238'

function Start-Focus {
    if ($lstFocus.SelectedIndex -lt 0) { Show-Info 'Elige primero la app en la que te vas a enfocar (lista de la izquierda).'; return }
    if ($script:FocusSaved) { Stop-Focus }
    $target = ($lstFocus.SelectedItem -split '  —  ')[0]
    $distract = @($clbDistract.CheckedItems | ForEach-Object { [string]$_ } | Where-Object { $_ -ne $target })
    if ($chkClose.Checked -and $distract -and -not (Confirm-Action "Se van a cerrar: $($distract -join ', ').`n`n¿Continuar?" 'Modo enfoque')) { return }

    $saved = @{ Prios = @{}; Overlay = $null; Target = $target }
    if ($chkClose.Checked -and $distract) { Set-Status 'Cerrando distracciones...'; Stop-AppGracefully $distract }

    foreach ($p in Get-Process -Name $target -ErrorAction SilentlyContinue) {
        try { $saved.Prios[$p.Id] = $p.PriorityClass; $p.PriorityClass = 'High' } catch {}
    }
    if ($chkLower.Checked) {
        $others = Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $_.ProcessName -ne $target -and $_.Id -ne $PID -and $script:Protegidos -notcontains $_.ProcessName }
        foreach ($o in $others) {
            foreach ($p in Get-Process -Name $o.ProcessName -ErrorAction SilentlyContinue) {
                if ($saved.Prios.ContainsKey($p.Id)) { continue }
                try { if ($p.PriorityClass -eq 'Normal') { $saved.Prios[$p.Id] = $p.PriorityClass; $p.PriorityClass = 'BelowNormal' } } catch {}
            }
        }
    }
    if ($chkTrim.Checked) {
        $bg = Get-Process | Where-Object { $_.ProcessName -ne $target } | Select-Object -ExpandProperty ProcessName -Unique
        [void](Optimize-Memory $bg)
    }
    if ($chkPower.Checked) {
        try { $g = [Guid]::Empty; [void][OPC.Native]::PowerGetEffectiveOverlayScheme([ref]$g); $saved.Overlay = $g; [void][OPC.Native]::PowerSetActiveOverlayScheme($GuidBestPerf) } catch {}
    }
    $script:FocusSaved = $saved
    $w = Get-Process -Name $target -ErrorAction SilentlyContinue | Where-Object MainWindowHandle -ne 0 | Select-Object -First 1
    if ($w) { [void][OPC.Native]::ShowWindow($w.MainWindowHandle, 9); [void][OPC.Native]::SetForegroundWindow($w.MainWindowHandle) }
    $focusState.Text = "Modo enfoque: ACTIVO en $target"; $focusState.ForeColor = [Drawing.Color]::ForestGreen
    Write-Log "Modo enfoque activado: $target (cerradas: $($distract -join ', '))"
    Set-Status "Enfocado en $target"
}

function Stop-Focus {
    $s = $script:FocusSaved
    if (-not $s) { return }
    foreach ($id in $s.Prios.Keys) { try { (Get-Process -Id $id -ErrorAction Stop).PriorityClass = $s.Prios[$id] } catch {} }
    if ($null -ne $s.Overlay) { try { [void][OPC.Native]::PowerSetActiveOverlayScheme($s.Overlay) } catch {} }
    $script:FocusSaved = $null
    $focusState.Text = 'Modo enfoque: apagado'; $focusState.ForeColor = [Drawing.SystemColors]::ControlText
    Write-Log "Modo enfoque desactivado"
    Set-Status 'Modo enfoque desactivado: prioridades y energía restauradas'
}

$focusBar = New-Bar
$focusBar.Controls.Add((New-Button 'Activar modo enfoque' { Start-Focus } $true))
$focusBar.Controls.Add((New-Button 'Desactivar' { Stop-Focus }))
$focusBar.Controls.Add((New-Button 'Actualizar listas' { Update-FocusLists }))
$focusOpts.Controls.AddRange(@($chkClose, $chkLower, $chkTrim, $chkPower, $focusState))

$tabFocus.Controls.Add($focusSplit); $tabFocus.Controls.Add($focusOpts); $tabFocus.Controls.Add($focusBar)
$tabFocus.Controls.Add((New-Hint 'Da prioridad alta a la app que elijas, cierra lo que distrae y pone el equipo en modo rendimiento. «Desactivar» deja todo como estaba (las apps cerradas no se vuelven a abrir).'))

# ================================================================ Pestaña: Inicio
$tabStart = New-Tab 'Inicio'
$lvStart = New-ListView @('Programa', 'Estado', 'Dónde', 'Comando') @(240, 90, 150, 520) $true
$script:LoadingStart = $false

function Update-Startup {
    $script:LoadingStart = $true
    $lvStart.BeginUpdate(); $lvStart.Items.Clear()
    foreach ($s in Get-StartupItems) {
        $it = Add-Row $lvStart @($s.Nombre, $(if ($s.Activo) { 'Activo' } else { 'Desactivado' }), $s.Donde, $s.Comando) $s
        $it.Checked = $s.Activo
        if ($s.Admin -and -not $script:EsAdmin) { $it.ForeColor = [Drawing.Color]::Gray }
    }
    $lvStart.EndUpdate()
    $script:LoadingStart = $false
}

$lvStart.Add_ItemCheck({
    param($s, $e)
    if ($script:LoadingStart) { return }
    $item = $lvStart.Items[$e.Index].Tag
    if ($item.Admin -and -not $script:EsAdmin) { $e.NewValue = $e.CurrentValue; Show-Info 'Este programa arranca para todos los usuarios; abre la app como administrador para cambiarlo.'; return }
    $on = $e.NewValue -eq 'Checked'
    try { Set-StartupEnabled $item $on; $item.Activo = $on; $lvStart.Items[$e.Index].SubItems[1].Text = $(if ($on) { 'Activo' } else { 'Desactivado' }); Set-Status "$($item.Nombre): $(if ($on) { 'arrancará con Windows' } else { 'ya no arrancará con Windows' })" }
    catch { $e.NewValue = $e.CurrentValue; Show-Info "No se pudo cambiar: $($_.Exception.Message)" }
})

$startBar = New-Bar
$startBar.Controls.Add((New-Button 'Actualizar' { Update-Startup } $true))
$startBar.Controls.Add((New-Button 'Apps de inicio en Configuración' { Start-Process 'ms-settings:startupapps' }))
$tabStart.Controls.Add($lvStart); $tabStart.Controls.Add($startBar)
$tabStart.Controls.Add((New-Hint 'Quita la casilla para que un programa ya no arranque solo al encender. No se desinstala nada y se puede volver a activar (es lo mismo que hace el Administrador de tareas).'))

# ---------------------------------------------------------------- Arranque
$form.Controls.Add($tabs); $form.Controls.Add($status)

$timer = New-Object Windows.Forms.Timer; $timer.Interval = 2000
$script:TimerTicks = 0
$timer.Add_Tick({
    if ($tabs.SelectedTab -eq $tabRes) { Update-Meters }
    $script:TimerTicks++
    if ($chkAuto.Checked -and $tabs.SelectedTab -eq $tabProc -and $script:TimerTicks % 3 -eq 0) { Update-Processes }
})
$tabs.Add_SelectedIndexChanged({
    switch ($tabs.SelectedTab) {
        $tabProc  { if ($lvProc.Items.Count -eq 0) { Update-Processes } }
        $tabFocus { if ($lstFocus.Items.Count -eq 0) { Update-FocusLists } }
        $tabStart { if ($lvStart.Items.Count -eq 0) { Update-Startup } }
    }
})
$form.Add_Shown({ [void][OPC.Native]::CpuPercent(); Update-Meters; $timer.Start() })
$form.Add_FormClosing({ $timer.Stop(); [OPC.Scan]::Cancel = $true; if ($script:FocusSaved) { Stop-Focus } })

if ($Prueba) {
    # Filas en orden inverso y dos fechas iguales. No se accede al disco.
    $rows = foreach ($n in 3, 2, 1, 5, 4) {
        [pscustomobject]@{
            Name = "archivo$n"; Path = "archivo$n"; Bytes = 1; Files = 1; IsDir = $false
            Group = if ($n -le 3) { 1 } else { 2 }
            Modified = ([datetime]'2026-01-01').AddDays([Math]::Min($n, 4))
        }
    }
    Show-Entries $rows 'Prueba'
    Set-DuplicateChecks
    $marked = ($lvFiles.Items | Where-Object { $_.Checked } | ForEach-Object { $_.Tag.Name }) -join ','
    if ($marked -ne 'archivo3,archivo2,archivo5') { throw "Selección incorrecta: $marked" }
    'OK: conserva el más antiguo por grupo y desempata por ruta'
    Update-Meters; Update-Processes; Update-FocusLists; Update-Startup
    "OK: pestañas=$($tabs.TabPages.Count) procesos=$($lvProc.Items.Count) inicio=$($lvStart.Items.Count) enfoque=$($lstFocus.Items.Count)/$($clbDistract.Items.Count) CPU=$($mCpu.Val.Text) RAM=$($mRam.Val.Text) Disco=$($mDisk.Val.Text)"
    $form.Dispose(); return
}

# Capturas para la documentación: solo pestañas sin datos personales (no Archivos ni Inicio) y sin borrar nada
if ($Capturas) {
    New-Item -ItemType Directory -Force -Path $Capturas | Out-Null
    $form.TopMost = $true; $form.Show(); $form.Activate()
    $pump = { param($ms) $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt $ms) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 30 } }
    $shot = {
        param($name)
        & $pump 800
        $c = $form.RectangleToScreen($form.ClientRectangle)
        $r = [Drawing.Rectangle]::FromLTRB($c.Left, $form.Top + 1, $c.Right, $c.Bottom)
        $bmp = New-Object Drawing.Bitmap($r.Width, $r.Height)
        $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.Location, [Drawing.Point]::Empty, $r.Size)
        $bmp.Save((Join-Path $Capturas "$name.png"), [Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    }
    & $pump 2500; & $shot 'resumen'
    $tabs.SelectedTab = $tabClean; & $pump 300; Invoke-Analyze; & $shot 'limpieza'
    $tabs.SelectedTab = $tabProc; & $pump 2500; Update-Processes; & $shot 'procesos'
    $tabs.SelectedTab = $tabFocus; & $shot 'enfoque'
    $timer.Dispose(); $form.Close(); $form.Dispose(); return
}

try { [void]$form.ShowDialog() }
catch { [System.Windows.Forms.MessageBox]::Show("Error: $($_.Exception.Message)", 'Optimizador PC', 'OK', 'Error') | Out-Null }
finally { $timer.Dispose(); $form.Dispose() }
