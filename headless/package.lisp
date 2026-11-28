(defpackage #:stack-ui-headless
  (:use #:cl)
  (:nicknames #:ui-protocol/headless)
  (:export
   #:headless-backend
   #:make-headless-ui #:ui-step #:ui-fire #:ui-ops #:ui-snapshot #:ui-advance #:ui-quit-p
   #:headless-clipboard #:headless-focus #:headless-subscriptions #:headless-stop-count))

(in-package #:stack-ui-headless)
