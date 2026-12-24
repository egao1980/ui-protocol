# Lane rules for every step agent (lane `ui-ul-6b1d`, Windows 11)

These hold for every agent that works in this checkout. They do not replace the step prompt.

## Repos and boundaries

- You write only in `D:\work\cl-workspace\lane-ui-protocol-ui-ul-6b1d` (ui-protocol, branch `agent/ui-ul-6b1d`). The brief lives in `D:\work\cl-workspace\lane-cl-stack-ui-ul-6b1d\docs\capabilities\ui.md`; only the contract author writes it.
- Never touch another repo or checkout (`ui-spec`, `ui-backend-webview`, `ui-backend-iup`, `ui-backend-tui`, `command-protocol`, `logic-protocol`, lisp-mcp, other `lane-*` directories). You may read them. A gap in another library is written down in `.team-solve/notes.md` (what is missing, the proposed export) and not worked around.
- Do not spawn agents. Do not push, open PRs, file issues or run `cl-repo` publish commands: the coordinator does that.

## Lisp source: lisp-code only

- For `.lisp` and `.asd` use the `lisp-code` MCP server from the first search: `mcp__lisp-code__source-find-definitions`, `source-find-references`, `source-outline`, `source-read`, and `mcp__lisp-code__edit` for every change (op `new-file` for new files; several changes in one `edit` call). Load the tools with one ToolSearch `select:`.
- No generic Read, Grep, Glob-content, PowerShell or Bash reads of `.lisp` / `.asd`, and never Edit, Write or sed on them.
- Paths for lisp-code are relative to `D:\work\cl-workspace`, e.g. `lane-ui-protocol-ui-ul-6b1d/src/reconcile.lisp`.

## Live image: one named connection

- One `lisp-image` connection named after your step (`ui-ul-6b1d-<step>`), passed as `connection` on every `repl-*`, `debug-*` and `inspect` call. The server is shared with other lanes.
- `repl-spawn` with the default command fails in cl-repo projects (lisp-mcp#145, #149). Spawn with:
  `repl-spawn {"name": "ui-ul-6b1d-<step>", "command": "ros +Q run --", "directory": "lane-ui-protocol-ui-ul-6b1d"}`
  then set the source registry once with `repl-eval`:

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

  It must answer the lane checkout. Then `repl-load-system` / `repl-run-tests {"system": "ui-protocol"}` (the whole suite takes about 20 s; the 0.5.0 baseline is 283 passing cases).
- Loop: reproduce one case, edit with `lisp-code`, `repl-compile` the changed forms, rerun that case on the same connection. `repl-eval` for experiments. No temporary driver scripts, no new process per change. An error returns the debugger state: use `debug-backtrace`, `debug-frame-locals`, `debug-invoke-restart`.
- Before you return: `repl-disconnect {"connection": …, "kill": true}`, then check no `sbcl` process whose working directory is the lane checkout is left from you.
- Installed Lisp: sbcl-bin 2.6.11 only. No CCL, ECL or ABCL work.

## Shell

- PowerShell is the shell. Every shell command goes through the wrapper, from `D:\work\cl-workspace`: `pwsh scripts/run_cmd.ps1 -- <command>` (Git: `pwsh scripts/run_cmd.ps1 -C lane-ui-protocol-ui-ul-6b1d -- git status --short --branch`). It prints the last ten lines and a log path; read the log with the file reader when you need more.
- `cl-repo` is `cl-repo.cmd`, never an extensionless launcher. Prefix: `$env:Path = "$HOME\.roswell\bin;$env:Path"; $env:CL_REPOSITORY_DEST = "$HOME\.cl-repository-client"`. Quoted `--eval` strings are lost through the `.cmd` hop: use a file. A fresh `cl-repo.cmd test` is only a named final check; the coordinator runs the verdict.
- Scratch files: `C:\Users\egao1\AppData\Local\Temp\ui-ul-6b1d\<your step>\`, never a shared folder. Delete yours when done.

## Code rules

- Senior Common Lisp: match the repo's naming, file headers that state the rules, ASDF and formatting. Types where they clarify.
- **Public interface only (hard rule).** Outside a system use only what it exports: no `pkg::name`, no `%name` of another system, no `find-symbol`, tests included. `ui-protocol/headless` and `ui-protocol/gallery` are other systems than `ui-protocol` and use only its exports. A missing export of logic-protocol, policy-protocol, canvas-protocol or another dependency is written in `notes.md` for the coordinator to file; add no internal use.
- **Rules and logic go through the logic family** (`logic-protocol`, `policy-protocol`, `sat-protocol`), like `src/rules.lisp`. No hand-rolled rule tables, `cond` / `case` decision chains or bespoke precedence code for allow/deny, precedence, selection, staleness or "which alternative". Small, local, obviously total predicates are fine.
- **Own stack first.** No new third-party dependency, no private mini-implementation of anything the stack has. cl-stack protocols and backends are allowed as dependencies.
- Errors are conditions and restarts (CLHS 9); inside the run a refusal is data. The run loop never blocks on a view.
- Tests are Rove, through the existing ASDF test-op. Floors: `(:version "rove" "0.15.1")`, `(:version "rove-fixtures" "0.1.2")`. No real sleeps, no network.
- **0.5.0 callers keep working.** Every exported 0.5.0 name keeps its signature and behaviour; published backends (`ui-backend-webview` 0.1.0) and `ui-spec` 0.1.0 must run unchanged on 0.6.0.
- **Sealed tests.** The U0, UA, UD and UR suites and, once sealed, the UL suites are the spec. Solver, reviewer and repair never edit `tests/`, `.team-solve/task.md` or the brief, and never delete or skip an assertion. A sealed test that cannot pass: stop that part, write the file, the line and the proposed fix in `notes.md`, and say so in your reply.
- A new protocol or an underspecified feature is built with team-solve: this run is that. Do not start another.

## Commits (only the steps that are told to commit)

- Terse message. The last line is exactly `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>` and nothing follows it. No session ids or session URLs anywhere.
