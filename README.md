# Marea

Marea es un espacio personal AI privado en español, nativo en Qt 6 / QML para Linux y Omarchy, integrado con un notch dinámico en el borde superior (`plugin/`, instalado como `nightmare.marea`) y una aplicación de escritorio (`src/`, ejecutable `marea`).

## Qué funciona actualmente

- **Píldora viva y notch superior (`nightmare.marea`):** invisible como panel en reposo, activado con el gesto del puntero en el borde superior, clic en la píldora (`≈ Marea`) o arrastrando un archivo encima (`DropArea`). En reposo refleja carátula + título + ecualizador MPRIS cuando suena música, pulso mientras Codex piensa o insignia de decisiones pendientes.
- **Aspecto NotchNook con utilidades reales:** reproductor MPRIS con carátula difuminada y barra de progreso/salto cuando el reproductor informa posición, clima bajo petición (`wttr.in`), calendario semanal/mensual y reloj, atajos rápidos reales (`Captura`, `Grabar`, `Foco 25m` con `omarchy-reminder`, `Nota` rápida) y bolsillo **Bandeja local** para arrastrar archivos o pegar texto explícitamente con `wl-paste` al hacer clic.
- **Runtime Codex endurecido (`plugin/marea_core.py`):** ejecuta `codex exec` en modo `--ephemeral`, `--sandbox read-only`, `--ignore-user-config`, `--ignore-rules`, herramientas deshabilitadas (`shell_tool`, `unified_exec`, `apps`, `plugins`, `hooks`, etc.), red deshabilitada en sandbox y aislamiento de `$HOME` en `permissions.isolated.filesystem`, enviando el prompt por `stdin` cerrado (fuera de `/proc/<pid>/cmdline`).
- **Sesiones, roles y Salas colaborativas:** conversaciones persistentes en `~/.local/share/marea/state.json` (`0600`), roles iniciales editables (`Marea`, `Brújula`, `Pluma`, `Foco`), descubrimiento real de modelos de Codex desde `~/.codex/models_cache.json` y `~/.codex/config.toml`, y modo **Sala** (`run-room`) secuencial entre 2 y 4 roles con progreso por paso y aportes desplegables.
- **Lienzo declarativo, contexto citado y notas:** bloques `<marea_canvas>` validados por esquema (listas verificables interactivas, resúmenes y tablas sin QML ejecutable), formato enriquecido con HTML escapado, selección explícita de archivos UTF-8 con bloqueo de rutas sensibles (`~/.ssh`, `~/.gnupg`, `auth.json`), citas `[Fuente: ...]` inspeccionables y gestor de notas en `~/.local/share/marea/notes/`.
- **Aprobaciones, auditoría y Rutinas visibles:** cola **Necesita tu decisión** (`save_note`, `create_reminder`, `capture_screen`, `compose_email`), registro en `~/.local/share/marea/audit.jsonl`, y **Rutinas** con ejecución manual (`run-routine`) o programación opt-in explícita mediante unidades `systemd --user` pausables.
- **Aplicación de escritorio (`marea --workspace`):** interfaz completa sincronizada sobre el mismo almacén y capacidades.

## Build y pruebas

```bash
./bin/build
./bin/test -V
python3 -B -m unittest -v tests/test_marea_core.py
python3 -Bu tests/test_notch_qml.py
python3 -Bu tests/test_notch_qml.py --real-codex
omarchy plugin validate ~/.config/omarchy/plugins/nightmare.marea
```

Consulte [`docs/product-research.md`](docs/product-research.md) para la dirección de producto y [`docs/next-improvements.md`](docs/next-improvements.md) para la lista priorizada de siguientes mejoras.
