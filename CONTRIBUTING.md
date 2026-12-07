# Cómo contribuir a Optimizador PC

¡Gracias por tu interés! Puedes ayudar reportando errores, proponiendo nuevas categorías de limpieza o mejorando la interfaz.

## Preparar tu entorno
Solo necesitas Windows 10/11; no hay que instalar nada.

```powershell
git clone https://github.com/Sand027/optimizador-pc.git
cd optimizador-pc
powershell -STA -ExecutionPolicy Bypass -File OptimizadorPC.ps1            # abre la app
powershell -ExecutionPolicy Bypass -File OptimizadorPC.ps1 -Analizar       # reporte en consola, no borra nada
powershell -ExecutionPolicy Bypass -File build.ps1                         # construye dist\OptimizadorPC.exe
```

## Reglas de oro (la app borra archivos)
1. **Todo lo que borra pide confirmación** y queda anotado en `%LOCALAPPDATA%\OptimizadorPC\registro.log`.
2. **Archivos del usuario → papelera.** Solo los temporales y cachés se borran directo.
3. **Nunca** tocar documentos, fotos, contraseñas, historial ni sesiones de los navegadores.
4. Una categoría nueva de limpieza necesita: ruta documentada, qué app la recrea y si hay que cerrar algún programa antes.
5. Prueba tus cambios con `-Analizar` antes de limpiar de verdad.

## Flujo de trabajo
1. Haz un *fork* y crea una rama: `git checkout -b mejora/descripcion-corta`.
2. Verifica que `-Prueba` y `-Analizar` terminen sin errores.
3. Abre un *Pull Request* explicando qué cambia y cómo lo probaste.

Al participar aceptas el [Código de Conducta](CODE_OF_CONDUCT.md).
