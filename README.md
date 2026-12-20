<div align="center">

<img src="share/marea.svg" alt="Kurove AI Logo" width="96" height="96" />

# Kurove AI

### **Liquid Notch × Multi-Agent AI Orchestrator × Local-First Personal OS for Linux & Omarchy**

[![Qt 6](https://img.shields.io/badge/Qt_6-QML_%2F_C%2B%2B17-41CD52?style=for-the-badge&logo=qt&logoColor=white)](https://www.qt.io/)
[![Wayland](https://img.shields.io/badge/Wayland-Quickshell_%2F_Hyprland-00ADD8?style=for-the-badge&logo=linux&logoColor=white)](https://quickshell.outfoxxed.me/)
[![Multi-Runtime](https://img.shields.io/badge/Kurove_AI-Codex_%7C_Claude_%7C_OpenCode_%7C_Gemini-F59E0B?style=for-the-badge)](docs/next-improvements.md)
[![Local-First](https://img.shields.io/badge/Privacy-100%25_Local--First_%26_FTS5-10B981?style=for-the-badge)](docs/product-research.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-6366F1?style=for-the-badge)](LICENSE)

<br />

**Kurove AI** convierte la barra superior de tu escritorio Linux/Omarchy en un **Notch líquido inteligente** y lo conecta con un **Sistema Operativo Personal nativo** y un **orquestador multi-agente en paralelo**. Todo guardado localmente en tu equipo (`0600`), sin nubes ocultas y con aprobación explícita antes de ejecutar cualquier acción.

<br />

<img src="docs/screenshots/hero-dashboard-dark.png" alt="Kurove AI Dashboard Dark" width="100%" />

</div>

---

## ¿Qué es Kurove AI y para qué sirve?

La mayoría de asistentes de escritorio viven en ventanas aisladas del navegador o terminales separadas de tu flujo diario. **Kurove AI** une **tres mundos en una sola arquitectura nativa (C++ / Qt 6 Quick + Quickshell + Python)**:

1. **Dynamic Liquid Notch en la barra superior (`th3rig.kurove-ai`):**
   - Píldora viva con controles multimedia **MPRIS** reales (carátula, barra de progreso y volumen PipeWire), temporizador **Pomodoro**, **Espejo de cámara opt-in** y bandeja de archivos **Kiln Frosted Glass** con **Quick Look** y arrastre bidireccional Wayland (se auto-limpia de Tray cuando sueltas el archivo en tu escritorio o gestor de archivos).
2. **Orquestador Kurove AI (`Directo · Sala · Orquesta`):**
   - Conéctate a **Codex CLI**, **Claude Code**, **OpenCode**, **Gemini CLI** o **modelos locales**, elige motor por sesión o por subagente, y lanza **Orquesta paralela**: el coordinador **Kurove** divide tu objetivo (`<kurove_plan>`), ejecuta especialistas en paralelo (`Brújula`, `Arqui`, `Pluma`, `Foco` y roles propios) y sintetiza una solución accionable con checklists interactivos y propuestas aprobables.
3. **Sistema Operativo Personal unificado (`Inicio · Agenda · Finanzas · Carpetas · Notas Pro`):**
   - Un solo lugar para organizar tu día (**Calendario mensual + línea de tiempo *time-blocking* arrastrable + recordatorios + pendientes por pilar**), constancia de hábitos (**Dot Tracker de 14 días**), **Finanzas y portafolio**, métricas de **Salud**, **Notas Pro** (Markdown + lienzo de trazo libre) y **Respaldos incrementales SHA-256**.

---

## Galería de interfaces

<details open>
<summary><strong>Ver todas las vistas (Notch, Orquestador AI, Agenda, Finanzas, Carpetas Kiln y Modo Claro)</strong></summary>

### Notch líquido superior & Carpetas Kiln *Frosted Glass*
| Notch Nook (Multimedia, Clima, Agenda & Espejo) | Carpetas Kiln + Quick Look + Auto-limpieza |
| :---: | :---: |
| <img src="docs/screenshots/notch-home-dark.png" alt="Notch Home" width="100%" /> | <img src="docs/screenshots/notch-tray-kiln.png" alt="Notch Tray Kiln" width="100%" /> |

### Orquestador Multi-Runtime & Dashboard en Modo Claro
| Kurove AI Studio (`Codex · Claude · OpenCode · Gemini`) | Modo Claro editorial adaptativo |
| :---: | :---: |
| <img src="docs/screenshots/kurove-ai-orchestrator.png" alt="Kurove AI Orchestrator" width="100%" /> | <img src="docs/screenshots/hero-dashboard-light.png" alt="Dashboard Light" width="100%" /> |

### Agenda Unificada, Finanzas / Hábitos y Espacio Tray
| Calendario, Recordatorios y Pendientes Arrastrables | Finanzas, Portafolio, Dot-Trackers y Salud |
| :---: | :---: |
| <img src="docs/screenshots/calendar-unified.png" alt="Calendar Unified" width="100%" /> | <img src="docs/screenshots/finance-life.png" alt="Finance and Life" width="100%" /> |

| Espacio de Carpetas Kiln en Escritorio |
| :---: |
| <img src="docs/screenshots/tray-kiln-folders.png" alt="Tray Kiln Desktop" width="90%" /> |

</details>

---

## Cómo funciona la orquesta de Kurove AI

```mermaid
flowchart LR
    U["Objetivo del usuario"] --> K["Kurove (Coordinadora)"]
    K --> P["<kurove_plan> Subtareas"]
    P --> S1["◈ Brújula (Claude / Codex)"]
    P --> S2["⌘ Arqui (Codex / OpenCode)"]
    P --> S3["✎ Pluma (Gemini / Codex)"]
    S1 --> SYN["Síntesis Maestra + <marea_canvas>"]
    S2 --> SYN
    S3 --> SYN
    SYN --> APR{"Cola de Decisiones (Aprobación explícita)"}
    APR --> ACT["Notas · Memoria · Agenda · Pendientes · Finanzas · Recordatorios"]
```

- **Aislamiento y control:** por defecto los runtimes se ejecutan en sandbox aislado de solo lectura; ninguna acción sobre archivos, notas, memoria, calendario, finanzas o sistema se ejecuta sin tu confirmación en **Decisiones**.
- **Contexto acumulado sin duplicar archivos:** indexación local **SQLite FTS5** (`0600`) sobre notas, fuentes autorizadas, conversaciones previas y conectores opt-in (**Apple CalDAV/CardDAV**, **.ics / .vcf**, **EXIF por referencia**).

---

## Arquitectura del proyecto

| Componente | Ruta | Función |
| :--- | :--- | :--- |
| **Plugin Notch (Quickshell)** | [`plugin/`](plugin/) | Píldora en barra (`BarWidget.qml`), ventana curva (`Panel.qml`), páginas del Nook y carpetas `DropTrayShelf.qml` |
| **Núcleo & Orquestador Python** | [`plugin/marea_core.py`](plugin/marea_core.py) | Multi-runtime (`codex`, `claude`, `opencode`, `gemini`, `local`), `ThreadPoolExecutor`, SQLite FTS5, Delta Backups |
| **Conectores & Grafo** | [`plugin/marea_connectors.py`](plugin/marea_connectors.py) | Parsers `.ics`/CalDAV, `.vcf`/CardDAV, metadatos EXIF y grafo neuronal de contexto |
| **App Nativa Qt 6 / C++17** | [`src/`](src/) | `Backend` Qt, `Theme` sincronizado con Hyprland/Omarchy, `Translator` y vistas modulares en `src/pages/` |
| **Suite de Pruebas** | [`tests/`](tests/) | Pruebas unitarias Python (`22/22`), Qt Test C++/QML (`16/16`) y harness offscreen Quickshell (`134` checks) |

---

## Compilación, instalación y pruebas

### Requisitos
- **Linux** con **Qt 6** (`Core`, `Gui`, `Network`, `Qml`, `Quick`, `QuickControls2`, `DBus`, `Test`), **CMake >= 3.21**, compilador C++17 y **Python 3**.
- Para el notch en barra: **Omarchy / Quickshell** (Wayland / Hyprland).
- Runtimes AI opcionales (detectados automáticamente): `codex`, `claude`, `opencode`, `gemini`, `ollama`.

### Instalar y ejecutar en local

```bash
git clone https://github.com/2ShadowKiller1/kurove-ai.git
cd kurove-ai

# Compilar app nativa y ejecutar pruebas C++/Qt
./bin/build
./bin/test -V

# Ejecutar suite Python y pruebas offscreen del Notch
python3 -B -m unittest -v tests/test_marea_core.py
python3 -Bu tests/test_notch_qml.py

# Instalar binario (~/.local/bin) y plugin Quickshell (~/.config/omarchy/plugins/th3rig.kurove-ai)
./bin/install
omarchy plugin validate ~/.config/omarchy/plugins/th3rig.kurove-ai
```

### Lanzar el espacio de escritorio

```bash
marea --workspace
```

---

## Privacidad y almacenamiento local

- Toda tu información personal se almacena únicamente en `~/.local/share/marea/` con permisos restringidos (`0600`/`0700`) y **nunca sale de tu equipo** salvo los fragmentos de contexto que autorices explícitamente en una sesión AI.
- Respaldo incremental verificado mediante **Delta Backups** con manifiesto JSON y hashes **SHA-256**.

Consulta [`docs/next-improvements.md`](docs/next-improvements.md) para ver el historial de hitos y próximas mejoras.
