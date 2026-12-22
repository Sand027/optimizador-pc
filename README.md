# Optimizador PC

Utilidad portátil para Windows 10 y 11. Revisa qué ocupa espacio, prepara una limpieza de temporales y encuentra copias de archivos antes de decidir qué quitar.

[Descargar la versión publicada](https://github.com/Sand027/optimizador-pc/releases/latest) · [Uso desde PowerShell](#ejecutar-desde-el-código)

![Pestaña Archivos con dos grupos de ejemplo. La columna Acción indica qué copias conservar y cuáles enviar a la papelera.](docs/capturas/duplicados.png)

*Captura de la versión candidata con datos ficticios. La versión estable se descarga desde Releases.*

## Busca duplicados

1. Abre **Archivos**, elige una carpeta y pulsa **Duplicados**. Puedes ajustar el tamaño mínimo.
2. Pulsa **Marcar copias** para conservar un archivo por grupo según la fecha de modificación. Revisa la columna **Acción**.
3. Confirma **Enviar marcados a la papelera**. Antes de mover una copia, la app comprueba que sigue habiendo otra con el mismo contenido.

El total suma el tamaño de las copias. El espacio ocupado puede diferir, por ejemplo, si Windows usa compresión. Abre las carpetas para elegir archivos individuales. La acción de papelera está disponible para archivos de datos en unidades locales fijas. [Comportamiento de la API de papelera de Windows](https://learn.microsoft.com/en-us/dotnet/api/microsoft.visualbasic.fileio.filesystem.deletefile?view=netframework-4.8.1)

## Revisa antes de limpiar

**Limpieza → Analizar** prepara una lista de temporales y cachés. Puedes revisar la selección y su tamaño antes de confirmar. La limpieza permanente solo intenta borrar los archivos del análisis que se mantienen sin cambios. Si una app sigue abierta, se omite su caché. El vaciado de la papelera se confirma por separado.

![Pestaña Limpieza con estimaciones de ejemplo por categoría](docs/capturas/limpieza.png)

| Pantalla | Qué puedes hacer |
| --- | --- |
| Resumen | Ver el uso del equipo y consultar recomendaciones de espacio. |
| Archivos | Explorar carpetas, localizar archivos grandes y comparar duplicados. |
| Procesos | Ver consumo, solicitar el cierre de apps y ajustar su prioridad. |
| Modo enfoque | Dar prioridad a una app y elegir qué ajustes aplicar durante la sesión. El cierre de otras apps es opcional. |
| Inicio | Revisar y cambiar qué programas arrancan con el usuario. |

## Ejecutar desde el código

Requisitos: Windows PowerShell 5.1 y Windows 10 u 11.

~~~powershell
git clone --branch revision/optimizador https://github.com/Sand027/optimizador-pc.git
Set-Location optimizador-pc
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File OptimizadorPC.ps1
~~~

| Comando | Resultado |
| --- | --- |
| `powershell.exe -NoProfile -File OptimizadorPC.ps1 -Analizar` | Reporte en consola sin borrado. |
| `powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File OptimizadorPC.ps1 -Prueba` | Prueba la interfaz y las reglas de limpieza con archivos temporales. |
| `powershell.exe -NoProfile -ExecutionPolicy Bypass -File build.ps1` | Compila el ejecutable portátil y genera el ZIP en `dist`. |

La interfaz usa Windows Forms. El motor de archivos y el lanzador se compilan con C#. El registro de operaciones se guarda localmente en `%LOCALAPPDATA%\OptimizadorPC\registro.log`. El ejecutable se distribuye sin firma digital.

[Contribuir](CONTRIBUTING.md) · [Reportar un problema de seguridad](SECURITY.md) · [Licencia MIT](LICENSE)
