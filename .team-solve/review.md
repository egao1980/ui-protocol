# Review: slice UL (ui-protocol 0.6.0)

Reviewer: fresh context, connection `ui-ul-6b1d-review` (spawned, killed, pid 64668 gone).
Run: team-solve-20261224204000, head e9a88fd plus the uncommitted implementation.

## Test status (from the captured test-op, not from the solver's notes)

- `.team-solve/test-status.txt`: `0`.
- `.team-solve/test-output.log` (written 21:26:15, after the last source write at 21:21:14): a fresh
  `cl-repo test` image on SBCL 2.6.11; it compiles every file of the three systems and ends with
  `✓ 386 tests completed`, `All 386 tests passed.`, `PASS ui-protocol`.
- 386 test names are in the log: the 283 of 0.5.0 and the 103 of the six UL suites.
- The three ratio cases as the log prints them: commit 7.8, reconcile 8.0, window shift 8.0 (bound 16).
- Compile: two STYLE-WARNINGs only (`%TICKET-AGENT` and `%VIEW-PRINCIPAL` "could not be inlined"), no
  undefined function or variable.
- `git status --short tests` is empty: no edit and no build file under `tests/`. `src/package.lisp`,
  `headless/package.lisp`, `gallery/package.lisp` are unchanged (no export added or removed).
- No contract-hash failure appears in the log.

**No repair is needed for the test status.** The findings below are against the brief, task.md and
the lane rules; none makes a sealed test fail. F1 and F2 are for the one repair round.

## Findings

### F1 (major, task.md item 2 not met, measured): the headless backend applying ops is quadratic in the siblings

- `headless/headless.lisp`, `(defmethod stack-ui:backend-insert ((b headless-backend) …))`: `append` of
  `subseq 0 index` and `nthcdr index` per op: O(index) per insert.
- `headless/headless.lisp`, `(defmethod stack-ui:backend-remove …)`: `remove handle` over the child list per op.
- `headless/headless.lisp`, `%view-apply`, branches `:insert` and `:remove`: the same two expressions.
- task.md item 2: "Nothing else on the commit path may be quadratic in the siblings (the fact base update,
  the headless backend applying ops, the commit report)." The solver's notes say it was left undone.
- Measured in the review image (SBCL 2.6.11, this checkout, public API only):
  - N `backend-insert` calls under one parent, at index 0..N-1: 200: 0.18 ms; 1600: 9.9 ms; 6400: 180 to 211 ms.
    8 times the siblings cost 54 times; 4 times cost 18 to 21 times.
  - a whole headless commit that inserts N keyed `text` rows under one stack (`ui-send`, `ui-step`):
    200: 1.37 ms; 1600: 24.3 ms; 6400: 264 ms (ratios 17.7 and 10.9), while `reconcile` alone of the same
    tree is 0.090 / 0.73 / 4.5 ms (8.2 and 6.2).
  - controls that are linear: a commit that sets one prop of every row 1.26 / 11.3 / 60.8 ms; a commit that
    removes and destroys every row 2.46 / 21.8 / 117 ms. So `%base-commit` (one `%changed-facts` query per
    `:set`, per destroyed node), `%commit-changes` and the removals are not the quadratic part.
- No sealed test sees it: the three ratio cases change one prop or move eight rows.

### F2 (major, brief "Restoration", reproduced): an entry of a mover inside a mover gets a path where nothing is mounted

- `src/views.lisp`, `%restoration-follow`: it rewrites the records op by op, in place. After the outer
  mover's `:insert` rewrote an entry under it, the inner mover's old path (`%mirror-path old handle`) no
  longer matches that entry, so the inner mover's entries keep the outer one's new prefix.
- Brief: "A re-parented node takes its entries with it: in every record, an entry at or under the old key
  path of a moved node gets the new path."
- Reproduced with the public API: old `w/a/@A/@B`, new `w/b/@A` and `w/c/@B`; record
  `((("w" "a" (:run-key "A")) :scroll 1) (("w" "a" (:run-key "A") (:run-key "B")) :caret 2))`.
  Ops: `(:remove 2 3) (:insert 5 3 0) (:remove 3 4) (:insert 6 4 0)`.
  After the commit `(ui-run-key-path "B")` is `("w" "c" (:run-key "B"))`, and the record is
  `((("w" "b" (:run-key "A")) :scroll 1) (("w" "b" (:run-key "A") (:run-key "B")) :caret 2))`:
  the second entry names a path that is not mounted; by the brief's sentence it is B's new path.
- Proposal A named this case ("in one pass over the original paths"); the build did not take it.
- The sealed `record-follows-a-moved-node` has one mover.

### F3 (medium, task.md item 6, read from the source): a revalidation commit asks every choose again

- `src/choose.lisp`, `%revalidate`: the check before the commit asks only the concerned chooses, but the
  commit is `(%commit-tree run (%run-tree run))`, and `src/run.lisp` `%commit-tree` makes a new
  `%choice-resolver` that calls `%choose-index` for every choose of the tree. `%choice-resolver` has no way
  to reuse a kept index. A changed choose is also decided twice (the check, then the commit).
- task.md item 6: "only the chooses that read the fact are asked again"; the brief: "the run decides again
  the chooses whose `:depends` covers the changed fact".
- Effect: cost (one query per alternative with a `:when` plus one per choose, for every choose), and a
  choose that is not concerned takes part in a commit attributed to the reporting view. No test counts the
  decisions. I did not find an input where the mounted result differs; none is claimed.

### F4 (low, commit path): `%current-prop` searches every echo per prop of every diffed node

- `src/reconcile.lisp`, `%current-prop` (called from `diff-node` in `%reconcile` when the old mirror has
  overrides): `assoc … :test #'equal` over `mirror-overrides` for each prop of each kept node. With k echoes
  recorded since the last commit a diff of N siblings costs N x props x k. It is quadratic in the siblings
  only when a batch echoes a value for a number of siblings that grows with N. As in 0.5.0; Proposal B named it.

### F5 (low): `%act` writes "ui-act" for a call whose perform step signalled

- `src/agent.lisp`, `%act`: `became` starts as `:performed`, so any non-local exit out of
  `%on-ui-thread` before an outcome exists (the docstring says: "also when the batch it ran signalled") is
  logged as performed. The brief says the record is "by what became of the action". No test covers an
  action whose batch signals; left to the owner.

### Notes, no change asked

- `src/run.lisp` `%apply-ops`: `member` over the skipped handles per op; grows only with failed creates. As 0.5.0.
- `src/reconcile.lisp` `%mirror-lookup`, `src/agent.lisp` `%window-over`, `ui-row`: `find` over siblings per
  lookup; reads, not the commit path.
- `src/run.lisp` `%commit-plist` -> `%commit-paths`: one walk of the new mirror per observed commit; linear.
- `src/reconcile.lisp` `%first-duplicate`: a list scan for 8 keys or fewer, a table above; bounded.
- `src/reconcile.lisp` `%normalise`, `register`: "the second" node of a duplicated run key is the second in
  pass order (a parent's siblings before their children), which is not tree order when the first one in the
  tree is deeper. The sealed case passes ("the parent of the second one"); the other order is untested and
  the brief does not say which it means.

## Lane rules

- **Another system's internals**: none found. `headless/headless.lisp` names every ui-protocol symbol with
  one colon (`stack-ui:…`) in the forms read (`backend-insert`, `backend-remove`, `backend-destroy`,
  `backend-view-restoration`, `make-headless-ui`, `%view-apply`, `headless-view-note`,
  `headless-view-restoration`); `gallery/gallery.lisp` (`catalog` methods, `gallery-names`, `%agent-step`)
  uses names of the packages it uses. No `find-symbol` in `headless/`, `gallery/` or `src/choose.lisp`
  (`source-find-references`); the one in `src/run.lisp` `%ui-class-for` reads the system's own package and
  is in the 0.4.0 checkout too. logic-protocol is used through `stack-logic:` exports only in
  `src/choose.lisp`. Limit: I read the UL forms and the forms on the commit path, not every form of every file.
- **Rules through the logic family**: no breach found. `src/choose.lisp`: `%choose-index` decides by
  `stack-logic:query` (eligibility: the `:when` body; the choice: `(:chosen C ?i)` under the assumed
  `:alternative` / `:eligible` facts) and takes the lowest answer, which the brief states ("Of several
  answers the lowest index is mounted"). `:depends` is `+depends-rules+` (six rules) over facts about rule
  forms; `:because` is `explain` on a `copy-program`. Kept in Lisp and small: `%concerned-p` (two `member`
  calls matching a changed key against `:depends`; Proposal A had it as a `(:concerned ?c)` rule),
  `+named-facts+`, `+assumed-relations+`. `%execute` and `%agent-step` are dispatches on a command or event
  kind, as in 0.5.0.
- **0.5.0 exports**: `reconcile (mirror tree)` unchanged; `make-headless-ui`, `run-ui`, `%view-options` gained
  keywords only; `gallery-names` gained `&key all` and returns the seven names without it (test
  `gallery-catalog`); `%mnode` / `%mirror` grew by optional BOA arguments. The 283 old cases pass. Limit:
  I could not diff Lisp against 0.5.0 (lane rule), so "no prop order changed" rests on those cases.
- **`tests/`**: untouched.
- **Quadratic on the commit path**: F1 (measured), F4 (conditional). The diff, the fact base update and
  `%commit-changes` measured linear (F1, controls).

## What the brief promises and no test covers

1. Nested movers: entries of a mover below another mover (F2); golden ops of a mover inside a mover.
2. The cost of the headless backend for a commit of many inserts under one parent (F1); the three ratio
   cases cover one changed prop and eight rows.
3. "Only the chooses that read the fact are asked again" (F3): nothing counts decisions.
4. `backend-view-restoration` "default method nothing; a backend written for 0.5.0 needs no change": the
   tests use the headless backend, which has a method.
5. Published `ui-backend-webview` 0.1.0 and `ui-spec` 0.1.0 "run unchanged on 0.6.0": not run here (other
   repos); only `gallery-names` is pinned.
6. After `use-plain-keys`: what `ui-run-key-path` and the fact `(:run-key H NAME)` say for the duplicated
   name; the test checks the op list only.
7. `:duplicate-run-key` when the first node in tree order is deeper than the second (see Notes).
8. A `choose` directly under a `collection` (the row key of the chosen node, its index); a `choose` whose
   chosen node the support filter drops.
9. `a11y-violations` on a tree with a `choose` (the solver's open point: it signals `:choose`).
10. `:range` "no stale rule refuses it": covered for the offline default and the event, not for an agent
    `ui-act … :range` with `:commit` / `:saw`.
11. `ui-tree-text` with `:depth` on a collection given by `:indices` ("the offset form counts the children
    not shown" is tested for the offset form only).
12. The "Scale" table (`collection`, 20 of 1000 and of 10000): no test; the solver's numbers are in notes.md.
13. `ui-act` log when the batch of the action signals (F5), and `:outside-window` when the node leaves
    between the check and the perform (the solver's open point: `:missing`).
14. The `view-fact` subscription when a view is given up (its facts are retracted with no message).
15. `:restoration` through `run-ui` (tested through `make-headless-ui` and `make-ui-run`).
16. The README example ("actually run in a fresh image"): not checked by a test, not re-run by this review.

## Repair instructions (one round; then the mandatory test-op)

1. F1, `headless/headless.lisp`: make `backend-insert`, `backend-remove` and the `:insert` / `:remove`
   branches of `%view-apply` cost O(1) amortised for an append at the end and no more than one pass for a
   middle insert, without consing a fresh list per op (the solver's own decision: "the headless child lists
   stop consing a list per op"). Every reader of the child list (`backend-destroy`, `ui-snapshot`,
   `%form-fields`, `headless-view-snapshot`, `%view-handle`, `forget`) must see the same order as now. Check
   with the review's measurement: N inserts under one parent at 200, 1600, 6400; the ratio for 8 times the
   siblings should be near 8, as `reconcile` alone is. Lisp only through lisp-code; no edit under `tests/`.
2. F2, `src/views.lisp` `%restoration-follow`: compute every move of the commit first (old path, new path,
   both from the two mirrors), then rewrite each entry once from its original path by the longest old path
   that is a prefix of it. Check with the case above: after the commit the second entry's key path is
   `(ui-run-key-path "B")`, i.e. `("w" "c" (:run-key "B"))`, and the first is `("w" "b" (:run-key "A"))`.
3. F3: either make the revalidation commit reuse the kept index of the chooses that are not concerned
   (Proposal A, answer 4), or, if that is not done in this round, write under "Repair" in notes.md that it
   is left and why, for the owner. Do not change what the sealed `choose-test` sees.
4. F4, F5 and the notes: no change in this round unless trivial; list them for the owner.
5. Then run the test-op again (`check-feature.sh`, the coordinator's verdict). The run is not complete
   before that command passes with 386 passing cases.

Verdict: tests pass (status 0, 386 of 386); no repair needed for the test status; two major findings
(F1, F2) and one medium (F3) for the repair round; completion only after the next test-op passes.
