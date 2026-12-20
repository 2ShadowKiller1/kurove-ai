# Kurove AI

**Kurove AI** es un Sistema Operativo Personal privado (*local-first*) en español, nativo en Qt 6 / QML para Linux y Omarchy, integrado con un notch líquido dinámico en la barra superior (`plugin/`, instalado como `th3rig.kurove-ai`) y una aplicación de escritorio completa (`src/`, ejecutable `marea --workspace`).

## Capacidades principales

- **Notch líquido en la barra (`th3rig.kurove-ai`):** píldora viva en el borde superior que muestra multimedia MPRIS activa (carátula, título, ecualizador y volumen PipeWire), estado de enfoque Pomodoro, insignia de decisiones pendientes, carpetas **Kiln Frosted Glass** con **Quick Look** y arrastre bidireccional Wayland con auto-limpieza.
- **Orquestador Kurove AI multi-runtime:** detección y conexión real con **Codex CLI**, **Claude Code**, **OpenCode**, **Gemini CLI** y modelos locales, con selector de motor por sesión o por subagente.
- **Subagentes paralelos (`Orquesta`) y Salas (`Sala`):** el coordinador **Kurove** descompone objetivos complejos (`<kurove_plan>`), lanza subagentes especialistas en paralelo (`Brújula`, `Pluma`, `Foco`, `Arqui` y roles personalizados) y sintetiza una respuesta maestra con propuestas de acción aprobables.
- **Sistema Operativo Personal unificado:**
  - **Inicio:** centro de mando unificado con resumen del día, agenda + recordatorios + pendientes rápidos, balance financiero, salud y estudio AI.
  - **Agenda:** calendario mensual y línea de tiempo con *time-blocking* arrastrable, categorías (`Personal`, `Trabajo`, `Hobbies`), recordatorios `omarchy-reminder` y conectores Apple/Google (`.ics`/CalDAV, `.vcf`/CardDAV, EXIF por referencia).
  - **Finanzas y Vida:** flujo de ingresos/gastos por categoría, monitor de activos/cripto, tareas por pilar, *Dot Tracker* de hábitos (14 días), Pomodoro y salud diaria.
  - **Notas Pro, Contexto y Respaldos:** editor Markdown + trazo libre, grafo de conocimiento local, búsqueda SQLite FTS5, cola de aprobaciones **Decisiones** y respaldos incrementales (*Delta Backups* SHA-256).

## Build, instalación y pruebas

```bash
./bin/build
./bin/test -V
python3 -B -m unittest -v tests/test_marea_core.py
python3 -Bu tests/test_notch_qml.py
./bin/install
omarchy plugin validate ~/.config/omarchy/plugins/th3rig.kurove-ai
```

Consulte [`docs/product-research.md`](docs/product-research.md) para la dirección de producto y [`docs/next-improvements.md`](docs/next-improvements.md) para la hoja de ruta.
