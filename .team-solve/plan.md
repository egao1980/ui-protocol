# Plan: slice UV, several views per run (ui-protocol 0.7.0)

Run: `team-solve-20261224222200`. Lane `ui-uv-2f8e`, branch `agent/ui-uv-2f8e`, head `5e2f131`
(the UV contract: sealed failing suites `24dcec2`, task and lane rules `5e2f131`), working tree clean at planning.
Queue item: egao1980/cl-stack#1102.

Every step agent reads, in this order:

1. `.team-solve/lane-rules.md` (binding).
2. `.team-solve/task.md`.
3. The brief `D:\work\cl-workspace\lane-cl-stack-ui-uv-2f8e\docs\capabilities\ui.md`: "Several views" (line 1342),
   "UV contract" (1361), "UV contract decisions" (1470), "Tests (slice UV, headless)" (1527). Background, only as needed:
   "UD contract" (626), "UR contract" (871), "UL contract" (1033) and their decisions.
4. This plan.
5. `tests/` through lisp-code: `view-class-test.lisp` first (it holds the helpers of all seven suites), then
   `quit-frame-test.lisp` (more helpers), then the suite of the package at hand, then `tests/support.lisp`.

The brief wins over task.md, task.md over this plan. The tests are the spec. `.team-solve/archive-ul-0.6.0/` is the
previous slice's ledger: read-only, not a specification, not this run's.

Agents talk only through files in `.team-solve/`. Nobody spawns agents, commits, pushes, opens PRs, files issues or
publishes: the coordinator does.

## State found by the planner

The planner read source and tests through lisp-code and did not start an image or run the suite. The baseline numbers
are task.md's (433 tests, 40 failing, all in the seven UV suites, 393 passing): the solver confirms them first.

- `ui-protocol.asd`: `ui-protocol` 0.6.0, serial components `package conditions nodes commands backend reconcile run
  rules views engine threads a11y agent choose`. `ui-protocol/headless`, `ui-protocol/gallery`, `ui-protocol/tests`.
- `src/package.lisp` already exports the UV names (the last block: `ui-view-classes` … `local-transport-take`), and
  `headless/package.lisp` exports `headless-view-root`. None is defined yet.
- `src/reconcile.lisp`: `mirror` = `(next roots index overrides runs)`; `mnode` = `(handle key class props node children
  parent row)`. `%reconcile mirror tree filter resolve` → ops and the new mirror; handles come from `mirror-next`.
  `%mirror-lookup`, `%mirror-path`, `%mirror-node`, `%mirror-echo` are all per mirror.
- `src/run.lisp`: the run has ONE mirror (`%run-mirror`), one kept tree (`%run-tree`), `%run-commit`, a commit log of
  `(n . ops)` (`%note-commit`, called only when there are ops), `%run-echoes`, `%run-batch-views`.
  `%commit-tree` is the one commit path (a batch through `%render`; a revalidation of UL with `%previous`): reconcile,
  `%note-commit`, `%restoration-follow`, `%apply-ops`, `backend-commit`, the report. `%quit` removes and destroys the
  roots through the backend, `%base-quit`, empties the mirror keeping `next`, `backend-commit`, `%run-end`,
  `backend-quit`; it tells no view anything and gives none up. `ui-dispatch` records an echo with `%mirror-echo` on the
  run's mirror and `%base-echo` (numbered as the commit being made; it makes no commit).
- `src/views.lisp`: `%view` = `(id class principal …)` with link, timer, stamp. `ui-attach-view (run &key id class
  principal)`. `%link-changed` is the one place a transition is reported (`backend-view-link`, view facts, restoration,
  `view-event` messages, `%revalidate`). `%give-up`, `%away`, `%back`, `%away-expired`. `ui-resync (run commit)` answers
  from `%resync-kind`, `%ops-since`, `%mount-ops` of the run's mirror. `%judge-and-apply` builds `%event-facts`, calls
  `%judge` (rules.lisp) and then `ui-dispatch`; `%cancel-requests` sends the cancel forms `%cancel-set` names.
- `src/rules.lisp`: `+event-rules+` (data), `%make-base`, `%base-update` (the one write), `%base-commit` (facts from the
  ops of a commit), `%node-facts`, `%event-facts`, `%judge`, `%refusal`, `ui-refusal-text` (a generic function on the
  reason), `+run-rules+` and `%cancel-set` (the request rule), `ui-offline-rule`, `%view-options` (the run options,
  checked). `src/choose.lisp` and `src/agent.lisp` (`agent-access-policy`, the policy evaluation) are the two examples
  of "Lisp builds facts and takes the answer" to follow.
- `headless/headless.lisp`: a headless view ASKS: `backend-commit` calls `%view-take-frame` for each connected view
  whose commit is below the run's, which calls `(ui-resync run commit)`. `backend-view-link :after` keeps the link and
  drops a detached view. `make-headless-view (run &key id class principal)`. `headless-view-fire` resolves a key path in
  the view's own tree (`%view-handle`).
- `check-feature.sh` is `cl-repo test --system ui-protocol`: the coordinator's verdict.

## Decomposition

Ten work packages, in the solver's order. Each ends with its suite green, every earlier suite still green and the
393 cases of the baseline still green. Commit nothing: say in notes.md where each package ends, so a repair can find it.

| # | Package | task.md item | Suite that proves it | Main files |
|---|---------|--------------|----------------------|------------|
| W0 | Baseline: load, run the suite once, write the numbers (tests, failing, per UV suite) in notes.md before any edit | — | whole suite | none |
| W1 | Mirrors per view class: `ui-view-classes`, `ui-view-as`, `:view-class`, `ui-run-view-class`, `ui-run-mirrors`; one handle sequence; the mirror made with the first view of a listed class and dropped with the last; `ui-handle-key` for any mirror; facts of every mirror with `(:mirror H CLASS)` | 1 | `view-class-test` (the program's side, mirrors, facts) | `src/run.lisp`, `src/reconcile.lisp`, `src/rules.lisp`, `src/views.lisp`, `src/engine.lisp`, `src/nodes.lisp` or `src/commands.lisp` (where `ui-view` is declared), `headless/headless.lisp` |
| W2 | Frames per view: one commit number per run, a batch is a commit when any mirror has ops; `ui-resync … :view`; a frame per commit for every connected view, also empty; events of a class view (`:outside` for another mirror) | 2 | `view-class-test` (commits, frames, resync, events) | `src/run.lisp`, `src/views.lisp`, `src/rules.lisp`, `headless/headless.lisp` |
| W3 | Subtree views: `:root`, `ui-view-root`, the projection (mount ops of a subtree, ops inside and outside, a root that comes and goes), `(:outside ID)` → `:gone` with its text, the request rule "no view that shows it" | 3 | `subtree-view-test` | `src/views.lisp`, `src/rules.lisp`, `src/reconcile.lisp`, `headless/headless.lisp` |
| W4 | Reported values: `ui-audience-rules`, `:audience-rules`, `ui-run-audience-rules`; the echo op of the commit being made, with its audience, in frames and in a resync; the display as audience and source; the last report of a batch | 4 | `echo-test` | `src/rules.lisp` or a new file, `src/run.lisp`, `src/views.lisp` |
| W5 | The end of a run: the `:end` frame, every view given up, nothing after the quit; `ui-resync` and `ui-deliver` after the end; `ui-stop`; `abort-run` without the frame | 5 | `quit-frame-test` | `src/run.lisp`, `src/views.lisp`, `headless/headless.lisp` |
| W6 | Transports: `ui-transport`, `transport-frame`, `transport-link`, `:transport`, `ui-view-transport`, `ui-view-back … :commit`, `ui-transport-error` with `continue` and `detach-view`; `local-transport`; `ui-view-offline-rules` | 6 | `transport-test` | a new file `src/transport.lisp`, `src/conditions.lisp`, `src/views.lisp`, `src/run.lisp` |
| W7 | Which view is asked: `ui-request-view`, the `:ask` rules | 7 | `request-view-test` | the audience-rules file, `src/views.lisp` |
| W8 | Access per view: `:view-access`, `ui-run-view-access`, `ui-view-denied` with `use-value`, `(:denied ID)` → `:denied` at rank 15 with its text | 8 | `view-access-test` | `src/views.lisp`, `src/rules.lisp`, `src/conditions.lisp`, `src/agent.lisp` (read; share its evaluation, do not copy it) |
| W9 | The headless view follows all of it: `:root`, `headless-view-root`, its own frames, the `:end` frame, key paths of its own tree; `make-headless-ui` passes the three new options | 9 | all seven | `headless/headless.lisp` (grows with W1 to W8; W9 is the check that nothing is left) |
| W10 | Version 0.7.0 and the description naming UV, new components in the `.asd`, file headers that state the rules, docstrings on every new exported name, the README section with one example evaluated in the image, the cost measurements | 10, "Cost" | whole suite; `reconcile-scale-test` | `ui-protocol.asd`, `README.md`, headers, `notes.md` |

Dependencies: W1 before all. W2 before W3 to W6 (a frame per view is what each of them changes). W3 before W5 (the end
frame of a subtree view) and before W7 (a view "shows" a node). W4 before W7 (the `:ask` rules live in the audience
rules). W5 before W6 (the transport hears the end). W8 after W3 (`:gone` comes before `:denied`). The headless view is
the only client the tests have, so each package carries its part of W9.

### Traps the planner saw in the source

Each must be answered by the design, in the proposal, not discovered by a failing test.

1. **Handles are one sequence, mirrors are separate structures.** `%reconcile` takes handles from `mirror-next` of the
   mirror it is given. Every mirror's `next` must be the run's one counter before its reconcile and the counter must
   take the result after it, also when a mirror is made at an attach and when `%quit` empties the run's mirror.
2. **Which mirror owns a handle.** `ui-handle-key`, `ui-dispatch` (the echo and `%event-message`), `%event-facts`,
   `%shown-value`, `%node-text` and `%cancel-requests` all read `(%run-mirror run)` today. A view's event names a handle
   of the view's mirror. The lookup must not be a walk over mirrors per node per event; and native `ui-dispatch`, the
   agent functions and the commit reports stay on the run's mirror (decision 28).
3. **A commit with no op for the run's mirror.** `%commit-tree` commits `when ops` and `%note-commit` assumes ops are
   not empty. UV: the batch is a commit when ANY mirror has ops, or a reported value is owed. The run's backend still
   gets only its own ops; `ui-ops` is empty; `ui-changes-since`, the commit report and the watches are about the run's
   mirror and must not report a commit of another mirror as a change of theirs (read `view-class-test` and the sealed
   UA/UD suites for what a report of such a commit is).
4. **The commit log.** It holds `(n . ops)` of the run's mirror; `%ops-since`, `%resync-kind`, `ui-changes-since` and
   `%base-commit`'s `dropped` read it. A view of another mirror, a subtree view and an echo with an audience all need
   "the ops of commit N as view V is owed them". 0.5.0's `(ui-resync run commit)` must answer exactly what it did.
5. **Making and dropping a class mirror is no commit**, yet its nodes enter and leave the fact base
   (`(:mounted H)`, `(:handler-set H NAME N)`, `(:mirror H CLASS)`). Say which N the handler-set facts carry and check
   it against `facts-of-every-mirror` and the stale rules.
6. **UL's commits outside a batch.** `%revalidate` commits through `%commit-tree` with `%previous`. Every commit owes
   every connected view a frame, so the frame step belongs to the commit path, not to `%render`. A `choose` is decided
   once per run, for `:display`, in every mirror (brief line 1513): the resolver is shared, not run per view.
7. **The echo.** `%base-echo` numbers a report as the commit being made and makes no commit; `%run-echoes` keeps
   `(n handle prop path principal view)`. UV adds: the audience by a query (only when somebody reported: the cost
   rule), the op in the commit being made, a batch that is a commit because of it, `backend-set` BEFORE the reconcile's
   ops when `:display` is owed, one op per node and prop per batch with the audience of the last report, and the op
   kept with its audience for a resync. With the default rules nothing of this may change a single op, frame or
   commit number of 0.6.0 (`echo-is-for-the-run-by-default` pins it; three sealed UR tests depend on it).
8. **The end.** `%quit` and `ui-stop` and the close of the only window all end the run; `abort-run` (`%abort`) too,
   without the frame. Order: `:end` frames to connected views (not to away ones), then every view given up through the
   one transition path (`backend-view-link` and `transport-link` hear `:detached`) but with NO `:detach` message, no
   cancel form, no `view-event` report and no revalidation. `%link-changed` does all four today.
9. **How a headless view gets the `:end` frame with its ops.** `quit-is-the-last-frame` expects
   `(:end ((:remove 0 H) (:destroy H)) 1)` in `headless-view-frames`, and `(ui-resync run 1 :view id)` AFTER the end to
   answer `(:end nil 1)`. The headless system uses only exports and its views ask (brief: "A headless view asks for its
   own frames"). The proposal must say exactly which exported call hands the headless view the end ops, and when.
   Read `transport-test` before choosing: a headless view must not appear to have a transport if a test reads
   `ui-view-transport` for it.
10. **`headless backend-commit` takes a frame only when the view is behind.** With empty frames that stays right, but a
    frame must be taken per commit, not one frame for several commits, where a test counts frames.
11. **Restoration follows moves in the run's mirror** (`%restoration-follow`). Records are per view id with full key
    paths (brief line 1514); a view of a class mirror has its nodes in another mirror. Do not break UL's suite; say
    what a class view's record follows.
12. **`ui-attach-view` re-attach.** A live id that attaches again is back with the class, principal, root and transport
    it had: the new keys are ignored then, and the access check is not what the brief asks for a returning view unless
    a test says so.
13. **Access order.** `:gone` (rank 10, `:outside`) comes before `:denied` (rank 15): the policy is asked only about a
    node the view shows. An `:ask` decision of the policy is a refusal. The display's events and agents are not views.
14. **Transport calls are never inside an op** and never block the run; an error in a method is `ui-transport-error`
    with `continue` and `detach-view`, and the commit stands. `detach-view` from inside the frame loop must not skip or
    repeat another view's frame.
15. **0.6.0 backends.** A backend class that knows nothing of UV must keep working: no new required backend generic
    function, no new argument to an existing one, `backend-view-link` unchanged.

## Files

### May change

- `src/conditions.lisp`, `src/nodes.lisp`, `src/commands.lisp`, `src/backend.lisp`, `src/reconcile.lisp`, `src/run.lisp`,
  `src/rules.lisp`, `src/views.lisp`, `src/engine.lisp`, `src/threads.lisp`, `src/agent.lisp`, `src/choose.lisp`,
  `src/a11y.lisp`
- `headless/headless.lisp`, `gallery/gallery.lisp` (only if a README example needs a program there; prefer not)
- New files under `src/` when the chosen design wants them (expected: one for transports, one for mirrors and frames
  or for the audience rules), each with a header that states its rules, added to the `ui-protocol` system's
  `:components` in the right serial place.
- `ui-protocol.asd`: `:version "0.7.0"`, the description naming UV, new `src/` components, a dependency only if it is a
  cl-stack protocol or backend. The `ui-protocol/tests` form is not touched.
- `README.md` (the UV section, the status line, the system table)
- `.team-solve/notes.md`: by small patches at the marker or under the heading each agent owns. Never overwritten.

### Change only with a written reason in notes.md

- `src/package.lisp`, `headless/package.lisp`, `gallery/package.lisp`: the UV names are exported already. Removing or
  renaming an export is forbidden. Adding one needs the test or the brief line that requires it, named in notes.md.

### Read-only

- `tests/` (every file; leave no build files there)
- `.team-solve/task.md`, `.team-solve/lane-rules.md`, `.team-solve/contract.sha256`, `.team-solve/archive-ul-0.6.0/`,
  `.team-solve/plan.md` (after the planner)
- the brief `lane-cl-stack-ui-uv-2f8e/docs/capabilities/ui.md` and everything else outside this checkout
- `check-feature.sh`, `cl-repo.lock`, `.github/`, `LICENSE`, `.gitattributes`, `.gitignore`
- the `ui-protocol/tests` system form in `ui-protocol.asd`

A sealed test that cannot pass: stop that part, write the file, the line and the proposed fix under your heading in
notes.md, and say so in your reply. Do not edit, skip or delete it.

## Locked decisions (not to be reopened)

From the brief ("UV contract decisions" 1 to 29, the contract text, the earlier slices) and task.md. An ideator or
solver who thinks one is wrong writes it in notes.md for the owner and builds what is locked.

1. Everything is an addition to 0.6.0: exported names keep signature and behaviour; new keyword arguments and options
   only. Three exceptions: a run that ends gives its views up (links `:detached`, a later event refused `:detached`);
   `ui-resync` on an ended run answers `:end`; a request is cancelled when no view *that shows it* is left.
2. `ui-view` keeps two arguments. The class is the third argument of `ui-view-as`, whose default method calls `ui-view`.
3. A class has a mirror only when the program lists it in `ui-view-classes`, asked when the view attaches. The run has
   a class of its own (`:view-class`, a symbol, default `:full`); the display, the agent functions and views of
   unlisted classes show the run's mirror.
4. Handles are one sequence per run. One commit number per run, not per mirror.
5. Every connected view is owed one frame per commit, also with no op. No commit, no frame.
6. `ui-resync` takes `:view`; there is no second function. Without the key it is 0.5.0's.
7. A subtree view is a projection of its mirror's ops under the run's handles: no second mirror. Its root is inserted
   under handle 0 at index 0. An absent root is an empty tree, no error.
8. An event outside the sender's tree is `:gone` by the rule `(rule (:refused ?e 10 :gone) :- (:outside ?e))`.
9. **Per-view echo is opt-in** (decision 11). The default audience rules owe a reported value to nobody.
   `(ui-audience-rules :echo :per-view)` adds the one rule the brief prints. Nobody flips the default.
10. An owed reported value is an op `(:set H PROP VALUE)` of the commit being made and makes the batch a commit. One
    op per node and prop per batch: the last report, with its audience. `:display` is an audience and a source.
11. Who is owed what is a rule set of its own, `:audience-rules`, added to the run's program. It takes none of UL's
    names (`:view-rules`, `:choose-rules`, `:restoration`).
12. The end of a run is a frame `(:end OPS N)` with the run's last commit, no number of its own; then every view is
    given up, the away ones too; no `:detach` message and no cancel form. `abort-run`: the same without the frame.
13. A transport is an object per view (`:transport`) with two generic functions the run calls on the UI thread, never
    inside an op: `transport-frame` (required) and `transport-link` (default: nothing). Inbound it uses `ui-call`,
    `ui-run-enqueue-call`; nothing new.
14. `ui-view-back … :commit` names the view's commit; else the run counts from the last frame handed to the transport.
15. `ui-transport-error` with `continue` and `detach-view`; the commit stands.
16. The in-process transport is a thread-safe queue with a blocking take, in ui-protocol itself; items
    `(:link VIEW LINK)` and `(:frame VIEW KIND OPS COMMIT)`.
17. The offline rules of a view go out as `((HANDLE EVENT RULE) …)`, integers and keywords only.
18. `ui-request-view`: a named view is never replaced; else the `:ask` rules, lowest rank, the display first within a
    rank, then attach order. The two default rules are the brief's, ranks 20 and 40. UV builds the selection, not `query`.
19. Access per view is `:view-access` through `agent-access-policy`'s levels, default `:act`. Attaching is the action
    `"read"` on the root's path string. A denied event is `:denied` at rank 15 by a rule on `(:denied ID)`; a policy's
    `:ask` is a refusal. Read access is checked at the attach; no per-node filtering of frames.
20. The agent functions, `ui-handle`, `ui-tree`, `ui-find`, `ui-act`, `ui-watch`, `ui-changes-since`, the commit
    reports and every backend op are about the run's own mirror. The unsupported-node filter applies to it only.
21. Deferred, not built here: a choice or a collection window per view (cl-stack#1132), value conflicts across
    mirrors, `ui-changes-since` and `ui-tree` for another mirror, `query`, anything in another repository.
22. Rules go through the logic family: `:echo-to`, `:ask`, `:outside`, `:denied` and the request rule are
    logic-protocol rule forms as data, queried on the run's fact base; access is a policy-protocol evaluation. No
    `cond` or `case` chain or precedence code decides any of them. Something the published family cannot express is
    kept minimal behind one function and named in notes.md to be filed.
23. Public interface only; no new third-party dependency; errors are conditions and restarts, a refusal inside the run
    is data; the run never blocks on a view or a transport.
24. Cost: a run with no view, no class of its own and the default rules pays nothing measurable for UV. Per commit the
    work is per mirror and per connected view, not per node per view. `reconcile-scale-test` keeps its three ratios.

## Candidate designs

Three shapes for the middle of the slice (W1 to W6). The public names are fixed by the contract; these differ in where
the state lives and who computes a view's frame. They are starting points for the ideators, not a choice.

### Design 1: the commit log is the source, a frame is computed on demand (protocol layer)

- The run keeps its mirror as today and a small ordered table of the other mirrors (class → mirror, kept tree), with
  one handle counter threaded through each reconcile.
- A commit's log entry holds the ops per mirror and the echo ops with their audience. `(ui-resync run commit :view v)`
  is the only function that knows what a view is owed: it picks the view's mirror, filters the entries by the view's
  subtree and audience, or answers the mount ops of the subtree. The run pushes to a transport by calling the same
  function right after `backend-commit`; a headless view asks with it.
- Subtree: a per-commit projection of the entry's ops, decided from the handles of the subtree before and after.
- For: one function, nothing kept per view but the last pushed commit; an away or absent view costs nothing; a resync
  and a push cannot disagree. Against: the projection of old entries needs the subtree's membership as it was at each
  commit (a node that left the subtree since), so the entry must carry enough to project later, or the answer falls
  back to `:tree`.

### Design 2: a frame is made at the commit, per connected view (protocol layer, view-centric)

- At each commit the run walks its connected views once and builds each one's frame from the ops of its mirror: the
  projection and the audience filter happen while the old and the new mirror are both at hand. Views of one class and
  one root share the result.
- The frame goes to the transport at once; for views that ask, the run keeps the projected ops per (mirror, root) group
  for the kept commits, and `ui-resync … :view` reads that group's log.
- For: the projection is exact and simple (both mirrors in hand); the per-commit work is per connected view by
  construction. Against: state per group to keep and to drop (when the last view of a group goes, when a view goes
  away and comes back with another commit); more memory with many distinct roots; the "pays nothing with no view"
  rule needs the walk to be empty, which it is.

### Design 3: a view channel as a CLOS seam, the headless view and the transports as its clients (protocol plus facade)

- A small internal class per (mirror, root) "channel" with generic functions for the three things the brief says UV
  needs of the reconciler (reconcile a mirror with the run's handles, the mount ops of a subtree, the handles of a
  subtree) and for "the frame of commit N". The run's own display is the channel of its mirror with no root.
- Views hold a channel; `ui-resync … :view`, the transport push, the `:end` frame, `ui-view-offline-rules` and
  `ui-request-view`'s "shows" are all questions to the channel. The rule sets stay data in one file
  (`:echo-to`, `:ask`) beside `src/rules.lisp`.
- The facade part: `ui-protocol/headless` becomes a pure client of the exported seam, and a backend that serves views
  itself inherits `ui-transport` (decision 18).
- For: the seam UW and the backends need is explicit and testable; one place for "does this view show H".
  Against: more structure than the tests ask for; a channel must not become public API by accident (nothing new is
  exported without a reason in notes.md); dispatch per op would break the cost rule, so the generic functions are per
  commit, never per node.

Whatever is chosen: the four decisions (`:echo-to`, `:ask`, `:outside`/`:gone`, `:denied`) and the request rule are
rules as data queried on the run's fact base, in every design. The designs differ only in how the facts and the ops
are produced and kept.

## Instructions for the ideators (Proposal A, Proposal B)

Two ideators work independently and do not read each other's section until both are written.

- Read the list at the top of this plan, in order. Read every one of the seven UV suites through lisp-code before
  writing: the proposal is judged against the assertions, not against the prose.
- Do not edit any `.lisp` or `.asd`, `tests/`, task.md, the brief or this plan. You may open one image
  (`ui-uv-2f8e-ideate-a` or `ui-uv-2f8e-ideate-b`) to load the system and try expressions with `repl-eval`; define
  nothing that stays, and disconnect with `kill` before you return.
- Write one proposal into notes.md by a small patch that inserts right after your marker (`<!-- proposal-a -->` or
  `<!-- proposal-b -->`), leaving the marker and every other section as they are. Never rewrite the file. Aim for 80 to
  160 lines.
- Ideator A starts from Design 1, ideator B from Design 2; either may take Design 3's seam or argue for another shape.
  Say which layer each part sits in (protocol `src/`, the headless backend, a facade).
- A proposal has:
  1. the data: what the run, a mirror, a view and a commit-log entry hold, with slot names and shapes;
  2. the path of one commit, in order, from the batch to the last frame, naming the existing functions that change
     and the new ones (with signatures), and where the echo op, `backend-set` for `:display` and the empty frame go;
  3. the attach, away, back, detach and end paths, in order of calls (`backend-view-link`, `transport-link`,
     `transport-frame`, messages);
  4. the rule forms, written out: the audience rules for both `:echo` values, the `:ask` rules, the `:outside` and
     `:denied` event rules, the request rule as changed; and for each the facts assumed and the one query that takes
     the answer;
  5. the access evaluation: which exported policy-protocol and `agent-access-policy` calls, the request built for an
     attach and for an event;
  6. an answer to each of the fifteen traps above, by number, in one to three lines;
  7. the cost: what a run with no view pays per batch, and what a commit pays per mirror and per connected view;
  8. what is not expressible with the published logic or policy family, if anything, and the one function it hides
     behind; any export you think is missing, with the test or brief line that needs it;
  9. the risks, and which sealed 0.6.0 suites are most likely to break.
- Do not reopen a locked decision. A doubt goes in the proposal under "For the owner", and you design what is locked.

## Instructions for the solver

- Read the list at the top, then both proposals. Write under "Solver decision" in notes.md, by a small patch, before
  the first edit: the design chosen, what was taken from each proposal, what was rejected and why, and the baseline
  numbers of W0. Then build W1 to W10 in order.
- One image, `ui-uv-2f8e-solve`, spawned and set up as lane-rules.md says. Loop: one failing case, edit with
  `lisp-code` (several changes in one `edit` call), `repl-compile` the changed forms, rerun that case on the same
  connection; the whole suite at the end of each package. No temporary driver scripts, no new process per change.
- `.lisp` and `.asd` only through lisp-code. New files with `new-file`, with a header that states the file's rules,
  listed in `ui-protocol.asd`.
- Follow the skills named in the step prompt (asdf, cl-unit-testing, cl-stack-conditions, cl-repository-ci) and the
  repo's style: `%name` for internals, docstrings that start with the thread rule, file headers that state the rules.
- Rules are data. Before writing a `cond` or `case` that picks a view, an audience, a refusal or an access level,
  stop: it is a rule form and one query. Small, local, total predicates are fine.
- The headless system uses only `ui-protocol`'s exports; of logic-protocol, policy-protocol and canvas-protocol only
  exported symbols. A gap is written in notes.md (what is missing, the proposed export), kept behind one function.
- Never edit `tests/`, task.md, the brief, this plan. A sealed test that cannot pass: stop that part and write it up.
- After each package add two or three lines under "Solver decision": the package, the suites green, the total.
- W10: every new exported name has a docstring; the README example is evaluated on the image and its output pasted as
  it came; the three ratios of `reconcile-scale-test` and a no-view batch against 0.6.0 are measured and written in
  notes.md with how they were measured.
- Final check on the image: `repl-run-tests` on `ui-protocol`, zero failing, the count in notes.md. The fresh-process
  verdict is the coordinator's. Disconnect with `kill`, check no `sbcl` of yours is left, delete your scratch folder.
- Do not commit, push, publish or file issues. In your reply name the files changed and anything left open.

## Instructions for the reviewer

- Read the list at the top, then the "Solver decision" section, then the diff against `5e2f131` (the wrapped
  `git diff --stat` for the list; the Lisp itself through lisp-code).
- First the seal: `git diff 5e2f131 -- tests .team-solve/task.md` must be empty, and no assertion skipped by other
  means (a reader conditional, a redefinition, a handler that swallows a failure). The brief is unchanged.
- One image, `ui-uv-2f8e-review`: load, run the suite, confirm zero failing and the count. Run each UV suite alone too.
- Review against, in this order:
  1. the locked decisions above, one by one, and the three allowed exceptions only;
  2. 0.6.0 behaviour: every exported 0.6.0 name keeps its signature (compare the lambda lists), no new required
     backend generic function, the default run makes the 0.6.0 ops, frames and commit numbers, the echo default;
  3. rules through the logic family: search the changed forms for decisions made in Lisp (`cond`, `case`, `find-if`
     with a hand-written order) about audiences, the asked view, `:gone`, `:denied`, access, the request rule;
  4. public interface only: no `pkg::name`, no `find-symbol`, in `src/`, `headless/`, `gallery/`;
  5. conditions and restarts: `ui-view-denied` (`use-value`), `ui-transport-error` (`continue`, `detach-view`), their
     readers, reports that read as sentences, no error swallowed, no blocking call on the UI thread;
  6. the traps above, by number, each tried on the image where a test does not already pin it (a transport that
     signals in the middle of the frame loop, `detach-view` from there, a class mirror made and dropped twice, a
     subtree root that moves by run key, an end with an away view, a view that re-attaches with other keys);
  7. cost: the no-view path makes no second `ui-view-as` call and no audience query; nothing is per node per view;
  8. threads: the local transport from another thread, no lock held across a program or transport call;
  9. docstrings on every new export, file headers, the `.asd` (version, description, components, no new third-party
     dependency), the README example evaluated again.
- Write findings under "Review" in notes.md by small patches: numbered, each with the file, the form, what is wrong,
  a reproduction expression, and a severity (must fix, should fix, note). End with a verdict line: accept, or repair
  with the list of must-fix numbers. Change no source and no test. Disconnect with `kill` before you return.

## Instructions for a repair

- Read the "Review" section and fix the must-fix findings only, each by the same loop as the solver, on one image
  `ui-uv-2f8e-repair`. Write under "Repair": the finding number, the change, the case that proves it, the suite total.
- The seal and every rule above hold for a repair too.
