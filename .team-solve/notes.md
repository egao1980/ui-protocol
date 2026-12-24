# Ledger: slice UV, several views per run (ui-protocol 0.7.0)

Run: `team-solve-20261224222200`
Lane: `ui-uv-2f8e`, branch `agent/ui-uv-2f8e`, contract head `5e2f131`. Queue item: egao1980/cl-stack#1102.

How to write here: insert a small patch at your own marker or under your own heading. Never overwrite or rewrite
this file, never touch another agent's section. The plan is `.team-solve/plan.md`; the rules are
`.team-solve/lane-rules.md`. The ledger of the previous slice is `.team-solve/archive-ul-0.6.0/` and is not this run's.

Planner's note: the planner read source and tests through lisp-code only and opened no image. The baseline numbers
(433 tests, 40 failing, all in the seven UV suites) are task.md's; the solver confirms them in W0.

## Proposal A

Ideator A (starts from Design 1 of the plan). Insert right after the marker; leave the marker in place.

### Proposal A: the commit log is the source; `ui-resync … :view` is the one function that knows what a view is owed

Layer: all of it in `src/` (protocol); `headless/` only asks through exports. No new export, no new dependency, no
new backend generic function. Read: the brief's UV parts, all seven suites, `run/views/rules/choose/agent/reconcile`
and `headless` through lisp-code. Tried on image `ui-uv-2f8e-ideate-a` (killed): the rule forms of 4 and the policy
requests of 5 give the answers the suites expect on the published logic-protocol and policy-protocol.

**Change to Design 1.** Projecting an old log entry for a subtree later is not exact (a node that left since has no
key any more). So the entry carries the projection, made at the commit with both mirrors at hand, once per distinct
`(mclass . root)` *in use* (views not given up), not per view. Nothing is kept per view or per group outside the log,
and it goes when the entry goes: Design 2's exactness without its group state.

**1. Data.**

- `ui-run`, new slots: `view-class` (symbol, `:full`), `audience-rules`, `view-access` (as given) and `view-policy`
  (`(agent-access-policy view-access)`, made once in `%view-options`, so a bad value is the `type-error`);
  `next-handle` (the one counter); `class-mirrors`: ordered alist `(class . %class-mirror)`,
  `(defstruct %class-mirror mirror tree made)` (MADE: the commit it was made at); `owed`: reported values of the batch
  being made, `((handle prop value source mclass) …)`, last per `(handle prop)`; `extras`: alist `(n . %extra)`, only
  for kept commits that have more than the display's ops; `last`: the entry of the commit just made (the push reads it
  when `:commit-history` is 0); `end-frames`: alist `(view-id . ops)`, non-NIL only inside the end path.
- `%run-commit-log` keeps its shape `(n . ops)`: OPS is what the display was given (`backend-set` ops of reported
  values owed to `:display`, then the reconcile's ops), so 0.5.0's `ui-resync`, `%ops-since`, `%resync-kind` and the
  DROPPED of `%base-commit` read it as before. It now gets an entry for every commit, also with OPS NIL.
- `(defstruct %extra skip mirrors subtrees echoes)`: SKIP, how many leading display-echo ops the log entry has;
  MIRRORS `((class . ops) …)`; SUBTREES `(((mclass . root) . ops) …)`, a key for every root in use at that commit
  (ops may be NIL); ECHOES `((handle prop value audience) …)`, AUDIENCE a list of view ids and `:display`.
- `%view`, new slots: `root`, `transport`, `mclass` (NIL: the run's mirror; else its listed class, decided at the
  attach), `since` (the run's commit at the attach), `pushed` (the commit of the last frame handed to its transport).
- Mirrors and mnodes do not change. `(%mirror-for run mclass)` and its `setf` are the only way to a mirror by class.

**2. One commit** (`%commit-tree run tree &optional decided (class-trees :kept)`; `%render` passes the fresh class
trees, `%revalidate` is not touched and so re-reconciles the kept ones):

1. `%call-view` calls `(ui-view-as program model (ui-run-view-class run))`; `%render` then calls it once per class
   mirror, each inside the same `retry-view` / `use-previous-view` loop (`use-previous-view`: that mirror is kept).
2. `%owed-echoes run`: NIL at once when `(%run-owed run)` is NIL; else one audience query per pending value (4) →
   `%extra` echoes, those with an empty audience dropped.
3. One `%choice-resolver`; `%reconcile` of the run's mirror (with `%support-filter`), then of each class mirror in
   order (no filter), each through `(%reconcile-next run mirror tree filter resolve)`: a shallow `copy-mirror` with
   `next` = `next-handle` only when they differ, and `next-handle` takes `mirror-next` of the result.
4. A commit when `(or ops (some class ops) echoes)`. `%note-commit run parts echoes` (PARTS: `(mclass ops old new)`,
   the run's first): the number, the log entry, the `%extra` (only if a class part, a root in use or an echo exists),
   the projections (`%project ops old new root`, below), one `%base-commit` for all parts, `%restoration-follow` per
   part that has ops.
5. Display: `backend-set` for each echo owed to `:display` on a node of the run's mirror, then `%apply-ops` with the
   reconcile's ops, then `backend-commit` (a headless view asks here and gets its frame, also an empty one, because
   the number moved).
6. `(when (%run-views run) (%push-frames run))`: each connected view with a transport, in attach order, is handed
   `(transport-frame tr run id :ops (%view-frame-ops run view entry) n)`; views a `detach-view` named are given up
   after the loop.
7. The batch reset and the report as today: `committed` stays the reconcile's ops of the run's mirror.

```lisp
(defun %view-frame-ops (run view n ops extra)   ; the ops of commit N as VIEW is owed them; UI-RESYNC folds it
  (append (and extra (loop for (h prop value audience) in (%extra-echoes extra)
                           when (member (%view-id view) audience :test #'equal)
                             collect (list :set h prop value)))
          (cond ((%view-root view) (cdr (assoc (%view-group view) (%extra-subtrees extra) :test #'equal)))
                ((%view-mclass view) (cdr (assoc (%view-mclass view) (and extra (%extra-mirrors extra)))))
                (t (nthcdr (if extra (%extra-skip extra) 0) ops)))))

(defun ui-resync (run commit &key view)
  (%check-ui-thread run 'ui-resync)
  (check-type commit (or null integer))
  (cond ((%run-ended-p run) (values :end (cdr (assoc view (%run-end-frames run) :test #'equal)) (%run-commit run)))
        ((null view) <the 0.5.0 body, unchanged>)
        (t (let* ((v (%known-view run view))
                  (kind (%resync-kind run commit (%view-kept run v))))   ; rule 3, with the view's (:kept K)
             (values kind
                     (if (eq kind :ops) (%view-ops-since run v commit) (copy-tree (%view-mount-ops run v)))
                     (%run-commit run))))))
```

`%view-kept`: the run's kept number for a whole view of the run's mirror (0.5.0 exactly); `(max kept since)` for a
class or a subtree view, because entries before its attach hold nothing for it. `%view-mount-ops`: `%mount-ops` of the
view's mirror, or for a root the creates and inserts of the node there and `(:insert 0 R 0)` (NIL when none);
`%mount-ops` gets an optional mnode for that. `%project ops old new root` (R0, R1: the handle at ROOT before, after):
both NIL → NIL; R0 only, or R0 ≠ R1 → `(:remove 0 R0) (:destroy R0)`, then the mount of R1 if any; R1 only → its
mount; the same → the ops whose node is under R (parent chain, memoised per commit: `:create :set :insert` in NEW,
`:remove :destroy` in OLD); a mover that arrives from outside is its mount, one that leaves gets `(:destroy H)` after
its remove.

**3. Paths.** `%link-changed` is split: `%link-told` (`backend-view-link`, then `transport-link`, then the view
facts) and the rest (restoration, `view-event` messages, `%revalidate`).

- Attach `(ui-attach-view run &key id (class :full) principal root transport)`: type checks (ROOT a proper non-empty
  list or NIL, TRANSPORT a `ui-transport` or NIL); a live id → back, the new keys ignored, no access check; else the
  access check (5, `use-value` gives another root); `mclass` from `(ui-view-classes program)`, asked here; the class
  mirror made if absent (one `ui-view-as`, `%reconcile-next` from `%empty-mirror`, its facts with `(:mirror H CLASS)`,
  `made` = the commit; no commit); the view with `since` = `pushed` = the commit; `%link-told :connected`;
  `transport-frame … :tree mount-ops n`; the rest.
- Away: `%link-told :away`, the rest. Nothing is pushed while away.
- Back `(ui-view-back run view &key commit)` and a send: `%link-told :connected`; with a transport the frame
  `(ui-resync run (or commit pushed) :view id)` answers, `pushed` = n; the rest.
- Detach, timeout: the view leaves the table; `%link-told :detached`; the rest; `%cancel-requests`; its class mirror
  is dropped when no view of the class is left (its facts go, also `(:handler-set …)` of `made`; no commit).
- End, in `%quit`: before the mirror is emptied, `end-frames` ← `(id . removes-and-destroys of what it shows)` per
  connected view (nothing when there is no view); the existing removes, `%base-quit` (plus `:mirror`), the empty
  mirrors, `backend-commit`, report; `%run-end :done`; then `%end-views`: `transport-frame … :end ops n` per connected
  transport view in attach order; then per view in attach order a quiet give-up (`%link-told :detached` only: no
  message, no cancel form, no revalidation), its `end-frames` entry dropped after it; then `backend-quit`.
  `%abort`: `%run-end :aborted`, `%end-views` with no frames.

**4. Rules** (data; Lisp builds facts and takes the answer).

```lisp
;; audience rules: (ui-audience-rules) is a copy of the first two; :echo :per-view appends the third
(rule (:ask 20 ?v) :- (:causing ?v) (:shows ?v))
(rule (:ask 40 ?v) :- (:shows ?v))
(rule (:echo-to ?v) :- (:echo ?s ?h ?p) (:shows ?v) (/= ?v ?s))
;; fixed, in the base beside them (as +run-rules+ is fixed): lowest rank, then the display, then attach order
(rule (:asked ?v) :- (aggregate :min ?r ?x (:ask ?x ?y)) (:ask ?r ?v))
(rule (:ask-order ?o ?v) :- (:asked ?v) (:order ?v ?o))
(rule (:ask-first ?v) :- (aggregate :min ?o ?x (:ask-order ?x ?y)) (:ask-order ?o ?v))
;; two more default event rules (+event-rules+)
(rule (:refused ?e 10 :gone) :- (:outside ?e))
(rule (:refused ?e 15 :denied) :- (:denied ?e))
;; the request rule, +run-rules+ 4, replaces (:left 1)
(rule (:shown ?h) :- (:shows ?v ?h))
(rule (:cancel ?order ?h ?n) :- (:detached ?v) (not (:shown ?h)) (:node ?order ?h) (:isa-node ?h ?c)
                                (:asks ?c ?n) (:handler ?h ?n))
```

- The base is `event ++ view ++ choose ++ audience ++ the three fixed rules`.
- Echo: `(%answers base '(:echo-to ?v) (list* '(:echo SOURCE H PROP) shows))`, SHOWS `(:shows V)` for each view not
  given up whose tree holds H and `(:shows :display)` when the run's mirror does. `ui-dispatch` records the pending
  value only when some rule of the base has the head `:echo-to` (a flag made once in `%view-options`): with the
  default rules there is no query and no `owed`.
- Ask `(ui-request-view run key-path &key view (cause *ui-event-view*))`: SHOWS as the brief says (connected views,
  one `%mirror-lookup` per mirror, the root's chain for a subtree view); VIEW given → it, when it is in SHOWS, else
  NIL; else `(%answer '?v (%answers base '(:ask-first ?v) facts))` with `(:shows V)`, `(:order :display 0)`,
  `(:order V i)` in attach order and `(:causing CAUSE)` only for a non-NIL cause (NIL is no logic constant).
- `:outside`: `%judge-and-apply` assumes `(:outside ID)` when the handle is in some mirror (`%handle-mirror`, one
  hash lookup per mirror) and not in the sender's tree. `ui-refusal-text :gone` words it when the proof rests on
  `:outside` (as the `:stale` method picks its text); the event fact is appended to BECAUSE when the proof lacks it.
- `:denied`: assumed after the evaluation of 5. Text: `denied: view 3 may not click main/save`.
- Request: `%cancel-set` walks every mirror and assumes `(:shows V H)` per view left and request node H in its tree.
- Resync kind: rule 3 as it is; only the `(:kept K)` fact is the view's.

**5. Access.** `%decide` (src/agent.lisp) gets `&key policy context` and is the one evaluation for agents and views:
`stack-policy:evaluate-policy`, `make-policy-request`, `decision-effect`; nothing copied. Attach:
`(%decide run "read" root nil :policy (%run-view-policy run) :context '((view-class C) (principal NAME) (kind KIND)))`;
not `:permit` → `ui-view-denied` (run, view: the id asked for, decision) inside a loop with `use-value`. Event, only
for a node in the sender's tree: `(%decide run (string-downcase name) path role …)`; not `:permit` → `(:denied ID)`.

**6. Traps.**

1. `%reconcile-next` threads `next-handle` through every reconcile, the making of a class mirror included; `%quit`
   keeps `(%empty-mirror next-handle)`.
2. A view's event resolves in `(%mirror-for run (%view-mclass view))`; `ui-dispatch`, `%event-facts` and the trial take
   the sender's mirror (from `*%view*`). `ui-handle-key`, `%node-text`, `%shown-value` use `%handle-mirror`. Native
   dispatch, agents and reports stay on the run's mirror.
3. 2.4's condition replaces `(when ops`. `ui-ops`, the report and `ui-changes-since` see the run's ops only; such a
   commit is an entry with no change, as a no-op batch already reports to an observed run.
4. 1 and `%view-frame-ops`. `(ui-resync run commit)` reads the unchanged log.
5. No commit; `(:handler-set H EV made)`, retracted with the mirror. An event of the view names a commit ≥ `made`.
6. The frame step is in `%commit-tree` (2.5, 2.6). One resolver per commit for every mirror; its records of all
   mirrors go to `%run-choices`, so a revalidation re-reconciles the kept class trees too.
7. Pending only with an `:echo-to` rule; the query at the commit, once per `(handle prop)`; `backend-set` in 2.5; SKIP
   keeps the display's op in the 0.5.0 log; the audience is in the `%extra` for a resync. Default rules: no op, no
   frame, no number changes.
8. 3, End: frames, then quiet give-ups through `%link-told`, the away views too.
9. The headless view asks: its `backend-view-link :after` method, hearing `:detached` while its own link is
   `:connected` and `(ui-quit-p run)`, calls `(ui-resync run commit :view id)` and takes the answer as its last
   frame. The run answers `(:end OPS N)` then because the view's `end-frames` entry lives until its give-up is over;
   afterwards, and for an away or unknown view, `(:end nil N)`. A headless view has no transport.
10. `backend-commit` keeps its test (`view commit < run commit`) and asks with `:view`; every commit calls it.
11. A record follows the moves of the mirror its view shows; the record of a view not attached follows the run's.
    `%restoration-follow` gets the ids to rewrite; with no class mirror it is 0.6.0's.
12. 3, Attach: keys ignored, no access check, `%back` (a transport gets its frame from `pushed`).
13. `:outside` is assumed first and the policy is not asked then; ranks 10 and 15 order the rest; a non-permit of any
    kind is `(:denied ID)`. The display and agents never reach this code.
14. `%transport-call` (the `%backend-op` pattern: `handler-bind` to `ui-transport-error`, `restart-case` with
    `continue` and `detach-view`) wraps both generic functions, outside every op. `detach-view` in the push loop only
    marks; the give-up runs after the loop, and `pushed` is set before each call, so a commit made by a give-up
    neither skips nor repeats a frame.
15. Nothing is asked of a backend: `backend-view-link` and `backend-commit` as they are.

**7. Cost.** No view, no class, default rules, per batch: three NIL tests (`class-mirrors`, `owed`, `views`), one slot
write, one `ui-view-as` (its default method is the `ui-view` call). No query, no `%extra`, no copy of a mirror. Per
commit otherwise: one view call and one reconcile per mirror; one projection per distinct root in use, linear in the
ops of the commit; one list per connected transport view. Per reported value with an `:echo-to` rule: one query.

**8. Not expressible / exports.** Nothing. No export is missing.

**9. Risks.** (a) The log entry for a commit with no display op: UA's watches and `ui-changes-since` (`agent-*`,
`changes-*` suites). (b) `%base-commit` split per part: UL's row and collection facts. (c) `%link-changed` split and
the end path: UD `view-*`, UR `outbox-*`, `stale-rule-test`. (d) Movers across a subtree root: no sealed test; the
reviewer's case. (e) `%run-end` now comes before the give-ups: a `ui-call :wait t` pending at a quit fails as before.

**Invariant.** For a connected view V and every commit n: the frame V gets (pushed or asked) is
`(ui-resync run (1- n) :view V)`, and its `:tree` frame followed by its frames is `%view-mount-ops` now, less what V
reported itself. Handles are disjoint across mirrors; the log has one entry per kept commit; `(:mounted H)` holds iff
some mirror has H; after the end no view is left and `ui-resync` answers `:end`.

**For the owner.** Closing the only window root of a class mirror from a view of that class quits the run, as it does
today for a view of the run's mirror. The proposal keeps that; say if a class view's close should only detach it.

<!-- proposal-a -->









## Proposal B

Ideator B (starts from Design 2 of the plan). Insert right after the marker; leave the marker in place.

### B: journals written at the commit (a representation, not a new generic)

Family. The obvious shape (Design 1) keeps one commit log and lets `ui-resync … :view` project it when asked. B is
Design 2 turned into a **representation**: what a view is owed is *stored*, per shown thing, at the commit, while the
old and the new mirror are both in hand. `ui-resync`, the transport push, the `:end` frame and the headless ask only
read. No new generic function, no new export, no channel class. Everything is protocol `src/`, except the last
paragraph of 3 (headless). Tried on image `ui-uv-2f8e-ideate-b` (killed): the rule forms of 4 and the policy probe of 5.

**1. Data.**
- `ui-run` slots added: `view-class`; `next-handle` (the one counter); `sides`, a list in creation order of
  `(%side class mirror tree journal)`, one per class mirror; `lenses`, a list of `(%lens side root top journal count)`,
  one per distinct (mirror, root) with ROOT non-NIL (SIDE NIL: the run's mirror; TOP: handle at ROOT now or NIL; COUNT:
  views not given up); `owed`, newest first, `(n (h prop value . audience) …)`; `ending`, an alist id → end ops, set
  only inside `%quit`; `audience-rules`, `view-access`, `echo-ruled` (does any audience rule have the head `:echo-to`:
  read once from the rule forms when the run is made).
- A journal is `(since . log)`, LOG `((n . ops) …)` newest first, dense from SINCE+1, cut to `commit-history`. Three
  owners: the run (`%run-commit-log`, as today, now dense: `(n)` for a commit with no op of its own, which
  `%base-commit`'s `kept = n - (length log)` already assumes), a side, a lens. A view with no root reads its
  mirror's journal: no lens is made for it, so UD views cost nothing new.
- `%view` slots added: `root`, `transport`, `side` (NIL: the run's mirror), `lens` (NIL: the whole mirror), `pushed`
  (commit of the last frame handed to its transport).

**2. One commit** (`%commit-tree run tree &optional decided`; `%render` is unchanged but for `%call-view`, which
calls `(ui-view-as program model (ui-run-view-class run))`).
1. `owed` ← `(%owed run)`: NIL at once unless `echo-ruled` and an echo is numbered `commit+1`. Else one query per
   pending echo (4) → `(h prop value . audience)`, VALUE by `%current-prop` in the mirror that holds H.
2. Reconcile the run's mirror, then each side in order, each seeded with `next-handle` (`copy-mirror` + `setf
   mirror-next` only when they differ, so a run with no side copies nothing) and writing it back. A side's tree is
   `ui-view-as` on a fresh render (same `retry-view` / `use-previous-view` restarts) and its kept `tree` on a
   revalidation; the same `resolve` closure of `%choice-resolver`, no support filter; `%run-choices` stays the run's.
3. Commit iff `(or ops side-ops owed)`: `%note-commit` logs `(n . (display-echo-ops ++ ops))`, calls `%base-commit`
   with the reconcile ops only, then `(%base-side run side n ops old new)` per side (the same delta code, factored
   out of `%base-commit`, plus `(:mirror H CLASS)` on a create and its retraction on a destroy), each side's and each
   lens's journal entry (`%project`, below), `(push (cons n owed) owed-journal)`.
4. `%restoration-follow` per mirror, over the records of that mirror's views (the run's mirror: all the others).
5. Backend: `backend-set` for each owed op whose audience has `:display` (through `%apply-ops`, so skips hold), then
   `%apply-ops` of the run's ops, then `backend-commit`. A headless view asks here.
6. `(%push-frames run n)`: a snapshot of `%run-views`; each still-connected view with a transport, in attach order,
   gets `(transport-frame tr run id :ops (%view-ops run view n) n)`, then `pushed` ← n. `detach-view` only marks the
   view; the marked ones are given up after the loop.
7. Batch end and report as today, from the run's own reconcile ops.

```lisp
(defun %view-ops (run view n)   ; one commit as VIEW is owed it; UI-RESYNC appends these for COMMIT+1 .. now
  (append (loop for (h prop value . audience) in (cdr (assoc n (%run-owed run)))
                when (member (%view-id view) audience :test #'equal) collect (list :set h prop value))
          (copy-tree (cdr (assoc n (cdr (%view-journal run view)))))))

(defun %project (lens ops old new)   ; OLD, NEW: the lens's mirror before and after -> the lens's ops
  ;; TOP changed (came, went, another handle): (:remove 0 old-top) (:destroy old-top), then
  ;; (%mount-ops new (list new-top)): %MOUNT-OPS gains an optional root list and so ends in (:insert 0 H 0).
  ;; Same TOP: keep an op when its subject is under TOP by the parent chain (MNODE-PARENT; NEW for :create :set
  ;; :insert, OLD for :remove :destroy): O(ops x depth), never a walk of the subtree.
  ;; A mover (%MOVED-P) coming in from outside: its mount ops from NEW before its :insert, and the later ops
  ;; under it dropped; one leaving: (:destroy h) after its (:remove p h).
  …)
```
`(ui-resync run commit &key (view nil view-p))`: ended run → `(values :end nil n)`; inside `%quit`, a view in
`ending` → `(values :end ops n)`; no VIEW → 0.5.0's body on the run's journal; VIEW → `%known-view` (so
`ui-unknown-view` and its `use-value`), then `:ops` with the `%view-ops` of each commit after COMMIT, or `:tree`
with `(%mount-ops mirror roots-the-view-shows)`. The kind is the existing rule 3 of `+run-rules+`, asked with
`(:kept (max run-floor journal-since))`: no new rule.

**3. Attach, away, back, detach, end.** `%link-changed` is split: `(%link-told run view link)` = `backend-view-link`,
`transport-link`, the view facts → the changed keys; the rest (restoration hand-over, `view-event` messages,
`%revalidate`) stays in `%link-changed`, which calls it first.
- Attach (new id): type checks (`root` a proper non-empty list, `transport` a `ui-transport` or NIL), access (5),
  then the side: made when CLASS is in `(ui-view-classes program)` and is not the run's class and has none
  (`ui-view-as`, reconciled from `(%empty-mirror next-handle)`, node facts with `(:handler-set H EV now)` and
  `(:mirror H CLASS)`, journal `(now)`: no commit, no backend op), the lens found or made, the view pushed on
  `%run-views`; `%link-told :connected`; the transport's `:tree` frame, `pushed` ← now; then the rest. The frame goes
  before `%revalidate` so a commit made there cannot reach the transport first.
- Away: `%link-told :away`, nothing pushed. Back (`ui-view-back run view &key commit`, or a send): `%link-told
  :connected`, then for a transport `(ui-resync run (or commit pushed) :view id)` → `transport-frame`, then the rest.
- Detach / timeout: `%give-up` as today (told `:detached`, the `:detach` message, the cancel forms), then the lens
  count; a lens at 0 goes; a side with no view left goes with its facts (the `:mirror` relation gives its handles)
  and its journal. No commit.
- End (`%quit`): `ending` ← id → `(:remove 0 h) (:destroy h)` of the roots each *connected* view shows (computed
  before anything is emptied); the run's removes, `%base-quit`, sides dropped; `backend-commit`; `transport-frame …
  :end ops n` per connected transport view; `(%give-up-all run)` = for every view, away ones too: out of
  `%run-views`, timer off, `:detached`, `%link-told` only (no message, no cancel form, no revalidation); `ending` ←
  NIL; `%run-end`; `backend-quit`. `%abort`: `%give-up-all` only.
- Headless (uses exports only): `make-headless-view … :root` passes it and reads `ui-view-root`; `%view-take-frame`
  calls `(ui-resync run commit :view id)`; `backend-commit` asks **every** connected view and keeps the answer
  unless it is `(:ops nil N)` with N the view's own commit. That is how the view takes `(:end OPS 1)` at the quit's
  `backend-commit` (trap 9) with no transport of its own; afterwards the answer is `(:end nil 1)`.

**4. Rules, as data** (all in the run's base, queried through `%answers`).
```lisp
;; +event-rules+, two more
(rule (:refused ?e 10 :gone) :- (:outside ?e))
(rule (:refused ?e 15 :denied) :- (:denied ?e))
;; (ui-audience-rules): the two :ask rules; :echo :per-view appends the third
(rule (:ask 20 ?v) :- (:causing ?v) (:shows ?v))
(rule (:ask 40 ?v) :- (:shows ?v))
(rule (:echo-to ?v) :- (:echo ?s ?h ?p) (:shows ?v) (/= ?v ?s))
;; internal, added to the base beside them: the order within a rank is a rule too
(rule (:ask-best ?r) :- (aggregate :min ?r ?x (:ask ?x ?y)))
(rule (:ask-turn ?n ?v) :- (:ask-best ?r) (:ask ?r ?v) (:turn ?v ?n))
(rule (:asked ?v) :- (aggregate :min ?n ?x (:ask-turn ?x ?y)) (:ask-turn ?n ?v))
;; +run-rules+ 4, the request rule: (:left 1) is replaced
(rule (:shown ?h) :- (:view-shows ?v ?h))
(rule (:cancel ?order ?h ?n) :- (:detached ?v) (not (:shown ?h)) (:node ?order ?h) (:isa-node ?h ?c)
                                (:asks ?c ?n) (:handler ?h ?n))
```
- Echo: assume `(:echo SOURCE H PROP)`, `(:shows V)` per view not given up whose tree holds H, `(:shows :display)`
  when the run's mirror holds it; query `(:echo-to ?v)`. Checked: `:display`, integer and string ids mix under `/=`.
- Ask: assume `(:shows V)` per *connected* view with a node at KEY-PATH in its tree, `:display` likewise,
  `(:turn :display 0)`, `(:turn V i)` by attach order, `(:causing C)` only when C is not NIL (NIL is no logic
  constant: `logic-syntax-error`); query `(:asked ?v)`. Checked: default → `:display`, a cause → the cause, the
  phone rule → the phone, nothing shown → no answer. `:view` given: that designator when it is among the `:shows`.
- `(:outside ID)`: assumed in `%judge-and-apply` when the base has `(:mounted H)` and the sender's tree does not
  hold H (the view's mirror index, then the parent chain to its lens's TOP). `ui-refusal-text :gone` reads it.
- `(:denied ID)`: assumed when the node is in the sender's tree and the decision of 5 is no permit.
- Request rule: `(:view-shows V H)` per view left (connected or away, as UD counted) and per request node of each
  mirror; `%cancel-set` walks every mirror that has a view.

**5. Access.** `%decide` gains the policy and extra context as arguments; agents call it as today, views with
`(agent-access-policy (ui-run-view-access run))` and the context `(run NAME) (view-class CLASS) (principal NAME)
(kind KIND)`, plus `(role ROLE)` for an event. Attach: action `"read"`, resources `(list (ui-path-string root))` or
none. Event: `(string-downcase name)` on the node's path string. The answer is read with
`stack-policy:decision-effect` (probe: `:permit`, `:forbid`, `:no-decision`; context keys match by name, so
ui-protocol's own symbols satisfy the sealed policy). No permit at an attach: `ui-view-denied` inside a
`restart-case` with `use-value` (another root, checked again in the same loop that serves `ui-unknown-view`).

**6. Traps.** 1 `next-handle`, seeded and written back around every reconcile, at a side's first mount and in
`%quit`. 2 A view's event looks in the view's own mirror only (O(1)); `ui-handle-key` tries the run's mirror, then
the sides (per mirror, not per node); native `ui-dispatch` never searches. 3 The log is dense; reports, watches and
`%run-changes` are computed from the run's own ops, so a side's commit is an empty change for them, like a no-op
batch today. 4 Journals per owner, plus `owed`; without `:view` the answer is the run's journal as before. 5 N is
the run's commit at the attach; the facts go with the side. 6 The frame step is in `%commit-tree`; one resolver.
7 2.1 and 2.5; with the default rules `echo-ruled` is false and no line of 0.6.0's path changes. 8 `%give-up-all`.
9 `ending` and `ui-resync`, above; a headless view has no transport. 10 One `backend-commit` per commit, one frame
taken. 11 Per mirror (2.4). 12 A live id is back as it was: new keys ignored, no access check. 13 `:outside` and
`:denied` are exclusive by construction, and rank 10 < 15. 14 `%transport-call` wraps both generics: `handler-bind`
on `error` signals `ui-transport-error` under `restart-case` with `continue` and `detach-view`; detaches are
deferred to the end of the loop, so no frame is skipped or repeated and no commit nests. 15 No backend generic
function is added or changed.

**7. Cost.** No view, no side, default rules: per batch two empty `dolist`s, one `eq` on `echo-ruled`, one compare
of `next-handle`; no `ui-view-as` beyond the run's, no query. Per commit: one reconcile and one base delta per
mirror; per lens O(its mirror's ops × depth); per connected view one `append`. Nothing is per node per view.
`ui-view-offline-rules` and `%cancel-set` walk a tree, on demand only.

**8. Gaps.** None found in logic-protocol or policy-protocol. No export is missing.

**9. Against Design 1, and risks.** For: the projection is exact with no history problem (a node that left a
subtree since); a resync and a push read the same stored ops; an away view costs its lens's journal only. Against:
state per (mirror, root) to make and drop, memory with many distinct roots (bounded by `commit-history`), and the
`ending` window makes `ui-resync` answer differently for the length of one `backend-commit`. Most likely to break:
`resync-test` and `view-link-test` (the dense log and `(:kept K)`), `fact-base-test` (`%base-commit` split),
`outbox-test` and the three UR echo tests (the echo path), `choose-test` and `restoration-test` (commits from
`%revalidate` during an attach), any sealed test that compares `(ui-event-rules)` with a literal list.

**For the owner.** A run made with its own `:event-rules` that lack the two new rules refuses neither `:outside`
nor `:denied`: the contract puts both in the default rules only. B builds that; adding them to the base
unconditionally would be the safer reading.

<!-- proposal-b -->









## Solver decision

The design chosen, what was taken from each proposal, the W0 baseline, then two or three lines per package.

**W0 baseline** (image `ui-uv-2f8e-solve`, before any edit, `rove:run :ui-protocol/tests`): 433 tests, 393 pass,
40 fail, all in the seven UV suites (view-class 9, subtree-view 6, echo 6 of 7, quit-frame 4, transport 8,
view-access 5, request-view 2). `echo-is-for-the-run-by-default` passes, as task.md says.

**Chosen: Proposal A** (the commit log is the source; `ui-resync … :view` is the one function that knows what a
view is owed; a subtree's projection is made at the commit and kept *in the log entry's extra*, so nothing is kept
per view or per group outside the log). All of it in `src/`; `headless/` asks through exports.

Why A over B. Both make the projection at the commit, with the old and the new mirror at hand, so both are exact.
They differ in where the result lives: B keeps a journal per side and per lens, with a count per lens, made and
dropped with views; A keeps one `%extra` beside the log entry and it leaves with the entry. A has no state whose
lifetime is a view's, so nothing to get wrong at detach, away, back or the end, and `commit-history` bounds it
without a second cut. A's `(max kept since)` covers the commits before a view's attach, which is what B's journal
`since` did.

Taken from A: the slots (`view-class`, `audience-rules`, `view-access` + the policy made once, `next-handle`,
`class-mirrors`, `owed`, `extras`, `last`, `end-frames`); `%extra` (skip, mirrors, subtrees, echoes); the unchanged
shape `(n . ops)` of the commit log, with the display's echo ops first; `%link-told` split out of `%link-changed`;
the end path (`%run-end`, then the `:end` frames of the transport views, then quiet give-ups) and trap 9: a
headless view asks `(ui-resync run commit :view id)` from `backend-view-link` when it hears `:detached` on a run
that is `:done`, and the run answers `(:end OPS N)` while the view's `end-frames` entry lives; `%decide` with
`:policy` and `:context`; the event fact added to BECAUSE when the proof rests on `:outside` or `:denied` only.

Taken from B: the flag `echo-ruled` read once from the rule forms (no audience query and no `owed` with the
default rules); the transport's `:tree` frame at the attach goes before `%revalidate`, so a commit made there
cannot reach the transport first; `(:view-shows V H)` as the name of the request rule's fact (it is in the run's
internal program, and `:shows` with one argument is the audience rules' in the base); `detach-view` only marks the
view inside the push loop and the give-up runs after it; the name `:turn` for the order of the `:ask` selection.

Rejected:
- B's headless `backend-commit` that asks every connected view and drops `(:ops nil N)` answers: it changes the
  rule "a frame when the view is behind" to carry the `:end` frame, and makes `ui-resync` answer differently for
  the length of the quit's `backend-commit`. A's window is per view and ends with that view's give-up.
- A's "the choose records of all mirrors go to `%run-choices`": `ui-choices` is a 0.6.0 name about the run's own
  mirror (decision 20). Each class mirror keeps its own records; `%revalidate` reads them all.
- A's `use-previous-view` "per class mirror keeps that mirror" is kept, but a `%previous` tree is simply a mirror
  that is not reconciled in that commit: there is no early exit, so an owed reported value still goes out.
- Skipping the policy for `:view-access :act` in Lisp: every event of a view is one policy evaluation, the level
  is data.

The fixed selection rules of `:ask` (`:ask-rank`, `:ask-turn`, `:ask-first`) are in the base beside the audience
rules; the request rule and `:view-shows` are in the run's internal program (`+run-rules+`).

**As built** (all packages written, then one forced reload on the image: no warning; suite 433 pass, 0 fail).

- W1/W2 conditions, generics, the run: `src/conditions.lisp` (`ui-view-denied`, `ui-transport-error`),
  `src/commands.lisp` (`ui-view-classes`, `ui-view-as`), `src/run.lisp` (the UV slots; the slot A calls `last` is
  `last-commit`; `%class-mirror`, `%extra`, `%mirror-of`, `%handle-mirror`, `%reconcile-next`, `%view-tree`,
  `%commit-tree`, `%note-commit`, `%owe`, `%quit`, `%abort`, `ui-dispatch` on the sender's mirror).
- W3 fact base: `src/rules.lisp`. `%base-commit` is now `%base-part` per mirror plus `%base-apply`; `%base-mount` and
  `%base-unmount` for a class mirror; `(:outside ?e)` and `(:denied ?e)` in `+event-rules+`; section 5, the audience
  rules (`ui-audience-rules`, `+ask-rules+`, `%derives-p`); `%view-options` takes the three options; `%cancel-set`
  with `(:view-shows V H)`.
- W4 transports: `src/transport.lisp` (new): `ui-transport`, `transport-frame`, `transport-link`,
  `%transport-call` (wraps into `ui-transport-error`, restarts `continue` and `detach-view`), `local-transport`.
- W5/W6 views and frames: `src/views.lisp` (`%view` slots, `%link-told`, `%attach-root`, `%sender-facts`,
  `ui-resync … :view`, `ui-view-back … :commit`, `ui-view-root`, `ui-view-transport`, `%restoration-follow` per
  mirror), `src/frames.lisp` (new): mirrors made and dropped, `%project`, `%commit-extra`, `%view-frame-ops`,
  `%view-resync`, `%push-frames`, `%end-frames`, `%end-views`, `ui-view-offline-rules`.
- W7 audiences: `src/audience.lisp` (new): `%owed-echoes`, `ui-request-view`.
- W8 access: `%decide` in `src/agent.lisp` takes `:policy` and `:context`; the attach and each event of a view are
  one `evaluate-policy` each.
- W9 engine and headless: `make-ui-run`, `run-ui`, `make-headless-ui` take the options; `ui-handle-key` answers for
  any mirror; `make-headless-view … :root`, `headless-view-root`, the view asks `ui-resync … :view`, takes the
  `:end` frame from `backend-view-link`. `%revalidate` (`src/choose.lisp`) also looks at the chooses of class
  mirrors.
- W10: `ui-protocol.asd` 0.7.0 with the three new files; README section "Several views per run" with an example
  evaluated on the image; headers in each file.

**Cost** (image, sbcl 2.6.11, headless, a two-node window, 2000 batches each of one `:set`): 44.5 µs per batch
with no view; 64.8 µs with three views (a plain one, a subtree, a `:compact` class with a local transport).
`reconcile-scale-test` passes with its own ratios. Not measured: the same batch on 0.6.0 (one image, one checkout),
so "no slower than 0.6.0 without views" is argued (three NIL tests per batch, see the header of `src/run.lisp`),
not shown.

**Left open, for the review to look at** (no sealed test covers them):
- `%project` (`src/frames.lisp`): a node that leaves the subtree and a child of it that stays inside in the same
  commit relies on the reconciler emitting the child's remove before the parent's. Written to be safe in the
  orders I could think of; not exercised.
- Restoration records of a view that is shown a class mirror follow that mirror's movers only; records of a
  subtree view are not rewritten relative to its root.
- A view attached before commit N that asks a resync from before its attach gets `:tree` (`since`), also when it
  is shown the run's whole mirror.
- `%quit` runs `%run-end`, then the views' end, then `backend-quit`; `%abort` the same without frames.









## Review

Numbered findings (file, form, what is wrong, a reproduction, severity), then the verdict line.

Reviewer, fresh context, image `ui-uv-2f8e-review` (killed). The full text is `.team-solve/review.md`.

**Captured test-op.** `test-status.txt` is `0`. `test-output.log` ends with `✓ 433 tests completed`,
`Summary: All 433 tests passed.`, `PASS ui-protocol` (fresh SBCL 2.6.11 image through `cl-repo`). No failed test, no
contract-hash message. Compile: 2 STYLE-WARNINGs, "could not be inlined" for `%TICKET-AGENT` and for `%VIEW-ID`,
`%VIEW-PRINCIPAL`, `%VIEW-MCLASS`: the two kinds 0.6.0 had. **No test-driven repair is needed.**

The reproductions below are the reviewer's own (a program written for the review, exports only); they are not in
the test log and no sealed test covers them.

1. **must-fix.** `src/frames.lisp`, `%project`, the `:remove` branch. `(:destroy CHILD)` is emitted right after the
   `:remove` of a node that moved out of the subtree. The reconciler removes a parent from its place before it
   removes that parent's children from it, and `:destroy` is recursive for a view. A child that stays inside the
   subtree is destroyed with the parent that left. This is the solver's first open point; the order is the other one.
   Reproduction: window `"w"`, stack `"a"`, stack `"p"` with stack `"inner"`; items are stacks keyed
   `(run-key NAME)` with a text `"t"`, and may hold items; a headless view with `:root '("w" "a")`. Before: `g1` in
   `a`, `g2` in `g1`. After: `g1` in `inner`, `g2` in `a`.
   - run's ops: `(:remove 2 5) (:remove 5 10) (:insert 2 10 0) (:insert 9 5 0)` (2 `a`, 5 `g1`, 10 `g2`, 9 `inner`)
   - view's frame: `(:ops ((:remove 2 5) (:destroy 5) (:remove 5 10) (:insert 2 10 0)) 3)`
   - run's subtree: `("a" ((:run-key "g2") ("t")))`; view's snapshot: `("a" (NIL))`

   Random placements (five run-keyed items, two of them groups; 400 seeds of 40 batches; three live subtree views
   and three that drop and return): 358 seeds reach a wrong view; all 914 mismatches are this case. With flat items
   (300 seeds of 40): none.
2. **should-fix.** task.md "What to build" 10: `ui-view-root`, `ui-view-transport` (`src/views.lisp`) and the reader
   `headless-view-root` have no docstring. The new readers `ui-run-view-class`, `ui-run-audience-rules`,
   `ui-run-view-access`, `ui-error-transport`, `ui-error-operation`, `ui-error-decision` have none as functions, like
   0.6.0's readers.
3. **note, no repair.** `%view-resync` answers `:tree` for a commit from before the view's attach also for a whole
   view of the run's mirror, where the brief's wording would allow `:ops`. `:tree` is always correct. For the owner.

Checked, nothing found: headless uses `stack-ui:` exports only; the audience and the asked view are queries on the
run's base, the default owes a reported value to nobody (decision 11); `%transport-call` and its two restarts;
`ui-protocol.asd` 0.7.0, no new third-party dependency; the three changed signatures. Not checked: the README
example again, the cost figures again, the published backends and `ui-spec` on 0.7.0.

**Verdict:** test-op PASS (status 0, 433 of 433). One must-fix (1) and one should-fix (2) for the one repair round;
the mandatory test-op after it decides. Not complete before that command passes.









## Repair

Per must-fix finding: the number, the change, the case that proves it, the suite total.

### Repair instructions (from the reviewer; the repair agent writes its own entry below)

The test-op status is 0: no failing test to repair. The round is for the review's findings. Do not edit `tests/`,
`task.md` or the brief. Lisp through lisp-code only; one image `ui-uv-2f8e-repair`, killed at the end.

- **Finding 1, `src/frames.lisp`, `%project`.** In the `:remove` branch, do not emit `(:destroy CHILD)` at once for a
  node that moved out of the subtree (`(and (%mirror-node new child) (not (is-in child)))`). Collect those handles
  and emit their `(:destroy H)` after the last op of the frame, in the order of their removes. Tried by the reviewer
  as a redefinition in the review image only: the 400 seeds of 40 batches then give no mismatch, live views and
  resync. Update the docstring ("A node that moved out is destroyed for the view, after its remove") and the file
  header if it says the same.
  Prove it on the image with the reviewer's case, through exports only: a program whose window `"w"` has a stack
  `"a"` and a stack `"p"` with a stack `"inner"`, items as stacks keyed `(run-key NAME)` holding a text `"t"` and
  their own items; a headless view with `:root '("w" "a")`; from `g1` in `a` with `g2` in `g1` to `g1` in `inner`
  with `g2` in `a`. Expected: `headless-view-snapshot` of the view equals the list of the node at `("w" "a")` in
  `ui-snapshot`, here `("a" ((:run-key "g2") ("t")))` by key. Also the other way round (`g1` back into `a`, `g2`
  into `inner`) and with the view dropped before and returned after (resync).
- **Finding 2.** Add docstrings to `ui-view-root` and `ui-view-transport` (`src/views.lisp`) and to the reader
  `headless-view-root` (its slot's `:documentation`, or the generic function's, as the file does for its other
  readers). The six run and condition readers: only if the repo gives 0.6.0's readers one.
- Finding 3: nothing to do.
- Then the whole suite on the image (433 expected to pass), a forced reload with no new warning, and record the
  change, the case and the total here. The coordinator's test-op is the verdict.

### Repair entry (repair agent)

No source changed. `test-status.txt` was `0`, and the repair step's prompt says to leave the sources unchanged in that
case. No image was opened and no test was run in this step.

**Findings 1 (must-fix, `%project`) and 2 (should-fix, docstrings) are still open.** The step prompt and the reviewer's
instructions above disagree about a zero status; the prompt was followed. A passing test-op does not cover finding 1:
no sealed test exercises it. The coordinator decides who applies the two fixes.









## Gaps in other libraries (for the coordinator to file)

What is missing, where, and the proposed export. One entry per gap; add below.




