(in-package #:ui-protocol/tests)

;;; a11y-test: the accessibility lint and a11y props.
;;; Brief: "Accessibility fields", proposed decision "Accessibility lint";
;;; src/a11y.lisp header.

(defun initial-view (name)
  (let ((program (stack-ui-gallery:gallery-program name)))
    (ui-view program (ui-init program))))

;;; Brief "Accessibility fields": a gallery with labels has no violations.
(deftest labelled-gallery-is-clean
  (dolist (name (remove :unlabelled (stack-ui-gallery:gallery-names)))
    (ok (null (a11y-violations (initial-view name)))
        (format nil "gallery ~S: no violations" name))))

;;; ... and one without labels has exactly the expected ones, in tree order.
(deftest unlabelled-gallery-violations
  (ok (equal '((:kind :unnamed :key-path ("main" "icon-button"))
               (:kind :unnamed :key-path ("main" "search"))
               (:kind :unnamed-image :key-path ("main" "canvas")))
             (a11y-violations (initial-view :unlabelled)))))

(deftest a11y-violation-kinds
  (flet ((kinds (&rest children)
           (mapcar (lambda (v) (getf v :kind)) (a11y-violations (window children :key "w")))))
    (ok (equal '(:unnamed) (kinds (button "" :key "b"))) "an empty label is no label")
    (ok (null (kinds (button "" :key "b" :a11y '(:label "Close")))) ":a11y :label names it")
    (ok (equal '(:unnamed :unnamed :unnamed) (kinds (checkbox "c") (select-input "s" '("a"))
                                                    (submit-button ""))))
    (ok (null (kinds (text "") (stack nil))) "non-interactive nodes need no name")
    (ok (equal '(:unnamed) (kinds (canvas:text-input "q"))) "plain canvas inputs count")
    (ok (equal '(:unnamed-image) (kinds (chart :line :series (list (canvas:make-series "s" '((0 . 1))))))))
    (ok (null (kinds (chart :line :title "Sales" :series (list (canvas:make-series "s" '((0 . 1))))))))
    (ok (null (kinds (drawing-view :a11y '(:description "A plot")))))
    (ok (null (kinds (button "" :a11y '(:hidden t)))) "hidden nodes are skipped")
    (ok (equal '(("w" (stack 0) "deep"))
               (mapcar (lambda (v) (getf v :key-path))
                       (a11y-violations (window (list (stack (list (button nil :key "deep")))) :key "w"))))
        "key paths use effective keys")))

;;; Brief "Accessibility fields": the a11y fields are props.
(deftest a11y-fields-are-props
  (ok (equal '(:label "Go" :live :polite)
             (cdr (assoc :a11y (node-props (button "x" :a11y '(:label "Go" :live :polite)))))))
  (let ((run (make-headless-ui
              (fixed-view (lambda (m) (declare (ignore m))
                            (window (list (text "t" :key "t" :a11y '(:description "D"))) :key "w"))))))
    (ok (equal '(:description "D") (snap-prop run '("w" "t") :a11y)) "they reach the backend")))
