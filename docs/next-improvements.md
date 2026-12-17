# Marea — hoja de ruta de próximas mejoras

Punto de control guardado tras consolidar la arquitectura base NotchNook × Agently y verificar los flujos principales. Aún quedan mejoras importantes de pulido, rendimiento e interacción para iteraciones futuras:

## 1. Experiencia NotchNook y multimedia
- **Selector de fuente MPRIS:** si varios reproductores están activos (p. ej. navegador + Spotify/Cider), permitir elegir fuente dentro del tile multimedia.
- **Controles rápidos de volumen/audio (PipeWire) y espejo de cámara opt-in:** deslizador limpio de volumen del sink activo y vista previa de webcam solo mientras se pulse explícitamente el botón espejo.
- **Drag-out desde Bandeja local:** además de arrastrar archivos hacia el notch (`DropArea`), soportar `Drag` hacia otras ventanas/apps del escritorio Wayland.
- **Deslizador continuo / gesto en bordes adaptativos:** afinar tolerancia horizontal en monitores ultrawide o múltiples pantallas y transición de apertura aún más orgánica.

## 2. Capacidades AI tipo Agently
- **Streaming real de tokens:** evaluar conexión persistente o protocolo por eventos con Codex para mostrar texto palabra a palabra en lugar de esperar al bloque `item.completed`.
- **Memoria semántica/búsqueda real en el Espacio:** indexación local rápida (FTS5/SQLite o búsqueda estructurada) sobre sesiones, notas guardadas, fuentes y auditoría.
- **Propuestas de memoria curada:** que un rol pueda proponer guardar hechos/preferencias clave en una nota de memoria tras confirmación explícita del usuario.
- **Edición completa de rutinas y selector de modelo por rutina:** poder editar rutinas existentes en la UI, elegir horario diario/cada N horas en `Main.qml` igual que en el notch y revisar historial de ejecuciones pasadas.
- **Runtimes adicionales bajo autorización:** soporte opcional de Claude o modelos locales si el usuario configura y autoriza esas sesiones.

## 3. Arquitectura y pruebas
- **Dividir `NotchContent.qml` y `Main.qml` por páginas (`HomePage.qml`, `AssistantPage.qml`, `ContextPage.qml`, `AgendaPage.qml`):** reducir archivos grandes a componentes pequeños y fáciles de revisar.
- **Pruebas UI automatizadas más profundas:** clicks simulados en `Sala`, `CanvasCard`, `DropTrayShelf`, `Agenda/Rutinas`, paleta `Ctrl+K` y navegación por teclado completa (focus rings visibles en todos los controles).
- **Auditoría visual multi-tema continua:** verificar contrastes extremos en temas claros y oscuros adicionales (`flexoki-light`, `gehenna`, `hakr`, `vantablack`).
