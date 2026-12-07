<#
  Construye OptimizadorPC.exe: un lanzador de C# que lleva OptimizadorPC.ps1 por dentro.
  Usa el compilador de .NET Framework que ya trae Windows (no hay que instalar nada).

  Uso:  powershell -ExecutionPolicy Bypass -File build.ps1
#>
$ErrorActionPreference = 'Stop'
$raiz = $PSScriptRoot
$csc = Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:windir 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (-not (Test-Path $csc)) { throw 'No encontré csc.exe de .NET Framework 4.x' }

$salida = Join-Path $raiz 'dist'
New-Item -ItemType Directory -Force -Path $salida | Out-Null
$exe = Join-Path $salida 'OptimizadorPC.exe'

& $csc /nologo /target:winexe /optimize+ `
    "/out:$exe" `
    "/win32icon:$(Join-Path $raiz 'lanzador\OptimizadorPC.ico')" `
    "/resource:$(Join-Path $raiz 'OptimizadorPC.ps1'),OptimizadorPC.ps1" `
    /reference:System.Windows.Forms.dll `
    (Join-Path $raiz 'lanzador\Lanzador.cs')
if ($LASTEXITCODE) { throw "csc terminó con código $LASTEXITCODE" }

Copy-Item (Join-Path $raiz 'LEEME.txt') $salida -Force
$zip = Join-Path $salida 'OptimizadorPC.zip'
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path $exe, (Join-Path $salida 'LEEME.txt') -DestinationPath $zip
Write-Host "Listo: $exe ($([math]::Round((Get-Item $exe).Length / 1KB)) KB) y $zip"
