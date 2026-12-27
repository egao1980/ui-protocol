(defsystem "ui-protocol"
  :version "0.29.0"
  :description "Native cross-platform desktop UI for cl-stack: program GFs, node trees over canvas-protocol components, a linear reconciler with run keys, backends, agent access, views with links, an outbox contract and resync, a standing fact base, principals, stale rules and explained refusals, restoration records and the hand-off, windowed collections, choose with facts about views, several views per run: a mirror per view class, subtree views, a frame per view and commit, audience rules, transports, access per view; the wider vocabulary: headings, images, links, toolbars, scroll and split, sliders, switches and radio groups, popovers and context menus, listbox, tree and combobox on one selection model, view-owned node state, field states, drag and drop; a debugger and inspector of a running UI: the debugger seam, proofs of facts, event results and the act log as data, and tool windows in ui-protocol/debugger (U0, UA, UD, UR, UL, UV, UN, UT)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "canvas-protocol" "0.19.0")
               (:version "event-protocol" "0.2.2")
               (:version "policy-protocol" "0.6.1")
               (:version "log-protocol" "0.3.0")
               ;; the run's rule sets (src/rules.lisp); the Datalog backend
               ;; sets LOGIC-PROTOCOL:*LOGIC-BACKEND* when it loads
               (:version "logic-protocol" "0.8.1")
               (:version "logic-backend-datalog" "0.8.1")
               "bordeaux-threads"
               "float-features"
               ;; the weak registry of runs (src/run.lisp)
               "trivial-garbage"
               (:version "trivial-main-thread" "2.0.1"))
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "nodes")
               ;; the wider vocabulary and node state (slice UN)
               (:file "vocabulary")
               (:file "commands")
               (:file "backend")
               (:file "reconcile")
               ;; what a secret node may tell (ui-protocol#71)
               (:file "secrets")
               (:file "run")
               (:file "rules")
               ;; what a view's :submit says of the read-only fields (#96)
               (:file "submits")
               ;; transports (slice UV)
               (:file "transport")
               (:file "views")
               ;; what a person is filling in (#129)
               (:file "filling")
               ;; mirrors, subtrees, frames and audiences of several views
               ;; (slice UV)
               (:file "frames")
               (:file "audience")
               (:file "engine")
               (:file "threads")
               (:file "a11y")
               (:file "agent")
               ;; choose, facts about views (slice UL)
               (:file "choose"))
  :in-order-to ((test-op (test-op "ui-protocol/tests"))))

(defsystem "ui-protocol/headless"
  :description "ui-protocol backend that records ops on a Lisp tree, with a virtual clock"
  :depends-on ("ui-protocol")
  :pathname "headless"
  :serial t
  :components ((:file "package")
               (:file "headless")))

(defsystem "ui-protocol/gallery"
  :description "ui-protocol programs with scripts and checks, run by every backend probe, and tool windows on live runs"
  ;; the tool windows (slice UT): the debugger, on targets that have no display
  :depends-on ("ui-protocol" "ui-protocol/headless" "ui-protocol/debugger" "bordeaux-threads")
  :pathname "gallery"
  :serial t
  :components ((:file "package")
               (:file "gallery")))

;; Slice UT (brief: "UT contract"): a debugger and inspector of a running UI,
;; written as ui-protocol programs. Only exported names of its dependencies.
(defsystem "ui-protocol/debugger"
  :description "A debugger and inspector of a running ui-protocol UI: an inspection of a run, its snapshot, stops with the run's restarts, the tool window and its panels"
  :depends-on ("ui-protocol"
               ;; CANVAS:COLUMN, for the tables of the panels
               (:version "canvas-protocol" "0.9.0")
               "bordeaux-threads"
               ;; the last stop's condition is kept weakly
               "trivial-garbage")
  :pathname "debugger"
  :serial t
  :components ((:file "package")
               (:file "debugger")
               (:file "inspection")
               (:file "snapshot")
               (:file "stops")
               ;; what is typed into Query and Value -> a datum
               (:file "typed-text")
               (:file "window")
               (:file "panels")
               (:file "tool")))

;; Slice UC (brief: "UC contract, the ui half"): commands declared with
;; command-protocol as buttons, menu items, a palette, forms and agent actions.
;; ui-protocol itself does not load command-protocol.
(defsystem "ui-protocol/commands"
  :description "Declared commands (command-protocol) in a ui-protocol program: nodes that follow a command's availability, the gate every invocation goes through, the approval, the form for missing arguments, the palette, and the commands as agent actions"
  :depends-on ("ui-protocol"
               (:version "command-protocol" "0.1.2")
               "schema-protocol"
               (:version "policy-protocol" "0.6.1")
               (:version "log-protocol" "0.3.0")
               "bordeaux-threads")
  :pathname "commands"
  :serial t
  :components ((:file "package")
               (:file "program")
               (:file "refusals")
               (:file "arguments")
               (:file "answers")
               (:file "nodes")
               (:file "gate")
               (:file "approval")
               (:file "form")
               (:file "palette")
               (:file "commands")
               (:file "agents")))

(defsystem "ui-protocol/tests"
  :depends-on ("ui-protocol" "ui-protocol/headless" "ui-protocol/gallery"
               ;; slice UT
               "ui-protocol/debugger"
               ;; slice UC
               "ui-protocol/commands"
               (:version "command-protocol" "0.1.2")
               "schema-protocol"
               "policy-protocol" "log-protocol"
               ;; slice UR: a proof's fact, and a backend without aggregates
               "logic-protocol"
               "logic-backend-datalog"
               (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2")
               "bordeaux-threads" "trivial-main-thread")
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "support")
               (:file "program-test")
               (:file "tree-test")
               (:file "reconcile-test")
               (:file "events-test")
               (:file "subscription-test")
               (:file "thread-test")
               (:file "main-thread-test")
               (:file "engine-test")
               (:file "conditions-test")
               (:file "a11y-test")
               (:file "gallery-test")
               (:file "agent-tree-test")
               (:file "agent-act-test")
               (:file "agent-policy-test")
               (:file "agent-watch-test")
               ;; slice UD (view-link-test has the helpers of the four suites)
               (:file "view-link-test")
               (:file "outbox-test")
               (:file "resync-test")
               (:file "away-cancel-test")
               ;; ui-protocol#14
               (:file "wait-deadline-test")
               ;; slice UR (fact-base-test has the helpers of the three suites)
               (:file "fact-base-test")
               (:file "stale-rule-test")
               (:file "agent-base-test")
               ;; slice UL (run-key-test has the helpers of the six suites)
               (:file "run-key-test")
               (:file "reconcile-scale-test")
               (:file "restoration-test")
               (:file "collection-test")
               (:file "choose-test")
               ;; the review of slice UL (.team-solve/review.md)
               (:file "ul-review-test")
               ;; ui-protocol#32
               (:file "act-log-test")
               (:file "view-class-test")
               (:file "subtree-view-test")
               (:file "echo-test")
               (:file "quit-frame-test")
               (:file "transport-test")
               (:file "view-access-test")
               (:file "request-view-test")
               ;; the review of slice UV (.team-solve/review.md)
               (:file "uv-review-test")
               ;; the wider vocabulary and node state (slice UN, 0.8.0): the contract
               (:file "vocabulary-test")
               (:file "extension-prop-test")
               (:file "anchored-test")
               (:file "selection-test")
               (:file "tree-node-test")
               (:file "combobox-test")
               (:file "node-state-test")
               (:file "drag-drop-test")
               (:file "un-gallery-test")
               ;; slice UT (inspection-test has the helpers of the six suites)
               (:file "inspection-test")
               (:file "stop-test")
               (:file "debugger-window-test")
               (:file "restart-window-test")
               (:file "debugger-seam-test")
               (:file "tool-gallery-test")
               ;; ui-protocol#39 (uses the bench of inspection-test)
               (:file "display-id-test")
               ;; the review of slice UT (.team-solve/ut-review.md)
               (:file "ut-review-test")
               (:file "node-props-test")
               (:file "node-facts-test")
               ;; ui-protocol#56
               (:file "secret-test")
               (:file "secret-view-test")
               ;; ui-protocol#71
               (:file "secret-names-test")
               ;; ui-protocol#77
               (:file "secret-container-test")
               ;; ui-protocol#80
               (:file "secret-alert-test")
               (:file "text-selection-test")
               ;; ui-protocol#91
               (:file "read-only-test")
               ;; ui-protocol#87
               (:file "typed-value-test")
               (:file "dead-thread-test")
               (:file "row-key-test")
               (:file "drawing-view-test")
               (:file "drop-source-test")
               (:file "submit-fields-test")
               (:file "tree-data-test")
               (:file "node-class-test")
               (:file "chart-props-test")
               (:file "fact-cost-test")
               (:file "filling-in-test")
               (:file "display-first-test")
               ;; slice UC, the ui half (command-support has the helpers of the seven)
               (:file "command-support")
               (:file "command-node-test")
               (:file "command-gate-test")
               (:file "command-approval-test")
               (:file "command-question-test")
               (:file "command-form-test")
               (:file "command-secret-test")
               (:file "command-guard-test")
               (:file "command-palette-test")
               (:file "command-agent-test")
               (:file "command-hazard-test")
               (:file "command-review-test"))
  :perform (test-op (o c)
                    ;; RUN-SUITE, not RUN: ROVE:RUN calls LOAD-SYSTEM, a recursive OPERATE
                    ;; inside this perform (#5). TEST-OP already loaded the system.
                    (unless (symbol-call :rove :run-suite :ui-protocol/tests)
                      (error "tests failed for ~A" (component-name c)))))
