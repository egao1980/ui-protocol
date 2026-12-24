# ui-protocol

Native cross-platform desktop UI for [cl-stack](https://github.com/egao1980/cl-stack): a CLOS protocol for desktop windows driven from a Lisp image.

A program is a model with `ui-update` and `ui-view` (the Elm shape tui-protocol uses). `ui-view` returns a declarative tree of [canvas-protocol](https://github.com/egao1980/canvas-protocol) components plus window-level nodes. A reconciler diffs successive trees into five operations (create, set, insert, remove, destroy). Backends implement only those operations and report native events, which the protocol turns into messages.

Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md). Research: [`docs/research/native-ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/research/native-ui.md).

| System | |
|--------|--|
| `ui-protocol` | package `ui-protocol` (`stack-ui`): program GFs, commands, subscriptions, nodes, reconciler, run loop, `ui-call`, conditions, backend GFs |
| `ui-protocol/headless` | package `stack-ui-headless`: a backend that records ops on a Lisp mirror, with a virtual clock (Rove on Linux, macOS and Windows, no display) |
| `ui-protocol/gallery` | package `stack-ui-gallery`: the programs every backend probe runs, with their scripts and checks |
| `ui-protocol/tests` | the sealed Rove contracts (U0, UA) |

Status: **U0** implemented (0.1.0) and **UA**, agent access (0.3.0). Published to `ghcr.io/egao1980/cl-systems/ui-protocol`. The rules are in the headers of `src/*.lisp` and `headless/headless.lisp`; the sealed tests are under `tests/`.

## Agent access

An agent (an MCP client, a REPL, another thread) reads the mounted tree of a running program as plain data and drives it by key path. It works the same on every backend and from any thread. Rules: the header of `src/agent.lisp`.

```lisp
(defvar *run*
  (stack-ui-headless:make-headless-ui (stack-ui-gallery:gallery-program :counter)
                                      :name "counter" :agent-access :act))

(princ (stack-ui:ui-tree-text (stack-ui:ui-tree :run "counter")))
;; window "Counter" [main]
;;   text "Count: 0" [main count]
;;   button "+" [main inc]
;;   button "-" [main dec] (disabled)

(stack-ui:ui-find :run "counter" :role :button :name "+")
;; => (("main" "inc"))

(stack-ui:ui-act '("main" "inc") :click :run "counter")
;; => (:OPS 2 :CHANGED (("main" "count") ("main" "dec")) :CLOSED NIL)

(stack-ui:ui-tree :run "counter" :root '("main" "count"))
;; => (:ROLE :TEXT :NAME "Count: 1" :CLASS STACK-UI:TEXT :PATH ("main" "count") :ACTIONS NIL)

(stack-ui:ui-stop *run*)
```

- **Runs.** `run-ui`, `make-ui-run` and `make-headless-ui` take `:name` (default: the program's class name in lower case and the smallest free counter, `"counter-1"`) and `:agent-access`. `(ui-runs)` lists the live runs, `(find-ui-run name)` finds one. Every function below takes `:run`: a run or its name; the default is `*ui*`, else the only live run.
- **Reading.** `(ui-tree &key run root depth)` returns agent nodes: plists with `:role`, `:name`, `:class`, `:path`, the state (`:value`, `:checked`, `:options`, table rows, ...), `:actions` and `:children`. `node-role`, `node-name` and `node-actions` answer for a node as written. `ui-tree-text` prints the outline, `(ui-find &key run role name class within)` returns key paths.
- **Acting.** `(ui-act key-path action &key value run)` does what a user would do (`:click`, `:change`, `:toggle`, `:select`, `:sort`, `:page`, `:activate`, `:submit`, `:choose`, `:cancel`, `:dismiss`, `:close`, `:focus`), lets the run handle it and returns what the commit touched. It goes through `backend-perform`. A node that is missing, hidden, disabled or without that handler signals `ui-not-actionable` with the restarts `skip-action` and `use-value` (another key path).
- **Waiting and watching.** `(ui-wait-for spec &key run timeout)` blocks until `ui-find` matches or signals `ui-wait-timeout`; on the UI thread it drives the run and lets time pass with `backend-wait` (the headless clock is virtual). `(ui-watch function &key run)` calls FUNCTION with each commit plist, off the UI thread; `ui-unwatch` stops it.
- **Access.** `:agent-access` is `:none`, `:read` (the default) or `:act`, or a [policy-protocol](https://github.com/egao1980/policy-protocol) policy for rules per action (`"read"`, `"click"`, ...), key path (`"main/inc"`, see `ui-path-string`), run and role. `:forbid` and no decision refuse (`ui-not-actionable`, reason `:denied`, with the decision). `:ask` signals `ui-action-needs-approval` with the restarts `approve` and `deny`; unhandled, it is a refusal. Every action is logged through log-protocol with its caller (`*ui-agent*`); the value of an input marked `:a11y (:secret t)` is `:redacted` in the tree, the log and conditions. A program tells an agent's message from a user's by `*ui-event-origin*`.
- **Screenshots.** `(ui-capture key-path &key run)` returns what `backend-capture` gives, for a backend whose capabilities have `:capture`.

Writing a backend: implement the `backend-*` generic functions (`src/backend.lisp`). Drive the run through the exported run-engine interface in `src/engine.lisp`: `make-ui-run`, `ui-run-start`, `ui-run-step`, `ui-run-wait`, `ui-run-enqueue-call`, `ui-run-live-p`, `ui-run-state`, `ui-run-ui-thread`, `check-ui-thread`, `ui-handle-key`, `backend-clock` and `backend-wake`. `ui-protocol/headless` uses nothing else. For agent access a backend may specialize `backend-perform` (native state follows an agent's action, then the next method dispatches), `backend-wait` (how time passes) and `backend-capture`.

Thread 0: a backend that needs the initial thread (an in-process macOS toolkit) makes `run-ui` signal `ui-not-main-thread` off thread 0. Its `run-on-main-thread` restart, or `(run-ui program :on-main-thread t)`, hands the run to [trivial-main-thread](https://codeberg.org/shinmera/trivial-main-thread)'s task loop on thread 0 and waits for the model.

Tests: `./check-feature.sh` (`cl-repo test --system ui-protocol`).

MIT licence.
