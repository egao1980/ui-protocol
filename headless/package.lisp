(defpackage #:stack-ui-headless
  (:use #:cl)
  (:nicknames #:ui-protocol/headless)
  ;; Only exported ui-protocol names: the backend protocol and the run engine
  ;; (ui-protocol src/engine.lisp), as written in the code with STACK-UI:.
  (:export
   #:headless-backend
   #:make-headless-ui #:ui-step #:ui-fire #:ui-ops #:ui-snapshot #:ui-advance #:ui-quit-p
   #:headless-clipboard #:headless-focus #:headless-subscriptions #:headless-stop-count))

(in-package #:stack-ui-headless)
