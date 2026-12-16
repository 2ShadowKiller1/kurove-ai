# Product research and direction

Research snapshot: 16 December 2026. This is a design/architecture review, not
an endorsement of or dependency on any one product.

## Agently

Agently's public product materials describe a Mac desktop app built around a
lead agent (Linus), user-created role agents, a shared Brain with cited
sources, a ranked “Needs you” approval queue, multi-agent Rooms, scheduled
Routines, and Canvas/Work surfaces. Its 0.1.64 changelog (16 Dec 2026) also
describes parallel chats and a Liquid Glass treatment on selected window
surfaces, while keeping the active chat opaque. The changelog is useful for
product behavior and motion/material direction; launch videos are not proof of
how a feature behaves in the shipping application.

Agently is a proprietary Mac product. Marea uses none of its code, artwork,
branding, or implementation. The references here are public product
descriptions only.

Sources:

- [Agently product overview](https://agently.dev/llms-full.txt)
- [Agently changelog](https://agently.dev/changelog)

## Related projects

| Project | What overlaps | License / fit |
| --- | --- | --- |
| [Sentinel](https://github.com/sentinel-projects/sentinel) | Cross-platform local-first assistant; C++20, Qt 6 and QML; modular tools/providers | GPL-3.0. Closest native-stack architecture reference; inspect maturity and dependencies before reuse. |
| [HyprChat](https://github.com/AlexMacocian/hyprchat) | Hyprland-native QML chat, streaming tools and agents | MIT. Narrower chat surface, not a full workspace/approval dashboard. |
| [Meo AI](https://github.com/QwQdoge/meo-ai) / [Newelle](https://github.com/qwersyk/Newelle) | Assistant clients and multiple providers; Meo AI describes Qt/QML, web and Android clients | GPL-3.0; Meo AI is a Newelle fork. Broader assistant/client focus rather than the same team workflow. |
| [A2UI](https://github.com/a2ui-project/a2ui) | Protocol for streaming agent-generated interface descriptions | Apache-2.0. Its documented renderers target web and mobile stacks; no first-party Qt/QML renderer was confirmed in this review. A protocol, not a desktop product. |

Repository metadata checked during this review: Sentinel was actively updated
in December 2026 but early-stage; HyprChat is a small MIT QML project; Meo AI
inherits GPL-3.0 from Newelle; A2UI lists React, Angular, Lit, Flutter,
SwiftUI and Jetpack Compose renderers.

## Marea's proposed angle

The opportunity is not “Agently but in QML.” Explore a Linux-native,
local-first command center that can eventually bring together agent sessions
from user-selected runtimes, make trust boundaries visible, and keep approvals
fast to review. Start with one cohesive home surface rather than reproducing
every Agently section.

1. **Now — visual prototype:** fictional activity, approval queue, team roster,
   agenda, shared-memory highlights, searchable sample content, and session-only
   demo-agent creation; no provider, persistent storage, or external actions.
2. **Next — product decisions:** choose the first real workflow, define
   local-data ownership and permissions, and decide which existing runtimes
   (if any) to orchestrate.
3. **Later — safe execution:** keep orchestration off the GUI thread, make
   approvals explicit and auditable, and render any agent-authored UI from a
   constrained declarative schema rather than executable QML.

## Visual and motion notes

- Use a clear editorial hierarchy, a stable navigation rail, one primary
  approval surface, and a compact live-work column. Avoid a wall of cards.
- Motion should communicate state: one low-amplitude ambient wave, short
  color/position transitions on selection, and progress changes that ease to
  their new value. Avoid animating the entire background continuously.
- Keep interactive controls usable with keyboard and reduced-motion settings
  should become a product requirement before shipping.
- The prototype currently uses one repeating ring (3.8 s round trip), 180 ms
  selection transitions and a 700 ms eased progress change. These are design
  starting points, not performance measurements.

## Architecture and hardware fit

The prototype is a single C++/Qt 6 Quick app with QML-owned layout and
interactions and a small QObject backend for state. Sample data is local and
in-memory. A future agent runner must never block the GUI thread; use async
processes or workers and explicit, typed signals for state changes.

The target machine has an Intel i5-10400F, 15 GiB RAM, AMD Radeon RX 5600 XT
with 6 GiB VRAM, and a 1920×1080 280 Hz monitor. GL reports accelerated
OpenGL 4.6. No Marea frame-time/FPS benchmark has been run, and the monitor
refresh rate is not a promise that every effect will render at 280 FPS.
