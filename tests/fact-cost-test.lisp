(in-package #:ui-protocol/tests)

;;; The cost of one reported fact does not depend on how many others the run has
;;; (0.27.1, ui-protocol#124). Timed as reconcile-scale-test does: the least of several
;;; rounds at one size and at eight times that size. Work that reads every fact gives
;;; about 8, a lookup about 1.

(defparameter +fact-cost-bound+ 4
  "The largest ratio allowed between a run with many facts and one with few.")

(defun fc-run (&rest options)
  (apply #'make-headless-ui
         (make-program :view (lambda (m) (declare (ignore m)) (window (list (text "x" :key "t")) :key "w"))
                       :update (lambda (m msg) (values m (list :fact (first msg) (second msg)))))
         options))

(defun fc-view-facts (run n)
  (dotimes (i n run)
    (ui-set-view-fact run :display (format nil "junk~D" i) i)))

(deftest view-fact-cost
  (testing "a fact that changes"
    (ok (< (scale-ratio (lambda (n)
                          (let ((run (fc-view-facts (fc-run) n)) (i 0))
                            (least-seconds 5 (lambda () (ui-set-view-fact run :display "junk1" (incf i)))))))
           +fact-cost-bound+)))
  (testing "a fact that comes and goes"
    (ok (< (scale-ratio (lambda (n)
                          (let ((run (fc-view-facts (fc-run) n)))
                            (least-seconds 5 (lambda ()
                                               (ui-set-view-fact run :display "new" 1)
                                               (ui-set-view-fact run :display "new" nil))))))
           +fact-cost-bound+)))
  (testing "a new fact, where a rule of the program derives view facts"
    (ok (< (scale-ratio (lambda (n)
                          (let ((run (fc-view-facts
                                      (fc-run :view-rules '((stack-logic:rule (:view-fact ?v :wide t)
                                                             :- (:view-fact ?v :width 900))))
                                      n))
                                (i 0))
                            (least-seconds 5 (lambda ()
                                               (ui-set-view-fact run :display (format nil "n~D" (incf i)) 1))))))
           +fact-cost-bound+))))

;;; What a view reported is told from what a rule derives of it, as before.
(deftest reported-fact-beside-a-derived-one
  (let ((run (fc-run :view-rules '((stack-logic:rule (:view-fact ?v :wide t)
                                    :- (:view-fact ?v :width 900))))))
    (flet ((base () (ui-view-facts run :display))
           (wide-p () (and (ui-query run '(:view-fact :display :wide ?x)) t)))
      (ui-set-view-fact run :display :width 900)
      (ok (wide-p) "derived")
      (ok (equal '((:view-fact :display :width 900)) (base)))
      (ui-set-view-fact run :display :wide t)
      (ok (member '(:view-fact :display :wide t) (base) :test #'equal) "reported too")
      (ui-set-view-fact run :display :width 100)
      (ok (wide-p) "what was reported stays when the rule derives it no more")
      (ui-set-view-fact run :display :wide nil)
      (ok (not (wide-p)))
      (ok (equal '((:view-fact :display :width 100)) (base))))))

(deftest fact-is-replaced-not-added
  (let ((run (fc-run)))
    (dolist (name '(:a "a" a 1))
      (ui-set-view-fact run :display name "one")
      (ui-set-view-fact run :display name "two")
      (ok (equal `((:view-fact :display ,name "two")) (ui-view-facts run)))
      (ui-set-view-fact run :display name nil)
      (ok (null (ui-view-facts run))))
    (dolist (value '(1 2 nil))
      (ui-send (list :mode value) run)
      (ui-run-step run)
      (ok (equal (and value `((:fact :mode ,value))) (ui-facts run :fact))))))
