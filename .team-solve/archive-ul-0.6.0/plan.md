# Plan: slice UL (ui-protocol 0.6.0)

Run: `team-solve-20261224204000`. Lane `ui-ul-6b1d`, branch `agent/ui-ul-6b1d`, head `e9a88fd` (the UL contract commit: sealed failing suites).
Queue item: egao1980/cl-stack#1118 (folds in egao1980/ui-protocol#32 and #29).

Every step agent reads, in this order: `.team-solve/lane-rules.md` (binding), `.team-solve/task.md`, the brief
`D:\work\cl-workspace\lane-cl-stack-ui-ul-6b1d\docs\capabilities\ui.md` sections "UL contract", "UL contract decisions",
"Tests (slice UL, headless)" (lines 1029 to 1283), with "The reconciler" (264), "UD contract", "UR contract" and
"From the Flutter read-through" (F1, F4, F5, F11, F12) as background, then this plan, then `tests/` through lisp-code.
`.team-solve/contract-author-brief.md` is not a specification: do not rely on it.
The brief wins over task.md, task.md over this plan. The tests are the spec.

Agents talk only through files in `.team-solve/`. Nobody spawns agents, pushes, opens PRs, files issues or publishes.

## State found by the planner

- Systems (`ui-protocol.asd`): `ui-protocol` 0.5.0 (`src/`: package, conditions, nodes, commands, backend, reconcile, run,
  rules, views, engine, threads, a11y, agent), `ui-protocol/headless` (`headless/`: package, headless),
  `ui-protocol/gallery` (`gallery/`: package, gallery), `ui-protocol/tests` (already lists the six UL files; Rove floors set).
- Baseline as task.md states it (the planner did not run the suite): 283 cases of 0.5.0 pass; of the 103 UL cases 97 fail
  and 6 pass. The solver confirms these numbers first and writes them into notes.md before changing anything.
- `src/reconcile.lisp`: `%reconcile mirror tree filter` is the one diff. Its quadratic spots are `assoc` over the new
  siblings per old child, `member` over `kept`, `find` in `kept` per new child, `(nth i l)`, `%insert-at` and `remove` on
  L, and `%first-duplicate`. `%siblings` does placement checks, keys, the duplicate condition with `use-positions`, then
  the filter, in that order. `mnode` = (handle key class props node children); `mirror` = (next roots index overrides).
- `src/run.lisp` `%render`: `%call-view` then `%reconcile old tree (%support-filter run)`, `%note-commit`, `%apply-ops`,
  `backend-commit`, `%commit-plist` / `%report-commit`. The run keeps the last tree in `%run-tree`.
- `src/rules.lisp` `%base-commit`: one fact-base update per commit, built from the ops. Its `:destroy` branch retracts the
  facts of every handle below the destroyed node in the OLD mirror, and `:insert` / `:remove` do nothing.
- `check-feature.sh` is `cl-repo test --system ui-protocol`: the coordinator's verdict, not a step agent's loop.

## Decomposition

Seven work packages. The order is the solver's order; each ends with its suite green and the 283 old cases still green.

| # | Package | Task items | Suite that proves it | Main files |
|---|---------|-----------|----------------------|------------|
| W1 | Linear reconciler, no behaviour change: normalise first (keys, checks, filter, 0.5.0 order), diff with tables | 2 | `reconcile-scale-test` (3 ratios; 2 controls stay green), all 0.5.0 suites | `src/reconcile.lisp`, then `src/rules.lisp`, `src/run.lisp`, `headless/headless.lisp` where the commit path is quadratic |
| W2 | Run keys and movers | 1 | `run-key-test` (20) | `src/nodes.lisp`, `src/reconcile.lisp`, `src/conditions.lisp`, `src/rules.lisp`, `src/run.lisp`, `src/agent.lisp` |
| W3 | ui-protocol#32: the log of `ui-act`, the text of `ui-unknown-view` | 7 | `act-log-test` (5 failing; 4 controls stay green) | `src/agent.lisp`, `src/conditions.lisp`, `src/views.lisp` |
| W4 | Restoration and the hand-off | 3 | `restoration-test` (18) | `src/views.lisp` (or a new file), `src/backend.lisp`, `src/commands.lisp`, `src/run.lisp`, `headless/headless.lisp` |
| W5 | Collections and the `:catalog` gallery program | 4, 5 | `collection-test` (28) | `src/nodes.lisp`, `src/reconcile.lisp`, `src/rules.lisp`, `src/run.lisp`, `src/agent.lisp`, `src/conditions.lisp`, `gallery/gallery.lisp` |
| W6 | Choose, view facts, rules, revalidation, `ui-choices` | 6 | `choose-test` (23) | `src/nodes.lisp`, `src/reconcile.lisp`, `src/rules.lisp`, `src/run.lisp`, `src/views.lisp`, `src/commands.lisp`, `src/agent.lisp`, `headless/headless.lisp` |
| W7 | File headers, README section with an example run in a fresh image, version 0.6.0, the measurements | 8, 9, "Cost follows the window" | whole suite, fresh image | the headers of the files task.md item 8 names, `README.md`, `ui-protocol.asd` |

Dependencies: W1 before W2, W5 and W6 (they all extend the normalised sibling list and the table diff). W2 before W4
(entries of a moved node) and before W6 (a run key across alternatives). W3 is independent and small. W5 before the
gallery. W7 last. Commit after each package (terse message, the lane-rules trailer), so a repair can bisect.

Traps the planner saw in the source; each must be answered by the design, not discovered by a failing test:

1. **`:destroy` and movers.** A mover rescued out of a destroyed subtree is still below that subtree in the OLD mirror.
   Everything that walks the old subtree on `:destroy` (`%base-commit` through `%subtree-handles`, the commit report, the
   changes of `ui-changes-since`, the echoes, the headless backend's free, `%cancel-set`) must leave the mover alone.
2. **The greedy placement must stay byte-identical.** The 0.5.0 step "when L[i] is not N's node" decides which kept
   children get `remove`/`insert`. A linear version needs an invariant that reproduces L without holding it as a list
   that is searched. The golden op lists in `reconcile-test` and `many-siblings-same-ops` are the judge.
3. **Condition order.** Placement checks, keys, `ui-duplicate-key` (`use-positions`), then the filter, per parent, in the
   order 0.5.0 meets the parents (brief decision 5). The run-key collection and `:duplicate-run-key` (`use-plain-keys`)
   are placed so that two siblings with one run key still give the 0.5.0 condition (decision 3).
4. **`reconcile` stays pure and public.** The run needs more than `(mirror tree)`: a support filter today, a choice
   resolver tomorrow. `reconcile` itself refuses a `choose` (reason `:choose`).
5. **`explain` takes a ground atom only** (task.md): the proof behind `:because` is taken on a copy of the base
   (`copy-program`, `add-rules`). Anything else the published logic family (0.8.1) cannot express is kept minimal behind
   one function and named in notes.md; it is not worked around.
6. **A fact change is not a message.** Revalidation re-reconciles the kept tree (`%run-tree`) with no `ui-update`, no
   `ui-view`, and commits only when a choice differs; the attribution is the reporting view's principal.
7. **`gallery-names`** keeps seven names; `:all t` adds `:catalog` (decision 13: the published webview probes iterate it).
8. **Cost follows the window and the ops**: `(:row …)` and `(:total …)` facts are kept from the ops of the commit, not
   from a walk of the tree, and not through a rule that joins over every row at each query.

## Files

### May change

- `src/conditions.lisp`, `src/nodes.lisp`, `src/commands.lisp`, `src/backend.lisp`, `src/reconcile.lisp`, `src/run.lisp`,
  `src/rules.lisp`, `src/views.lisp`, `src/engine.lisp`, `src/threads.lisp`, `src/a11y.lisp`, `src/agent.lisp`
- `headless/headless.lisp`, `gallery/gallery.lisp`
- New files under `src/` when the chosen design wants them (for example one for restoration, one for choose), added to the
  `ui-protocol` system's `:components` in the right serial place. Each gets a header that states its rules.
- `ui-protocol.asd`: `:version "0.6.0"`, the description naming UL, new `src/` components, and a dependency only if it is a
  cl-stack protocol or backend. The `ui-protocol/tests` form is not touched.
- `README.md` (the UL section, the status line, the system table)
- `.team-solve/notes.md`: by small patches at the section each agent owns. Never overwritten, never rewritten whole.

### Change only with a written reason in notes.md

- `src/package.lisp`, `headless/package.lisp`, `gallery/package.lisp`: the UL names are already exported. Removing or
  renaming an export is forbidden. Adding one needs the test or the brief line that requires it.

### Read-only

- `tests/` (every file; also leave no build files there)
- `.team-solve/task.md`, `.team-solve/lane-rules.md`, `.team-solve/contract.sha256`, `.team-solve/contract-author-brief.md`,
  `.team-solve/plan.md` (after the planner)
- the brief `lane-cl-stack-ui-ul-6b1d/docs/capabilities/ui.md` and everything else outside this checkout
- `check-feature.sh`, `.github/`, `LICENSE`, `.gitattributes`, `.gitignore`
- the `ui-protocol/tests` system form in `ui-protocol.asd`

A sealed test that cannot pass: stop that part, write file, line and proposed fix under your heading in notes.md, say so
in your reply. Do not edit, skip or delete it.

## Locked decisions (not to be reopened)

From the brief ("UL contract decisions" 1 to 26, and the earlier slices) and task.md. An ideator or solver who thinks one
is wrong writes it in notes.md for the owner and builds what is locked.

1. Everything is an addition to 0.5.0. Exported 0.5.0 names keep signature and behaviour; new keyword arguments only. No
   prop order of an existing class changes. The published `ui-backend-webview` 0.1.0 and `ui-spec` 0.1.0 run unchanged.
2. A tree with no run key, no `collection`, no `choose`, in a run without the new options, gives the 0.5.0 ops, plists
   and facts. Exceptions: the log of `ui-act`, one text of `ui-unknown-view`, the `(:view …)` and `(:link …)` facts.
3. Run key: the key form `(:run-key NAME)`, NAME a logic-protocol constant compared with `equal`; printed `@name`;
   unique in a tree; a run-keyed node that stays under its parent is an ordinary kept child; only a change of parent is a
   move. Mover rules 1 to 4 of the brief and its three golden op lists. A mover is taken out once.
4. `ui-duplicate-key` reason `:duplicate-run-key` with `use-plain-keys` for two parents; two siblings stay the 0.5.0
   condition with `use-positions`.
5. The reconciler normalises the new tree first, then diffs with tables. Same ops, same order, same conditions and
   restarts in the same order. The ratio bound is 16; `reconcile-scale-test` is kept as it is.
6. `reconcile` is a pure function of mirror and tree; on a tree with a `choose` it signals `ui-tree-error` `:choose`.
7. Restoration: a record per view, an alist `(key-path . state)`, state a plist replaced whole, an entry with no state
   removes. Not in the mirror, ops, fact base or a commit; no message, no `ui-view` call, no commit. The record outlives
   the view. `backend-view-restoration` has a default method that does nothing and is called only with a non-empty
   record, at exactly the four occasions of the brief. `:display` is not reserved. A hand-off promises only the merge
   and the backend call.
8. `collection` is a subclass of ui `stack`, role `:list`; props in the brief's order; checks at construction with the
   brief's reasons; the row key check at reconcile (`:row-key`). `:range` is a message: no echo, no target prop, offline
   default `:drop`. One window per collection. Facts `(:total H N)` and `(:row COLLECTION-H ROW-H INDEX)`.
   `:outside-window` with `ui-error-collection`, not logged. ASCII hyphen in the rows note. `ui-row` signals `ui-error`
   for a path that is no mounted collection. `ui-act :range` takes `:value (offset count)`.
9. `choose` is resolved by the run where the reconciler computes keys; the chosen node is mounted under the choose's key
   (`:key`, or `(choose POSITION)`); the chosen node's own key is not used; no `choose` class in an op. `?VIEW` is
   matched by name in any package and bound by substitution; 0.6.0 decides once per run for `:display`.
10. Which alternative is eligible, which wins, what a choose depends on and why are logic-protocol queries, rules and
    proofs over the run's fact base. The default choose rules are the brief's two rule forms, as data. Choose rules are
    added to the run's base; a choose's identity in them is its path string. The base keeps no fact about a choice;
    `ui-choices` is the read. `:depends` is read from the rules, not from a run of them. NIL is no fact value: it retracts.
11. A fact change is no message. A `set-fact` belongs to its update's batch; a view's fact outside a batch makes its own
    commit only when a choice changed. A given-up view loses its `:view-fact`s. `view-fact` delivers `(message… VIEW VALUE)`.
12. ui-protocol#32: one log record per `ui-act` call that passed its own checks, by the final outcome; `use-current` logs
    a refusal with `:reason :stale`; `(:handler H :close)` for the only window root is the contract and needs no code.
13. `(gallery-names)` keeps the seven names; `(gallery-names :all t)` adds `:catalog`.
14. Process: Rove through the existing test-op; conditions and restarts, a refusal inside the run is data; public
    interface only; rules through the logic family; no new third-party dependency; no private mini-implementation of
    anything the stack has; no real sleeps, no network; SBCL 2.6.11 only.
15. Deferred, not built here (decision 26 and "waits for UV/UW"): the SAT check of alternatives, a node moving into its
    own descendant, a record per principal, the per-view choice, a window per view, an echo per view for rows, restoration
    and fact reports over the wire.

## Candidate designs

The open question is where the new machinery lives. Three candidates; the ideators argue them, the solver picks or merges.

### Design 1: one normalised tree in the protocol core (layer: protocol)

`%reconcile` gets a first pass that turns the view into a normalised tree: per parent, in 0.5.0 order, the placement
checks, the effective keys, the duplicate condition, the row key check, the support filter, and each `choose` replaced by
its chosen node under the choose's key. The pass also fills the tables: key to child per parent, run key to node. The
second pass diffs normalised tree against mirror with the tables and the mover rules. The run hands the core its two
hooks (support filter, choice resolver) in one argument; public `reconcile` passes a resolver that signals `:choose`.
The mirror gains what the tables need (run key to mnode, parent of a handle). Facts, the report and restoration read the
ops plus the old and new mirror, as `%base-commit` does today.

- For: one place computes keys, so decision 5 and the choose placement rule hold by construction; movers and the linear
  diff share the tables; `reconcile` stays pure.
- Against: `src/reconcile.lisp` grows; the resolver is a callback from the pure core into the run's fact base.
- Cost: two passes over the new tree; the mirror index is already rebuilt per reconcile.

### Design 2: resolve in the run, keep the reconciler small (layer: facade, the run)

The reconciler only becomes linear and learns movers. `choose`, the row index, restoration and the view facts live in
run-level files (new `src/choose.lisp`, `src/restoration.lisp`; collection facts in `src/rules.lisp`). Before each
reconcile the run walks the view once, decides every choose against the fact base, and gives the reconciler a tree
without `choose` plus a table "this node is mounted under that key". Collections stay ordinary stacks to the diff; their
facts and agent fields are computed after the commit from the ops and the new mirror.

- For: the core stays close to 0.5.0, which protects the golden op lists; each feature has its own file and header.
- Against: keys are then computed in two places (the run's walk needs the key path of a choose for its path string, with
  `use-positions` and the filter applied), which risks a second, slightly different key rule; nodes are immutable, so
  "the chosen node's own key is not used" needs the override table or a wrapper node type.
- Cost: one more walk of the new tree per commit.

### Design 3: push windowing and restoration to the backend protocol (layer: backend)

New backend generic functions carry more of the feature: the backend keeps restoration state and the row placement, and
the run only forwards (`backend-view-restoration` plus, say, a row-placement call); the fact base derives `(:row …)`
by rule from child facts rather than keeping it from ops.

- For: a native backend that virtualises gets first-class calls.
- Against, and why it is not the default: the brief locks that the run keeps the record and never interprets it, that a
  0.5.0 backend needs no change, and that the facts follow the ops at op cost. Only two pieces of this design survive:
  `backend-view-restoration` with its do-nothing default, and the headless backend doing its op application by handle
  table. Ideators may use it as the contrast case; a proposal built on it must show it breaks no locked decision.

The planner's lean is Design 1 for keys, choose and movers, with Design 2's file split for restoration and the view
facts (they never touch the diff). That is a lean, not a decision: the solver decides and writes why.

## Instructions for the ideators (two, independent)

You are one of two ideators with a fresh context. You write a design, no code. Do not read the other proposal's section
in notes.md before you have written yours, and do not edit it afterwards.

- Ideator A writes under "Proposal A", ideator B under "Proposal B", each by a small patch that inserts right after its
  own marker comment in `.team-solve/notes.md`. Keep the marker. Touch no other section. Never overwrite the file.
- Ideator A starts from Design 1, ideator B from Design 2, and each is free to leave its start when the source says so:
  say where and why. Read the source through lisp-code (`source-outline`, `source-read`, `source-find-*`) and the UL
  tests the same way. A live image is optional (`ui-ul-6b1d-idea-a` / `ui-ul-6b1d-idea-b`, spawned as lane-rules.md
  says, experiments by `repl-eval` only, disconnected with kill before you return). No edits to any `.lisp` or `.asd`.
- A proposal is at most about 150 lines and answers, concretely (names of functions and slots, which file):
  1. The linear diff: the invariant that reproduces the 0.5.0 greedy placement and its `remove`/`insert` ops exactly,
     and the table-based first duplicate that still names the first key in sibling order.
  2. Movers: where the run-key table of the old mirror and the old parent of a handle come from; "taken out once";
     the rescue before a destroy; where `:duplicate-run-key` is signalled relative to the 0.5.0 conditions; what
     `use-plain-keys` does to the rest of that reconcile.
  3. Trap 1: the list of every place that walks an old subtree on `:destroy`, and what each does with a mover.
  4. Choose: where it is resolved, how the key path and the path string exist at that point, which facts are assumed,
     the exact logic-protocol calls (query, the copy for `explain`, `proof-base-facts`), how `:depends` is read from the
     rule forms (consider stating the reachability itself as logic-protocol rules over facts about the rule forms),
     how revalidation finds the chooses a changed fact concerns, and how a commit made by revalidation is attributed.
  5. Collections: how `(:row …)` and `(:total …)` follow the ops at window cost, the row key check, `:outside-window`
     in the agent, and what `:range` needs in the event rules and the offline defaults.
  6. Restoration: the storage, the four call occasions, the rewrite of entries of a moved node, the hand-off merge.
  7. ui-protocol#32: where the one log record is written.
  8. What on the commit path is quadratic today besides the diff (fact base update, headless ops, commit report,
     `ui-changes-since`), read from the source, and the fix for each.
  9. Risks, what you are unsure of, and every gap of logic-protocol / policy-protocol / canvas-protocol you met, with the
     proposed export. No workaround.
- Check each claim about a library against its exports (`source-packages`, `source-find-definitions`); public interface
  only. Name the tests that judge each answer.

## Instructions for the solver

You have a fresh context. Read the files in the order at the top, then both proposals in notes.md.

1. Spawn the one connection `ui-ul-6b1d-solve` as lane-rules.md says, load the system, run the suite, and write the
   baseline numbers under "Solver decision" (expected: 283 old cases pass, 97 UL fail, 6 UL pass).
2. Decide: under "Solver decision" write which design (A, B or a merge), what you took from each and what you rejected
   and why, in at most 40 lines, before the first edit. Insert by a small patch at that heading; never overwrite notes.md.
3. Build W1 to W7 in order. Loop per case: reproduce one case, edit with `mcp__lisp-code__edit` (several changes per
   call), `repl-compile` the changed forms, rerun that case on the same connection. After each package: the package's
   suite and the whole suite, then a commit. W1 lands with no behaviour change: the 283 cases and the two scale controls
   are green before W2 starts.
4. Rules that bind every edit: lisp-code only for `.lisp` / `.asd`; no `pkg::name`, no `find-symbol`; choices, eligibility,
   precedence, dependence and explanation are logic-protocol queries, rules and proofs, with no `cond` / `case` chain
   deciding them; no private mini-implementation; conditions and restarts for errors, data for refusals inside the run;
   the run loop never blocks on a view; file headers state the rules as exactly as the 0.5.0 headers do.
5. Measure the brief's cases (the three ratios of the linear table; one row's prop and a one-row window move for a stack
   of 1000 and 10000 rows and a collection of 20 of 1000 and of 10000) on the same connection and put the numbers under
   "Solver decision". They must not be an order of magnitude worse than the brief's.
6. W7: the README example is run in a fresh image (a named final check), and its printed results are what the comments
   show. `ui-protocol.asd` gets 0.6.0 and the description names UL. No CHANGELOG (the repository has none).
7. Also write under "Solver decision": every gap in another library (what is missing, the proposed export), every rule
   kept "minimal behind one function" with its name, every sealed test you could not pass (file, line, proposed fix),
   and the final counts. A demo for `cl-stack-demos` is the coordinator's follow-up: note what the demo should show.
8. Before you return: whole suite green on your connection, no build files under `tests/`, `git status` clean apart from
   `.team-solve/`, `repl-disconnect` with kill, no `sbcl` of yours left, your scratch folder deleted.

## Instructions for the reviewer

You have a fresh context and did not write the code. Read the files in the order at the top, the diff
`e9a88fd..HEAD` (Lisp through lisp-code; `git diff --stat` and file names through the wrapper), and notes.md. Write under
"Review" by a small patch; never overwrite notes.md. You change no source: findings only, each with file, form, what is
wrong, and the test or brief line that shows it. Order them by severity. Your connection is `ui-ul-6b1d-review`.

Check, and say for each "holds" or the finding:

1. Sealed files: `git diff --stat e9a88fd..HEAD -- tests/ .team-solve/task.md` is empty; no assertion skipped; the
   `ui-protocol/tests` form unchanged; no build files under `tests/`.
2. The whole suite in your image: 386 cases, none failing (283 + 103). Run `reconcile-scale-test` twice.
3. 0.5.0 compatibility: no exported name changed signature; no prop order changed; a backend with no
   `backend-view-restoration` method works; the golden op lists of `reconcile-test` untouched and green.
4. Public interface only: no `::`, no `find-symbol`, no `%name` of another system in `headless/`, `gallery/`, or toward
   logic-protocol, policy-protocol, canvas-protocol.
5. Rules through the logic family: read the choose code for a hand-written decision (a `cond` / `case` / sort that picks
   an alternative, decides eligibility or computes `:depends` outside logic-protocol). The default choose rules are the
   brief's two forms, as data.
6. Complexity: nothing on the commit path quadratic in the siblings (diff, duplicate check, fact base update, headless
   op application, commit report, `ui-changes-since`); collection facts follow the ops. Compare the solver's numbers
   with the brief's tables.
7. Trap 1 of this plan: a mover rescued from a destroyed subtree keeps its facts, its echo, its queued event and its
   restoration entries. Try one case the tests do not have, by `repl-eval`.
8. Purity: `reconcile` called twice on one mirror and tree gives `equal` ops; no mirror is modified.
9. No message, no `ui-view` call and no commit for a restoration report, a hand-off and a fact that changes no choice.
10. Conditions: the reasons and restarts of the brief's "Conditions" paragraph, by name; restarts report text; no error
    escapes the run loop.
11. Documentation and version: the headers task.md item 8 names cover the new rules; the README example gives the printed
    results when you run it in a fresh image; 0.6.0 and UL in the `.asd`, the status line and the system table.
12. Locked decisions of this plan: none reopened. Gaps of other libraries are written down, not worked around.

End the section with a verdict line: `VERDICT: pass` or `VERDICT: repair`, and the list a repair agent must fix.
Disconnect with kill before you return.

## Repair

A repair agent (connection `ui-ul-6b1d-repair`) fixes only what the review lists, under the same rules as the solver,
and writes under "Repair" what it changed per finding and the final counts. It does not reopen the design.

## The ledger

`.team-solve/notes.md` has one heading per role: Proposal A, Proposal B, Solver decision, Review, Repair. The two
proposal sections each hold one marker comment. Agents insert at their own place with small patches; parallel agents
never rewrite the file, never reflow another section, and never remove a marker. The verdict of the feature is the
coordinator's run of `check-feature.sh`, not a step agent's reply.
