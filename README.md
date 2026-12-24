# ui-protocol

Native cross-platform desktop UI for [cl-stack](https://github.com/egao1980/cl-stack): a CLOS protocol for desktop windows driven from a Lisp image.

A program is a model with `ui-update` and `ui-view` (the Elm shape tui-protocol uses). `ui-view` returns a declarative tree of [canvas-protocol](https://github.com/egao1980/canvas-protocol) components plus window-level nodes. A reconciler diffs successive trees into five operations (create, set, insert, remove, destroy). Backends implement only those operations and report native events, which the protocol turns into messages.

Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md). Research: [`docs/research/native-ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/research/native-ui.md).

| System | |
|--------|--|
| `ui-protocol` | package `ui-protocol` (`stack-ui`): program GFs, commands, subscriptions, nodes, reconciler, run loop, `ui-call`, conditions, backend GFs, agent access, views with numbered commits, links, events and resync |
| `ui-protocol/headless` | package `stack-ui-headless`: a backend that records ops on a Lisp mirror, with a virtual clock (Rove on Linux, macOS and Windows, no display), and scripted views (`headless-view`) |
| `ui-protocol/gallery` | package `stack-ui-gallery`: the programs every backend probe runs, with their scripts and checks |
| `ui-protocol/tests` | the sealed Rove contracts (U0, UA, UD) |

Status: **U0** implemented (0.1.0), **UA**, agent access (0.3.0), and **UD**, views that go away and come back (0.4.0). Published to `ghcr.io/egao1980/cl-systems/ui-protocol`. The rules are in the headers of `src/*.lisp` and `headless/headless.lisp`; the sealed tests are under `tests/`.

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
;;    2

(stack-ui:ui-tree :run "counter" :root '("main" "count"))
;; => (:ROLE :TEXT :NAME "Count: 1" :CLASS UI-PROTOCOL:TEXT :PATH ("main" "count") :ACTIONS NIL)
;;    2

(stack-ui:ui-stop *run*)
```

- **Runs.** `run-ui`, `make-ui-run` and `make-headless-ui` take `:name` (default: the program's class name in lower case and the smallest free counter, `"counter-1"`) and `:agent-access`. `(ui-runs)` lists the live runs, `(find-ui-run name)` finds one. Every function below takes `:run`: a run or its name; the default is `*ui*`, else the only live run.
- **Commit numbers (0.4.0).** `ui-tree` and `ui-act` return the run's commit number as a second value; `(ui-watch function :commit t)` adds `:commit N` to each plist of that watch. The 0.3.0 plists keep their keys.
- **Reading.** `(ui-tree &key run root depth)` returns agent nodes: plists with `:role`, `:name`, `:class`, `:path`, the state (`:value`, `:checked`, `:options`, table rows, ...), `:actions` and `:children`. `node-role`, `node-name` and `node-actions` answer for a node as written. `ui-tree-text` prints the outline, `(ui-find &key run role name class within)` returns key paths.
- **Acting.** `(ui-act key-path action &key value run)` does what a user would do (`:click`, `:change`, `:toggle`, `:select`, `:sort`, `:page`, `:activate`, `:submit`, `:choose`, `:cancel`, `:dismiss`, `:close`, `:focus`), lets the run handle it and returns what the commit touched. It goes through `backend-perform`. A node that is missing, hidden, disabled or without that handler signals `ui-not-actionable` with the restarts `skip-action` and `use-value` (another key path).
- **Waiting and watching.** `(ui-wait-for spec &key run timeout)` blocks until `ui-find` matches or signals `ui-wait-timeout`; on the UI thread it drives the run and lets time pass with `backend-wait` (the headless clock is virtual). `(ui-watch function &key run)` calls FUNCTION with each commit plist, off the UI thread; `ui-unwatch` stops it.
- **Access.** `:agent-access` is `:none`, `:read` (the default) or `:act`, or a [policy-protocol](https://github.com/egao1980/policy-protocol) policy for rules per action (`"read"`, `"click"`, ...), key path (`"main/inc"`, see `ui-path-string`), run and role. `:forbid` and no decision refuse (`ui-not-actionable`, reason `:denied`, with the decision). `:ask` signals `ui-action-needs-approval` with the restarts `approve` and `deny`; unhandled, it is a refusal. Every action is logged through log-protocol with its caller (`*ui-agent*`); the value of an input marked `:a11y (:secret t)` is `:redacted` in the tree, the log and conditions. A program tells an agent's message from a user's by `*ui-event-origin*`.
- **Screenshots.** `(ui-capture key-path &key run)` returns what `backend-capture` gives, for a backend whose capabilities have `:capture`.

## Views, links and resync

A run can be shown by views that are not in its process: a browser tab, a remote window. A view's link can drop and come back while the run goes on. Slice UD (0.4.0) gives the run what it needs for that, with no transport: numbered commits, views with a link state, events a view sends, and a resync. Rules: the headers of `src/views.lisp` and `src/rules.lisp`. A run nobody attaches a view to works as in 0.3.0.

```lisp
(defvar *ui* (stack-ui-headless:make-headless-ui
              (stack-ui-gallery:gallery-program :counter) :away-timeout 30))
(defvar *view* (stack-ui-headless:make-headless-view *ui* :class :compact))

(stack-ui:ui-run-commit *ui*)                                       ; => 1
(stack-ui-headless:headless-view-fire *view* '("main" "inc") :click)
;; => (:ID 1 :STATUS :APPLIED)
(stack-ui-headless:ui-step *ui*)
(second (stack-ui-headless:headless-view-frames *view*))
;; => (:OPS ((:SET 2 :STRING "Count: 1") (:SET 4 :ENABLED T)) 2)

(stack-ui-headless:headless-view-drop *view*)                       ; the link drops
(stack-ui:ui-views *ui*)        ; => ((:ID 1 :CLASS :COMPACT :LINK :AWAY))
(stack-ui-headless:headless-view-fire *view* '("main" "inc") :click)
;; => (:ID 2 :STATUS :QUEUED)
(stack-ui-headless:headless-view-fire *view* '("main" "inc") :focus)
;; => (:STATUS :DROPPED)
(stack-ui-headless:ui-fire *ui* '("main" "inc") :click)             ; the run goes on
(stack-ui-headless:ui-step *ui*)

(stack-ui-headless:headless-view-return *view*)                     ; back: resync, then the outbox
;; => ((:ID 2 :STATUS :APPLIED))
(car (last (stack-ui-headless:headless-view-frames *view*)))
;; => (:OPS ((:SET 2 :STRING "Count: 2")) 3)
(stack-ui-headless:ui-step *ui*)
(stack-ui:ui-model *ui*)                                            ; => 3
(stack-ui-headless:headless-view-resend *view* 2)                   ; at most once
;; => (:ID 2 :STATUS :APPLIED)
(stack-ui:ui-resync *ui* 1)
;; => :OPS
;;    ((:SET 2 :STRING "Count: 1") (:SET 4 :ENABLED T) (:SET 2 :STRING "Count: 2")
;;     (:SET 2 :STRING "Count: 3"))
;;    4

(stack-ui-headless:headless-view-drop *view*)
(stack-ui-headless:ui-advance *ui* 31)                              ; past the away timeout
(stack-ui-headless:headless-view-link *view*)                       ; => :DETACHED
(stack-ui:ui-views *ui*)                                            ; => NIL
```

- **Commits.** `(ui-run-commit run)`: 0 before the first mount, 1 after it, one more for each reconcile that has ops. The run keeps the ops of the last `:commit-history` commits (default 32). `(ui-resync run commit)` returns `(values kind ops current)`: `:ops` with what a view that has COMMIT is missing, or `:tree` with the ops that build the whole tree.
- **Views.** `(ui-attach-view run &key id class)` returns the id; `ui-view-away`, `ui-view-back` and `ui-detach-view` move the link (`:connected`, `:away`, `:detached`); `ui-views` and `ui-view-link` read it. An unknown id signals `ui-unknown-view` (restart `use-value`). With `:away-timeout SECONDS` the run gives up on a view that stays away that long, on the backend's clock. A program hears of links through the subscription `(view-event message)`: MESSAGE with `:attach`, `:away`, `:back` or `:detach`, the id and the class. A backend hears through `backend-view-link` (default method: nothing).
- **Events.** `(ui-deliver run view events)` takes events `(:id N :commit C :handle H :event E :payload P)` and returns one result per event: `(:id N :status :applied)`, or `:refused` with `:reason` `:gone`, `:stale`, `:disabled`, `:no-handler` or `:detached`. An id is applied at most once per view: a resend gets the result remembered. `*ui-event-view*` is the sender's id while `ui-update` handles the message.
- **Rules are data.** What refuses an event is a set of [logic-protocol](https://github.com/egao1980/logic-protocol) rules that conclude `(:refused ID RANK REASON)`; the lowest rank wins. `(ui-event-rules)` returns the default set; `:event-rules` on the run replaces or extends it. What a view does with an event while it is away is `:offline-rules`, entries `(rule &key event class key-path)` with RULE `:queue`, `:drop` or `:block`; the strictest match wins, and `(ui-offline-rule run class key-path event)` answers from any thread.
- **Pending requests.** When the last view is given up on, a mounted `alert` with `:on-close` and a `file-chooser` with `:on-cancel` are answered with their handler and `:cancelled :detached`, after the `:detach` report.

Writing a backend: implement the `backend-*` generic functions (`src/backend.lisp`). Drive the run through the exported run-engine interface in `src/engine.lisp`: `make-ui-run`, `ui-run-start`, `ui-run-step`, `ui-run-wait`, `ui-run-enqueue-call`, `ui-run-live-p`, `ui-run-state`, `ui-run-ui-thread`, `check-ui-thread`, `ui-handle-key`, `backend-clock` and `backend-wake`. `ui-protocol/headless` uses nothing else. For agent access a backend may specialize `backend-perform` (native state follows an agent's action, then the next method dispatches), `backend-wait` (how time passes) and `backend-capture`.

Thread 0: a backend that needs the initial thread (an in-process macOS toolkit) makes `run-ui` signal `ui-not-main-thread` off thread 0. Its `run-on-main-thread` restart, or `(run-ui program :on-main-thread t)`, hands the run to [trivial-main-thread](https://codeberg.org/shinmera/trivial-main-thread)'s task loop on thread 0 and waits for the model.

Tests: `./check-feature.sh` (`cl-repo test --system ui-protocol`).

MIT licence.
