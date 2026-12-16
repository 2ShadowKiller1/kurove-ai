# Marea

![Marea dashboard prototype with sample agents and an approval card](docs/marea-preview.png)

Marea is a private Qt Quick prototype for a local-first AI team dashboard.
It explores how ongoing work, shared context, agents and human approvals could
feel in a native Omarchy app.

**This is only a UI prototype.** It uses fictional sample content, stores
nothing, makes no network requests, and does not connect to an AI provider.
Buttons demonstrate local state changes; “Guardar nota” does not write a file.

## Run and test

```bash
./bin/build
./bin/test
omarchy agent look app -- ./build/marea
```

The window follows the active Omarchy color palette and language. Press `?` for
the in-app shortcut list. `Ctrl+Enter` toggles the sample task; `Ctrl+1` through
`Ctrl+5` switch between overview, decisions, agents, memory and routines.
From the agents view, `Ctrl+N` adds a fictional agent for the current session.

## Current prototype

- Dedicated overview, decision queue, agents, shared memory, routines and
  filtered search views.
- A fictional approval queue, agent roster, today's agenda, active work and
  shared-memory highlights.
- Add a temporary demo agent, pause/resume sample work and routines, approve or
  defer a decision, and search sample content. These actions only change
  in-memory demo state.
- A restrained repeating wave, short state transitions and animated progress
  bars. No frame-rate target has been claimed or measured.

See [`docs/product-research.md`](docs/product-research.md) for the reference
product review and the design/architecture direction.
