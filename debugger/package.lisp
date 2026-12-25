(defpackage #:stack-ui-debugger
  (:use #:cl)
  (:nicknames #:ui-protocol/debugger)
  ;; Only exported names of ui-protocol and policy-protocol, written in the
  ;; code with STACK-UI: and STACK-POLICY: (brief: "UT contract").
  (:export
   ;; an inspection: one observer of one run
   #:ui-inspect #:ui-inspection
   #:ui-inspection-run #:ui-inspection-live-p #:ui-inspection-close
   #:ui-inspection-windows
   ;; the snapshot
   #:ui-inspection-snapshot
   ;; stops: the condition and restart surface
   #:with-ui-debugger #:ui-inspection-debugger
   #:ui-inspection-stops #:ui-inspection-pending
   #:ui-choose-restart #:ui-decline-stop
   #:ui-stale-stop #:ui-stale-stop-id #:ui-stale-stop-outcome
   ;; the tool window
   #:debugger #:make-debugger #:debugger-panel #:debugger-panels
   #:debug-ui
   #:debugger-inspection))

;;; Beyond the contract's list: DEBUGGER-INSPECTION, the inspection of a tool
;;; window's program (GALLERY-TOOL-TARGET of ui-protocol/gallery reads it).
