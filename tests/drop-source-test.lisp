(in-package #:ui-protocol/tests)

;;; drop-source-test: the source of the display's own :drop (ui-protocol#108), and a text
;;; dropped on a window (ui-protocol#107).

(defparameter +no-drop-of-locked+
  '(stack-logic:rule (:refused ?e 45 :locked)
    :- (:drop ?e ?source ?position) (:handler ?source :drop))
  "A program's rule: a node that takes drops (c3) is not dropped anywhere.")

(defparameter +no-drop-from-outside+
  '(stack-logic:rule (:refused ?e 45 :foreign) :- (:drop ?e :outside ?position)))

(defun ds-board (&rest rules)
  (make-headless-ui (un-board-program) :event-rules (append (ui-event-rules) rules)))

(defun ds-drop (run target source payload &optional (position :on))
  "Drop as a backend does: SOURCE a key path, :OUTSIDE or NIL."
  (let ((*ui-drop-source* (if (consp source) (ui-handle run source) source)))
    (and (ui-fire run target :drop payload position nil) t)))

(deftest ds-the-display-names-the-source
  (let ((run (ds-board +no-drop-of-locked+)))
    (unwind-protect
         (progn
           (ok (null (ds-drop run '("w" "bin") '("w" "c3") '(:card 3))) "the program's rule")
           (ok (ds-drop run '("w" "bin") '("w" "c2") '(:card 2)))
           (ui-step run)
           (ok (equal '((:dropped (:card 2) :on nil)) (ui-model run))))
      (ui-stop run)))
  (let ((run (ds-board)))
    (unwind-protect
         (ok (null (ds-drop run '("w" "c3") '("w" "c3") '(:card 3))) "the default rule")
      (ui-stop run))))

(deftest ds-a-source-that-is-not-known
  (testing "a program with a rule about drops: refused"
    (let ((run (ds-board +no-drop-of-locked+)))
      (unwind-protect
           (progn
             (ok (null (ds-drop run '("w" "bin") nil '(:card 2))) "not named")
             (ok (null (ds-drop run '("w" "bin") '("w" "plain") '(:card 2))) "it is no source")
             (ok (null (let ((*ui-drop-source* 4711))
                         (ui-fire run '("w" "bin") :drop '(:card 2) :on nil)))
                 "not mounted")
             (ok (null (ds-drop run '("w" "bin") '("w" "c2") '(:card 1)))
                 "what is dropped is not what it drags")
             (ok (null (ds-drop run '("w" "bin") '("w" "c1") '(:card 1) '(:on))) "no position")
             (ui-step run)
             (ok (null (ui-model run))))
        (ui-stop run))))
  (testing "a program without one: as before"
    (let ((run (ds-board)))
      (unwind-protect
           (progn
             (ok (ds-drop run '("w" "bin") nil '(:card 2)))
             (ok (ds-drop run '("w" "c3") nil '(:card 3))))
        (ui-stop run))))
  (testing "a rule about another event asks for no source"
    (let ((run (ds-board '(stack-logic:rule (:refused ?e 45 :quiet)
                           :- (:event ?e ?v ?h :click ?c)))))
      (unwind-protect (ok (ds-drop run '("w" "bin") nil '(:card 2)))
        (ui-stop run)))))

(deftest ds-from-outside
  (let ((run (ds-board +no-drop-of-locked+)))
    (unwind-protect (ok (ds-drop run '("w" "bin") :outside "a text") "known, and no node")
      (ui-stop run)))
  (let ((run (ds-board +no-drop-from-outside+)))
    (unwind-protect
         (progn (ok (null (ds-drop run '("w" "bin") :outside "a text")))
                (ok (ds-drop run '("w" "bin") '("w" "c1") '(:card 1))))
      (ui-stop run)))
  (let ((run (ds-board)))
    (unwind-protect
         (ok (signals (ds-drop run '("w" "bin") :elsewhere "a text") 'type-error))
      (ui-stop run))))

(deftest ds-a-view-and-an-agent
  (un-with-run (run (un-board-program)
                    :event-rules (append (ui-event-rules) (list +no-drop-of-locked+)))
    (ui-attach-view run :id :phone)
    (flet ((status (id payload &rest source)
             (un-drop-status run :phone
                             (apply #'un-drop-event run id '("w" "bin") payload source))))
      (ok (equal '(:refused :locked) (status 1 '((:card 3) :on nil) '("w" "c3"))))
      (ok (equal '(:applied nil) (status 2 '((:card 2) :on nil) '("w" "c2"))))
      (ok (equal '(:refused :drop-source) (status 3 '((:card 1) :on nil)))
          "a view that names none does not pass the rule by")
      (ok (equal '(:refused :drop-source) (status 4 '((:card 1) :on nil) '("w" "c2")))
          "nor one that names another node")
      (ok (search "source" (getf (ui-explain run :phone 3) :text))))
    (ok (eq :locked (un-reason (lambda ()
                                 (ui-act '("w" "bin") :drop :value '(("w" "c3") :on) :run run)))))
    (ui-act '("w" "bin") :drop :value '(("w" "c2") :on) :run run)
    (ui-step run)
    (ok (= 2 (length (ui-model run))))))

;;; ---- a source that is no node (ui-protocol#110) ----

(defun ds-shrinking-program ()
  "The board; the message :less takes the card c1 away."
  (make-program :model '()
                :update (lambda (model message) (cons message model))
                :view (lambda (model)
                        (un-win (if (member :less model)
                                    (rest (un-board-children))
                                    (un-board-children))))))

(deftest-parametrize ds-a-source-that-is-no-node
    ((rules) :ids ("default-rules" "drop-rules")
     ('())
     ((list +no-drop-of-locked+)))
  (un-with-run (run (ds-shrinking-program) :event-rules (append (ui-event-rules) rules))
    (ui-attach-view run :id :phone)
    (ui-attach-view run :id :bin :root '("w" "bin"))
    (let ((c1 (ui-handle run '("w" "c1")))
          (commit (ui-run-commit run))
          (id 0))
      (labels ((deliver (view source)
                 (let ((result (first (ui-deliver
                                       run view
                                       (list (list :id (incf id) :commit commit
                                                   :handle (ui-handle run '("w" "bin"))
                                                   :event :drop :payload '((:card 1) :on nil)
                                                   :source source))))))
                   (list (getf result :status) (getf result :reason))))
               (display (source)
                 (let ((*ui-drop-source* source))
                   (ui-fire run '("w" "bin") :drop '(:card 1) :on nil))))
        (testing "no node has the handle"
          (ok (equal '(:refused :gone) (deliver :phone 99)))
          (ok (search "dragged" (getf (ui-explain run :phone 1) :text)))
          (ok (null (display 99))))
        (testing "the view was not sent the node"
          (ok (equal '(:refused :gone) (deliver :bin c1)))
          (ok (equal '(:applied nil) (deliver :phone c1)) "this one was"))
        (testing "without the source, after that"
          (ok (equal (if rules '(:refused :drop-source) '(:applied nil)) (deliver :bin nil)))
          (ok (eq (null rules) (and (display nil) t))))
        (testing "the node is gone since"
          (ui-send :less run)
          (ui-step run)
          (let ((before (length (ui-model run))))
            (ok (equal '(:refused :gone) (deliver :phone c1)))
            (ok (null (display c1)))
            (ok (eq :not-draggable
                    (un-reason (lambda ()
                                 (ui-act '("w" "bin") :drop :value '(("w" "c1") :on) :run run)))))
            (ui-step run)
            (ok (= before (length (ui-model run))) "the program heard of none")))))))

(deftest ds-files-on-a-window-are-not-judged
  (un-with-run (run (fixed-view (lambda (model)
                                  (declare (ignore model))
                                  (window nil :key "w" :title "W" :on-drop :files)))
                    :event-rules (append (ui-event-rules) (list +no-drop-of-locked+)))
    (ok (equal '(:files ("a.txt")) (ui-fire run '("w") :drop '("a.txt"))))))

;;; ---- a text dropped on a window ----

(defun ds-text-program (&key (handler '(:text 1)) (update (lambda (model message)
                                                            (cons message model))))
  (make-program :model '() :update update
                :view (lambda (model)
                        (declare (ignore model))
                        (window (list (text "x" :key "t")) :key "w" :title "W" :on-drop :files
                                                           :on-drop-text handler))))

(defun ds-warnings (function)
  "The UI-BACKEND-WARNINGs FUNCTION signals, muffled."
  (let ((found '()))
    (handler-bind ((ui-backend-warning (lambda (w) (push w found) (muffle-warning w))))
      (funcall function))
    (nreverse found)))

(deftest ds-a-dropped-text
  (with-agent-run (ui (ds-text-program))
    (ui-fire ui '("w") :drop-text (format nil "a~cb" (code-char 0)))
    (ui-step ui)
    (ok (equal (list (list :text 1 (format nil "a~cb" (code-char 0)))) (ui-model ui))
        "as it is")
    (ok (not (member :drop-text (getf (un-node ui "w") :actions))) "no action of an agent")
    (ok (eq :drop (ui-offline-rule ui 'window '("w") :drop-text))))
  (with-agent-run (ui (ds-text-program :handler nil))
    (ok (null (ui-fire ui '("w") :drop-text "a")) "nobody takes it: nothing happens")
    (ok (null (assoc :on-drop-text (node-props (window nil :key "w")))) "no new prop")))

(deftest ds-the-limit-of-a-dropped-text
  (with-agent-run (ui (ds-text-program))
    (let ((most (make-string +ui-dropped-text-limit+ :initial-element #\q))
          (more (make-string (1+ +ui-dropped-text-limit+) :initial-element #\q)))
      (ok (null (ds-warnings (lambda ()
                               (ok (ui-fire ui '("w") :drop-text most))
                               (ui-step ui)))))
      (ok (= 1 (length (ui-model ui))))
      (let ((warnings (ds-warnings (lambda ()
                                     (ok (null (ui-fire ui '("w") :drop-text more)))
                                     (ui-step ui)))))
        (ok (= 1 (length warnings)) "the program is told")
        (ok (not (search "qq" (princ-to-string (first warnings))))))
      (ok (= 1 (length (ui-model ui))) "it is not cut")
      (ok (null (let ((*error-output* (make-broadcast-stream)))
                  (ui-fire ui '("w") :drop-text '(:not "a text")))))
      (ui-attach-view ui :id :phone)
      (ok (equal '(:refused :drop-text) (un-deliver ui :phone 1 '("w") :drop-text (list more))))
      (ok (equal '(:applied nil) (un-deliver ui :phone 2 '("w") :drop-text '("short")))))))

(deftest ds-a-dropped-text-is-told-to-nobody
  (with-agent-run (ui (ds-text-program :update (lambda (model message)
                                                 (declare (ignore model message))
                                                 (error "update failed"))))
    (ui-attach-view ui :id :phone)
    (flet ((clean-p (object) (not (search "hunter2" (prin1-to-string object)))))
      (ui-fire ui '("w") :drop-text "hunter2")
      (let ((e (handler-case (progn (ui-step ui) nil) (ui-error (e) e))))
        (ok (equal '(:text 1 :redacted) (ui-error-ui-message e)))
        (ok (clean-p (princ-to-string e))))))
  (with-agent-run (ui (ds-text-program :update (lambda (model message)
                                                 (declare (ignore message))
                                                 model)))
    (ui-attach-view ui :id :phone)
    (un-deliver ui :phone 1 '("w") :drop-text '("hunter2"))
    (ui-fire ui '("w") :drop-text "hunter2")
    (ui-step ui)
    (ok (not (search "hunter2"
                     (prin1-to-string
                      (list (ui-tree :run ui) (ui-act-log :run ui) (ui-facts ui)
                            (ui-explain ui :phone 1) (ui-view-results ui :phone)
                            (multiple-value-list (ui-changes-since 0 :run ui)))))))))
