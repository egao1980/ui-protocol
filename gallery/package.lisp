(defpackage #:stack-ui-gallery
  (:use #:cl #:stack-ui)
  (:nicknames #:ui-protocol/gallery)
  (:shadowing-import-from #:stack-ui #:every)
  (:export #:gallery-names #:gallery-program #:gallery-script #:gallery-checks))

(in-package #:stack-ui-gallery)
