(in-package #:ui-protocol/tests)

;;; request-view-test (slice UV, .team-solve/task.md; brief: "UV contract",
;;; "Which view is asked"; open question 17). (ui-request-view run key-path
;;; &key view cause) -> the view a request about that node goes to: a view id,
;;; :DISPLAY for the backend's own display, or NIL. The order is the :ask
;;; rules of the run's audience rules. Helpers: view-class-test.

(deftest request-view-default-order
  (with-studio (run '())
    (ok (eq :display (ui-request-view run '("main" "name"))) "the display shows the node")
    (ok (null (ui-request-view run '("main" "nope"))) "nobody shows it")
    (let ((whole (ui-attach-view run))
          (mini (ui-attach-view run :class :compact))
          (panel (ui-attach-view run :root '("main" "name")))
          (late (ui-attach-view run :class :compact)))
      (declare (ignorable whole))
      (ok (eq :display (ui-request-view run '("main" "name")))
          "of those that show it: the display, then the views in attach order")
      (ok (eql mini (ui-request-view run '("mini" "go")))
          "a key path is looked up in each view's own mirror")
      (ok (eql panel (ui-request-view run '("main" "name") :cause panel))
          "the view that caused the message comes first, when it shows the node")
      (ok (eql panel (let ((*ui-event-view* panel))
                       (ui-request-view run '("main" "name"))))
          "the default cause is *UI-EVENT-VIEW*")
      (ok (eq :display (ui-request-view run '("main" "save") :cause panel))
          "a cause that does not show it is passed over")
      (ok (eql late (ui-request-view run '("mini" "go") :view late)) "a named view")
      (ok (null (ui-request-view run '("main" "save") :view panel))
          "a named view that does not show the node: nobody, not somebody else")
      (ui-view-away run mini)
      (ok (eql late (ui-request-view run '("mini" "go"))) "an away view cannot answer")
      (ok (null (ui-request-view run '("mini" "go") :view mini)))
      (ok (off-thread-wrong-p (lambda () (ui-request-view run '("main" "name"))))
          "a UI-thread operation"))))

;;; A program's own rule. (:view VIEW CLASS) is the fact ui-protocol 0.6.0
;;; keeps for each view.
(deftest request-rules-of-the-program
  (let ((rules (append (ui-audience-rules)
                       '((rule (:ask 5 ?v) :- (:shows ?v) (:view ?v :phone))))))
    (with-desk (run '() :audience-rules rules)
      (let ((whole (ui-attach-view run))
            (phone (ui-attach-view run :class :phone)))
        (declare (ignorable whole))
        (ok (eql phone (ui-request-view run '("main" "name")))
            "the lowest rank is asked: here a phone, before the display")
        (ok (eq :display (ui-request-view run '("main" "name") :view :display))
            "the display can be named")))))
