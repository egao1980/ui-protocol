(defpackage #:stack-ui-headless
  (:use #:cl)
  (:nicknames #:ui-protocol/headless)
  ;; Only exported ui-protocol names: the backend protocol and the run engine
  ;; (ui-protocol src/engine.lisp), as written in the code with STACK-UI:.
  (:export
   #:headless-backend
   #:make-headless-ui #:ui-step #:ui-fire #:ui-ops #:ui-snapshot #:ui-advance #:ui-quit-p
   #:headless-clipboard #:headless-focus #:headless-subscriptions #:headless-stop-count
   ;; scripted views (slice UD; brief: "UD contract")
   #:headless-view #:make-headless-view
   #:headless-view-id #:headless-view-class #:headless-view-link #:headless-view-commit
   #:headless-view-snapshot #:headless-view-frames #:headless-view-outbox
   #:headless-view-results
   #:headless-view-fire #:headless-view-drop #:headless-view-return
   #:headless-view-resend #:headless-view-close
   ;; restoration records (slice UL; brief: "UL contract")
   #:headless-view-note
   #:headless-view-restoration
   #:headless-view-root
   #:start-headless-ui))

(in-package #:stack-ui-headless)
