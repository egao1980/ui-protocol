(defpackage #:ui-protocol/tests
  (:use #:cl #:rove #:stack-ui #:stack-ui-headless
        ;; slice UT
        #:stack-ui-debugger)
  (:shadowing-import-from #:stack-ui #:every))

(in-package #:ui-protocol/tests)
