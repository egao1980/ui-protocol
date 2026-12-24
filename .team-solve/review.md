# Review: slice UV, several views per run (ui-protocol 0.7.0)

Run `team-solve-20261224222200`, lane `ui-uv-2f8e`, reviewer in a fresh context (image `ui-uv-2f8e-review`, killed).
Read: `task.md`, `notes.md`, `lane-rules.md`, the brief's "Several views" (UV contract, decisions, tests),
`test-status.txt`, `test-output.log`, and the implementation through lisp-code (`src/frames.lisp`,
`src/audience.lisp`, `src/transport.lisp`, the outline of `src/views.lisp`, the UV forms of `headless/headless.lisp`).

## The captured test-op

- `test-status.txt`: `0`.
- `test-output.log` (3933 lines, `cl-repo` test of `ui-protocol` in a fresh SBCL 2.6.11 image): ends with
  `✓ 433 tests completed`, `Summary: All 433 tests passed.`, `PASS ui-protocol`. No `✗` line, no failed test, no
  contract-hash message.
- Compile: `caught 2 STYLE-WARNING conditions`, both "could not be inlined because the structure definition … was not
  yet seen": `%TICKET-AGENT` (compiling `run`) and `%VIEW-ID`, `%VIEW-PRINCIPAL`, `%VIEW-MCLASS` (compiling `views`).
  The same two kinds were in the 0.6.0 ledger (`archive-ul-0.6.0/review.md`); UV adds two accessor names to the
  second. No full warning, nothing undefined. The two `redefining UI-UPDATE … in DEFMETHOD` warnings are the tests'
  own (`update-error-retry-message`, `update-error-skip-message`).

**The sealed contract passes: no failing test, so no test-driven repair is needed.**

## Findings

Reproductions are the reviewer's own, on image `ui-uv-2f8e-review`, with a program written for the review through
the exports of `ui-protocol` and `ui-protocol/headless` only. They are not in the test log and no sealed test covers
them.

### 1. must-fix: `%project` destroys a node that left the subtree before its children are taken out of it

`src/frames.lisp`, `%project`, the `:remove` branch: `(:destroy CHILD)` is emitted right after the `:remove` of a
node that moved out of the view's subtree. The reconciler removes a parent from its place *before* it removes that
parent's children from it, and `:destroy` is recursive for a view (`%view-apply` forgets the children; the run's own
ops destroy a subtree by its root only). So a child that stays inside the subtree is destroyed with the parent that
left, and the next ops name a node the view no longer has. This is the case the solver left open in `notes.md`
("relies on the reconciler emitting the child's remove before the parent's"): the order is the other one.

Contract: brief, UV contract, "Subtree views" ("the view is shown the node mounted at ROOT") and "What UV needs from
UL" ("a node that moves into or out of a view's subtree is, for that view, a mount or a removal").

Reproduction. A window `"w"` with a stack `"a"` and a stack `"p"` holding a stack `"inner"`; items are stacks keyed
`(run-key NAME)` with one text child `"t"`, and an item may hold other items. A headless view with
`:root '("w" "a")`. Model before: `g1` in `a`, `g2` in `g1`. Model after: `g1` in `inner`, `g2` in `a`.

- the run's ops of that commit: `(:remove 2 5) (:remove 5 10) (:insert 2 10 0) (:insert 9 5 0)`
  (2 = `a`, 5 = `g1`, 10 = `g2`, 9 = `inner`)
- the view's frame: `(:ops ((:remove 2 5) (:destroy 5) (:remove 5 10) (:insert 2 10 0)) 3)`
- the run's subtree at `("w" "a")`: `("a" ((:run-key "g2") ("t")))`
- the view's snapshot: `("a" (NIL))`

Scale: random placements of five run-keyed items (two of them groups) over `a`, `inner` and the groups, 400 seeds of
40 batches, three live subtree views (`("w" "p")`, `("w" "p" "inner")`, `("w" "a")`) and three that drop and return
(resync): 358 seeds reach a view whose snapshot is not the run's subtree. All 914 recorded mismatches are this case
(a node in the subtree before, mounted outside it after, with a descendant of before that is in the subtree after).
The same test with flat items (no item inside an item), 300 seeds of 40: no mismatch, so moves in and out, a root
that comes and goes and the resync path are otherwise exact.

Repair that was tried (redefined in the review image only, the source is untouched): collect the nodes that moved
out and emit their `(:destroy H)` after the last op of the frame, in the order of their removes, in place of the
`(out (list :destroy child))` inside the `:remove` branch. With that the 400 seeds of 40 give no mismatch, live and
resync.

### 2. should-fix: new exported names without a docstring (task.md, "What to build" 10)

`ui-view-root` and `ui-view-transport` (`src/views.lisp`) and the reader `headless-view-root` have no docstring
(`(documentation … 'function)` is NIL). The readers `ui-run-view-class`, `ui-run-audience-rules`,
`ui-run-view-access`, `ui-error-transport`, `ui-error-operation`, `ui-error-decision` have none as functions either;
0.6.0's readers (`ui-run-commit`, `ui-error-run`) are the same, so for those the repo's habit (the slot and the file
header) may be the answer. The two functions are plainly inside item 10.

### 3. note: a whole view of the run's mirror gets `:tree` for a commit from before its attach

`%view-resync` uses `(max kept since)` for every view. The brief says `:ops` "while the run keeps every commit after
COMMIT". For a view of the run's whole mirror with no echo owed, the kept log would serve. `:tree` is always a
correct answer, and only `ui-view-back … :commit` with a number older than the attach reaches it. The solver named
it. Not a repair; for the owner if the wire (UW) cares.

### Checked, nothing found

- Public interface: `ui-protocol/headless` has no unexported `ui-protocol` symbol accessible, and its UV forms
  (`%view-take-frame`, the `backend-view-link :after` method, `%view-apply`) call `stack-ui:` exports only.
- Rules: the audience of a reported value (`%owed-echoes`) and the view asked (`ui-request-view`) are queries on the
  run's base (`(:echo-to ?v)`, `(:ask-first ?v)`); `(ui-audience-rules)` is the two `:ask` rules and
  `:echo :per-view` adds the third, as the brief prints them. The default owes a reported value to nobody
  (decision 11 stands).
- Conditions: `%transport-call` signals `ui-transport-error` with `continue` and `detach-view`; `detach-view` only
  marks the view inside the push loop.
- `ui-protocol.asd`: version 0.7.0, the description names UV, no new third-party dependency.
- Signatures: `(ui-resync run commit &key view)`, `(ui-attach-view run &key id (class :full) principal root
  transport)`, `(ui-view-back run view &key commit)`.
- `source-check` of `src/frames.lisp`: clean.
- Not checked: the README example was not evaluated again; the cost figures in `notes.md` were not measured again;
  the published backends and `ui-spec` were not run on 0.7.0.

## Verdict

Test-op: PASS (status 0, 433 of 433), no test-driven repair needed. Review: one must-fix outside the sealed tests
(finding 1) and one should-fix (finding 2) for the one repair round; the mandatory test-op after it decides. Not
complete until that command passes.
