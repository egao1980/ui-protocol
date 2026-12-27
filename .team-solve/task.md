---
system: ui-protocol
test-system: ui-protocol/tests
brief: ../lane-cl-stack-ui-commands-5f07/docs/capabilities/ui.md
---

# Slice UC, the ui half: `ui-protocol/commands` (ui-protocol 0.26.0)

Read first: `D:\work\cl-workspace\lane-ledger-ui-command-palette-5f07\step-rules.md`. Its rules hold for every step.

Implement the brief's section "UC contract, the ui half (`ui-protocol/commands`, ui-protocol 0.26.0)": the system `ui-protocol/commands` in `commands/`, package `ui-protocol/commands` with the nickname `stack-ui-commands`.

- The sealed tests are `tests/command-*-test.lisp`. The package and its exports, and the system in `ui-protocol.asd`, exist as stubs.
- `ui-protocol` itself (`src/`), the headless backend, the gallery and the debugger do not change, and `ui-protocol` does not depend on command-protocol.
- Only exported names of other systems. Who may run what is decided by command-protocol and policy-protocol.
- Every other suite of `ui-protocol/tests` stays green.

What matters most, in this order: a command hidden or disabled for the person cannot be run by an agent, by any way; an agent cannot approve for the person; a secret argument is in no tree, log, condition or printed state; the line is never evaluated and interns nothing; availability is asked again only when a fact of its rule changes.

The README and the version are the coordinator's.
