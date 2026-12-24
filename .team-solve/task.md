---
system: ui-protocol
test-system: ui-protocol/tests
brief: https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md#uv-contract
---

# Slice UV: several views per run (ui-protocol 0.7.0)

Queue item: https://github.com/egao1980/cl-stack/issues/1102 (lane `ui-uv-2f8e`).

Contract: the "UV contract", "UV contract decisions" and "Tests (slice UV, headless)"
subsections of `docs/capabilities/ui.md` in egao1980/cl-stack.

State: contract written, NOT sealed. This branch is cut from 0.5.0 (f9da288). The
solve waits for ui-protocol 0.6.0 (slice UL, cl-stack#1118). Before the seal:

1. rebase this branch on the published 0.6.0 main;
2. adjust the seven UV suites to 0.6.0's seams (disclose each change);
3. bump the version to 0.7.0, then `check-feature --seal`.

Acceptance: the seven suites below pass, and every sealed suite (U0, UA, UD, UR, UL)
still passes unchanged.

- `tests/view-class-test.lisp` (also the helpers of the seven)
- `tests/subtree-view-test.lisp`
- `tests/echo-test.lisp`
- `tests/quit-frame-test.lisp`
- `tests/transport-test.lisp`
- `tests/view-access-test.lisp`
- `tests/request-view-test.lisp`

On 0.5.0: 324 tests, 40 fail (the UV cases; `echo-is-for-the-run-by-default` passes
by design: it pins the 0.5.0 default), the 283 older ones pass.

Two cases need a 0.6.0 fact, `(:view VIEW CLASS)`: `echo-rules-of-the-program`,
`request-rules-of-the-program`.

Rules for the solve: the audience, `:outside` and `:denied` rules are logic-protocol
rule forms beside `src/rules.lisp`; access goes through policy-protocol. No rule
tables or `cond` chains. Public interfaces only. Exports are already in
`src/package.lisp` and `headless/package.lisp`.
