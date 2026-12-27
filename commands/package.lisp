(defpackage #:ui-protocol/commands
  (:use #:cl)
  (:nicknames #:stack-ui-commands)
  ;; Only exported names of ui-protocol, command-protocol, schema-protocol,
  ;; policy-protocol and log-protocol, written in the code with their prefix
  ;; (brief: "UC contract, the ui half").
  (:export
   ;; the program and its state
   #:command-program
   #:model-command-state #:model-with-command-state
   #:command-surfaces
   #:with-command-view
   ;; nodes
   #:command-button #:command-item
   #:availability-questions
   ;; the palette
   #:open-palette #:close-palette #:+palette-line-limit+
   ;; agents
   #:ui-commands #:ui-run-command
   #:ui-command-refused #:ui-command-refused-reason
   #:ui-command-refused-text #:ui-command-refused-command #:command-approval-key))
