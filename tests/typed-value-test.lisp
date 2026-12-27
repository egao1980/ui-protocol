(in-package #:ui-protocol/tests)

;;; typed-value-test (0.17.2, ui-protocol#87): a commit made for a fact, from the
;;; tree of the last view, leaves alone a value that was reported and whose
;;; message still waits. The program's next view answers it.

(defparameter *wide* '((:view-fact ?view :width ?w) (>= ?w 600)))

(defun typed-program (view &optional (answer #'identity))
  "The model is (NAME . DONE). (:name TEXT) sets NAME to what ANSWER makes of TEXT,
(:done CHECKED) sets DONE."
  (make-program :model (list* "one" nil)
                :view view
                :update (lambda (model message)
                          (ecase (first message)
                            (:name (cons (funcall answer (second message)) (cdr model)))
                            (:done (cons (car model) (second message)))))))

(defun name-field (model &rest keys)
  (apply #'text-input "Name" :key "name" :value (car model) :on-change '(:name) keys))

(defun wide-or-narrow (wide narrow)
  (choose (list (alternative wide :when *wide*) (alternative narrow)) :key "layout"))

(defun beside-view (model)
  "The field and the checkbox stand beside the choose."
  (window (list (name-field model)
                (checkbox "Done" :key "done" :checked (cdr model) :on-change '(:done))
                (wide-or-narrow (text "wide") (text "narrow")))
          :key "w"))

(defun inside-view (model &key (wide-value (car model)) narrow-a11y)
  "Each layout has a field of its own at the same place."
  (window (list (wide-or-narrow
                 (stack (list (text "wide") (name-field (cons wide-value nil))))
                 (stack (list (text "narrow") (name-field model :a11y narrow-a11y)))))
          :key "w"))

(defun mount-typed (view &optional (answer #'identity))
  (let ((run (mount (typed-program view answer))))
    (ui-ops run :clear t)
    run))

(defun taken-ops (run)
  (prog1 (ui-ops run) (ui-ops run :clear t)))

(defun ops-of-prop (prop ops)
  (remove-if-not (lambda (op) (and (eq (first op) :set) (eq (third op) prop))) ops))

(defparameter *beside* '("w" "name"))
(defparameter *inside* '("w" "layout" "name"))

(deftest-parametrize a-fact-leaves-a-typed-value-alone
    ((label view path)
     ("beside the choose" #'beside-view *beside*)
     ("inside the alternatives" #'inside-view *inside*))
    (let* ((run (mount-typed view))
         (handle (ui-handle run path))
         (commit (ui-run-commit run)))
    (ui-fire run path :change "onex")
    (dolist (width '(800 300 900))
      (ui-set-view-fact run :display :width width)
      (let ((ops (taken-ops run)))
        (ok ops (format nil "~A, width ~D: the layout changed" label width))
        (ok (null (ops-of-prop :value ops)) "and the value was not set")
        (ok (equal "onex" (snap-prop run path :value)))))
    (ok (eql (+ commit 3) (ui-run-commit run)))
    (ok (eql handle (ui-handle run path)))
    (ok (equal "one" (car (ui-model run))) "the message waits")
    (ui-step run)
    (ok (equal "onex" (car (ui-model run))))
    (ok (null (taken-ops run)) "the program kept the value: nothing to say")
    (ui-set-view-fact run :display :width 300)
    (ok (null (ops-of-prop :value (taken-ops run))))))

(deftest-parametrize the-program-still-has-the-last-word
    ((label answer expected)
     ("it refuses the value" (constantly "one") "one")
     ("it changes the value" #'string-upcase "ONEX"))
    (let ((run (mount-typed #'beside-view answer)))
    (ui-fire run *beside* :change "onex")
    (ui-set-view-fact run :display :width 800)
    (taken-ops run)
    (ui-step run)
    (ok (equal (list (list :set (ui-handle run *beside*) :value expected)) (taken-ops run))
        label)
    (ok (equal expected (snap-prop run *beside* :value)))))

(deftest the-last-of-several-reports-stays
  (let ((run (mount-typed #'beside-view)))
    (ui-fire run *beside* :change "onex")
    (ui-fire run *beside* :change "onexy")
    (ui-fire run '("w" "done") :change t)
    (ui-set-view-fact run :display :width 800)
    (let ((ops (taken-ops run)))
      (ok (null (ops-of-prop :value ops)))
      (ok (null (ops-of-prop :checked ops)) "a checkbox too"))
    (ok (equal "onexy" (snap-prop run *beside* :value)))
    (ok (eq t (snap-prop run '("w" "done") :checked)))
    (ui-step run)
    (ok (null (taken-ops run)))
    (ok (equal '("onexy" . t) (ui-model run)))))

(deftest a-fact-reported-in-the-batch-before-the-message
  ;; the call runs first, and its commit is made while the message is queued
  (let ((run (mount-typed #'beside-view)))
    (ui-run-enqueue-call run (lambda () (ui-set-view-fact run :display :width 800)))
    (ui-fire run *beside* :change "onex")
    (ui-step run)
    (ok (null (ops-of-prop :value (taken-ops run))))
    (ok (equal "onex" (car (ui-model run))))))

(deftest another-value-in-the-new-layout-is-set
  ;; the new alternative says something else about the field than the old one did
  (let ((run (mount-typed (lambda (model) (inside-view model :wide-value "other")))))
    (ui-fire run *inside* :change "onex")
    (ui-set-view-fact run :display :width 800)
    (ok (equal (list (list :set (ui-handle run *inside*) :value "other"))
               (ops-of-prop :value (taken-ops run))))
    (ok (equal "other" (snap-prop run *inside* :value)))))

(deftest a-field-the-new-layout-does-not-have
  (let ((run (mount-typed (lambda (model)
                            (window (list (wide-or-narrow (text "wide")
                                                          (stack (list (name-field model)))))
                                    :key "w")))))
    (ui-fire run *inside* :change "onex")
    (ui-set-view-fact run :display :width 800)
    (ok (null (ui-handle run *inside*)))
    (ui-step run)
    (ok (equal "onex" (car (ui-model run))) "its message is still worked off")
    (ui-set-view-fact run :display :width 300)
    (ok (equal "onex" (snap-prop run *inside* :value)))))

(deftest a-field-that-moves-with-the-layout
  (let* ((key '(:run-key "name"))
         (run (mount-typed
               (lambda (model)
                 (flet ((field ()
                          (text-input "Name" :key (run-key "name") :value (car model)
                                             :on-change '(:name))))
                   (window (list (wide-or-narrow
                                  (stack (list (stack (list (field)) :key "side"))
                                         :key "a")
                                  (stack (list (field)) :key "b")))
                           :key "w")))))
         (handle (ui-handle run (list "w" "layout" key))))
    (ui-fire run (list "w" "layout" key) :change "onex")
    (ui-set-view-fact run :display :width 800)
    (ok (eql handle (ui-handle run (list "w" "layout" "side" key))))
    (ok (null (ops-of-prop :value (taken-ops run))))
    (ui-step run)
    (ok (null (taken-ops run)))))

(deftest a-prop-that-is-not-in-every-node
  ;; :SELECTED of a table is an extension prop: absent, it has its default
  (let ((run (mount (make-program
                     :model nil
                     :update (lambda (model message) (declare (ignore model)) (second message))
                     :view (lambda (model)
                             (window (list (apply #'un-table :key "table" :selection-mode :single
                                                             :on-select '(:select) (and model (list :selected model)))
                                           (wide-or-narrow (text "wide") (text "narrow")))
                                     :key "w"))))))
    (ui-fire run '("w" "table") :select '(1))
    (ui-ops run :clear t)
    (ui-set-view-fact run :display :width 800)
    (ok (null (ops-of-prop :selected (taken-ops run))))
    (ui-step run)
    (ok (null (taken-ops run)))
    (ok (equal '(1) (ui-model run)))))

;;; Views

(deftest a-fact-and-a-value-typed-in-a-view
  (let* ((run (mount-typed #'beside-view))
         (ada (make-headless-view run))
         (bo (make-headless-view run))
         (handle (ui-handle run *beside*)))
    (clear-frames ada bo)
    (headless-view-fire ada *beside* :change "onex")
    (ui-set-view-fact run :display :width 800)
    (dolist (view (list ada bo))
      (ok (null (loop for (nil ops) in (headless-view-frames view)
                      append (ops-of-prop :value ops)))
          "no view is told the old value"))
    (clear-frames ada bo)
    (ui-step run)
    (ok (null (append (headless-view-frames ada) (headless-view-frames bo))))
    (ok (equal "onex" (loop for (op h nil props) in (nth-value 1 (ui-resync run nil))
                            when (and (eq op :create) (eql h handle))
                              return (cdr (assoc :value props)))))))

(defclass typed-in-classes (test-program) ())
(defmethod ui-view-classes ((program typed-in-classes)) '(:compact))
(defmethod ui-view-as ((program typed-in-classes) model class)
  (declare (ignore class))
  (ui-view program model))

(deftest a-value-typed-in-a-view-of-another-class
  (let* ((program (change-class (typed-program #'beside-view) 'typed-in-classes))
         (run (mount program))
         (view (make-headless-view run :class :compact)))
    (clear-frames view)
    (ok (equal '(:id 1 :status :applied) (headless-view-fire view *beside* :change "onex")))
    (ui-set-view-fact run (headless-view-id view) :width 800)
    (ui-set-view-fact run :display :width 800)
    (let ((ops (loop for (nil ops) in (headless-view-frames view) append ops)))
      (ok ops "its layout changed")
      (ok (null (ops-of-prop :value ops))))
    (clear-frames view)
    (ui-step run)
    (ok (null (loop for (nil ops) in (headless-view-frames view)
                    append (ops-of-prop :value ops))))
    (ok (equal "onex" (snap-prop run *beside* :value)) "the run's own mirror has it now")))

;;; Secrets: what was typed under a mark is not kept in a field without it.

(deftest a-secret-typed-before-the-mark-goes
  (let* ((run (mount-typed (lambda (model) (inside-view model :narrow-a11y '(:secret t)))))
         (view (make-headless-view run)))
    (clear-frames view)
    (ui-fire run *inside* :change "hunter2")
    (ui-set-view-fact run :display :width 800)
    (ok (equal "one" (snap-prop run *inside* :value)) "as before 0.17.2")
    (ok (null (search "hunter2" (prin1-to-string (headless-view-frames view)))))
    (ok (null (search "hunter2" (prin1-to-string
                                 (multiple-value-list
                                  (ui-resync run nil :view (headless-view-id view)))))))))

(deftest a-secret-that-stays-secret
  (let* ((run (mount-typed (lambda (model)
                             (window (list (name-field model :a11y '(:secret t))
                                           (wide-or-narrow (text "wide") (text "narrow")))
                                     :key "w"))))
         (view (make-headless-view run)))
    (flet ((told ()
             (prin1-to-string (list (headless-view-frames view)
                                    (multiple-value-list
                                     (ui-resync run nil :view (headless-view-id view)))))))
      (clear-frames view)
      (ui-fire run *beside* :change "hunter2")
      (ui-set-view-fact run :display :width 800)
      (ok (equal "hunter2" (snap-prop run *beside* :value))
          "the backend's own display keeps it")
      (ok (null (search "hunter2" (told))) "no view is told")
      (ui-step run)
      (headless-view-fire view *beside* :change "hunter3")
      (ui-set-view-fact run :display :width 300)
      (ok (null (search "hunter" (told))) "nor the view it was typed in")
      (ui-step run)
      (ok (null (search "hunter" (told)))))))
