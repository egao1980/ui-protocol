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

Status: **U0** implemented (0.1.0), published to `ghcr.io/egao1980/cl-systems/ui-protocol`. The rules are in the headers of `src/*.lisp` and `headless/headless.lisp`; the sealed U0 tests are under `tests/`.

Writing a backend: implement the `backend-*` generic functions (`src/backend.lisp`). Drive the run through the exported run-engine interface in `src/engine.lisp`: `make-ui-run`, `ui-run-start`, `ui-run-step`, `ui-run-wait`, `ui-run-enqueue-call`, `ui-run-live-p`, `ui-run-state`, `ui-run-ui-thread`, `check-ui-thread`, `ui-handle-key`, `backend-clock` and `backend-wake`. `ui-protocol/headless` uses nothing else.

Thread 0: a backend that needs the initial thread (an in-process macOS toolkit) makes `run-ui` signal `ui-not-main-thread` off thread 0. Its `run-on-main-thread` restart, or `(run-ui program :on-main-thread t)`, hands the run to [trivial-main-thread](https://codeberg.org/shinmera/trivial-main-thread)'s task loop on thread 0 and waits for the model.

Tests: `./check-feature.sh` (`cl-repo test --system ui-protocol`).

MIT licence.
