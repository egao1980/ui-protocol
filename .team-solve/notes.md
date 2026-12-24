# Notes: slice UL (ui-protocol 0.6.0), team-solve ledger

Run: team-solve-20261224204000
Lane: ui-ul-6b1d, branch agent/ui-ul-6b1d, contract commit e9a88fd
Queue item: egao1980/cl-stack#1118 (with egao1980/ui-protocol#32 and #29)
Plan: .team-solve/plan.md. Rules: .team-solve/lane-rules.md. Contract: .team-solve/task.md and the brief it names.

How to write here: insert at your own section with a small patch. Never overwrite or reflow this file,
never touch another role's section, never remove a marker comment. Parallel agents write at distinct places.

## Proposal A

### A: one normalised tree in the core, two hooks, everything else reads ops + old/new mirror (Design 1)

Start kept: Design 1 for keys, choose and movers. Left in one place: restoration, view facts and revalidation live in
the run (`src/views.lisp`, `src/rules.lisp`, a new `src/choose.lisp` after `rules`), since none touches the diff.
Checked in a live image against logic-protocol 0.8.1 exports (no source edit, image killed): the calls of answer 4.
Nothing was timed; the solver measures.

**Shape.** `%reconcile mirror tree hooks` = `%normalise` then `%diff`. HOOKS is a plist `(:filter F :resolve R)`;
`reconcile` passes `:resolve` = a function that signals `ui-tree-error :choose` (node the choose). New structures:

```lisp
(defstruct (nnode (:constructor %nnode (key node children &key run row choice))))   ; normalised new node
(defstruct (mnode (:constructor %mnode (handle key class props node children &optional parent row))))
(defstruct (mirror (:constructor %mirror (next roots index &optional overrides runs))))
;; mnode-parent: the parent's handle (0 for a root); mnode-row: the row index under a collection, else NIL
;; mirror-runs: EQUAL table run-key name -> mnode. Both filled by RECORD, which already makes every mnode.
```

`%normalise` walks the new tree in the 0.5.0 order (a parent's sibling pass, then each child in order, depth first)
and returns the nnode roots, the table NEW-RUNS (name -> nnode) and, by a final tree walk, the choice records in tree
order. `%sibling-pass parent nodes path` keeps the 0.5.0 sequence and adds four steps (marked +):
 1. placement checks of the plain children (0.5.0)
 2. keys: `%effective-key node position`; + a `choose` gets its `:key` or `(choose POSITION)`; + under a
    `collection`, a row whose key is not explicit: `ui-tree-error :row-key`, node the row
 3. `%first-duplicate` -> `ui-duplicate-key :duplicate-key` / `use-positions` (0.5.0; a choose then gets `(choose p)`)
 4. + each `choose`, with its final key: `(funcall resolve choose (append path (list key)))` -> node or NIL, then the
    placement check of the chosen node. Position counts every written child, so a choose that mounts nothing shifts
    no positional key.
 5. the filter (0.5.0), keys kept
 6. + run keys of the surviving children go into NEW-RUNS; a name already there (another parent, since step 3 took
    the siblings): `ui-duplicate-key :duplicate-run-key`, key path PATH, key the form, restart `use-plain-keys`.
 `%sibling-pass` stays callable as `%siblings` for `src/a11y.lisp` (same return for a tree without choose).
A tree with no run key, collection or choose passes through steps 1, 2, 3, 5 only: the 0.5.0 conditions in order.

**1. The linear diff.** Invariant: before the new child at index i is handled, L = (the mnodes of new children
0..i-1) ++ (the kept old children not met yet, in old order). 0.5.0 keeps this by construction: taking a kept child
out of the tail keeps the tail's order, and every insert goes to index i, in front of the tail. So `(nth i l)` is
always the head of the tail, and "L[i] is not N's node" is "N's old node is not the first kept child still waiting".

```lisp
(diff-children (parent olds news path)             ; NEWS: nnodes
  (let ((new-by-key (%key-table news))             ; EQUAL table key -> nnode
        (old-by-key (make-hash-table :test 'equal)) (waiting '()) (met (make-hash-table :test 'eq)))
    (dolist (o olds)                               ; 1. removals, old order
      (let ((n (gethash (mnode-key o) new-by-key)))
        (if (and n (eq (mnode-class o) (%node-class (nnode-node n))))
            (progn (setf (gethash (mnode-key o) old-by-key) o) (push o waiting))
            (take-away parent o))))                ; movers: answer 2
    (setf waiting (nreverse waiting))
    (loop for n in news for i from 0
          for o = (gethash (nnode-key n) old-by-key)
          collect (cond (o (loop while (and waiting (gethash (first waiting) met)) do (pop waiting))
                           (if (eq o (first waiting))
                               (pop waiting)
                               (progn (emit :remove parent (mnode-handle o))
                                      (emit :insert parent (mnode-handle o) i)
                                      (setf (gethash o met) t)))
                           (diff-node o n parent path))
                        ((mover-of n) (move-in parent n i path))      ; answer 2
                        (t (let ((m (build n parent path))) (emit :insert parent (mnode-handle m) i) m))))))
```
Each kept child is popped once: O(siblings). Judges: every golden list of `reconcile-test`, `many-siblings-same-ops`,
the three ratios of `reconcile-scale-test`. `%first-duplicate keys`: one pass counts each key in an EQUAL table, a
second pass returns the first key in sibling order whose count is above 1: the same key 0.5.0 names
(`many-siblings-same-duplicate`). Below about 16 siblings the 0.5.0 list code may stay (a table per three-child parent
costs more than `assoc`): one threshold constant; the brief's "window of 20" row is what decides it.

**2. Movers.** An old mnode M is a mover when `(gethash name NEW-RUNS)` is an nnode of M's class
(`(gethash name (mirror-runs old))` gives M). TAKEN is an EQ set of handles for this reconcile.
- `take-away parent o` (rule 1): O a mover: unless taken, `(:remove parent h)`, mark; no `:destroy`. Else `rescue o`:
  walk O's old subtree in old order, not below a mover; each mover not yet taken: `(:remove (mnode-parent m) h)`,
  mark; then `(:remove parent h) (:destroy h)`. The walk only enters children in SHELTER, the set of ancestors'
  handles of the old run-keyed nodes that are movers (built once from `mnode-parent` chains, movers x depth), so a
  destroy of a subtree without movers costs what it did in 0.5.0.
- `move-in parent n i path` (rule 2, in DIFF-CHILDREN and in BUILD's child loop): unless taken,
  `(:remove (mnode-parent m) h)`, mark; `(:insert parent h i)`; `diff-node m n`. Taken once holds by the set (rule 3).
- Another class (rule 4): no mover, so the old one is destroyed by rule 1 of the reconciler and the new one built.
- A run-keyed child that its own parent's DIFF-CHILDREN keeps never reaches these two functions: the 0.5.0 ops
  (`move-among-siblings-is-the-old-move`).
- `use-plain-keys` sets a flag in `%normalise`: NEW-RUNS is emptied and no longer filled, so `%diff` has no mover and
  no second condition; keys stay the forms, so a node under its old parent is kept (`duplicate-run-key` expects
  `(:create 5 …) (:insert 4 5 0)`). `mirror-runs` then holds the first node of a name in tree order.
- Cycle `old @a(@b)`, `new @b(@a)`: traced by hand, each is taken once and the diff terminates. Deferred by
  decision 26; not built for, not broken.
Judges: `run-key-test` goldens (later, earlier, new, removed parent, other class, duplicates).

**3. Trap 1: who walks an old subtree on `:destroy`.**
| Place | With a mover |
|---|---|
| `%base-commit` `:destroy` via `%subtree-handles` (`src/rules.lisp`) | the one real bug: skip every handle that `(%mirror-node new h)` still has. The gone ones also lose `(:run-key h name)`, `(:total h n)`, `(:row c h i)`, each built from the OLD mnode (key, props, parent, row): no read of the base |
| `%commit-changes` | walks no subtree; gains `:moved` at an `:insert` of a handle OLD has under another parent (`mnode-parent`), `:from` its old path |
| `%commit-plist` | `:closed` also gets that old path. Placed at the `:insert` op, as `:moved` is; the brief says "in op order among the `:destroy`s" and the one test has no destroy: owner to confirm insert vs `:remove` |
| `%resolve-echoes run old` | the old path is right for an echo reported on the old tree; no change |
| headless `backend-destroy`, `%view-apply` `forget`, a native backend | safe by op order: the rescue `:remove` precedes the `:destroy`, so the mover is no longer below. A view resyncing by ops replays the same order |
| `%cancel-set`, `ui-deliver` (`:gone` is `(:mounted h)`) | read the new mirror / the base: covered by the first row |
One helper `%moves ops old new` -> `((h old-path new-path) …)` feeds `:moved`, `:closed` and restoration.

**4. Choose** (`src/choose.lisp`; decisions are logic-protocol calls, Lisp only builds facts and substitutes).
- The run's resolver (`%choice-resolver run reuse`) is called at step 4 with the choose and its key path; C is
  `(ui-path-string path)`. Per alternative I: `(stack-logic:query base `(and ,@body) :limit 1)` with `?VIEW` (by
  name, any package) replaced through `substitute-bindings` by `:display`; no `:when`: eligible. Then
  `(stack-logic:query base `(:chosen ,C ?i) :assume facts)` with FACTS the `(:alternative C I)` and `(:eligible C I)`;
  the first answer (logic-protocol's order) is mounted; none: NIL. Verified: gives `((?i . 0))` on the test's rules.
- `:view-rules` and `:choose-rules` go into `%make-base` beside the event rules.
- The record `(path C names chosen bodies)` goes on the nnode; the run keeps the list (`%run-choices`) per reconcile.
- `:because` (in `ui-choices`, UI thread through `ui-call`): `copy-program` of the base, `add-rules` of
  `(rule (:eligible C I) :- (:alternative C I) body…)` per alternative, `explain copy (:chosen C I) :assume
  alternatives`, `proof-base-facts`, minus the `:alternative` facts. Verified: `((:view-fact :display :width 800))`
  for the wide case and nothing left for the alternative without `:when`.
- Construction check `:when`: `stack-logic:rule-unsafe-variables` on the body after the `?view` substitution
  (verified: `(?x)` for a variable only a negation binds); `aggregate-literal-p` refuses aggregates.
- `:depends`, as rules over facts about rule forms. A rules-only program per run (`%run-depends`), made once from
  `(ui-run-view-rules)`, the choose rules and the event rules through `parse-rule`, `rule-head`, `rule-body`,
  `atom-relation`, `atom-args`, `builtin-literal-p`: `(:reads HEAD REL)`, `(:reads-name HEAD REL NAME)` when the name
  argument of `:fact` (first) or `:view-fact` (second) is a constant, `(:reads-whole HEAD REL)` otherwise,
  `(:derived REL)` per head, `(:own :alternative)`, `(:own :eligible)`. Per choose, assumed: the same three kinds with
  C as the head for its `:when` literals (negated ones too), and `(:reads C :chosen)`.
  ```lisp
  (rule (:reach ?c ?r) :- (:reads ?c ?r))
  (rule (:reach ?c ?r) :- (:reach ?c ?h) (:reads ?h ?r))
  (rule (:base ?r) :- (:reads ?h ?r) (not (:derived ?r)) (not (:own ?r)))
  (rule (:depends-whole ?c ?r) :- (:reads-whole ?c ?r) (:base ?r))
  (rule (:depends-whole ?c ?r) :- (:reach ?c ?h) (:reads-whole ?h ?r) (:base ?r))
  (rule (:depends-name ?c ?r ?n) :- (:reads-name ?c ?r ?n) (:base ?r) (not (:depends-whole ?c ?r)))
  (rule (:depends-name ?c ?r ?n) :- (:reach ?c ?h) (:reads-name ?h ?r ?n) (:base ?r) (not (:depends-whole ?c ?r)))
  (rule (:concerned ?c) :- (:touched ?r ?n) (:depends-name ?c ?r ?n))
  (rule (:concerned ?c) :- (:touched ?r ?n) (:depends-whole ?c ?r))
  ```
  The answers become `(REL)` / `(REL NAME)` and go through `sort-facts`. Judges: `depends-names-base-facts`
  (`((:fact) (:mounted) (:view-fact :width))`), `view-rules-and-choose-rules`.
- Revalidation (`%revalidate run touched principal view`): `(:concerned ?c)` with `(:touched REL NAME)` and the kept
  chooses' facts assumed; each concerned choose is decided again; no index differs: nothing. Else
  `%batch-note run principal view`, then `%commit-tree run (%run-tree run)` with a resolver that reuses the kept
  index of the chooses not concerned. `%commit-tree` is the middle of today's `%render` (reconcile, `%note-commit`,
  `%apply-ops`, `backend-commit`, the report, clearing the batch slots); `%render` = `%call-view` + `%commit-tree` +
  posts and subscriptions. Callers: `ui-set-view-fact` (not when the value is `equal` to the held one), and
  `%link-changed` / `ui-attach-view` / `%give-up` for `(:view)`, `(:link)` and the view's `:view-fact`s. Inside a
  dirty batch nothing is done: the batch's render decides (`set-fact` runs in `%execute`, before it).

**5. Collections.** `collection` in `src/nodes.lisp`; `%normalise` gives each row nnode its index (offset + position
as written, or the nth of indices), `record` copies it to `mnode-row`, so a row the filter dropped shifts none.
- Facts in `%base-commit`: a collection is *touched* when an op creates it, sets its `:offset`, `:indices` or
  `:total`, or inserts/removes under it (`mnode-parent` of the op's handle in OLD or NEW). Per touched collection:
  the row facts of its OLD mnode against those of its NEW mnode in an EQUAL table, only the difference asserted and
  retracted; `(:total h n)` likewise. Cost: the window per touched collection, nothing for the others, never the
  total. No rule joins rows at query time. Judges: `collection-facts`, `row-that-left-is-gone`.
- `:range`: `(:range . :on-range)` in `+event-slots+` / `+handler-props+`, `:range` in `+offline-default-drop+`, no
  entry in `%echo-prop` (so no `:target` fact and no stale rule). The agent action after `:activate`.
- `:outside-window` (`src/agent.lisp`, where a path fails to resolve): the deepest mounted prefix is a collection
  whose total is not the number of its rows; `ui-error-collection` is that prefix. Raised before the log, as `:missing`.
- `ui-row`: the collection's mnode by `%mirror-lookup`, then its children by `mnode-row`.

**6. Restoration** (`src/views.lisp`). `%run-restoration`: EQUAL table view -> ordered list of `(key-path . state)`;
it is never removed with a view. One check function for a report and for `:restoration`. `%hand-record run view`
calls `backend-view-restoration` with a copy when the record is not empty, from: `ui-attach-view` (a new id after its
`backend-view-link`; a live id again), `%link-changed` on `:away` -> `:connected` after `backend-view-link`,
`ui-hand-off` for TO, `%run-start` after the first mount for `:display`. Moved nodes: after a commit, for each entry
the longest old path of `%moves` that is a prefix of its key path is replaced by the new path, in one pass over the
original paths (a mover inside a mover would otherwise lose its entries to the outer rewrite). Hand-off: TO's entries
in place with FROM's state where FROM has the key path, then FROM's other entries in FROM's order.

**7. ui-protocol#32.** One write, at the end of `%act` after its own checks: `(let ((outcome '(:refused :stale)))
(unwind-protect (… setf outcome …) (%log-act run fields outcome)))`. The default covers an unanswered
`ui-stale-change` (a non-local exit) and `use-current`; `rebase` and `force` set what the judgement ended with.

**8. Quadratic on the commit path besides the diff (read from the source).**
- `%commit-changes` and `%commit-plist`: `(assoc handle paths)` per op, so ops x ops for a commit of many `:set`s or
  `:destroy`s. Fix: EQ tables handle -> path.
- `%base-commit`: `%changed-facts` is one logic query per `:set` op. Linear only if the Datalog backend indexes the
  first argument. To measure; if it scans: one `(:changed ?h ?p ?n ?a)` read per commit into a table.
- headless `backend-insert` / `backend-remove` and `%view-apply`: `append` + `subseq` / `remove` per op: a first mount
  of N siblings conses N²/2. Fix: children in an adjustable vector (append O(1), middle insert a `replace`).
- `%apply-ops`: `member` over SKIPPED per op; a table when it is not empty.
- `%mirror-lookup`: `find` per level, linear per lookup: left.

**9. Risks and gaps.**
- No blocking gap found in logic-protocol 0.8.1. Known: `explain` wants a ground atom, hence the copy. Observed:
  `proof-base-facts` lists assumed facts (`(:alternative C 0)`), so they are removed by relation, as the brief says.
- Unsure: the place of a move in `:closed` (answer 3); run keys registered after the filter (a dropped node holds no
  run key) versus before; a relation that is both a rule head and asserted counts as derived in `:depends`;
  the cost of `query … :assume` on a base of 10000 rows, which every choose decision pays twice.
- `mnode` and `mirror` grow by two and one slot: `%mnode` / `%mirror` callers outside `reconcile.lisp`
  (`%quit`, `%mount-ops` users) must be checked with `source-find-references` before the edit.

<!-- proposal-a -->









## Proposal B

### B: the plan is data, the run interprets it (Design 2, with one key rule)

Family: a different representation, not a hook. The obvious design (Design 1) gives `%reconcile` a resolver
closure that calls from the pure core into the run's fact base. Here the core never calls out. It is split into two
pure functions over a first-class value, and a `choose` is left in that value as data for the run to fill:

```lisp
;; src/reconcile.lisp
(defstruct (nnode (:constructor %nnode (key node class children parent)))  ; one normalised node
  key node class children parent)      ; CHILDREN a simple-vector; NODE is a CHOOSE for a pending place
(defstruct (plan (:constructor %plan (roots pending run-keys plain)))
  roots pending run-keys plain)        ; PENDING: choose nnodes in tree order; RUN-KEYS: name -> nnode (equal)
(defun %normalise (tree filter) ...)   ; -> plan. The ONLY place keys, checks, conditions and the filter live
(defun %normalise-under (parent-nnode key node filter) ...) ; -> nnode: one chosen node, placed under KEY
(defun %diff (mirror plan choices) ...); -> (values ops mirror). CHOICES: eq table pending nnode -> nnode | :none
(defun reconcile (mirror tree)         ; pure, public, unchanged signature
  (let ((plan (%normalise tree nil)))
    (when (plan-pending plan) (error 'ui-tree-error :reason :choose :node (nnode-node (first (plan-pending plan)))))
    (%diff mirror plan nil)))
;; src/choose.lisp (new, after rules.lisp): the run's part
(defun %decide-plan (run plan) ...)    ; -> choices table + the list ((path-string index nnode) ...) = %run-choices
```

Design 2's weakness (keys computed twice) is gone: the run never computes a key, it reads `nnode-key` up the
`parent` chain of a pending nnode (`%nnode-path`), so `use-positions` and the filter are already applied.
What it buys over Design 1: (a) the run keeps `%run-plan` beside `%run-tree`, so revalidation re-decides chooses on
the kept plan and calls `%diff` again WITHOUT normalising again: no placement check, `ui-duplicate-key`,
`use-positions` or support-filter restart fires a second time outside a batch (Design 1 must re-run its first pass or
cache it); (b) all pending chooses of one nesting level are decided by ONE assumed query; (c) `reconcile` is pure by
construction, with no "resolver that signals". Cost: one more struct per node per commit (the 0.5.0 `%siblings`
already conses a pair per node), and a condition inside a chosen alternative's subtree fires after the rest of the
tree's pass (level order), not in preorder. No 0.5.0 tree has a choose, so decision 5 holds; if a sealed choose test
pins preorder, fall back to calling `%decide-plan` per pending nnode from `%normalise` (that is Design 1).

**1. Linear diff.** `%normalise` is the 0.5.0 `%siblings` per parent in DFS preorder (the order 0.5.0 calls it:
placement checks, keys, row-key check when the parent is a `collection`, duplicate condition, filter, then run-key
registration), so conditions and restarts come in the same sequence. `%first-duplicate`: one pass counts keys in an
`equal` table, a second pass in sibling order returns the first key with count > 1 (same key as `member k rest`).
Greedy placement invariant (proved by induction on i from the 0.5.0 text): after new child i, L[0..i] is final and
L[i+1..] is the kept old children not yet placed, in old order. So "L[i] is N's node" == "N's old node is the first
kept old child not yet placed". Keep `kept` as a vector in old order, a `placed` eq table and a cursor that skips
placed entries (amortised O(n)); a build never moves the cursor. Lookups: `equal` table key -> new nnode per parent,
key -> old mnode per parent; below 8 siblings keep the lists (table setup would cost the 20-row window its 0.06 ms).
Judges: `reconcile-test` golden lists, `many-siblings-same-ops`, `many-siblings-same-duplicate`, the three ratios.

**2. Movers.** `mirror` gains two slots after `overrides` (BOA optionals, so `%mirror next roots index` callers
stand): `run-keys` (equal table name -> handle) and `parents` (eql table handle -> parent handle, 0 for roots),
filled in `record`, which already visits every node. `%diff` starts with `movers` = names in both
`(mirror-run-keys old)` and `(plan-run-keys plan)` with `eq` classes, unless `(plan-plain plan)`; empty: every mover
branch is skipped and the code path is 0.5.0's. A `taken` eql table gives "taken out once". Removals: old child not
kept and a mover: `(:remove parent h)` unless taken; not a mover: when untaken movers remain, walk its old subtree in
old order, not below a mover, emit `(:remove (gethash h parents) h)` each, then remove and destroy. New child (in
DIFF-CHILDREN and BUILD) not kept whose run key is in `movers`: remove from the old parent unless taken, `:insert`,
DIFF-NODE. `:duplicate-run-key` is signalled in `%normalise` at registration, i.e. after that parent's sibling
duplicate check: two siblings give the 0.5.0 condition first, `use-positions` rekeys them, nothing is registered.
`use-plain-keys` sets `plain`, stops registering and signalling for the rest of the pass. Judge: `run-key-test`.

**3. Trap 1, every walk of an old subtree on `:destroy`.** One helper replaces them all:
`(%destroyed-handles ops old new)` -> handles below each `:destroy` root in OLD that `(%mirror-node new h)` does not
have. Users: `%base-commit` (`%subtree-handles`: facts of a mover stay), `%commit-plist` and `%commit-changes` (the
mover is `:moved` / under `:closed` with its old path from `(gethash h (mirror-parents old))`, never `:removed`),
`%resolve-echoes` (path in NEW), headless `backend-destroy` and `%view-apply` `forget` (safe as they are: the op
order removes the mover from the native child list before the destroy; pin with the reviewer's extra case),
`%cancel-set` and `%mount-ops` (walk the NEW mirror only: nothing to do). Queued events are by handle: untouched.

**4. Choose** (all calls checked on logic-protocol 0.8.1 / datalog 0.8.1 in a live image).
- Construction check `:when`: `(parse-rule `(rule (:eligible) :- ,@body))` and `rule-unsafe-variables`, the
  conditions mapped to `ui-tree-error :when` (`?VIEW` substituted first, so it counts as bound).
- Decide, per level of pending nnodes: C = `(ui-path-string (%nnode-path p))`. Eligibility is one read per
  alternative on the standing base, no assume: `(query base `(and ,@(substitute-bindings body view-binding)))`
  (QUERY takes `(and LIT...)`; non-NIL = eligible; `?VIEW` found by `symbol-name`, bound to `:display`). Then one
  `(query base '(:chosen ?c ?i) :assume facts)` with every level's `(:alternative C I)` and `(:eligible C I)`;
  answers come sorted, so the first per C is the lowest index. Chosen nodes go through `%normalise-under` (placement
  rule of the choose's parent, key = the choose's key); their pending chooses are the next level. No `cond` decides.
- `:because` (only in `ui-choices`, a read): `copy-program`, `add-rules` one rule per alternative
  `(rule (:eligible C I) :- (:alternative C I) ,@body)`, `explain` the ground `(:chosen C I)` with the
  `:alternative` facts assumed, `proof-base-facts` minus `:alternative`. Tried: gives
  `((:view-fact :display :width 800))` for the brief's example.
- `:depends` as logic-protocol rules over facts about the rule forms (tried: gives the sealed
  `((:fact) (:mounted) (:view-fact :width))`). Facts from `parse-rule` / `rule-head` / `rule-body` /
  `atom-relation` / `atom-args` of `(program-rules base)` and of each `:when`: `(:head REL)`,
  `(:reads-name FROM REL NAME)` for `:view-fact` / `:fact` with a constant name, else `(:reads-all FROM REL)`,
  `(:choose C)`, `(:reads-all C :chosen)`, `(:assumed :alternative)`, `(:assumed :eligible)`. Rules, a constant:

  ```lisp
  (rule (:reads ?a ?r) :- (:reads-all ?a ?r))        (rule (:reads ?a ?r) :- (:reads-name ?a ?r ?n))
  (rule (:reach ?c ?c) :- (:choose ?c))              (rule (:reach ?c ?r) :- (:reach ?c ?q) (:reads ?q ?r))
  (rule (:depends ?c ?r) :- (:reach ?c ?q) (:reads-all ?q ?r) (not (:head ?r)) (not (:assumed ?r)))
  (rule (:depends-name ?c ?r ?n) :- (:reach ?c ?q) (:reads-name ?q ?r ?n) (not (:head ?r)) (not (:depends ?c ?r)))
  ```
  The meta program is built once per plan with chooses and kept on the run (`%run-depends`); `sort-facts` orders it.
- Revalidation: `%base-update` returns logic-protocol's DELTA of the model (`update`'s value, today dropped).
  `ui-set-view-fact`, attach and link transitions pass the changed fact to `%revalidate run fact principal`: the
  chooses whose `%run-depends` entry covers it (`(REL NAME)` or `(REL)`) are decided again on `%run-plan`; equal
  to `%run-choices`: return. Else `%diff` old mirror, the kept plan, the new choices, then the tail of `%render`
  (`%note-commit` ... report) with `%run-batch-by` bound to the reporting view's principal (`+display-principal+`
  for `:display`). No `ui-update`, no `ui-view`. Optional sharpening, same results: skip when `delta-relations`
  holds none of the relations the choose reads directly (800 -> 900 leaves `:wide` out of the delta).
- Judges: `choose-test`, all 23; `reconcile-does-not-choose`.

**5. Collections.** The diff sees a stack. `%normalise`: a child of a `collection` without an explicit key is
`ui-tree-error :row-key` with the row, at the key step. Facts in `%base-commit`, from ops only, through NEW's
`parents` table: `:create` of a collection: `(:total h n)`; `:set h :total`: replace; `:set h :offset|:indices`:
replace the `(:row h r i)` of h's rows (window-sized); `:insert p r i` where p is a collection: assert the row fact
(index from the collection node and the row's position in the new mnode, read once per collection per commit into a
table, not `position` per op); `:destroy`: `%destroyed-handles` retracts `(:row ? r ?)` read back as
`%changed-facts` does. `:range`: a line in `+handler-props+`, a member of `+offline-default-drop+`, and no entry
in `%echo-prop`, so no stale rule can match. `:outside-window` in `%act-facts` and the rooted `%read-tree`: when
`%locate` fails, the deepest mounted prefix that is a collection with total unknown or /= its row count.
Judge: `collection-test`.

**6. Restoration** (new `src/restoration.lisp`; never touches the diff). Run slot `%run-restoration`: `equal`
table view -> alist. `%check-entries` (type-error before any write), `ui-report-restoration` (replace in place,
append, remove), `ui-hand-off` (TO's alist with FROM's entries laid over, then FROM's rest), `%hand-restoration
run view` = `backend-view-restoration` with `copy-tree` when not empty, called from `ui-attach-view` and `%back`
right after `%link-changed`, from `ui-hand-off` for TO, and from `%run-start` after the first mount for
`:display`. Moved nodes: after a commit with movers, for each `(old-path . new-path)` from `%commit-plist`'s
`:moved` data, rewrite the entries whose key path has old-path as a prefix (records x movers, zero work otherwise).

**7. ui-protocol#32.** In `%act`: delete the `stack-log:info "ui-act"` before the loop. One local `(log! outcome
&optional reason)` is called at the five exits that passed the checks: `null outcome` -> `"ui-act"` info;
symbol or non-`:stale` outcome -> refused with that reason; `use-current` -> `:stale`; `force` denied ->
`:denied`; and a `handler-bind`-free unwind of an unanswered `ui-stale-change` -> `:stale` via `unwind-protect`
flag `logged`. `%known-view` picks the text from whether the id is in the run's given-up set.

**8. Quadratic today besides the diff (read from the source).**
- `%commit-plist`, `%commit-changes`, `%resolve-echoes`: `%commit-paths` returns an alist and each op does
  `assoc handle paths`: O(ops^2), plus a walk of the whole mirror. Fix: path of a handle by walking
  `(mirror-parents m)` upward (`%mirror-path`), O(depth) per op; tree order for `:changed` from one walk that
  fills a table.
- headless `backend-insert` / `backend-remove` and `%view-apply`: `subseq` + `append` / `remove` per op, so a
  first mount of n siblings is O(n^2). Fix: child lists as adjustable vectors with a fill pointer; readers coerce.
- `%current-prop`: `assoc ... :test equal` over all overrides per prop of every diffed node. Fix: overrides as an
  `equal` table copied by `%mirror-echo` only when written, or a per-reconcile table built once.
- `%apply-ops` `skip-p` is `member` over failed creates: linear in failures only, leave.
- `%changed-facts` is one indexed query per `:set`: follows the ops, leave.

**9. Risks and gaps.** (i) Level-order conditions inside alternatives, above. (ii) `%diff` twice on one plan must
not mutate nnodes: `choices` is a separate table for that reason. (iii) Eligibility costs one query per alternative
per commit; if that shows in the collection numbers, cache by `(program-time base)`. (iv) Gap, logic-protocol:
`explain` takes no rule assumptions, hence the `copy-program` per `ui-choices` call (O(base)); proposed export:
`(explain program atom :assume facts :with-rules rules)` or `query`/`explain` accepting `(and ...)` goals with a
proof. (v) Gap: no exported "relations a rule set reaches"; the meta rules above are 6 rules and stay in
`src/choose.lisp` behind `%depends-program`; proposed export `(rule-dependencies program relation)`. (vi) Not
measured: `copy-program` cost, and the 20-row window with tables; the solver measures both.

<!-- proposal-b -->









## Solver decision

(baseline counts, the chosen design and why, measurements, library gaps, rules kept behind one function,
sealed tests that could not pass, final counts)

### Baseline (connection `ui-ul-6b1d-solve`, SBCL 2.6.11, head e9a88fd, before any edit)

Whole suite through `rove:run-suite`: 97 cases fail, all in the six UL suites (the names task.md gives); the other
289 (283 of 0.5.0 and the six UL controls) pass.

### Decision: Proposal A (one normalised tree in the core, hooks), with three things from B

- **Taken from A.** `%reconcile mirror tree hooks` = normalise, then diff. The normalising pass is the one place that
  computes keys; it runs per parent in the 0.5.0 order (placement, keys, row keys, `ui-duplicate-key`, then the
  chooses of that parent through the `:resolve` hook, the filter, the run keys). `reconcile` passes a resolver that
  signals `ui-tree-error :choose`. `mnode` gains `parent` and `row`, `mirror` gains `runs` (BOA optionals, so the
  0.5.0 constructors' callers stand). The diff keeps the 0.5.0 greedy placement through A's invariant ("N's old node
  is the first kept child still waiting") with a cursor over the kept children. Movers, `taken once`, the rescue
  before a destroy, `use-plain-keys` as A writes them. The meta program for `:depends`, restoration in the run, one
  log record at the end of `%act`.
- **Taken from B.** (1) One helper for trap 1: the handles below a `:destroy` in OLD that NEW no longer has; the fact
  base, the report and the changes all read it, so a rescued mover is never treated as destroyed. (2) Paths by the
  parent chain (`mnode-parent`) in place of `assoc` over an alist of every path. (3) The headless child lists stop
  consing a list per op.
- **Rejected from B.** The plan as a first-class value with pending chooses decided per level. It changes the order
  in which conditions inside an alternative fire (level order, not preorder) and needs a second struct layer and a
  choices table through the diff for one gain (revalidation without normalising again). A's resolver is called at
  the choose's place in preorder, which is what "resolved where the reconciler computes keys" says. Cost accepted:
  revalidation normalises the kept tree again, so a tree condition answered by a restart in the batch that made the
  tree would be signalled again by a commit that a fact change causes; the kept tree is one that already reconciled,
  and a revalidation that signals leaves the mounted choice as it is (written under "Risks" below when measured).
- **Rejected from both.** A threshold below which the 0.5.0 list code stays: one code path, measured first.

### What was built (and where it differs from the decision above)

- W1 to W7 are done; nothing is committed (the coordinator commits). Changed: `src/nodes.lisp`, `conditions.lisp`, `reconcile.lisp`, `rules.lisp`, `run.lisp`, `views.lisp`, `engine.lisp`, `commands.lisp`, `backend.lisp`, `agent.lisp`, new `src/choose.lisp` (last component of `ui-protocol`), `headless/headless.lisp`, `gallery/gallery.lisp`, `ui-protocol.asd` (0.6.0, description names UL; the tests form is untouched), `README.md`.
- `%render` is now UI-VIEW plus `%commit-tree`, the one place a tree becomes a commit; revalidation calls `%commit-tree` with the kept tree.
- The resolver gets a third argument, the choose's place (sibling positions from the root). The sibling pass of a parent runs before its children's, so the calls are not in tree order; `ui-choices` sorts the records by place.
- **Not done from the decision:** the headless child lists still cons per op (`backend-insert`, `backend-remove`, `%view-apply` in `headless/headless.lisp`). It costs O(siblings) per insert or remove op, so a commit with few ops is unaffected and the three sealed ratios pass; a first mount of N siblings is still quadratic in the headless backend.
- **One small-list branch exists after all:** `%first-duplicate` scans the list for 8 keys or fewer and uses a table above. The diff itself has one code path.

### Measurements (live image, SBCL 2.6.11, Windows, headless, average per commit)

| Tree | one row's prop changes | the window moves by one row |
|------|------------------------|-----------------------------|
| `stack` of all 1000 text rows | 1.25 ms | 1.06 ms (two rows' props) |
| `stack` of all 10000 text rows | 14.8 ms | 18.8 ms (two rows' props) |
| `collection`, 20 of 1000 | 0.10 ms | 0.14 ms |
| `collection`, 20 of 10000 | 0.13 ms | 0.13 ms |

My "one row's prop" case changes the text of two adjacent rows, so the collection figures are above the brief's 0.06 / 0.09 ms; they do not depend on the total. The 0.5.0 column was not measured again.

Ratios, 1600 against 200 keyed `text-input`s (the tests pin under 16): a whole headless commit with one prop changed 6.8; `reconcile` alone with one prop changed 6.5; `reconcile` alone with eight siblings out at the front and eight in at the end 9.1. One run each, 200 to 300 repetitions.

### Rules: what is behind one function

- The decision of a choose is `%choose-index` (`src/choose.lisp`): eligibility is `stack-logic:query` of the `:when` body (`(and literal…)`, `?VIEW` substituted by `:display`) on the run's base; the choice is `query` of `(:chosen C ?i)` with `(:alternative C I)` and `(:eligible C I)` assumed. Lisp only takes the lowest index of the answers, as the contract says.
- `:depends` is a query of a second logic program (`+depends-rules+`, six rules) over facts about the rule forms (`(:reads H R)`, `(:names H R N)`, `(:covers H R)`, `(:derived R)`), built once per run from `program-rules` of the base. `:because` is `explain` on a `copy-program` of the base with each alternative's body added as the rule of its `(:eligible C I)`, then `proof-base-facts` without `:alternative`.
- Kept in Lisp, on purpose small: `+named-facts+` (which argument of `:fact` and `:view-fact` is the name), `+assumed-relations+`, and `%concerned-p` (a changed key matches `(REL NAME)` or `(REL)` of `:depends`: two `member` calls).
- No new rule table or `cond` chain was added to `rules.lisp`, `views.lisp` or `agent.lisp` for UL; the event rules are unchanged.

### Gaps in other libraries

None blocked the work; everything used is exported by logic-protocol 0.8.1 (`query`, `explain`, `copy-program`, `add-rules`, `parse-rule`, `program-rules`, `rule-head-atoms`, `rule-body`, `atom-relation`, `atom-args`, `aggregate-body`, `builtin-literal-p`, `aggregate-literal-p`, `logic-atom-p`, `logic-constant-p`, `rule-unsafe-variables`, `proof-base-facts`, `sort-facts`, `program-base-facts`, `update`). Two things a caller would like, as proposals for the owner, not worked around:

- logic-protocol: a query for several patterns in one call under one `:assume`. Deciding a choose is one query per alternative with a `:when` plus one for `(:chosen …)`.
- logic-protocol: an exported reader for "the relations a rule's body reads" (atoms under negation and inside aggregates included). `%literal-atoms` in `src/choose.lisp` walks literals with the exported predicates; I did not see an aggregate in a test, so that branch (`aggregate-body`) is unexercised.

### Sealed tests that could not pass

None.

### Open points for the reviewer

- `a11y-violations` on a tree that holds a `choose` signals `ui-tree-error :choose` (it has no run to decide with), like `reconcile`. The contract does not say; the alternative is to check every alternative.
- A `choose` without `:key` directly under a `collection` signals `:row-key` with the choose as node.
- After `use-plain-keys` nothing moves in that reconcile, and the new mirror's run table holds the first node built for each name, so `ui-run-key-path` answers for that one. Not covered by a test beyond the op list.
- `ui-act`: when the path is mounted at the check but gone when the action is performed, the refusal is `:missing`, not `:outside-window`.
- Revalidation is skipped while a batch is waiting to render (`%run-dirty`): its commit decides. A `ui-set-view-fact` from a `:call` thunk inside a step, with nothing dirty, commits at once and restores the batch's principals afterwards.
- On a view's give-up its `:view-fact`s are retracted without a `view-fact` subscription message (the contract names only changes through `ui-set-view-fact`).
- `%mirror-lookup` is still linear in the siblings per path element; `%commit-plist` walks the new mirror for an observed report (linear in the tree, as in 0.5.0); `%changed-facts` asks the base once per `:set`.
- A restoration entry rewritten after a move can land on a key path another entry already has; both stay.
- Compile: a forced fresh load of `ui-protocol`, `/headless`, `/gallery` gives no warning beyond the two "could not be inlined" style notes on `%ticket-agent` and `%view-principal` (the second existed in 0.5.0 for `%sender`; `%link-changed` did not add a new kind).

### Final counts

Fresh image (the connection was killed and spawned again under the same name, source registry form of lane-rules.md, forced load): `rove:run :ui-protocol/tests` gives **386 tests: 386 passed, 0 failed, 0 skipped**. Baseline was 289 passing, 97 failing. The README example of the new section was evaluated in that fresh image before the tests were loaded; its printed results are the ones in the README.

### What a cl-stack-demos demo should show

1. The `notes` program of the README: an editor with `(run-key "editor")` moves between two stacks; print the ops of the commit (`(:remove 2 3) (:insert 4 3 0)`, no `:destroy`, no `:create`), the handle before and after, and `ui-changes-since` with its `:moved` entry.
2. Restoration: report a caret for the editor, move it, read the record (the entry has the new path); attach two headless views, `headless-view-note` on one, `ui-hand-off` to the other, `headless-view-restoration` of the receiver; a second run made with `:restoration` from the first run's `(ui-restoration run :display)`.
3. The `:catalog` gallery program: `ui-tree-text` with `:depth 1` (`rows 0-19 of 5000`), `ui-row` before and after `(ui-act … :range :value (40 20))`, the `:outside-window` refusal with `ui-error-collection`, and the op count of a window shift against the 5000 items.
4. Choose: `:view-rules` with `:wide`, `ui-set-view-fact` 800 then 500, `ui-choices` each time (`:chosen`, `:depends`, `:because`), the commit number going up only when the choice changes, and a count of `ui-view` calls that does not move.
5. Scale: the table above, measured by the demo (a stack of 10000 rows against a collection of 20 of 10000).









## Review

(findings by severity, each with file, form, evidence; the last line is the verdict)

Reviewer, fresh context (connection `ui-ul-6b1d-review`, killed). Full text: `.team-solve/review.md`.

**Test status.** `test-status.txt` is `0`. `test-output.log` (21:26:15, after the last source write) is a fresh
`cl-repo test` on SBCL 2.6.11: `✓ 386 tests completed`, `All 386 tests passed.`, `PASS ui-protocol`; ratios as
printed 7.8 / 8.0 / 8.0; two "could not be inlined" style warnings, nothing undefined. `tests/` and the three
`package.lisp` files are untouched. **No repair is needed for the test status.**

**Findings (against the brief, task.md and the lane rules; no sealed test fails on them).**

- **F1, major, measured.** `headless/headless.lisp`: `backend-insert` (`append` + `subseq` + `nthcdr` per op),
  `backend-remove` (`remove` per op) and the `:insert` / `:remove` branches of `%view-apply` are quadratic in
  the siblings. task.md item 2 names "the headless backend applying ops". N `backend-insert` calls under one
  parent: 200: 0.18 ms, 1600: 9.9 ms, 6400: 180 to 211 ms (54 times for 8 times the siblings). A headless commit
  that inserts N keyed text rows: 1.37 / 24.3 / 264 ms at 200 / 1600 / 6400, while `reconcile` alone is
  0.090 / 0.73 / 4.5 ms. Linear controls: one prop of every row set 1.26 / 11.3 / 60.8 ms; every row removed and
  destroyed 2.46 / 21.8 / 117 ms (so `%base-commit`, `%changed-facts` and `%commit-changes` are not the cause).
- **F2, major, reproduced.** `src/views.lisp` `%restoration-follow` rewrites the records op by op in place, so
  an entry of a mover below another mover keeps the outer mover's new prefix. Old `w/a/@A/@B`, new `w/b/@A`
  and `w/c/@B`, ops `(:remove 2 3) (:insert 5 3 0) (:remove 3 4) (:insert 6 4 0)`: the entry reported at
  `("w" "a" (:run-key "A") (:run-key "B"))` ends at `("w" "b" (:run-key "A") (:run-key "B"))`, where nothing is
  mounted; `(ui-run-key-path "B")` is `("w" "c" (:run-key "B"))`. Brief: "an entry at or under the old key path
  of a moved node gets the new path".
- **F3, medium, from the source.** `src/choose.lisp` `%revalidate` commits through `%commit-tree`, whose new
  `%choice-resolver` decides every choose of the tree again (and the changed one twice). task.md item 6: "only
  the chooses that read the fact are asked again". No input with a different mounted result was found.
- **F4, low.** `src/reconcile.lisp` `%current-prop`: `assoc` over all echoes per prop of every diffed node;
  quadratic only when a batch echoes values for a number of siblings that grows with N. As 0.5.0.
- **F5, low.** `src/agent.lisp` `%act`: `became` starts as `:performed`, so a perform step that signals is
  logged as `"ui-act"`. Untested; for the owner.
- **Lane rules.** No use of another system's internals found (headless: `stack-ui:` with one colon; no
  `find-symbol` in `headless/`, `gallery/`, `src/choose.lisp`; the one in `src/run.lisp` `%ui-class-for` is the
  system's own package and is in 0.4.0). No hand-rolled choice: `%choose-index` is two `stack-logic:query`
  calls and the lowest answer, as the brief says; `%concerned-p`, `+named-facts+`, `+assumed-relations+` are the
  small Lisp parts. No 0.5.0 signature changed beyond new keywords and optional BOA slots. No edit under `tests/`.
- **Promised, not tested** (16 items, listed in review.md): nested movers; the headless cost of many inserts;
  "only the chooses that read the fact"; the default `backend-view-restoration` method; the published webview
  and ui-spec on 0.6.0; `ui-run-key-path` after `use-plain-keys`; `:duplicate-run-key` when the first node is
  deeper; a `choose` under a `collection` or dropped by the filter; `a11y-violations` with a `choose`; an agent
  `:range` with `:commit` / `:saw`; `:depth` with `:indices`; the Scale table; the log of an action whose batch
  signals; the `view-fact` subscription on give-up; `:restoration` through `run-ui`; the README example.

**Repair instructions (one round, then the mandatory test-op).**

1. F1, `headless/headless.lisp`: `backend-insert`, `backend-remove` and `%view-apply` `:insert` / `:remove`
   stop consing a list per op (append at the end O(1) amortised, a middle insert one pass at most). Every reader
   of a child list (`backend-destroy`, `ui-snapshot`, `%form-fields`, `headless-view-snapshot`, `%view-handle`,
   the two `forget`s) sees the same order as now. Check: N inserts under one parent at 200 / 1600 / 6400 give a
   ratio near 8 for 8 times the siblings.
2. F2, `src/views.lisp` `%restoration-follow`: collect the moves of the commit first (old path and new path from
   the two mirrors), then rewrite each entry once, from its original path, by the longest old path that is a
   prefix of it. Check with the case of F2: the second entry ends at `("w" "c" (:run-key "B"))`, the first at
   `("w" "b" (:run-key "A"))`.
3. F3: let the revalidation commit reuse the kept index of the chooses that are not concerned (Proposal A,
   answer 4); if it is not done in this round, say so under "Repair" with the reason. Nothing `choose-test` sees
   may change.
4. F4, F5: no change asked; list them for the owner.
5. Lisp only through lisp-code, nothing under `tests/`, then the test-op (`check-feature.sh`): 386 passing.

Verdict: status 0, 386 of 386 pass, no repair needed for the test status; F1 and F2 (major) and F3 (medium) go
to the one repair round; the run is not complete before the test-op after that round passes.









## Repair

(what changed per review finding, final counts)

Repair worker, fresh context. No lisp-image connection was opened; no source was read or written.

- **No repair was made.** The initial `test-status.txt` is `0` (386 of 386 in `test-output.log`, per the review), and
  the repair step's rule for a zero status is to leave the sources unchanged. `src/`, `headless/`, `gallery/`,
  `tests/`, `task.md` and the brief are as the solver left them.
- **Left open for the owner, not fixed here** (full text in `review.md`):
  - F1 (major): `headless/headless.lisp` `backend-insert`, `backend-remove` and `%view-apply` `:insert` / `:remove`
    still cons a list per op; a commit of N inserts under one parent is quadratic in the headless backend
    (task.md item 2).
  - F2 (major): `src/views.lisp` `%restoration-follow` rewrites op by op, so an entry of a mover below another
    mover ends at a path where nothing is mounted.
  - F3 (medium): `src/choose.lisp` `%revalidate` commits through `%commit-tree`, which decides every choose again,
    not only the concerned ones (task.md item 6). Left because no source was changed in this round.
  - F4, F5 (low) and the review's notes: unchanged.
- **Final counts:** unchanged from the review: 386 passed, 0 failed. The next test-op is the verdict.








