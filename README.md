# ui-protocol

Native cross-platform desktop UI for [cl-stack](https://github.com/egao1980/cl-stack): a CLOS protocol for desktop windows driven from a Lisp image.

A program is a model with `ui-update` and `ui-view` (the Elm shape tui-protocol uses). `ui-view` returns a declarative tree of [canvas-protocol](https://github.com/egao1980/canvas-protocol) components plus window-level nodes. A reconciler diffs successive trees into five operations (create, set, insert, remove, destroy). Backends implement only those operations and report native events, which the protocol turns into messages.

Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md). Research: [`docs/research/native-ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/research/native-ui.md).

| System | |
|--------|--|
| `ui-protocol` | package `ui-protocol` (`stack-ui`): program GFs, commands, subscriptions, nodes, reconciler, run loop, `ui-call`, conditions, backend GFs, agent access, views with numbered commits, links, events and resync, the run's fact base, principals, stale rules and explanations, run keys, restoration records and the hand-off, windowed collections, `choose` with facts about views |
| `ui-protocol/headless` | package `stack-ui-headless`: a backend that records ops on a Lisp mirror, with a virtual clock (Rove on Linux, macOS and Windows, no display), and scripted views (`headless-view`) with principals and restoration records |
| `ui-protocol/debugger` | package `stack-ui-debugger`: a debugger and inspector of a running UI, written as ui-protocol programs: an inspection of a run, its snapshot, stops with the run's restarts, the tool window and its panels |
| `ui-protocol/commands` | package `ui-protocol/commands` (`stack-ui-commands`): commands declared with command-protocol as buttons, menu items, a palette and forms, and as actions for agents. A system of its own: `ui-protocol` does not load command-protocol |
| `ui-protocol/gallery` | package `stack-ui-gallery`: the programs every backend probe runs, with their scripts and checks, and two tool windows on live runs |
| `ui-protocol/tests` | the sealed Rove contracts (U0, UA, UD, UR, UL, UV, UN, UT) |

Status: **U0** implemented (0.1.0), **UA**, agent access (0.3.0), **UD**, views that go away and come back (0.4.0), **UR**, a standing fact base, principals, stale rules and explained refusals (0.5.0), and **UL**, nodes that move between parents, a linear reconciler, restoration records, windowed collections and `choose` (0.6.0), and **UV**, several views per run: a mirror per view class, subtree views, a frame per view and commit, audience rules, transports and access per view (0.7.0), and **UN**, the wider vocabulary: twenty more nodes, one selection model, view-owned node state, field states, context menus, drag and drop (0.8.0), and **UT**, a debugger and inspector of a running UI and the gallery's tool windows (0.9.0). 0.10.0 adds the props of one node (`ui-node-props`) and facts about nodes (`ui-set-node-fact`, `ui-node-facts`), and says what a capture is. Since 0.20.0 `table` refuses a `:sort` that is neither a string nor NIL (`ui-tree-error`, `:sort`). 0.21.0 adds `:row-key` for a table and `ui-dead-thread` for a run whose UI thread has ended. 0.22.0 gives `drawing-view` its draw list, size and raw input. 0.23.0 judges the display's own drops by the drop rules and gives a window `:on-drop-text`. 0.24.0 refuses a form's submit that names no fields of the form and exports the field rule. 0.25.0 has `:data` on `ui-tree-text`. 0.26.0 keeps the extension props of a node made with `make-instance`. 0.27.0 adds `ui-protocol/commands`. Published to `ghcr.io/egao1980/cl-systems/ui-protocol`. The rules are in the headers of `src/*.lisp` and `headless/headless.lisp`; the sealed tests are under `tests/`.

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
- **Reading.** `(ui-tree &key run root depth)` returns agent nodes: plists with `:role`, `:name`, `:class`, `:path`, the state (`:value`, `:checked`, `:options`, table rows, ...), `:actions` and `:children`. `node-role`, `node-name` and `node-actions` answer for a node as written. `ui-tree-text` prints the outline, with `:data t` also the rows of tables and the pairs of kv-lists (below), `(ui-find &key run role name class within)` returns key paths.
- **Acting.** `(ui-act key-path action &key value run)` does what a user would do (`:click`, `:change`, `:toggle`, `:select`, `:sort`, `:page`, `:activate`, `:submit`, `:choose`, `:cancel`, `:dismiss`, `:close`, `:focus`), lets the run handle it and returns what the commit touched. It goes through `backend-perform`. A node that is missing, hidden, disabled or without that handler signals `ui-not-actionable` with the restarts `skip-action` and `use-value` (another key path). A `:read-only` field (0.17.1) has no action that reports a new value (`:change`, a combobox's `:search`): it is refused with `:no-handler`, with or without a handler, also when the field became read-only after the agent read it. `:focus`, `:select-text`, `:submit`, `:range` and `:drop` stay, and the program changes the value as it likes.
- **The caret of a text field (0.17.0).** On a backend that says where it is, the agent node of a `text-input` or `textarea` has `:caret N` after its value, and `:selection (ANCHOR CARET)` when something is selected (`(caret 3)`, `(selection 0-3)` in `ui-tree-text`; also in `ui-node-state` of `:display`). Indices are characters of the Lisp string in `:value`: not UTF-16 units, not bytes. Where the caret is in another view the run is not told. A caret that moves makes no commit, so read it again; `ui-watch` does not report it.
  - `(ui-act path :select-text :value (list anchor caret))` sets both and sends no event; equal numbers place the caret. An index past the end is `ui-not-actionable` with the reason `:outside-text`. A read-only field takes it, as it does from a person.
  - `(ui-act path :insert-text :value string)` puts STRING in place of the selection, at the caret when there is none, and the caret behind it: one step for undo and one `:change` with the whole text. It goes into the text the field shows at that moment, so a letter typed since the agent's read stays; a `:change` made of the text that was read would lose it. It needs a field that a person can edit: a `:change` handler or a value the view owns, and not `:read-only`. The access policy is asked for `"change"`, so a rule about changes holds for it.
  - With `:commit` or `:saw` both are judged as a `:change` is, so a selection for a text that has changed since is `ui-stale-change`.
  - **A secret field** has no `:caret`, no `:selection` and no `:select-text`: a place, or the refusal of one, would tell how much was typed. It does take `:insert-text`. That gives an agent no more than the `:change` it had already, and the answer, the log and conditions say nothing of the text (`:redacted`).
  - A backend that does not say has no `:caret`, and refuses both actions with `:no-handler`. To say it, a backend answers `:text-selection t` in `backend-capabilities`, implements `backend-text-selection`, and does the two actions in `backend-perform`. In a test: `(make-instance 'headless-backend :capabilities '(:text-selection t))`, where `(ui-fire run path :select-text 0 2)` and `(ui-fire run path :insert-text "x")` are the person.
- **Waiting and watching.** `(ui-wait-for spec &key run timeout)` blocks until `ui-find` matches or signals `ui-wait-timeout`; on the UI thread it drives the run and lets time pass with `backend-wait` (the headless clock is virtual). `(ui-watch function &key run)` calls FUNCTION with each commit plist, off the UI thread; `ui-unwatch` stops it.
- **Access.** `:agent-access` is `:none`, `:read` (the default) or `:act`, or a [policy-protocol](https://github.com/egao1980/policy-protocol) policy for rules per action (`"read"`, `"click"`, ...), key path (`"main/inc"`, see `ui-path-string`), run and role. `:forbid` and no decision refuse (`ui-not-actionable`, reason `:denied`, with the decision). `:ask` signals `ui-action-needs-approval` with the restarts `approve` and `deny`; unhandled, it is a refusal. Every action is logged through log-protocol with its caller (`*ui-agent*`); what a node marked `:a11y (:secret t)` holds is `:redacted` in every read, the log, the act log and conditions, and so in a debugger's snapshot (next item). The program gets the value in its messages, and a view-owned one with `(ui-restoration run view :secrets t)` on the UI thread. No view is sent it (below). A program tells an agent's message from a user's by `*ui-event-origin*`.
- **A form a person is filling in** (0.28.0, [#129](https://github.com/egao1980/ui-protocol/issues/129)). An agent does not close or send a node while a person has text in it that was not sent: `:close`, `:submit`, a click on a submit button, or on a button with the handler of the window's `:on-close`. `ui-act` asks first, `ui-action-needs-approval` with `ui-error-reason` `:filling-in` and `ui-error-text` (`filling-in: a person is filling in main/note`); with no yes it is `ui-not-actionable` with that reason, and an agent that is a view is refused. It is not told which field, nor anything of the text. A person, the program and its commands close any form. Text in a view that is away counts for ten minutes: `(ui-event-rules :filling-away SECONDS)`. The rule is one of `(ui-event-rules)`; a program names its other ways to close a form with rules that conclude `(:closes ID H)`, and lets an event through with `(:excused ID)`.
- **What the display knew first** (0.28.0, [#118](https://github.com/egao1980/ui-protocol/issues/118)). For backends: in `backend-perform`, `(ui-dispatch-display run handle :change shown)` reports text a person typed before the agent's action arrived, as the person's. Then `ui-dispatch` reports the agent's part.
- **Screenshots.** `(ui-capture key-path &key run)` returns what `backend-capture` gives, and that is what `:capture` names in the backend's capabilities: `t` or `:image`, an image-protocol image; `:text` (a terminal, for one), a list of strings, one per row; NIL, no capture: `ui-not-actionable` with the reason `:unsupported`.
- **What a secret node tells an agent (0.13.0, changed names).** The mark `:a11y (:secret t)` covers the node and everything below it, on any class. Such a node has the `:name` `:redacted` (`<redacted>` in `ui-tree-text`) unless it has a public one: its `:a11y :label`, or the caption of a field that is marked itself. Every other prop is `:redacted` too, unless it is on a short list of props that say how a node is built and used (`:enabled`, `:open`, `:level`, `:total`, ...) and its value has no text in it. So a text that nobody thought of, or a prop of a node class of another system, is hidden, not shown. `ui-find` and `ui-wait-for` match no hidden name, a `:merge` name says `<redacted>` in its place, `:saw` on a hidden value the program owns is always stale, and a string a view reports with `ui-set-node-fact` is kept as `:redacted` (a number is kept: do not report a text's length). When a node becomes secret, by its mark or by moving below one, the act log, explained refusals, node facts and the commits kept for a returning view forget what they held of it; a log line already written, and a tree an agent already read, stay as they are. A value typed into a view-owned secret field stays `:redacted` at its key path until another value is typed there, also when another node has the path by then. The report of a `ui-update-error` on a secret message, and of a `ui-view-error` while a secret node is mounted, names the cause by its type; `ui-error-cause`, `ui-error-model` and `ui-error-node` are the program's own objects as they are, for code in the image, so a tool that serves agents prints the condition and never those. A picture (`ui-capture`) is the display's, and the backend masks it. Told on purpose: that the node exists, its role, class, key path, row index, children and actions, those listed props, and whether a hidden prop holds anything. `:checked` is not told since 0.14.0, on or off: it is `:redacted` either way, and `:saw` on it is always stale. An alert that is marked itself tells its button labels since 0.15.0 (next item). No length or count of a hidden value is told, and which rows of a secret list are selected is not either. Two limits: keys are public, so never make one from a secret; and an agent that may act can try a value and see what the program does. The rule is in `src/secrets.lisp`.
- **The buttons of a secret alert (0.15.0).** An agent reads the button labels of an `alert` that is **marked itself**, so that it can choose one instead of trying: `:options` in `ui-tree`, `:buttons` as `((label . t) ...)` in `ui-node-props`, and the payload of a `:dismiss` in the act log, the log and conditions. Malformed `:buttons` are a `ui-tree-error` with the reason `:buttons` when the alert is mounted, which does not hold them (0.24.0). Its title, its message and what a button sends stay `:redacted`, and a payload that is no label is `(:redacted)`. **A label of a secret alert is public**: nothing checks what is in it, so do not put the secret, the title or the message in a label. An alert below a secret container hides its labels as well; that limit follows the rule for fields and is a reading of the decision in [#80](https://github.com/egao1980/ui-protocol/issues/80), not part of it. The labels follow the mark: when the alert comes to stand below a marked node, the act log, the kept commits and the views forget them. Since the same version the act log also hides the payload of an act that itself moved its node below a mark.
- **Secrets and views (0.12.0; the whole rule since 0.14.0, breaking).** An attached view may be on another machine, and the run cannot tell. So no attached view is sent the text of a secret node, marked `:a11y (:secret t)` or anywhere below one that is: not in a `:create` or `:set`, a frame, `ui-resync … :view`, a restoration record or a hand-off, and not the view it was typed in either.
  - Hidden means NIL in a `:create` and no `:set`. Hidden are the value and every other text (cells, pairs, headings, titles, options, tooltips), what is selected, active or `:checked`, and the message of a handler or a button (it is `t`; since 0.15.0 there is no op when only that message changed).
  - Still sent: how the node is laid out and used, its `:a11y :label`, and for a field **marked itself** its caption, `:options`, `:placeholder`, `:description`, `:error`, `:min`, `:max` and `:step`, and for an alert marked itself its buttons as `((label . t) ...)`. Do not put the secret in those. A field below a secret container keeps none of them: mark the field, not the form around it, when people fill it in from a remote view.
  - A node that becomes secret, by its mark, by one above it or by moving, is cleared in the views that had it. When the mark goes, the commit that removes it tells the views the text again, and since 0.16.2 also what is in a field then, whatever they show. So a program that wants the value kept from views clears it before it removes the mark.
  - A node below a mark carries `:secret t` in the `:a11y` a view gets, so a view of a subtree masks what is typed.
  - A program clears a field with NIL or `""`, and that is sent. A `:checked` that the program changes is not.
  - Of a secret node a restoration record tells a view only that it has the focus, is open or is expanded (0.16.0). A caret, a selection or a scroll offset would tell how much was typed; it is not handed back to the view it came from either.
  - `(ui-restoration run view :secrets t)` gives the program all a view noted. The backend's own display gets every value, for its mask. A view that attaches or returns shows an empty field, which changes nothing in the program.
- **Secrets, for a backend (0.14.0).** `(ui-node-secrecy run handle)` answers `:own`, `:inside` (a node above it is marked) or NIL, on the UI thread, inside an op too. Ask it, not the node's `:a11y`. A mark that comes or goes on a container, and a move, concern every node below, and no op names those: ask again at `backend-commit`. `(ui-told-prop run handle prop value)` is the value, or `:redacted`, as agents are told it (`((label . t) ...)` for the `:buttons` of an alert marked itself); use it for `backend-capture`.
- **The name of a node, for a backend (0.20.0, [#100](https://github.com/egao1980/ui-protocol/issues/100)).** `(ui-node-name run handle &key (mark "<redacted>"))`, on the UI thread, is the name `ui-tree` has: a string, `:redacted` or NIL. A node with `:a11y (:merge t)` and no name of its own gets those of the nodes below it, joined, with `mark` in the place of a secret one. It also answers for a node below a merged one, which `ui-tree` leaves out. For a backend that hands a screen reader a tree of its own.
- **Props of one node (0.10.0).** `(ui-node-props key-path &key run)` returns the current props of a mounted node on any backend, as a fresh plist in the order of `node-props`. A handler is `t` or NIL (an alert's `:buttons` are `(label . t)`), a function held anywhere else is `:function`, and what a secret node holds is `:redacted`, every prop that may hold a text (0.13.0; `:value`, `:initial-value` and `:text` before). Access and refusals are those of `ui-node-state`.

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
- **Events.** `(ui-deliver run view events)` takes events `(:id N :commit C :handle H :event E :payload P)` and returns one result per event: `(:id N :status :applied)`, or `:refused` with `:reason` `:gone`, `:stale`, `:disabled`, `:hidden`, `:no-handler` or `:detached`. `:disabled` and `:hidden` (since 0.10.1) hold for the node and for every node above it; `ui-dispatch` drops such an event. Since 0.29.1 a `:pointer :leave` after a `:pointer :down` the node has heard is still delivered when the node is disabled or hidden by then ([#119](https://github.com/egao1980/ui-protocol/issues/119)); every other event stays dropped. Up to 0.10.0 only the node's own `:enabled` counted, so an event sent for a hidden node, or for one inside a disabled or hidden node, ran its handler ([#61](https://github.com/egao1980/ui-protocol/issues/61)). An id is applied at most once per view: a resend gets the result remembered. `*ui-event-view*` is the sender's id while `ui-update` handles the message.
- **Read-only fields** (0.18.0, [#92](https://github.com/egao1980/ui-protocol/issues/92)). The program changes a `:read-only` field whenever it likes, and the change reaches every view. A person does not: a `:change` or a combobox's `:search` from a view, or from the backend's own display, is refused with `:read-only`, and `ui-explain` gives the text and `:current`, the value to put back. An event made before the commit that set the mark is kept: the person could not know. A display that is behind the run (a page in another process) says which commit it showed by binding `*ui-display-commit*` around `ui-dispatch`. The rule is one of `(ui-event-rules)`, over the facts `(:read-only H)` and `(:edits ID H)`.
  - A view's `:submit` (0.19.0, [#96](https://github.com/egao1980/ui-protocol/issues/96)) is judged by the same rule. A form's field plist, or an input's string, that gives a read-only field a value the program did not put there is refused. `:current` has what to put back: the fields as a plist, the state of a checkbox and a switch, or the input's value.
  - The view may send the value the field has now, or the one it had at the event's `:commit`. A field it leaves out is no change, but a checkbox or a switch left out is off.
  - A view is not told a secret, so a secret read-only field gives `""`. Any other value is refused, a right one too, and `:current` says `:redacted`.
  - What a person typed and the view never reported (no `:on-change`) is known only when the `:submit` was made before the mark.
  - A restoration report does not change a value the view owns in such a field.
- **Tables and kv-lists in the outline (0.25.0, [#24](https://github.com/egao1980/ui-protocol/issues/24), [#46](https://github.com/egao1980/ui-protocol/issues/46)).** `(ui-tree-text tree :data t)` prints a table's sort, page and number of rows as flags of its line, then its columns and rows, and the pairs of a kv-list, one line each. A row starts with the `#index` or the `key` that `:select` and `:activate` take. At most 20 rows or pairs per node (an integer for `:data` is another limit), 16 columns and 60 characters of a cell; what is cut is said. A line break in a cell is printed as `\n`, so no cell can make a line of the outline. A secret table or kv-list has none of this. Without `:data` the text is as before.

  ```text
  table "People" [main tabs people] (sort "-age", page 1 of 2, 2 rows)
    columns "Name" | "Age"
    #0 "Ada" | "36"
    #1 "Bob" | "25"
  ```
- **What a form's submit carries (0.24.0, [#53](https://github.com/egao1980/ui-protocol/issues/53)).** One plist `(KEYWORD value …)` of the fields below the form, in tree order. The keyword is the field's name in upper case. A value goes through unconverted: a string, a number or whatever the view has, and `""` for an empty field. A checkbox or a switch is in it only while it is checked, with its `:value`. A submit button is no field, and neither is a combobox, though a view may send one. `(ui-form-fields form)` is this rule. It reads a node as the program wrote it, and any other representation of a tree with `:class`, `:prop` and `:children`, so a view end or a session recorder needs no copy of the rule.
  - A payload that is no such plist, or has a name that is no keyword or no field of the form, is refused: before, it was applied and the program found no value. A view gets the reason `:submit`, with the text from `ui-explain`; from the backend's own display the program gets a `ui-backend-warning`. Neither holds anything of the payload, and no name in it is interned.
  - Two payloads are taken all the same: one with a field that has left the form since the commit the view showed, and any keywords for a form in which ui-protocol knows no field, since nodes of another system may be its fields.
  - Since the same version an agent's submit has what a view typed into a view-owned field, and leaves out a switch that is off. Before, it sent `""` and `"on"`.
- **Rules are data.** What refuses an event is a set of [logic-protocol](https://github.com/egao1980/logic-protocol) rules that conclude `(:refused ID RANK REASON)`; the lowest rank wins. `(ui-event-rules)` returns the default set; `:event-rules` on the run replaces or extends it. What a view does with an event while it is away is `:offline-rules`, entries `(rule &key event class key-path)` with RULE `:queue`, `:drop` or `:block`; the strictest match wins, and `(ui-offline-rule run class key-path event)` answers from any thread.
- **Pending requests.** When the last view is given up on, a mounted `alert` with `:on-close` and a `file-chooser` with `:on-cancel` are answered with their handler and `:cancelled :detached`, after the `:detach` report.

## Facts, principals and stale changes

Several people and agents can work on one run. Slice UR (0.5.0) lets the run say who changed what, refuse a change made against a value that someone else changed meanwhile, and explain every refusal. Rules: the headers of `src/rules.lisp`, `src/views.lisp` and `src/agent.lisp`.

```lisp
(defvar *ui* (stack-ui-headless:make-headless-ui
              (stack-ui-gallery:gallery-program :form) :name "form" :agent-access :act))
(defvar *ada* (stack-ui-headless:make-headless-view *ui* :principal "Ada"))
(defvar *bo* (stack-ui-headless:make-headless-view *ui* :principal "Bo"))

(stack-ui-headless:headless-view-drop *bo*)                         ; Bo's link drops
(stack-ui-headless:headless-view-fire *bo* '("main" "profile" "name") :change "Bob")
;; => (:ID 1 :STATUS :QUEUED)
(stack-ui-headless:headless-view-fire *ada* '("main" "profile" "name") :change "Ada L.")
;; => (:ID 1 :STATUS :APPLIED)
(stack-ui-headless:ui-step *ui*)
(stack-ui:ui-facts *ui* :changed)
;; => ((:CHANGED 3 :VALUE 2 "Ada"))

(stack-ui-headless:headless-view-return *bo*)                       ; the outbox is sent as queued
;; => ((:ID 1 :STATUS :REFUSED :REASON :STALE))
(stack-ui:ui-explain *ui* (stack-ui-headless:headless-view-id *bo*) 1)
;; => (:ID 1 :STATUS :REFUSED :REASON :STALE :TEXT
;;     "stale: \"Ada\" changed :value of main/profile/name since commit 1, which the event was made against"
;;     :BECAUSE
;;     ((:AUTHOR 1 "Bo") (:CHANGED 3 :VALUE 2 "Ada") (:EVENT 1 2 3 :CHANGE 1)
;;      (:QUEUED 1) (:TARGET 1 :VALUE))
;;     :CURRENT "Ada L.")
;;    #<LOGIC-PROTOCOL:PROOF (:REFUSED 1 25 :STALE)>

(stack-ui:ui-query *ui* '(:changed ?h :value ?n "Ada"))
;; => (((?H . 3) (?N . 2)))
(stack-ui:ui-changes-since 1 :run *ui*)
;; => ((:COMMIT 2 :CHANGE :ECHO :PATH ("main" "profile" "name") :PROP :VALUE :BY
;;      ((:PERSON "Ada")) :VIEWS (1)))
;;    1
;;    T

(let ((stack-ui:*ui-agent* "scribe"))                               ; an agent that read commit 1
  (handler-case (stack-ui:ui-act '("main" "profile" "name") :change
                                 :value "Zed" :run *ui* :commit 1)
    (stack-ui:ui-stale-change (c)
      (list (stack-ui:ui-stale-change-text c) (stack-ui:ui-stale-change-current c)))))
;; => ("stale: \"Ada\" changed :value of main/profile/name since commit 1, which the event was made against"
;;     "Ada L.")

(stack-ui:ui-stop *ui*)
```

- **The fact base.** A run keeps one logic-protocol program for its life: the event rules and the standing facts `(:commit N)`, `(:kept N)`, `(:mounted H)`, `(:enabled H)`, `(:handler H EVENT)`, `(:handler-set H EVENT N)`, `(:principal NAME KIND)` and `(:changed H PROP N AUTHOR)`. It is updated from the ops of each commit, so the cost follows the change and not the tree. `(ui-facts run &optional relation)` and `(ui-query run pattern &key assume)` read it, on the UI thread.
- **Principals.** `(ui-attach-view run :principal "Ada")` says who a view acts for: a name, `(:person NAME)` or `(:agent NAME)`; the default is `(:person "view-ID")`. `ui-view-principal` reads it. An agent is `(:agent *ui-agent*)`, the backend's own display `(:person "user")`, the run itself `(:program "program")`. `*ui-event-principal*` is the principal of the message `ui-update` is handling. Each change of a prop is attributed: `(:changed H PROP N AUTHOR)`, and a value a display reported (an echo) is numbered as the commit being made.
- **Stale rules.** `:stale-rules` on the run, entries `(rule &key event class key-path)` with RULE `:last-wins`, `:if-unchanged` or `:rebase`; the strictest match wins. Without a match: `:if-unchanged` for an event that waited in an outbox (`:queued t`) and for an agent's, else `:last-wins`. `:if-unchanged` refuses, `:stale`, when another principal changed the value after the commit the event was made against, or, when the sender says which value it saw (`:saw VALUE`), when that is not the current one. `:rebase` asks the program: `ui-update` is called on a scratch model with `*ui-speculating*` true, and `(ui-refuse reason)` there refuses the event with that reason. `ui-refuse` in a real update drops the message. The stale rules are logic rules in `(ui-event-rules)`, after UD's six; a program's rule that concludes `(:excused ID)` lets an event through.
- **Explanations.** `(ui-explain run view id)` returns the result of an event with `:text`, `:because` (the facts the refusal rests on) and `:current` (the value now), and logic-protocol's proof as a second value. The text comes from the generic function `(ui-refusal-text reason because run)`; a program adds methods for the reasons of its own rules. No text contains a value.
- **Agents.** `(ui-changes-since commit &key run)` returns `(values changes current complete-p)`: what changed after the commit an agent read, by whom and through which views. `(ui-act ... :commit C :saw VALUE)` has the action judged by the same rules before it is performed; a stale one signals `ui-stale-change` (readers `ui-stale-change-text`, `-current`, `-commit`) with the restarts `use-current`, `rebase` and `force` (`force` needs the access policy to permit the action `"force"`).
- **Other changes in 0.5.0.** An id the run gave up on is not attached again (`ui-unknown-view`, restart `use-value`). A view's event that arrives while an agent's action is being performed is the view's (`*ui-event-origin*` `:user`). A run made on a logic backend without `:stratified-negation` or `:aggregates` is a `ui-error` that names the feature. A run made with `:commit-history 0` keeps no commit: every resync answers `:tree`, so a connected headless view gets a `:tree` frame for each commit.

## Layouts that change: run keys, restoration, collections, choose

Slice UL (0.6.0) is for a tree whose shape changes while the program runs: a node that moves to another parent keeps its handle, a view's own state survives a reload or moves to another view, a long list is shown through a window, and the run picks a layout by rules over facts a view reports. Everything is an addition to 0.5.0. Rules: the headers of `src/reconcile.lisp`, `src/nodes.lisp`, `src/views.lisp`, `src/choose.lisp` and `src/agent.lisp`.

```lisp
(defclass notes () ())
(defmethod stack-ui:ui-init ((p notes)) (values :left nil))
(defmethod stack-ui:ui-update ((p notes) side message)
  (values (if (member message '(:left :right)) message side) nil))
(defmethod stack-ui:ui-view ((p notes) side)
  (let ((editor (stack-ui:textarea "body" :key (stack-ui:run-key "editor"))))
    (stack-ui:window
     (list (stack-ui:stack (when (eq side :left) (list editor)) :key "left")
           (stack-ui:stack (when (eq side :right) (list editor)) :key "right")
           (stack-ui:choose
            (list (stack-ui:alternative (stack-ui:text "two columns")
                                        :when '(:wide ?view) :name :wide)
                  (stack-ui:alternative (stack-ui:text "one column") :name :narrow))
            :key "layout"))
     :key "w" :title "Notes")))

(defvar *ui*
  (stack-ui-headless:make-headless-ui
   (make-instance 'notes) :name "notes" :agent-access :act
   :view-rules '((stack-logic:rule (:wide ?v) :- (:view-fact ?v :width ?w) (>= ?w 600)))))

(stack-ui:ui-run-key-path "editor" :run *ui*)
;; => ("w" "left" (:RUN-KEY "editor"))
(stack-ui:ui-report-restoration *ui* :display '((("w" "left" (:run-key "editor")) :caret 3)))
;; => ((("w" "left" (:RUN-KEY "editor")) :CARET 3))

(stack-ui:ui-send :right *ui*)                      ; the editor moves to the other stack
(stack-ui-headless:ui-step *ui*)
(last (stack-ui-headless:ui-ops *ui*) 2)
;; => ((:REMOVE 2 3) (:INSERT 4 3 0))               ; no :destroy, no :create
(stack-ui:ui-restoration *ui* :display)             ; its entry went with it
;; => ((("w" "right" (:RUN-KEY "editor")) :CARET 3))
(stack-ui:ui-changes-since 1 :run *ui*)
;; => ((:COMMIT 2 :CHANGE :MOVED :PATH ("w" "right" (:RUN-KEY "editor")) :FROM
;;      ("w" "left" (:RUN-KEY "editor")) :BY ((:PROGRAM "program")) :VIEWS NIL))
;;    2
;;    T

(stack-ui:ui-set-view-fact *ui* :display :width 800) ; a fact, not a message: no ui-view call
;; => 800
(stack-ui:ui-choices :run *ui*)
;; => ((:PATH ("w" "layout") :VIEW :DISPLAY :CHOSEN :WIDE :ALTERNATIVES (:WIDE :NARROW)
;;      :DEPENDS ((:VIEW-FACT :WIDTH)) :BECAUSE ((:VIEW-FACT :DISPLAY :WIDTH 800))))
(princ (stack-ui:ui-tree-text (stack-ui:ui-tree :run *ui*)))
;; window "Notes" [w]
;;   group [w left]
;;   group [w right]
;;     textbox [w right @editor]
;;   text "two columns" [w layout]
(stack-ui:ui-stop *ui*)

(defvar *catalog*                                    ; 5000 items, a window of 20
  (stack-ui-headless:make-headless-ui (stack-ui-gallery:gallery-program :catalog)
                                      :name "catalog" :agent-access :act))
(princ (stack-ui:ui-tree-text (stack-ui:ui-tree :run "catalog" :depth 1)))
;; window "Catalog" [main]
;;   text "Picked: nothing" [main picked]
;;   list "Items" [main items] rows 0-19 of 5000 (20 children not shown)
(stack-ui:ui-row '("main" "items") 41 :run "catalog")
;; => NIL
;;    5000
(handler-case (stack-ui:ui-act '("main" "items" "item-41") :click :run "catalog")
  (stack-ui:ui-not-actionable (c)
    (list (stack-ui:ui-error-reason c) (stack-ui:ui-error-collection c))))
;; => (:OUTSIDE-WINDOW ("main" "items"))
(getf (stack-ui:ui-act '("main" "items") :range :value '(40 20) :run "catalog") :ops)
;; => 81
(stack-ui:ui-row '("main" "items") 41 :run "catalog")
;; => ("main" "items" "item-41")
;;    5000
(stack-ui:ui-act '("main" "items" "item-41") :click :run "catalog")
;; => (:OPS 1 :CHANGED (("main" "picked")) :CLOSED NIL)
;;    3
(stack-ui:ui-stop *catalog*)
```

- **Run keys.** `:key (run-key NAME)` on any node: when the next tree holds a node of the same class with that key under another parent, the node is removed and inserted, never destroyed, so it keeps its handle, its echoed value, its facts, the events views made against it and its restoration entries (an entry follows the innermost moved node at or above it). NAME is a string, a number or a symbol. A run key is unique in a tree (`ui-duplicate-key`, reason `:duplicate-run-key`, restart `use-plain-keys`). `(ui-run-key-path name &key run)` finds the node; a path prints the key as `@name`. A commit report lists the old path under `:closed` and the new one under `:changed`; `ui-changes-since` has a `:moved` entry with `:from`.
- **The reconciler is linear.** One commit costs time linear in the siblings of each parent it diffs; the op lists are those of 0.5.0. A stack of 10000 keyed rows with one changed prop commits in about 15 ms headless (0.5.0: 2300 ms). The headless backend and a headless view apply the ops of a commit in time linear in the ops for a first mount, a run of inserts and a run of removals in sibling order.
- **Restoration.** What a view holds apart from the model (a scroll offset, a caret, an open panel) is its restoration record: an alist `(key-path . state)`, STATE a plist of readable data. `(ui-report-restoration run view entries &key replace)`, `(ui-restoration run view &key secrets)`, `ui-forget-restoration`; VIEW is a view id or `:display`. The run keeps one record per view, never reads it, and makes no commit for it. `(ui-hand-off run from to)`, or the command `(hand-off from to)`, lays FROM's entries over TO's record. The backend is handed a view's record through `backend-view-restoration` (default method: nothing) when the view attaches, reloads, comes back or receives a hand-off, and the display's once after the first mount. `:restoration` on the run takes the records an earlier run saved.
- **Collections.** `(collection rows &key total offset indices on-range …)` is a `stack` that shows a window on a list: the tree, the ops and the fact base hold the rows the program materialised, not the list. Rows have explicit keys (item identities), so a row that stays in the window keeps its handle. A view asks for rows with the event `:range offset count`, which sends the `:on-range` handler with the two numbers; the program decides what to show. For an agent: `:total`, `:offset` or `:indices` and each row's `:index` in `ui-tree`, `(ui-row collection-path index)`, the action `:range` with `:value (offset count)`, and the refusal `:outside-window` (with `ui-error-collection`) for a row that is not materialised. Facts: `(:total H N)`, `(:row COLLECTION-H ROW-H INDEX)`.
- **Choose.** `(choose (list (alternative node :when body :name name) …) :key key)` fills one place in a child list with the alternative the run's rules choose. `:when` is a logic-protocol body over the run's facts; `?view` stands for the view the choice is made for (`:display` in 0.6.0). Facts come from views (`(ui-set-view-fact run view name value)` gives `(:view-fact VIEW NAME VALUE)`), from the program (the command `(set-fact name value)` gives `(:fact NAME VALUE)`) and from the run (`(:view VIEW CLASS)`, `(:link VIEW LINK)`). `:view-rules` on the run derive relations such as `:wide`; `:choose-rules` (default `(ui-choose-rules)`: the lowest eligible index) say which eligible alternative wins. A fact that changes a choice makes a commit without calling `ui-update` or `ui-view`; one that changes no choice makes none. That commit leaves alone a value a view or the display reported and whose message still waits (0.17.2; before, the field showed the old text until the next batch): the program's next view answers it. Two exceptions: the new alternative gives the field another value than the old one did, or the field was secret and is not any more. That commit decides again only the chooses whose `:depends` covers the fact; the others keep their choice until a batch's commit, which decides them all. `a11y-violations`, which has no run, checks every alternative's node at the choose's key path. `(ui-choices &key run)` says what was chosen, what the choice depends on and the facts it stands on. A program that wants a view's fact in its model subscribes with `(view-fact name message)`.
- **Facts about nodes (0.10.0).** `(ui-set-node-fact run view key-path name value)` is `ui-set-view-fact` with a node as the subject, for a layout backend that knows how wide a node is: `(:node-fact VIEW PATH NAME VALUE)`, PATH as `ui-path-string` prints it, so an alternative says `:when '((:node-fact ?view "w/side" :width ?w) (>= ?w 600))`. `(ui-node-facts run &optional view key-path)` reads them. NIL retracts; the value a fact has already does nothing. A fact goes when its node leaves the key path (removed, built again, or moved to another parent, where it is reported again) and when the view is given up; the chooses that read it are then decided again. A backend may report from `backend-commit`, when the nodes of the commit are laid out: the chooses are then decided in the next batch, which is queued (0.16.1; before, they waited for another message). Which chooses want a fact it reads with `(ui-run-choices run)` (0.11.0): what `ui-choices` answers, on the UI thread, whatever `:agent-access` is.
- **Other changes in 0.6.0** (ui-protocol#32). `ui-act` writes one log record per call, by what became of the action: `"ui-act"` when it was performed, `"ui-act refused"` with `:reason` when the policy or the event rules refused it. `ui-unknown-view` says "gave up the view" for an id the run had and gave up on. `(gallery-names :all t)` adds `:catalog`; `(gallery-names)` keeps the seven names of 0.5.0.

## Several views per run

Slice UV (0.7.0) lets one run serve views that differ: a view class with a tree of its own, a view of one subtree, a view that is pushed its frames through a transport, a view that may only read. Everything is an addition to 0.6.0, with three changes at the end of a run (below). Rules: the headers of `src/run.lisp`, `src/frames.lisp`, `src/audience.lisp`, `src/transport.lisp`, `src/views.lisp` and section 5 of `src/rules.lisp`.

```lisp
(defclass memo () ())
(defmethod stack-ui:ui-init ((p memo)) (values "" nil))
(defmethod stack-ui:ui-update ((p memo) text message)
  (values (if (eq (first message) :typed) (second message) text) nil))
(defmethod stack-ui:ui-view ((p memo) text)
  (stack-ui:window
   (list (stack-ui:text-input "note" :key "note" :value text :on-change '(:typed))
         (stack-ui:text (format nil "~D characters" (length text)) :key "count"))
   :key "w" :title "Memo"))
(defmethod stack-ui:ui-view-classes ((p memo)) '(:compact))
(defmethod stack-ui:ui-view-as ((p memo) text (class (eql :compact)))
  (stack-ui:window (list (stack-ui:text text :key "note")) :key "w" :title "Memo"))

(defvar *memo* (stack-ui-headless:make-headless-ui (make-instance 'memo) :name "memo"))
(defvar *pipe* (stack-ui:make-local-transport))
(defvar *phone* (stack-ui:ui-attach-view *memo* :class :compact :transport *pipe*))
(defvar *count* (stack-ui:ui-attach-view *memo* :root '("w" "count")))

(stack-ui:ui-run-mirrors *memo*)
;; => (:FULL :COMPACT)
(stack-ui:local-transport-take *pipe*)
;; => (:LINK 1 :CONNECTED)
(stack-ui:local-transport-take *pipe*)              ; the tree of the :compact mirror
;; => (:FRAME 1 :TREE
;;     ((:CREATE 4 UI-PROTOCOL:WINDOW ((:TITLE . "Memo") …))
;;      (:CREATE 5 UI-PROTOCOL:TEXT ((:STRING . "") (:ENABLED . T) (:VISIBLE . T) (:A11Y)))
;;      (:INSERT 4 5 0) (:INSERT 0 4 0))
;;     1)
(stack-ui:ui-resync *memo* nil :view *count*)       ; one node, as the view's one root
;; => :TREE
;;    ((:CREATE 3 UI-PROTOCOL:TEXT
;;      ((:STRING . "0 characters") (:ENABLED . T) (:VISIBLE . T) (:A11Y)))
;;     (:INSERT 0 3 0))
;;    1

(stack-ui-headless:ui-fire *memo* '("w" "note") :change "hi")
(stack-ui-headless:ui-step *memo*)
(stack-ui:local-transport-take *pipe*)              ; one commit, one frame per view
;; => (:FRAME 1 :OPS ((:SET 5 :STRING "hi")) 2)
(stack-ui:ui-resync *memo* 1 :view *count*)
;; => :OPS
;;    ((:SET 3 :STRING "2 characters"))
;;    2
(stack-ui:ui-request-view *memo* '("w" "count"))
;; => :DISPLAY
(stack-ui:ui-request-view *memo* '("w" "count") :cause *count*)
;; => 2

(stack-ui:ui-stop *memo*)
(stack-ui:local-transport-take *pipe*)
;; => (:FRAME 1 :END ((:REMOVE 0 4) (:DESTROY 4)) 2)
(stack-ui:local-transport-take *pipe*)
;; => (:LINK 1 :DETACHED)
(stack-ui:ui-views *memo*)
;; => NIL
```

- **Mirrors and view classes.** `(ui-view-classes program)` lists the classes the program has a tree of its own for; `(ui-view-as program model class)` returns it (default: `ui-view`). `:view-class` on the run (default `:full`) is the class of the run's own mirror: what the display, the agent functions and a view of an unlisted class are shown. A view of a listed class is shown the mirror of its class, made with the first such view and dropped with the last; neither is a commit. `(ui-run-mirrors run)`. Handles are one sequence per run and commits one number: a batch is a commit when any mirror has ops. The fact base holds every mirror; a node of another mirror has `(:mirror H CLASS)`.
- **Frames.** `(ui-resync run commit &key view)` answers what that view is owed: the ops of its mirror, inside its root, without the values it reported. Every connected view is owed one frame per commit, `(:ops OPS N)`, also with no op.
- **Subtree views.** `(ui-attach-view run … :root key-path)`: the node mounted at the path is the view's one root (inserted under 0 at 0); nothing mounted there is an empty tree, and the view waits. `(ui-view-root run view)`. A view's event on a node that is mounted but not in its own tree is refused `:gone` (`(:outside ID)`). A pending request is cancelled when a detach leaves no view that shows its node.
- **Reported values.** Who else is owed a value a view, the display or an agent reported is decided by the run's audience rules (`:audience-rules`, default `(ui-audience-rules)`: nobody, as in 0.5.0). `(ui-audience-rules :echo :per-view)` owes it to every other audience that shows the node, as the op `(:set H PROP VALUE)` in the commit being made, in that audience's frames only. A program writes its own `(:echo-to ?v)` rules over `(:echo SOURCE H PROP)`, `(:shows V)` and the facts of the base.
- **Which view is asked.** `(ui-request-view run key-path &key view cause)` → a view id, `:display` or NIL, by the `:ask` rules of the audience rules: the view that caused the message when it shows the node, else the display, then the views in attach order.
- **The end of a run.** A run that ends (`:quit`, `ui-stop`, its only window closed) owes each connected view one last frame, `(:end OPS N)`, then gives every view up: links read `:detached`, `ui-views` is empty, no `:detach` message and no cancel form follows. From then on `ui-resync` answers `(values :end nil N)` and `ui-deliver` refuses with `:detached`. `abort-run` does the same without the `:end` frame. These three are the changes to 0.6.0 behaviour.
- **A run that is left without an end** (0.19.1, [#20](https://github.com/egao1980/ui-protocol/issues/20)). When `run-ui` is left by an error or a throw, or its loop returns while the run is live, the run becomes `:aborted`: out of `(ui-runs)`, its views given up, and a waiting `(ui-call … :wait t)` signals `ui-error`. The caller of `run-ui` gets the first error.
- **A run whose thread has ended (0.21.0, [#17](https://github.com/egao1980/ui-protocol/issues/17)).** A headless run made in one evaluation of a REPL that uses a new worker for each belongs to a thread that is gone. No call waits for it any more. `ui-call`, `ui-act`, `ui-tree` and the other reads signal `ui-dead-thread` (a `ui-error`) with the restart `adopt-run`: the calling thread becomes the UI thread and the call goes on. `(ui-adopt-run run)` does it without the error. The restart is offered when the backend answers `backend-adoptable-p` with true, which the headless one does; a toolkit stays with its thread, so the default is NIL. `ui-runs` and `ui-run-state` say `:thread-ended`, and `ui-stop` ends such a run on the calling thread. `(stack-ui-headless:start-headless-ui program …)` avoids the case: the run has a thread and a real clock of its own, and any thread may use it.
- **A backend in trouble that goes on (0.20.0, [#103](https://github.com/egao1980/ui-protocol/issues/103)).** A backend calls `(ui-backend-warn run operation &key cause message)` from any thread. The program is told on the UI thread, in the next batch, with `warn` of a `ui-backend-warning` (a `warning`, not a `ui-error`). `ui-error-backend`, `-operation`, `-message` and `-cause` read it. The report names the type of the cause, never its text, and `message` is a fixed text with nothing of the tree in it. In a handler around `run-ui`: `muffle-warning`, `abort-run`, or an ordinary `ui-send` that shows a notice.
- **Transports.** A view attached with `:transport` (a `ui-transport`) is pushed its frames: `(transport-link transport run view link)` after each transition, `(transport-frame transport run view kind ops commit)` with `:tree` at the attach, `:ops` after each commit (after `backend-commit`, in attach order), the resync when the view is back (`(ui-view-back run view :commit n)`), and `:end`. Both run on the UI thread and must not block. An error in a method is `ui-transport-error` with the restarts `continue` and `detach-view`; the commit stands. `(make-local-transport)` and `(local-transport-take transport &key timeout)` are the in-process transport: a thread-safe queue of `(:link VIEW LINK)` and `(:frame VIEW KIND OPS COMMIT)`. The other way a transport calls `ui-deliver` through `ui-call`. `(ui-view-offline-rules run view)` gives the offline rules of a view's tree as `((HANDLE EVENT RULE) …)`.
- **Access per view.** `:view-access` on the run: `:none`, `:read`, `:act` (the default) or a policy-protocol policy. Attaching is the action `"read"` on the root, with the context `(run NAME)`, `(view-class CLASS)`, `(principal NAME)`, `(kind KIND)`; anything but a permit is `ui-view-denied` (restart `use-value`: another root). Each event of a view is the action of its name on its node's path, with `(role ROLE)`; anything but a permit refuses it with `:denied` (`(:denied ID)`, rank 15).
- **Headless.** `make-headless-ui` takes the three options; `make-headless-view` takes `:root` (`headless-view-root`). A headless view asks for its own frames, takes the `:end` frame, and `headless-view-fire` takes a key path of the view's own tree.

## The wider vocabulary

Slice UN (0.8.0) adds twenty nodes and what a desktop program needs around them. Everything is an addition to 0.7.0: a tree that uses none of it has the props, ops, facts and tree text it had. Rules: the headers of `src/vocabulary.lisp` and `src/nodes.lisp` (the extension tail), section "Slice UN" of `src/conditions.lisp`, and the UN parts of `src/rules.lisp`, `src/agent.lisp` and `src/a11y.lisp`.

```lisp
(defclass picker () ())
(defmethod stack-ui:ui-init ((p picker)) (values (list :folder nil) nil))
(defmethod stack-ui:ui-update ((p picker) model message)
  (values (if (eq (first message) :folder) (list :folder (second message)) model) nil))
(defmethod stack-ui:ui-view ((p picker) model)
  (stack-ui:window
   (list (stack-ui:heading "Mail" :level 1 :key "title")
         (stack-ui:listbox (list (stack-ui:option "Inbox" :key "inbox")
                                 (stack-ui:option "Sent" :key "sent"))
                           :label "Folders" :selected (getf model :folder)
                           :on-select '(:folder) :key "folders")
         (stack-ui:slider "zoom" :label "Zoom" :min 50 :max 200 :step 10
                                 :initial-value 100 :key "zoom")
         (stack-ui:text-input "owner" :label "Owner" :value "Ada" :read-only t :key "owner"))
   :key "w" :title "Mail"))

(defvar *picker*
  (stack-ui-headless:make-headless-ui (make-instance 'picker) :name "picker" :agent-access :act))

(princ (stack-ui:ui-tree-text (stack-ui:ui-tree :run "picker")))
;; window "Mail" [w]
;;   heading "Mail" [w title]
;;   listbox "Folders" [w folders] rows 0-1
;;     option "Inbox" [w folders inbox] #0
;;     option "Sent" [w folders sent] #1
;;   slider "Zoom" [w zoom] = 100 (view-owned)
;;   textbox "Owner" [w owner] = "Ada" (read-only)

(stack-ui:ui-act '("w" "folders") :select :value '("sent") :run "picker")
;; => (:OPS 0 :CHANGED NIL :CLOSED NIL)      ; the model has it; the value was reported, no op is owed
;;    1
(handler-case (stack-ui:ui-act '("w" "folders") :select :value '("inbox" "sent") :run "picker")
  (stack-ui:ui-not-actionable (c) (list :refused (stack-ui:ui-error-reason c))))
;; => (:REFUSED :SELECTION)                  ; the mode is :single
(stack-ui:ui-act '("w" "zoom") :change :value 150 :run "picker")   ; no handler: the view owns it
;; => (:OPS 0 :CHANGED NIL :CLOSED NIL)
;;    1
(stack-ui:ui-node-state '("w" "zoom") :run "picker")
;; => (:VALUE 150)
(stack-ui:node-owned-props (stack-ui:slider "zoom" :initial-value 100))
;; => (:VALUE)

(princ (stack-ui:ui-tree-text (stack-ui:ui-tree :run "picker")))
;; window "Mail" [w]
;;   heading "Mail" [w title]
;;   listbox "Folders" [w folders] rows 0-1
;;     option "Inbox" [w folders inbox] #0
;;     option "Sent" [w folders sent] #1 (selected)
;;   slider "Zoom" [w zoom] = 150 (view-owned)
;;   textbox "Owner" [w owner] = "Ada" (read-only)

(stack-ui:ui-stop *picker*)
```

- **Nodes.** Canvas components of canvas-protocol 0.9.0 with a key and handlers: `heading`, `separator`, `progress`, `image`, `icon`, `link`, `item-list`, `toolbar`, `status-bar`, `scroll`, `split`, `slider`, `switch`, `radio-group`. ui-protocol's own: `popover` (a container placed wherever a container's child may be, not modal, shown while it is in the tree; `:anchor` is the key of a sibling, or NIL for its parent; `:dismiss` `:any` / `:request` / `:none`), and the collections with rows `listbox` and `combobox` (rows are `option`) and `tree` (rows are `tree-item`, each a collection of its child items; `:total nil` with `:on-range` is a lazy item). They window like `collection` (`:total`, `:offset`, `:indices`, `:on-range`).
- **The extension tail.** What 0.8.0 adds to a node of 0.7.0 is in `node-props` only when it is not its default, after `:enabled :visible :a11y`: `:read-only` and `:description` on inputs, `:dismiss` on a dialog, `:kind` on a menu item (`:normal`, `:check`, `:radio`), `:selection-mode :selected :on-select` on a table, `:on-open` on a menu, `:initial-P`, and on every node `:tooltip`, `:context-menu` (the key of a `menu` child of the window), `:busy`, `:drag` (a payload) and `:on-drop`. An input's `:error` may be a string. A checkbox takes `:checked :mixed`.
- **One selection model.** `listbox`, `tree` and `table` take `:selection-mode` (`:none`, `:single`, `:multiple`), `:selected` (a list of selection keys: the rows' keys in a listbox, the items' key paths in a tree, row indices in a table, or its row keys) and `:on-select`. A `:select` event is judged by `(ui-selection-rules)`, part of `(ui-event-rules)`, over the facts `(:selection-mode H MODE)` and what the event names: refused with `:selection` when the mode does not take it, for a view, the display and an agent alike.
- **Row keys (0.21.0, [#101](https://github.com/egao1980/ui-protocol/issues/101)).** `(table rows columns :row-key f)` names each record by `(funcall f row)`: readable data, unique in the table, else `ui-tree-error` with `:row-key`. Then `:selected`, the messages of `:on-select` and `:on-activate`, `ui-tree`, `ui-act` and the fact `(:selects-key ID KEY)` have keys, and a selection stays with its record through a sort, an insert or a removal. Backends and views keep indices; a table with keys also has the prop `:row-keys`, the keys of the `:rows` shown, for a backend that keeps one accessible node per record. A click made before a sort arrived means the record that was clicked; when that record is gone the event is refused as `:stale`. For an agent a key with no row is `ui-not-actionable`, `:missing-row`. A selection by a view against an older commit can still be refused as `:stale` when the sort moved the selected rows. `:initial-selected` cannot be used with `:row-key`. The keys of a secret table are not told to agents or views, and neither can name one of its rows. Without `:row-key` nothing changes.
- **Drawings (0.22.0, [#106](https://github.com/egao1980/ui-protocol/issues/106)).** `(drawing-view :draw-list list :width w :height h :pointer-rate 60 :on-pointer m :on-key m)` shows a canvas-protocol draw list, in units from the node's upper left corner, clipped to its rectangle. `:width` NIL is the width there is, `:height` NIL goes down to the lower end of the drawing. An equal list sends no op; for a large one give `:draw-version` (any value, compared with `equal`): while it stays the same the list is taken as unchanged and is not compared. The backend checks the list: a bad one is a `ui-backend-error` with the cause `canvas:invalid-draw-list`. `:on-pointer` gets KIND X Y BUTTON MODIFIERS (`:down`, `:up`, `:move`, `:leave`; units from the corner), `:on-key` gets KIND CHORD (`:press`, `:repeat`). The backend or view, not the run, holds moves to `:pointer-rate` a second, the newest wins, and never lets a press, release or leave overtake a move that is owed. A node with `:on-key` takes the focus. Agents get the role `:image` and the `:a11y` label, never the list in `ui-tree`, and only the action `:focus`; `ui-node-props` has the list. Of a secret drawing neither agents nor attached views get the list or a size, the places in its events are in no log, and the error of a bad list does not say what is in it. Over a wire an image in the list must be named by a string or a keyword. A backend that cannot draw refuses the node (`backend-supports-p`).
- **View-owned state.** A prop an event reports (`:value`, `:checked`, `:open`, `:active`, `:position`, `:selected`, `:expanded`; `(ui-reported-props class)` lists them per class) is the program's when it gives P, and the view's when it gives `:initial-P` instead: the value lives in the view's restoration record, no handler is needed, and it comes back with the record. `(node-owned-props node)` lists a node's; `(ui-node-state key-path &key run view)` reads the record; the tree text marks the node `(view-owned)`.
- **Context menus and popovers.** `:context-menu "key"` names a `menu` among the window's children; opening it is the menu's `:open` event with the node's key path (`:on-open`), for an agent the action `:menu` on the node.
- **Drag and drop.** `:drag payload` makes a node a source (`(:drag H)`), `:on-drop` a target; the event `:drop` carries the payload, a position (`:on`, `:before`, `:after`) and a child key. `(ui-act target :drop :value (list source-path position key))` does it for an agent; a source that is not draggable is `ui-not-actionable` with `:not-draggable`, and a node dropped on itself is refused with `:drop`.
- **Where a drop comes from (0.23.0, [#108](https://github.com/egao1980/ui-protocol/issues/108)).** A backend names what was dragged: `(let ((*ui-drop-source* handle)) (ui-dispatch run target :drop payload position key))`, or `:outside` for something from elsewhere. Then the rules judge the person's own drop like a view's or an agent's, with `(:drop ID SOURCE POSITION)`. A source that is no node, one the view was not sent or one gone since is refused in any program, before a rule sees the event: `:gone` for a view, NIL for the display, `:not-draggable` for an agent ([#110](https://github.com/egao1980/ui-protocol/issues/110)). The source is not known when none is named, or the node named does not drag that payload. A program with a rule about `(:drop …)` then refuses the drop with `:drop-source`, from its own display and from a view alike; a program without one takes it, as before. Files dropped on a window are not judged.
- **A text dropped on a window (0.23.0, [#107](https://github.com/egao1980/ui-protocol/issues/107)).** `(window … :on-drop-text :text-dropped)` sends `(:text-dropped "the text")`. Without the handler nothing happens; on an editable field the backend types the text there. It comes from another program: treat it as untrusted. It is as it was dropped, control characters included, and is in no log, condition or agent tree. A text of more than `+ui-dropped-text-limit+` (1,000,000) characters is refused whole: the program gets a `ui-backend-warning`, a view the refusal `:drop-text`.
- **Agent access and lint.** Roles, names, state (`:mixed`, `:expanded`, `:read-only`, `:error`, `:busy`, `:description`, `:owned`) and the actions `:search`, `:drop` and `:menu`; `a11y-violations` asks a slider, a switch, a radio group and a combobox for a name, an image for an `:alt`, and a `:context-menu` for its menu.
- **Gallery.** `(gallery-program :vocabulary)` and `(gallery-program :selection)` with their scripts and checks. They are reached by name; `(gallery-names)` and `(gallery-names :all t)` keep their lists.

### Node classes of a program's own

A program may subclass a node class, for example so that a view can tell a tile from any other stack. Make such a node with `make-instance`:

```lisp
(defclass tile (stack-ui:stack) ())
(make-instance 'tile :key "t" :on-drop '(:put) :children '())
```

Since 0.26.0 ([#113](https://github.com/egao1980/ui-protocol/issues/113)) `:on-drop`, `:drag`, `:tooltip`, `:context-menu`, `:busy`, `:read-only`, `:description`, `:dismiss`, a menu item's `:kind`, a menu's `:on-open` and a table's selection arrive as they do from the constructor, and a value that does not fit is a `ui-tree-error`. Before, they were lost without a word. Canvas's `:secret t` of a text input makes the node secret. What only a constructor takes (`:initial-value` and its like, `:row-key`, `:draw-list`, a window's `:on-drop-text`) `make-instance` refuses. Call the constructor and then `(change-class node 'tile)` for those.

## Charts

`chart` takes every option of canvas-protocol 0.19.0's `make-chart`, and since 0.27.0 ([#117](https://github.com/egao1980/ui-protocol/issues/117)) all of them reach a backend. The new ones are in the props only when they are not at their default, so other charts keep the props they had:

- `:orientation :horizontal`, `:value-labels t`, `:value-lines t`, and `:color-axis`, a plist like `:x-axis`. They are in the extension tail: an option that goes back to its default is told with the default (`:vertical`, NIL).
- `:mark` and `:markers` in a series' plist, `:format` in an axis' plist. A format may be a function: ui-wire refuses such a tree with a `wire-encode-error`. Use a format string for a chart that is seen over the wire.

A backend says which of `:horizontal-bars`, `:value-labels` and `:value-lines` it draws: `:charts (…)` in `backend-capabilities`, in the words of canvas's `chart-backend-capabilities`. A chart that needs another one is a `ui-unsupported-node` with the restarts `use-placeholder` and `skip-node`, and `ui-error-features` lists what is missing. Before, such a chart was drawn as standing bars without a word.

## Declared commands

`ui-protocol/commands` (0.27.0, [#15](https://github.com/egao1980/ui-protocol/issues/15)) shows commands declared with [command-protocol](https://github.com/egao1980/command-protocol) in a program: buttons and menu items that follow a command's rule, a palette, a form for the arguments that are missing, and the same commands for agents.

```lisp
(stack-policy:defpolicy can-edit () (forbid :when (mode "view") :feedback "The list is read-only")
                                    (permit :when (mode "edit")))
(stack-command:define-command-group notes () (:label "Notes"))
(stack-command:define-command add-note ((title string :min-length 1))
  (:documentation "Add a note") (:groups notes) (:shortcut "F2") (:enabled-when (policy can-edit)))
(stack-command:define-command purge-notes ()
  (:documentation "Delete every note") (:groups notes) (:effect :destructive))
(stack-command:define-command sign-in
    ((user string) (password string :annotations (:ui (:secret t))))
  (:documentation "Sign in") (:groups notes))

(defstruct (notes-model (:conc-name notes-)) (mode "edit") titles user commands)
(defmethod stack-command:context-facts ((m notes-model)) `((mode ,(notes-mode m))))
(defmethod stack-command:context-groups ((m notes-model)) '(notes))
(defmethod stack-ui-commands:model-command-state ((m notes-model)) (notes-commands m))
(defmethod stack-ui-commands:model-with-command-state ((m notes-model) state)
  (let ((new (copy-notes-model m))) (setf (notes-commands new) state) new))

(defclass notes (stack-ui-commands:command-program) ())
(defmethod stack-ui:ui-init ((p notes)) (make-notes-model))
(defmethod stack-ui:ui-view ((p notes) m)
  (stack-ui:window (list* (stack-ui-commands:command-button 'add-note)
                          (stack-ui-commands:command-button 'purge-notes)
                          (stack-ui-commands:command-surfaces m))
                   :key "main" :title "Notes"))
(defmethod stack-ui:ui-update ((p notes) m message)
  (let ((new (copy-notes-model m)))
    (ecase (first message)
      (add-note (push (getf (rest message) :title) (notes-titles new)))
      (purge-notes (setf (notes-titles new) '()))
      (sign-in (setf (notes-user new) (getf (rest message) :user))))
    new))
```

- **A command's message is its invocation**, `(add-note :title "Milk")`. It reaches `ui-update` only through one gate: a click, a shortcut, a line of the palette, a form and an agent all go through it. The gate asks the command's rule and, for an agent, the run's `:agent-access` policy, and the strictest answer counts. What is disabled or hidden for the person, an agent cannot run.
- **Ctrl+K opens the palette** (`:palette-chord`), or `(open-palette)` as the message of a menu item. The line is data: `parse-invocation` reads it, nothing in it is evaluated and no symbol is interned.
- **Missing arguments are asked for in a form**, a field per type. An agent that leaves one out is refused with the names of the arguments.
- **A destructive command, or a rule that says ask, shows an alert.** Only a person can answer it, for the very invocation it shows.
- **Each question is an alert of its own** (0.29.0, [#131](https://github.com/egao1980/ui-protocol/issues/131)). Its key is `"command-approval-"` and a number, another one for each question, and `(command-approval-key model)` returns the key of the one that is shown, or NIL. So the next question starts at its first button, "Do not run", in every view, and an answer that comes late is refused. Before, every question had the key `"command-approval"`: write `(list "main" (command-approval-key (ui-model run)))` where a script had `'("main" "command-approval")`.
- **A secret argument** is asked for in a secret field only. It is taken from no line and no agent, and is in no tree, log or error.
- **A rule is asked again only when a fact it reads changes**, or when the policy or the command was replaced. `(availability-questions program)` counts.

An agent has two functions:

```lisp
(stack-ui-commands:ui-commands :run run)      ; what it may run or ask for
(stack-ui-commands:ui-run-command "add-note \"Milk\"" :run run)          ; (:status :ran)
(stack-ui-commands:ui-run-command "purge-notes" :run run :wait 30)       ; the person is asked
(stack-ui-commands:ui-run-command "sign-in ann hunter2" :run run)        ; ui-command-refused, :secret-argument
```

A command that is refused signals `ui-command-refused` with a reason and a text and without a value. The rules are in "UC contract, the ui half" of the [brief](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md); a demo is `harness/ui-commands` of cl-stack-demos.

## Debugging a running UI

Slice UT (0.9.0) adds `ui-protocol/debugger`. An *inspection* observes one run, the target. It is not a view of it, and inspecting changes nothing in the target: no message, no commit, no op, no fact. A condition of the target's batch becomes a *stop*: the tool window shows the condition with the restarts that are active, and the restart somebody picks is invoked inside the signal. When nobody picks one the condition goes on, as without a debugger. Rules: the headers of `debugger/*.lisp`.

```lisp
(defclass fragile () ())
(defvar *broken* t)
(defmethod stack-ui:ui-init ((p fragile)) (values 0 nil))
(defmethod stack-ui:ui-update ((p fragile) model message)
  (declare (ignore message))
  (when *broken* (error "no such column"))
  (values (1+ model) nil))
(defmethod stack-ui:ui-view ((p fragile) model)
  (stack-ui:window (list (stack-ui:text (format nil "~D" model) :key "count")
                         (stack-ui:button "Add" :key "add" :on-click :add))
                   :key "w" :title "Fragile"))

(defvar *target*
  (stack-ui-headless:make-headless-ui (make-instance 'fragile) :name "fragile" :agent-access :act))

;; ON-STOP answers here because target and tool window share one thread:
;; fix the program, then click the first restart (RETRY-MESSAGE) in the tool window
(defvar *inspection*
  (stack-ui-debugger:ui-inspect
   *target* :on-stop (lambda (inspection stop)
                       (declare (ignore inspection stop))
                       (setf *broken* nil)
                       (stack-ui:ui-act '("debugger" "stop" "restarts" "r0") :click :run "tool"))))
(defvar *tool*
  (stack-ui-headless:make-headless-ui (stack-ui-debugger:make-debugger *inspection*)
                                      :name "tool" :agent-access :act))

(princ (stack-ui:ui-tree-text (stack-ui:ui-tree :run "tool")))
;; window "Debugger: fragile" [debugger]
;;   group [debugger bar]
;;     text "fragile: running, commit 1" [debugger bar status]
;;     button "Refresh" [debugger bar refresh]
;;   tablist [debugger panels] = "tree"
;;     group [debugger panels tree]
;;       list "Nodes" [debugger panels tree rows] rows 0-2 of 3
;;         button "window \"Fragile\" [w]" [debugger panels tree rows 1] #0
;;         button "text \"0\" [w count]" [debugger panels tree rows 2] #1
;;         button "button \"Add\" [w add]" [debugger panels tree rows 3] #2

(stack-ui-debugger:with-ui-debugger (*inspection*)
  (stack-ui-headless:ui-fire *target* '("w" "add") :click)
  (stack-ui-headless:ui-step *target*))

(mapcar (lambda (stop) (list (getf stop :id) (getf stop :condition) (getf stop :outcome)))
        (stack-ui-debugger:ui-inspection-stops *inspection*))
;; => ((1 UI-PROTOCOL:UI-UPDATE-ERROR (:INVOKED UI-PROTOCOL:RETRY-MESSAGE)))
(getf (stack-ui:ui-tree :run "fragile" :root '("w" "count")) :name)      ; => "1"
(getf (stack-ui-debugger:ui-inspection-snapshot *inspection* :since 1) :changes)
;; => ((:COMMIT 2 :CHANGE :SET :PATH ("w" "count") :PROP :STRING :BY ((:PERSON "user")) :VIEWS NIL))

(stack-ui:ui-stop *tool*)
(stack-ui:ui-stop *target*)
```

- **In a live image.** `(stack-ui-debugger:debug-ui target :backend backend)` opens a tool window on a run (or its name) with `run-ui` on a new thread and makes it the target's debugger; it returns the inspection and the window's run. Closing the window takes both off the target. A debugger function the target had before, a program's own or another window's, gets every condition the window gives no restart for, and is back when the window closes. The target's thread waits in a stop while a window on another thread is live. The window's thread is a new one, so a backend that needs thread 0 cannot be used here: make the program with `make-debugger` and run it yourself.
- **Attaching** is the action `"read"` on the target's `:agent-access`, asked once. An agent that picks a restart asks the same policy for `"restart"` on the restart's name, and one that declines a stop asks for `"restart"` on `"decline"` (since 0.9.1); `:read` refuses both, `:act` permits them. An agent's close of the tool window while a stop is pending gives the stop up, so it asks what a decline asks (since 0.9.2): refused, the window stays open and the stop card says why. With no stop pending a close is not asked about. An agent is `ui-act`'s caller or a view whose principal is `(:agent NAME)` (for a restart and a decline since 0.9.3). A person, at the window or at a view, is not asked.
- **The snapshot.** `(ui-inspection-snapshot inspection &key since)` is one plist of what the public read functions answer at one moment: the agent tree with handles, facts, changes, views, choices, event results, the act log, stops. No model and no raw props.
- **Answering a stop** without a window: `ui-inspection-pending`, `(ui-choose-restart inspection id index &key arguments agent)`, `(ui-decline-stop inspection id &key agent)`. A stop that is not pending signals `ui-stale-stop` with its outcome and the restart `use-value`.
- **Panels** (`:tree`, `:facts`, `:changes`, `:views`, `:choices`, `:log`, `:stops`) are methods of `(debugger-panel name snapshot state)`: add one with an `eql` method and name it in `make-debugger`'s `:panels`. Long lists are a window of `:rows` rows. `Query` in the facts panel takes a pattern (`(:handler ?h :click)`; a symbol with a package prefix is not read), and a click on a fact says which base facts it rests on.
- **New in `ui-protocol`.** `:debugger`, a function of `(condition run)`, on `run-ui`, `make-ui-run` and `make-headless-ui`, with `ui-run-debugger` and its `setf`; `(ui-why run fact)`; `(ui-view-results run view)`; `(ui-act-log &key run)`, bounded by `:act-history` (default 32); `(ui-check-access run action &key resource context)`, the access question for a tool of your own; `:depth` on `ui-tree-text`.
- **Gallery.** `(gallery-names :tools t)` lists `:debugger` and `:restarts`. `gallery-program` starts such a tool's target on its own thread; `(gallery-tool-target program)` is the run to stop afterwards. The other lists are unchanged.

Writing a backend: implement the `backend-*` generic functions (`src/backend.lisp`). Drive the run through the exported run-engine interface in `src/engine.lisp`: `make-ui-run`, `ui-run-start`, `ui-run-step`, `ui-run-wait`, `ui-run-enqueue-call`, `ui-run-live-p`, `ui-run-state`, `ui-run-ui-thread`, `check-ui-thread`, `ui-handle-key`, `backend-clock` and `backend-wake`. `ui-protocol/headless` uses nothing else. For agent access a backend may specialize `backend-perform` (native state follows an agent's action, then the next method dispatches), `backend-wait` (how time passes) and `backend-capture`.

Thread 0: a backend that needs the initial thread (an in-process macOS toolkit) makes `run-ui` signal `ui-not-main-thread` off thread 0. Its `run-on-main-thread` restart, or `(run-ui program :on-main-thread t)`, hands the run to [trivial-main-thread](https://codeberg.org/shinmera/trivial-main-thread)'s task loop on thread 0 and waits for the model.

Tests: `./check-feature.sh` (`cl-repo test --system ui-protocol`).

MIT licence.
