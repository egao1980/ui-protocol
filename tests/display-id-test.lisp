(in-package #:ui-protocol/tests)

;;; display-id-test (ui-protocol#39): :DISPLAY names the backend's own display
;;; in the restoration functions, so it is not a view id. A view attached under
;;; it was handed the display's restoration record and its reports replaced it.
;;; UI-ATTACH-VIEW now refuses the id (a TYPE-ERROR, with CHECK-TYPE's
;;; STORE-VALUE). Uses the bench of inspection-test.

(defparameter +display-record+ '((("main" "name") :scroll 42)))

(deftest display-is-not-a-view-id
  (with-bench (run)
    (ui-report-restoration run :display +display-record+)
    (ok (signals (setf *ut-sink* (ui-attach-view run :id :display)) 'type-error)
        "UI-ATTACH-VIEW refuses the id :DISPLAY")
    (ok (signals (setf *ut-sink* (make-headless-view run :id :display)) 'type-error)
        "so a headless view cannot take it either")
    (ok (null (ui-views run)) "nothing was attached")
    (ok (equal +display-record+ (ui-restoration run :display))
        "the display's record is as it was")))

(deftest display-id-store-value-attaches-under-another-id
  (with-bench (run)
    (ui-report-restoration run :display +display-record+)
    (let ((id (handler-bind ((type-error (lambda (c) (store-value "tab" c))))
                (ui-attach-view run :id :display))))
      (ok (equal "tab" id) "STORE-VALUE gives another id")
      (ok (equal '("tab") (mapcar (lambda (view) (getf view :id)) (ui-views run))))
      (ok (null (ui-restoration run "tab")) "the new view was handed nothing of the display's")
      (ui-report-restoration run "tab" '((("main" "name") :scroll 7)))
      (ok (equal +display-record+ (ui-restoration run :display))
          "and its reports do not reach the display's record"))))
