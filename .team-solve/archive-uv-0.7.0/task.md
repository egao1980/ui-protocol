---
system: ui-protocol
test-system: ui-protocol/tests
brief: ../lane-cl-stack-ui-uv-2f8e/docs/capabilities/ui.md
---

# Slice UV: several views per run (ui-protocol 0.7.0)

Queue item: https://github.com/egao1980/cl-stack/issues/1102 (lane `ui-uv-2f8e`).
Every agent that works here also follows `.team-solve/lane-rules.md`.

## The contract

In the brief (`docs/capabilities/ui.md`, a long file: read these parts, not all of it):

- "Several views" with its three subsections **"UV contract"**, **"UV contract decisions"** and
  **"Tests (slice UV, headless)"**: this is what to build. The decisions are locked.
- What it stands on: "UD contract", "UR contract", "UL contract" (and their decisions) for views, links,
  the outbox, resync, the fact base, the event rules, restoration, `choose` and the view facts.

The seven suites are the acceptance tests (`tests/view-class-test.lisp`, which also holds their helpers,
`subtree-view-test`, `echo-test`, `quit-frame-test`, `transport-test`, `view-access-test`,
`request-view-test`). Baseline at the seal: 433 tests, 40 fail (all UV cases), 393 pass
(the 392 of 0.6.0 main and `echo-is-for-the-run-by-default`, which pins the default and passes by design).

Done when every test of `ui-protocol/tests` passes, in a fresh process.

## What to build (ui-protocol 0.7.0)

1. **Mirrors per view class.** `ui-view-classes`, `ui-view-as`, the run option `:view-class`
   (`ui-run-view-class`), `ui-run-mirrors`. One handle sequence and one commit number per run. The fact
   base holds the nodes of every mirror, `(:mirror H CLASS)` for the nodes of the others.
2. **Frames per view.** `(ui-resync run commit &key view)`; one frame per commit for every connected view,
   also with no op; `:end` on a run that has ended.
3. **Subtree views.** `ui-attach-view … :root`, `ui-view-root`; the projection of the view's mirror; an
   event outside the sender's tree is `:gone` by a rule on `(:outside ID)`; a request is cancelled when no
   view that shows it is left.
4. **Reported values.** `ui-audience-rules`, `:audience-rules`, `ui-run-audience-rules`; the echo op of
   the commit being made, owed to its audience only, in a resync too. The default owes it to nobody:
   **per-view echo stays opt-in** (decision 11; the owner decides the default, do not flip it).
5. **The end of a run.** The `:end` frame, then every view given up; no message after the quit.
6. **Transports.** `ui-transport`, `transport-frame`, `transport-link`, `:transport`,
   `ui-view-transport`, `ui-view-back … :commit`, `ui-transport-error` with `continue` and `detach-view`;
   `local-transport`, `make-local-transport`, `local-transport-take`; `ui-view-offline-rules`.
7. **Which view is asked.** `ui-request-view` and the `:ask` rules.
8. **Access per view.** `:view-access`, `ui-run-view-access`, `ui-view-denied` with `use-value`, the
   `:denied` refusal by a rule on `(:denied ID)`.
9. **The headless view** follows all of it: `make-headless-view … :root`, `headless-view-root`, its own
   frames through `ui-resync … :view`, the `:end` frame, key paths of its own tree in `headless-view-fire`.
10. Version 0.7.0 in `ui-protocol.asd` (the description names UV), new source files listed there; a
    README section with one example that was evaluated; docstrings on every new exported name.

The exports are already in `src/package.lisp` and `headless/package.lisp`. A name the implementation needs
and that is not exported yet is added there and named in `notes.md`.

## Rules of this slice

- **0.6.0 keeps working.** Every exported 0.6.0 name keeps its signature and behaviour; new keyword
  arguments and options are the only changes. The brief names the three exceptions (a run that ends gives
  its views up; `ui-resync` on an ended run; the request rule). The published `ui-backend-webview`,
  `ui-backend-tui`, `ui-backend-iup` and `ui-spec` run on it unchanged: a backend that knows nothing of
  transports, mirrors or audiences works. Every sealed suite (U0, UA, UD, UR, UL) passes unchanged.
- **Rules go through the logic family** (workspace rule `rules-and-logic`). Who is owed a reported value,
  which view is asked, `:outside` and `:denied` are logic-protocol rule forms as data, beside those of
  `src/rules.lisp`, queried on the run's fact base; access is a policy-protocol evaluation, as
  `src/agent.lisp` does it. No hand-written `cond` / `case` chain or precedence code decides any of them.
  Lisp builds facts and takes the answer. If the published family cannot express something, keep it
  minimal behind one function and name it in `notes.md` to be filed.
- **Public interface only.** `ui-protocol/headless` and `ui-protocol/gallery` use only what `ui-protocol`
  exports; of the dependencies only exported symbols. No `pkg::name`, no `find-symbol`.
- **No new third-party dependency.** cl-stack protocols and backends are allowed.
- **Errors are conditions and restarts** (skill `cl-stack-conditions`); inside the run a refusal is data.
  The run never blocks on a view or a transport.
- **Cost.** A run with no view, no class of its own and the default rules pays nothing measurable for
  UV: no second `ui-view-as` call, no audience query when nobody reported a value. Per commit the work is
  per mirror and per connected view, not per node per view. Keep the three ratios of
  `reconcile-scale-test` passing; put what you measured in `notes.md`.
- **Tests are the spec.** Do not edit `tests/`, this file or the brief; do not delete or skip assertions.
  No real sleeps and no network in what you add. Leave no build files under `tests/`.
- Not in this slice: `query` itself, a choice or a collection window per view (cl-stack#1132), anything
  in another repository.
