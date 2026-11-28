(defpackage #:stack-ui-headless
  (:use #:cl)
  (:nicknames #:ui-protocol/headless)
  ;; The protocol-owned batch engine this backend drives (internal to
  ;; ui-protocol; a backend SPI export is a U1 follow-up).
  (:import-from #:ui-protocol
                #:%make-run #:%run-start #:%run-step #:%run-wait #:%run-live-p #:%run-state
                #:%run-mirror #:%run-ui-thread #:%check-ui-thread #:%enqueue
                #:%mirror-handle-key #:%backend-clock)
  (:export
   #:headless-backend
   #:make-headless-ui #:ui-step #:ui-fire #:ui-ops #:ui-snapshot #:ui-advance #:ui-quit-p
   #:headless-clipboard #:headless-focus #:headless-subscriptions #:headless-stop-count))

(in-package #:stack-ui-headless)
