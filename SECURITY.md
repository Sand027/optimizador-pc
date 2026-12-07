# Política de seguridad

Optimizador PC borra archivos y cambia qué programas arrancan con Windows, así que la seguridad es prioridad.

## Reportar una vulnerabilidad
**No abras un issue público.** Usa **Security → Report a vulnerability** en este repositorio para avisarnos en privado.

## Cómo protege tu equipo
- **Analizar** solo mide; nada se borra sin que confirmes.
- Los archivos que eliges en la pestaña Archivos van a la **papelera de reciclaje**.
- Carpetas protegidas: Windows, Archivos de programa, ProgramData, tu carpeta de usuario, Documentos, Escritorio y la raíz de cada disco.
- Desactivar un programa de inicio usa el mismo mecanismo del Administrador de tareas y se puede revertir.
- Sin conexión a internet, sin telemetría y sin instalar servicios.

## Sobre el antivirus
El `.exe` es un lanzador pequeño que abre `OptimizadorPC.ps1` con PowerShell. Algunos antivirus desconfían de ese patrón. Si prefieres no usar el `.exe`, ejecuta el script directamente o con `Abrir Optimizador.bat`; es exactamente el mismo programa.
