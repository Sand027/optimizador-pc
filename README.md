<h1 align="center">🧹 Optimizador PC</h1>

<p align="center">
  <b>Limpia basura y caché, encuentra archivos grandes y duplicados, controla procesos y apps de inicio.</b><br>
  Para Windows 10 y 11. Un solo archivo de 110 KB, sin instalar nada, gratis y de código abierto.
</p>

<p align="center">
  <a href="https://github.com/Sand027/optimizador-pc/releases/latest"><img src="https://img.shields.io/github/v/release/Sand027/optimizador-pc?label=descargar&color=0067c0" alt="Descargar"></a>
  <a href="https://github.com/Sand027/optimizador-pc/actions/workflows/pruebas.yml"><img src="https://github.com/Sand027/optimizador-pc/actions/workflows/pruebas.yml/badge.svg" alt="Pruebas"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licencia-MIT-green.svg" alt="Licencia MIT"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4?logo=windows&logoColor=white" alt="Windows 10 y 11">
  <img src="https://img.shields.io/badge/PowerShell-5.1-5391FE?logo=powershell&logoColor=white" alt="PowerShell 5.1">
</p>

<p align="center">
  <img src="docs/capturas/limpieza.png" alt="Pestaña de limpieza de Optimizador PC" width="760">
</p>

## ✨ Qué hace

| Pestaña | Para qué sirve |
|---|---|
| **Resumen** | Uso de CPU, RAM y disco en vivo, datos del equipo y **recomendaciones** sobre en qué se te va el espacio. |
| **Limpieza** | Temporales, miniaturas, informes de errores y caché de Chrome, Edge, Brave, Teams, Discord, Spotify, shaders, npm/pip y Windows Update. **Analizar** solo mide. |
| **Archivos** | Tamaño de cada carpeta, archivos más grandes y **duplicados** (compara contenido con SHA-256). Lo que borras va a la papelera. |
| **Procesos** | Apps agrupadas con su RAM y CPU; cerrar, cambiar prioridad o liberar RAM. Los procesos de Windows están protegidos. |
| **Modo enfoque** | Da prioridad a la app en la que trabajas, cierra distracciones y activa modo rendimiento. Al desactivarlo todo vuelve a como estaba. |
| **Inicio** | Activa o desactiva los programas que arrancan con Windows (igual que el Administrador de tareas, reversible). |

## 🛡️ Hecho para no romper nada

- Nada se borra sin **confirmación**, y todo queda anotado en `%LOCALAPPDATA%\OptimizadorPC\registro.log`.
- **No toca** documentos, fotos, contraseñas, historial ni sesiones del navegador.
- Conserva los temporales de las **últimas 24 horas** para no afectar programas abiertos.
- Carpetas del sistema y del usuario **protegidas**; no sigue enlaces de carpeta.
- Sin internet, sin anuncios, sin telemetría, sin servicios en segundo plano.

## 📥 Descargar y usar

1. Descarga **`OptimizadorPC.exe`** desde la [última versión](https://github.com/Sand027/optimizador-pc/releases/latest).
2. Doble clic. No se instala nada.
3. Para limpiar también los temporales de Windows: **Resumen → Reiniciar como administrador**.

> **Aviso de Windows SmartScreen o del antivirus:** el `.exe` no tiene firma digital de pago, así que Windows puede mostrar *"Windows protegió tu PC"* (**Más información → Ejecutar de todas formas**). Algunos antivirus también desconfían porque el `.exe` abre un script de PowerShell. Si prefieres, usa el script directamente (abajo); es exactamente el mismo programa, y el `.exe` lo construye GitHub Actions a partir de este código.

### Sin el .exe

```powershell
git clone https://github.com/Sand027/optimizador-pc.git
cd optimizador-pc
powershell -STA -ExecutionPolicy Bypass -File OptimizadorPC.ps1
```

O doble clic en `Abrir Optimizador.bat`. Para ver un reporte en consola **sin borrar nada**:

```powershell
powershell -ExecutionPolicy Bypass -File OptimizadorPC.ps1 -Analizar
```

## 🖼️ Capturas

| Resumen | Procesos |
|---|---|
| <img src="docs/capturas/resumen.png" alt="Resumen"> | <img src="docs/capturas/procesos.png" alt="Procesos"> |
| **Modo enfoque** | **Limpieza** |
| <img src="docs/capturas/enfoque.png" alt="Modo enfoque"> | <img src="docs/capturas/limpieza.png" alt="Limpieza"> |

## 🧑‍💻 Cómo está hecho

```
OptimizadorPC.ps1      La app completa: interfaz Windows Forms + motor de escaneo en C# (Add-Type)
lanzador/Lanzador.cs   .exe de 110 KB que lleva el script dentro y lo abre sin consola
build.ps1              Compila el .exe con el csc.exe que ya trae Windows
docs/capturas/         Capturas del README (se regeneran con -Capturas)
```

- **Escaneo rápido:** el recorrido de carpetas y el cálculo de duplicados corren en C# en segundo plano, así que la ventana no se congela.
- **Duplicados en tres pasos:** mismo tamaño → hash del primer MB → hash completo.
- **Construir el .exe:** `powershell -ExecutionPolicy Bypass -File build.ps1` (deja `dist\OptimizadorPC.exe` y `dist\OptimizadorPC.zip`).

## 🗺️ Próximos pasos

- [ ] Programar limpiezas automáticas
- [ ] Tema oscuro
- [ ] Firma digital del `.exe`

¿Tienes una idea? [Ábrela como issue](https://github.com/Sand027/optimizador-pc/issues/new/choose).

## 🤝 Contribuir

Las contribuciones son bienvenidas; lee la [guía para contribuir](CONTRIBUTING.md), sobre todo las reglas para todo lo que borra archivos. Las fallas de seguridad se reportan en privado ([SECURITY.md](SECURITY.md)).

Si te sirvió, dale una ⭐ al repositorio.

## 📄 Licencia

[MIT](LICENSE) © Oscar Sandoval Cabrera
