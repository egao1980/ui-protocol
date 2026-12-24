# Lane rules for every step agent (lane `ui-uv-2f8e`, Windows 11)

These hold for every agent that works in this checkout. They do not replace the step prompt.

## Repos and boundaries

- You write only in `D:\work\cl-workspace\lane-ui-protocol-ui-uv-2f8e` (ui-protocol, branch `agent/ui-uv-2f8e`). The brief is `D:\work\cl-workspace\lane-cl-stack-ui-uv-2f8e\docs\capabilities\ui.md`: read-only for every step.
- Never touch another repo or checkout (`ui-spec`, `ui-backend-webview`, `ui-backend-iup`, `ui-backend-tui`, `command-protocol`, `logic-protocol`, `canvas-protocol`, lisp-mcp, other `lane-*` directories). You may read them. A gap in another library is written down in `.team-solve/notes.md` (what is missing, the proposed export) and not worked around.
- `.team-solve/archive-ul-0.6.0/` is the ledger of the previous slice: read-only, and not this run's.
- Do not spawn agents. Do not commit, push, open PRs, file issues or run `cl-repo` publish commands: the coordinator does that.

## Lisp source: lisp-code only

- For `.lisp` and `.asd` use the `lisp-code` MCP server from the first search: `mcp__lisp-code__source-find-definitions`, `source-find-references`, `source-outline`, `source-read`, and `mcp__lisp-code__edit` for every change (op `new-file` for new files; several changes in one `edit` call). Load the tools with one ToolSearch `select:`.
- No generic Read, Grep, Glob-content, PowerShell or Bash reads of `.lisp` / `.asd`, and never Edit, Write or sed on them.
- Paths for lisp-code are relative to `D:\work\cl-workspace`, e.g. `lane-ui-protocol-ui-uv-2f8e/src/views.lisp`. `source-find-references` also lists other lanes' checkouts: ignore those lines.

## Live image: one named connection

- One `lisp-image` connection named after your step (`ui-uv-2f8e-<step>`), passed as `connection` on every `repl-*`, `debug-*` and `inspect` call. The server is shared with other lanes.
- Spawn with `repl-spawn {"name": "ui-uv-2f8e-<step>", "command": "ros +Q run --", "directory": "lane-ui-protocol-ui-uv-2f8e"}`, then set the source registry once with `repl-eval`:

  ```lisp
  (progn
    (require :asdf)
    (let* ((root #p"C:/Users/egao1/.local/share/cl-repository/systems/")
           (dirs (loop for sys in (uiop:subdirectories root)
                       for versions = (sort (copy-list (uiop:subdirectories sys))
                                            (lambda (a b)
                                              (uiop:version< (car (last (pathname-directory a)))
                                                             (car (last (pathname-directory b))))))
                       when versions collect (list :tree (namestring (car (last versions)))))))
      (asdf:clear-source-registry)
      (asdf:initialize-source-registry
       `(:source-registry (:tree ,(namestring (uiop:getcwd))) ,@dirs :ignore-inherited-configuration))
      (asdf:system-source-directory "ui-protocol")))
  ```

  It must answer the lane checkout. Then `repl-load-system {"system": "ui-protocol/tests"}` and `repl-run-tests {"system": "ui-protocol"}` (the whole suite takes about 30 s; the baseline is 433 tests, 40 failing, all in the seven UV suites). One case: `(rove:run-test 'ui-protocol/tests::NAME)`.
- Loop: reproduce one case, edit with `lisp-code`, `repl-compile` the changed forms, rerun that case on the same connection. `repl-eval` for experiments. No temporary driver scripts, no new process per change. An error returns the debugger state: use `debug-backtrace`, `debug-frame-locals`, `debug-invoke-restart`.
- Before you return: `repl-disconnect {"connection": …, "kill": true}`, then check no `sbcl` process whose working directory is the lane checkout is left from you. Stop only processes you started.
- Installed Lisp: sbcl-bin 2.6.11 only. No CCL, ECL or ABCL work.

## Shell

- PowerShell is the shell. Every shell command goes through the wrapper, from `D:\work\cl-workspace`: `pwsh scripts/run_cmd.ps1 -- <command>` (Git: `pwsh scripts/run_cmd.ps1 -C lane-ui-protocol-ui-uv-2f8e -- git status --short --branch`). It prints the last ten lines and a log path; read the log with the file reader when you need more.
- `cl-repo` is `cl-repo.cmd`, never an extensionless launcher. Prefix: `$env:Path = "$HOME\.roswell\bin;$env:Path"; $env:CL_REPOSITORY_DEST = "$HOME\.cl-repository-client"`. Quoted `--eval` strings are lost through the `.cmd` hop: use a file. A fresh `cl-repo.cmd test` is only a named final check; the coordinator runs the verdict.
- Scratch files: `C:\Users\egao1\AppData\Local\Temp\ui-uv-2f8e\<your step>\`, never a shared folder. Delete yours when done.
- If a tool denies permission, stop that operation and say so in your reply; do not retry it through another tool.

## Code rules

- Senior Common Lisp: match the repo's naming, file headers that state the rules, ASDF and formatting. Types where they clarify.
- **Public interface only (hard rule).** Outside a system use only what it exports: no `pkg::name`, no `%name` of another system, no `find-symbol`, tests included. `ui-protocol/headless` and `ui-protocol/gallery` are other systems than `ui-protocol` and use only its exports. A missing export of logic-protocol, policy-protocol, canvas-protocol or another dependency is written in `notes.md` for the coordinator to file; add no internal use.
- **Rules and logic go through the logic family** (`logic-protocol`, `policy-protocol`, `sat-protocol`), like `src/rules.lisp` and `src/choose.lisp`. No hand-rolled rule tables, `cond` / `case` decision chains or bespoke precedence code for allow/deny, audiences, "which view", precedence or selection. Small, local, obviously total predicates are fine.
- **Own stack first.** No new third-party dependency, no private mini-implementation of anything the stack has. cl-stack protocols and backends are allowed as dependencies.
- Errors are conditions and restarts (CLHS 9); inside the run a refusal is data. The run loop never blocks on a view or a transport.
- Tests are Rove, through the existing ASDF test-op. Floors: `(:version "rove" "0.15.1")`, `(:version "rove-fixtures" "0.1.2")`. No real sleeps, no network.
- **0.6.0 callers keep working.** Every exported 0.6.0 name keeps its signature and behaviour; the published backends and `ui-spec` must run unchanged on 0.7.0.
- **Per-view echo stays opt-in** (brief, UV decision 11). Do not change the default.
- **Sealed tests.** Every file under `tests/` is the spec. Solver, reviewer and repair never edit `tests/`, `.team-solve/task.md` or the brief, and never delete or skip an assertion. A sealed test that cannot pass: stop that part, write the file, the line and the proposed fix in `notes.md`, and say so in your reply. Only the coordinator may approve a fix to a test's shape; a change to what a test expects needs the owner.
- A new protocol or an underspecified feature is built with team-solve: this run is that. Do not start another.
- CI test workflows are disabled: do not trigger or re-enable them.
