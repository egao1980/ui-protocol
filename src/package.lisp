(defpackage #:ui-protocol
  (:use #:cl)
  (:nicknames #:stack-ui)
  ;; EVERY is the subscription constructor (brief: "(every seconds message)").
  ;; Inside this package CL's EVERY is written CL:EVERY. A package that uses
  ;; both CL and STACK-UI shadowing-imports STACK-UI:EVERY.
  (:shadow #:every)
  ;; canvas-protocol already exports USE-PLACEHOLDER (a chart without a
  ;; backend); ui-protocol's restart of the same meaning is that symbol.
  (:import-from #:canvas-protocol #:use-placeholder)
  (:export
   ;; program
   #:ui-init #:ui-update #:ui-view #:ui-subscriptions
   ;; commands (plus the keyword :quit)
   #:tick #:batch #:task #:effect #:focus #:clipboard-write #:clipboard-read
   ;; subscriptions
   #:every #:app-event #:shortcut #:view-event
   ;; run
   #:run-ui #:*ui* #:*ui-backend*
   #:ui-run #:ui-run-program #:ui-run-backend
   #:ui-send #:ui-call #:ui-stop #:ui-model #:ui-dispatch #:ui-handle
   ;; nodes: common
   #:ui-node #:node-key #:node-enabled-p #:node-visible-p #:node-a11y
   #:node-props #:node-children #:node-handler
   ;; nodes: canvas components (each a subclass of the canvas class of that name)
   #:stack #:grid #:card #:details #:fieldset #:tabs #:code-block #:kv-list
   #:badge #:table #:form #:text-input #:textarea #:number-input #:date-input
   #:checkbox #:select-input #:submit-button #:chart
   ;; nodes: ui-protocol's own
   #:button #:button-label #:text #:text-string
   #:window #:window-title #:window-width #:window-height #:window-min-width
   #:window-min-height #:window-resizable-p
   #:menu-bar #:menu #:menu-label #:menu-item #:menu-item-label #:menu-item-shortcut
   #:menu-item-checked-p #:menu-separator
   #:dialog #:dialog-title #:dialog-modal-p
   #:alert #:alert-text #:alert-title #:alert-kind #:alert-buttons
   #:file-chooser #:file-chooser-mode #:file-chooser-title #:file-chooser-filters
   #:file-chooser-multiple-p #:file-chooser-directory
   #:tray #:tray-icon #:tray-tooltip
   #:drawing-view
   ;; accessibility
   #:a11y-violations
   ;; reconciler
   #:reconcile
   ;; backend protocol
   #:ui-backend
   #:backend-start #:backend-run-loop #:backend-quit #:backend-stop #:backend-call
   #:backend-ui-thread-p #:backend-requires-main-thread-p
   #:backend-create #:backend-set #:backend-insert #:backend-remove #:backend-destroy
   #:backend-commit
   #:backend-supports-p #:backend-capabilities
   #:backend-schedule #:backend-cancel-scheduled #:backend-subscribe #:backend-unsubscribe
   #:backend-clipboard-read #:backend-clipboard-write #:backend-focus
   #:backend-clock #:backend-wake
   ;; the run engine, backend-facing (src/engine.lisp)
   #:make-ui-run #:ui-run-start #:ui-run-step #:ui-run-wait #:ui-run-enqueue-call
   #:ui-run-live-p #:ui-run-state #:ui-run-ui-thread #:check-ui-thread #:ui-handle-key
   ;; FFI and threads
   #:with-toolkit-float-traps #:ui-main-thread-p
   ;; agent access (src/agent.lisp)
   #:node-role #:node-name #:node-actions
   #:ui-tree #:ui-tree-text #:ui-find
   #:ui-act #:backend-perform
   #:ui-wait-for #:backend-wait
   #:ui-watch #:ui-unwatch
   #:ui-runs #:find-ui-run #:ui-run-name #:ui-run-agent-access
   #:agent-access-policy #:ui-path-string
   #:ui-capture #:backend-capture
   #:*ui-event-origin* #:*ui-agent*
   ;; views, commits and the outbox (slice UD; brief: "UD contract")
   #:ui-run-commit #:ui-resync
   #:ui-attach-view #:ui-view-away #:ui-view-back #:ui-detach-view
   #:ui-view-link #:ui-views #:backend-view-link
   #:ui-deliver #:*ui-event-view* #:*ui-display-commit*
   #:ui-event-rules #:ui-run-event-rules
   #:ui-offline-rule #:ui-run-offline-rules
   #:ui-run-away-timeout
   ;; the fact base, stale rules, explanations and attribution (slice UR;
   ;; brief: "UR contract")
   #:ui-facts
   #:ui-query
   #:ui-run-stale-rules
   #:ui-refuse
   #:*ui-speculating*
   #:ui-explain
   #:ui-refusal-text
   #:ui-changes-since
   #:ui-view-principal
   #:*ui-event-principal*
   #:ui-stale-change
   #:ui-stale-change-text
   #:ui-stale-change-current
   #:ui-stale-change-commit
   ;; windowed collections, choose, restoration and re-parenting (slice UL;
   ;; brief: "UL contract")
   #:run-key
   #:run-key-p
   #:run-key-name
   #:ui-run-key-path
   #:collection
   #:collection-total
   #:collection-offset
   #:collection-indices
   #:ui-row
   #:choose
   #:choose-alternatives
   #:alternative
   #:alternative-node
   #:alternative-name
   #:alternative-when
   #:ui-set-view-fact
   #:ui-view-facts
   #:set-fact
   #:view-fact
   #:ui-run-view-rules
   #:ui-choose-rules
   #:ui-run-choose-rules
   #:ui-choices
   #:ui-run-choices
   #:ui-report-restoration
   #:ui-restoration
   #:ui-forget-restoration
   #:backend-view-restoration
   #:ui-hand-off
   #:hand-off
   ;; the collection of a :outside-window refusal, and the restart of a
   ;; duplicate run key (slice UL)
   #:ui-error-collection
   #:use-plain-keys
   ;; conditions
   #:ui-error #:ui-tree-error #:ui-duplicate-key #:ui-unsupported-node
   #:ui-update-error #:ui-view-error #:ui-backend-error #:ui-wrong-thread
   #:ui-not-main-thread #:ui-no-backend
   #:ui-not-actionable #:ui-action-needs-approval #:ui-wait-timeout
   #:ui-unknown-view
   #:ui-error-message #:ui-error-node #:ui-error-reason #:ui-error-key-path #:ui-error-key
   #:ui-error-backend #:ui-error-program #:ui-error-ui-message #:ui-error-model
   #:ui-error-cause #:ui-error-operation #:ui-error-thread #:ui-error-expected
   #:ui-error-action #:ui-error-payload #:ui-error-decision #:ui-error-run
   #:ui-error-spec #:ui-error-seconds #:ui-error-view
   ;; restarts (CLHS CONTINUE and USE-VALUE are used as they are)
   #:use-positions #:use-placeholder #:skip-node #:retry-message #:skip-message
   #:retry-view #:use-previous-view #:abort-run #:run-on-main-thread
   #:skip-action #:approve #:deny
   ;; restarts of UI-STALE-CHANGE (slice UR)
   #:use-current
   #:rebase
   #:force
   #:ui-view-classes
   #:ui-view-as
   #:ui-run-view-class
   #:ui-run-mirrors
   #:ui-view-root
   #:ui-view-transport
   #:ui-audience-rules
   #:ui-run-audience-rules
   #:ui-run-view-access
   #:ui-view-denied
   #:ui-request-view
   #:ui-view-offline-rules
   #:ui-transport
   #:transport-frame
   #:transport-link
   #:ui-transport-error
   #:ui-error-transport
   #:detach-view
   #:local-transport
   #:make-local-transport
   #:local-transport-take
   #:heading
   #:separator
   #:progress
   #:image
   #:icon
   #:link
   #:item-list
   #:toolbar
   #:status-bar
   #:scroll
   #:split
   #:slider
   #:switch
   #:radio-group
   #:popover
   #:option
   #:listbox
   #:tree
   #:tree-item
   #:combobox
   #:ui-selection-rules
   #:node-owned-props
   #:ui-node-state
   #:ui-reported-props
   #:ui-run-debugger
   #:ui-why
   #:ui-view-results
   #:ui-act-log
   #:ui-run-act-history
   #:ui-check-access
   #:ui-node-props
   #:ui-set-node-fact
   #:ui-node-facts
   #:ui-node-secrecy
   #:ui-told-prop
   #:backend-text-selection
   #:ui-node-name
   #:ui-backend-warning
   #:ui-backend-warn
   #:ui-adopt-run
   #:adopt-run
   #:ui-dead-thread
   #:backend-adoptable-p
   #:+ui-dropped-text-limit+
   #:*ui-drop-source*
   #:ui-form-fields
   #:ui-error-features
   #:ui-dispatch-display
   #:ui-error-text))

(in-package #:ui-protocol)
