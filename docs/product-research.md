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

## Marea's product direction and implementation plan

The opportunity is not “Agently but in QML.” Explore a Linux-native,
local-first command center that can eventually bring together agent sessions
from user-selected runtimes, make trust boundaries visible, and keep approvals
fast to review. Start with one cohesive home surface rather than reproducing
every Agently section.

1. **Working assistant:** chat with a configured runtime, preserve conversation
   context, support cancellation/errors, and make provider/data behavior visible.
   First runtime is the user's existing Codex login; there is no local model
   installed on this machine. The notch integration is deployed with ephemeral
   Codex turns, a read-only sandbox, and in-memory history. It is intentionally
   a verified first slice, not a complete agent workspace.
2. **Sessions and roles:** persist named chats locally, let the user create
   role instructions and select among actually configured models/runtimes.
   Store data under Marea's own app-data directory; do not copy credentials or
   infer that every provider can share one conversation.
3. **Work context:** add explicitly selected local files and app data, with
   source attribution and per-source permissions. No implicit inbox, calendar,
   filesystem, or screen access.
4. **Actions and approvals:** build a review queue for proposed tool calls.
   Every external action requires a visible per-action approval, with an audit
   record and a cancel path. Start with reversible, narrow Omarchy actions.
5. **Rooms, routines, and canvas:** only after single-agent sessions, context,
   and approval flows are reliable; add collaboration and scheduled work with
   opt-in schedules, clear ownership, and an easy pause.

Do not add local-model packages, provider accounts, or background network calls
without explicit user authorization. Keep orchestration off the GUI thread and
render agent-authored UI only from a constrained declarative schema, never
executable QML.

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
