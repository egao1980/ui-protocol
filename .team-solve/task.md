---
system: ui-protocol
test-system: ui-protocol/tests
brief: ../lane-cl-stack-ui-un-5c1a/docs/capabilities/ui.md
---

# Slice UN: the wider vocabulary and node state (ui-protocol 0.8.0)

Queue item: https://github.com/egao1980/cl-stack/issues/1130. Lane `ui-un-5c1a`, branch `agent/ui-un-5c1a`, cut from 0.7.0.

The contract is the brief's sections "UN contract", "UN contract decisions" and "Tests (slice UN, headless)", plus the tests named below. The earlier contracts (U0, UA, UD, UR, UL, UV) stay in force: their tests are sealed and must keep passing. The component side is canvas-protocol 0.9.0 (`docs/capabilities/canvas.md`, "canvas-protocol 0.9.0"), which is published; the `.asd` floor is raised to it.

Everything is an addition. A tree that uses none of the new classes and none of the new arguments gives the props, ops, plists and facts of 0.7.0.

## The slice, in parts

1. **The extension tail.** Props UN adds to old classes and to every node are in `node-props` only when they are not the default, after `:enabled :visible :a11y`, in a fixed order. The reconciler reads an absent prop as its default (a prop that goes is a `:set` with the default). Checks with `ui-tree-error` reasons `:tooltip :context-menu :drag :handler :dismiss :kind :selection-mode :selected :initial`.
2. **Fourteen canvas-first nodes**: `heading separator progress image icon link item-list toolbar status-bar scroll split slider switch radio-group`: constructor, props, role, name, agent state, actions, events, headless mapping. Field states: `checkbox :checked :mixed`, `:error` as a string, `:read-only`, `:description`.
3. **Anchored**: `popover`, `:dismiss` on dialog and popover, `:context-menu` with a `menu` child of the window, the menu's `:on-open`, the agent action `:menu`, the lint kind `:context-menu`, menu items of kind `:radio` and `:check`.
4. **Collections with rows**: `option`, `listbox`, `tree`, `tree-item`, `combobox`, all subclasses of ui `collection` (UL's rows, window, `ui-row`, `:range`, `:outside-window` unchanged).
5. **The selection model**: `:selection-mode`, `:selected`, `:on-select` (the list as one argument) on listbox, tree and table; facts `(:selection-mode H MODE)`, assumed `(:selects ID N)` and `(:selects-key ID KEY)`; `(ui-selection-rules)`, part of `(ui-event-rules)`, judged for views, agents and the display, rank 45, reason `:selection`.
6. **Node state**: `:initial-P` makes P view-owned; the value lives in the view's restoration record under the node's key path; `ui-node-state`, `node-owned-props`, fact `(:owned H PROP)`, agent `:owned` and flag `view-owned`, the action offered without a handler. `:busy` and its fact `(:busy H)`.
7. **Drag and drop**: `:drag`, `:on-drop`, the event `:drop payload position key`, a view event's `:source HANDLE`, fact `(:drag H)`, assumed `(:drop ID SOURCE-H POSITION)`, the default rule (a node on itself, rank 45, reason `:drop`), the agent action `:drop` and the reason `:not-draggable`.
8. **Agent access**: the roles, the action order `:click :change :toggle :select :sort :page :activate :range :search :drop :menu :submit :choose :cancel :dismiss :close :focus`, the text flags `mixed read-only busy selected expanded collapsed view-owned`.
9. **The headless backend**: supports every new class; the native value of each reported prop follows `ui-fire` and `backend-perform`, also for a view-owned prop.
10. **Gallery**: the programs `:vocabulary` and `:selection`, each with script, checks and agent script.

Also due from the solver, not tested here: the version (0.8.0), README and docs, the demo.

## The skeleton the solver starts from

- `ui-protocol.asd`: canvas-protocol floor `0.9.0`; `src/vocabulary.lisp` after `nodes`; the nine UN test files after `uv-review-test`.
- `src/package.lisp`: 23 new exports: `heading separator progress image icon link item-list toolbar status-bar scroll split slider switch radio-group popover option listbox tree tree-item combobox ui-selection-rules node-owned-props ui-node-state`.
- `src/nodes.lisp`: `ui-node` has the slots `tooltip context-menu busy drag on-drop initial`; `table` has `selection-mode selected on-select`; `menu` `on-open`; `menu-item` `kind`; `dialog` `dismiss`. The 31 constructors of 0.7.0 take the UN keys. Given at their defaults nothing changes; given otherwise the constructor calls the stub.
- The stub: `(%un-pending what)` signals the internal condition `un-pending` (a plain `error`, not one of the repo's condition classes). `%un-keys` calls it from the old constructors; `define-pending` (in `src/vocabulary.lisp`) defines each new function as a call to it. Replace every use; delete all three when done.
- `src/vocabulary.lisp`: the twenty new classes with their slots, the new constructors, `ui-selection-rules`, `node-owned-props` and `ui-node-state`, all with their full lambda lists and the stub as the body. The file's header gives the prop order of each class.
- `gallery/gallery.lisp`: `+un-names+` names `:vocabulary` and `:selection`; `%entry` signals for them. The programs, scripts and checks are not written.
- Not in the skeleton: methods (`node-props`, `node-role`, `node-name`, state), rules, facts, events, the headless mapping, the lint.

## The tests

All in `tests/`, package `ui-protocol/tests`, registered in `ui-protocol/tests`. Headless, no sleeps, no network, exports only. Helpers named `un-...` are in `vocabulary-test.lisp` and `selection-test.lisp`.

| File | Cases | Covers |
|------|-------|--------|
| `vocabulary-test.lisp` | 16 | each canvas-first class: props in order, constructor checks, role, name, state, actions, text, `ui-fire` and `ui-act` with the message, echo and native value; the lint; `checkbox :mixed`; `:error` as a string; `:read-only`, `:description`; headless support; props, ops, text and facts of a 0.7.0 tree, literal |
| `extension-prop-test.lisp` | 10 | absent at the default, the order per class, window's `:on-drop` and tray's `:tooltip` stay ordinary props, `:set` when a prop appears, changes and goes, the backend gets it, `:tooltip` as the name's last fallback, `:busy` with its fact, flag, kept actions and a program's refusal rule, the checks |
| `anchored-test.lisp` | 9 | popover props, placement, role, state; `:dismiss` and the `:close` action; a menu as a window child; `:menu` and `:on-open`; the lint; radio and check items |
| `selection-test.lisp` | 16 | listbox and option props and checks; agent tree and text; the facts; `(ui-selection-rules)`; the default rules for a view, an agent (with and without `:commit`) and the display; a program's rule on `(:selects-key …)`; echo; a key that is not mounted; `:if-unchanged`; `:activate`; table; tree; tabs untouched |
| `tree-node-test.lisp` | 10 | leaf, branch, lazy; props and checks; roles, `:level`, `:expanded`; text; golden ops of an expansion; `:toggle` then `:range`; `:expanded` reported; UL's row and total facts, `ui-row`, `:outside-window`; `:activate`; the row-key rule |
| `combobox-test.lisp` | 6 | props; checks and lint; agent tree, text, action order; `:change` with a key and with free text; `:search` and re-windowing; offline defaults |
| `node-state-test.lisp` | 15 | `:initial-P` on every class that has one; the `:initial` check; fact, agent tree, flag; `ui-node-state`; the record written by the display, an agent and a view; no echo, no target; other keys kept; a later `:set` of `:initial-P`; a re-parent by run key; `:restoration`; a hand-off; a node built again |
| `drag-drop-test.lisp` | 8 | the fact; the event's payload; the `:drop` action; a window gets none; `:not-draggable`; the default rule for an agent and a view; a program's rule; the offline default |
| `un-gallery-test.lisp` | 3 | `(gallery-names)`; `:vocabulary` and `:selection`: what they show, script and checks, the agent script |

## Counts

At the contract commit, in a fresh image (SBCL 2.6.11, canvas-protocol 0.9.0), `rove:run-suite :ui-protocol/tests`:

- 534 cases: 441 existing, 93 new.
- The 441 existing cases pass.
- 90 of the 93 new cases fail. The three that pass already are `un-headless-supports-the-vocabulary` (the headless backend supports every class it does not refuse; the classes exist), `un-old-trees-unchanged` and `un-tabs-untouched` (0.7.0 behaviour that must stay).

Done is: all 534 pass, with `check-feature.sh` as the verdict.

Proof that the tests can pass: a throwaway implementation, in the image only, passed 90 of the 93 new cases together with all 441 existing ones (531 of 531 loaded). The three cases of `un-gallery-test.lisp` were not run against it: no gallery program was prototyped. They were read, not proven.

## Readings

Where the brief leaves a reading open, the tests pin these.

1. **Tail order.** Per class: `:read-only :description`; `:dismiss`; `:kind`; `:selection-mode :selected :on-select` (table); `:on-open` (menu); `:initial-P`; then `:tooltip :context-menu :busy :drag :on-drop`. A table's `:on-select` and a menu's `:on-open` are extension props (the brief's table leaves them out; both classes are sealed).
2. **`:initial-P` given as NIL** is view-owned too: `(:initial-open)` is in the props.
3. **Prop orders of the new classes.** `slider`: name label value min max step required error on-change. `switch`: checkbox's (name label checked value error on-change). `radio-group`: name options legend value required error on-change. `link`: label href on-click. `split`: direction position on-change. `popover`: anchor on-close (`:dismiss` in the tail when not `:any`). `option`: label description. `combobox`: name label value placeholder required error on-change, collection's, text free on-search. `:read-only` and `:description` are extension props on every input, old and new.
4. **A prop that goes** is a `:set` with the default: NIL, `:request` (dialog), `:normal`, `:none`. Several come in tail order, after the node's ordinary `:set`s. No test mixes props that appear with props that go in one diff.
5. **Checks.** `:context-menu #'car` is reason `:context-menu`; `:drag #'car` is `:drag`; `:on-drop #'car` is `:handler`. Children of a `tree` or `tree-item` that are not tree-items, and rows of a `combobox` that are not options, are reason `:row` (the brief states it for listbox). Canvas's own checks (heading level, split panes and position, link target, slider range) are a `canvas:canvas-error` or a `ui-tree-error`; the tests take either.
6. **An image with no alt** is built (the lint reports it); its `:alt` prop is not pinned.
7. **Agent state.** A switch that is off has no `:checked` key, as an unchecked checkbox. A tree-item has `:expanded` (T or NIL) unless its `:total` is 0. `:owned` comes after the state keys and before `:actions`. `:selected t` on a row; `:level` on an item. The order of the other new keys is not pinned.
8. **Text.** A leaf tree-item has no rows note; listbox, tree, branch items and combobox have collection's. The order of new flags among themselves and against old ones is not pinned (the tests read flags as a set), except that `mixed` replaces `checked`.
9. **Events.** A menu's event is `:open` with the key path as its payload. `:drop`'s message is the handler with `payload position key` appended. `:activate` on a tree carries the item's key path, on a listbox the row's key. A handler keyword with no payload is the bare keyword, as in 0.7.0.
10. **`:menu`.** Offered when `:context-menu` names a mounted `menu` child of the node's window, with or without `:on-open`. Its return value is not pinned.
11. **A window with `:on-drop`** gets no agent `:drop` action; `ui-fire` on it stays 0.1.0's.
12. **`:close`** is not offered on a dialog or popover with `:dismiss :none`; `ui-act` then signals `:no-handler`.
13. **`ui-act` refusals.** `:selection`, `:drop` and `:not-draggable` come after the call's own checks (`:missing`, `:hidden`, `:disabled`, `:no-handler`), with or without `:commit`. A drop target with no `:on-drop` is `:no-handler`.
14. **A view's `:drop` with no `:source`** assumes no `(:drop …)` fact, so the default rule does not refuse it.
15. **Headless.** The snapshot shows a view-owned prop's initial value after the mount and the fired value after an event. Whether it shows a record's value handed at the mount is not pinned; `ui-node-state` and the agent tree are.
16. **`:focus`** on the new controls is not pinned: the tests compare actions with `:focus` removed.
17. **Rules are compared by what they do** (refusals, counts, head shape), never with `equal` on rule forms: the variables are internal symbols.
18. **Offline defaults.** `:search` is `:drop`; `:drop` and a combobox's `:change` are `:queue`.

Left open on purpose, for the owner:

- **A table at `:selection-mode :none`.** The brief gives the fact `(:selection-mode H MODE)` to "each mounted node that has the model" and also says a 0.7.0 tree gives the facts of 0.7.0. A table with the default mode is both. No test pins whether it has the fact; a table with another mode has it, a listbox at `:none` has it.
- **`ui-node-state` after a later `:set` of `:initial-P` with no record entry** ("the record's, else the initial" against "changes nothing a view already shows"). Only the headless native value is pinned (it stays).
- **Per-view echo.** No test assumes a reported value reaches another view. Echo is checked on the run's own mirror for the display's and an agent's events only.

## Conflict with a sealed test

`tests/collection-test.lisp`, lines 330-331 (`gallery-catalog`) expects `(stack-ui-gallery:gallery-names :all t)` to be exactly `(:counter :form :todo :browser :windows :clock :unlabelled :catalog)`. The brief ("Gallery", decision 20) says `(gallery-names :all t)` lists `:vocabulary` and `:selection` after `:catalog`. The sealed test was not changed and no UN test contradicts it: the skeleton does not list the two names, `un-gallery-test.lisp` reaches the programs by name and pins only `(gallery-names)`. The owner decides: unseal that line, or keep the two programs out of `:all`.

## Seams of 0.7.0, used as built

- A view's `:drop` with `:source` is a hand-written event plist given to `ui-deliver`: `uev` and `headless-view-fire` have no `:source`.
- Runs that need `:event-rules`, `:stale-rules` or `:restoration` are made with `make-headless-ui … :agent-access :act` (`un-with-run`): `agent-mount` takes none of them.
- Values a controlled prop reports are read before `ui-step` (the echo and the native value); after the batch a fixed view sets the control back.

## Read-only

- `tests/` (every file, old and new)
- `.team-solve/task.md`
- the brief: `../lane-cl-stack-ui-un-5c1a/docs/capabilities/ui.md` and `canvas.md` beside it

A test that looks wrong is reported, with file and line, not edited.
