# ui-protocol

Native cross-platform desktop UI for [cl-stack](https://github.com/egao1980/cl-stack): a CLOS protocol for desktop windows driven from a Lisp image.

A program is a model with `ui-update` and `ui-view` (the Elm shape tui-protocol uses). `ui-view` returns a declarative tree of [canvas-protocol](https://github.com/egao1980/canvas-protocol) components plus window-level nodes. A reconciler diffs successive trees into five operations (create, set, insert, remove, destroy). Backends implement only those operations and report native events, which the protocol turns into messages.

Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md). Research: [`docs/research/native-ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/research/native-ui.md).

| System | |
|--------|--|
| `ui-protocol` | package `ui-protocol` (`stack-ui`): program GFs, commands, subscriptions, nodes, reconciler, run loop, `ui-call`, conditions, backend GFs |
| `ui-protocol/headless` | package `stack-ui-headless`: a backend that records ops on a Lisp mirror, with a virtual clock (Rove on Linux, macOS and Windows, no display) |
| `ui-protocol/gallery` | package `stack-ui-gallery`: the programs every backend probe runs, with their scripts and checks |
| `ui-protocol/tests` | the sealed Rove contract (U0) |

Status: **U0 contract** (team-solve seal). The API is stubbed: every function signals an internal not-implemented error, and the sealed tests under `tests/` fail until the U0 run implements it. The rules are in the headers of `src/*.lisp` and `headless/headless.lisp`. Not published yet.

Tests: `./check-feature.sh` (`cl-repo test --system ui-protocol`).

MIT licence.
