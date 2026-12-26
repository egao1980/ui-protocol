(in-package #:ui-protocol/tests)

;;; node-props-test (0.10.0, ui-protocol#47 point 2): UI-NODE-PROPS, the
;;; current props of one mounted node on any run.

(defun props-reason (thunk)
  "The reason of the UI-NOT-ACTIONABLE that THUNK signals, or NIL."
  (first (refusal-facts (refusal thunk))))

(defun props-view (&rest nodes)
  (fixed-view (lambda (model)
                (declare (ignore model))
                (window nodes :key "w"))))

(deftest node-props-of-a-node
  (with-agent-run (ui (props-view (stack (list (text "Hi" :key "t")) :gap :s :key "s"))
                      :access :read)
    (ok (equal (loop for (prop . value) in (snap-props (snap ui "w" "s"))
                     collect prop collect value)
               (ui-node-props '("w" "s") :run ui))
        "every prop of NODE-PROPS, in its order, as a plist")
    (ok (equal "Hi" (getf (ui-node-props '("w" "s" "t") :run ui) :string)))
    (ok (equal (ui-node-props '("w" "s") :run ui)
               (ui-node-props '("w" "s") :run (ui-run-name ui)))
        "a run by its name")))

(deftest node-props-are-current
  (with-agent-run (ui (make-program :model '("a")
                                    :view (lambda (model)
                                            (window (list (text (first (last model)) :key "t")
                                                          (text-input "n" :label "N" :value "old"
                                                                          :on-change :typed :key "n"))
                                                    :key "w"))))
    (send-step ui "b")
    (ok (equal "b" (getf (ui-node-props '("w" "t") :run ui) :string)) "after a commit")
    (ui-fire ui '("w" "n") :change "typed")
    (ok (equal "typed" (getf (ui-node-props '("w" "n") :run ui) :value))
        "the value the display reported, before the program answers")))

(deftest node-props-hide-handlers
  (with-agent-run (ui (props-view
                       (button "Go" :on-click '(:launch "code") :key "b")
                       (button "No" :key "n")
                       (alert "Sure?" :buttons '(("Yes" . (:yes 1)) ("No")) :key "a")))
    (ok (eq t (getf (ui-node-props '("w" "b") :run ui) :on-click)) "T: there is a handler")
    (ok (null (getf (ui-node-props '("w" "n") :run ui) :on-click)))
    (ok (equal '(("Yes" . t) ("No" . nil))
               (getf (ui-node-props '("w" "a") :run ui) :buttons))
        "an alert's buttons keep their labels")))

;;; A node class of another system may put any object in its props.
(defclass odd-node (stack) ((odd :initarg :odd :initform nil :reader odd-node-odd)))
(defmethod node-props ((n odd-node))
  (list* (cons :odd (odd-node-odd n)) (cons :buttons 3) (call-next-method)))

(deftest node-props-leak-no-function
  (let ((secretive (lambda () :called)))
    (with-agent-run (ui (props-view (make-instance 'odd-node
                                                   :key "o"
                                                   :odd (list 1 secretive
                                                              (vector "x" secretive)
                                                              (cons :tail secretive)))))
      (ok (equalp '(1 :function #("x" :function) (:tail . :function))
                  (getf (ui-node-props '("w" "o") :run ui) :odd))
          ":FUNCTION stands for a function, at any depth")
      (ok (eq t (getf (ui-node-props '("w" "o") :run ui) :buttons))
          "only an alert's :buttons are read as an alert's"))))

(deftest node-props-hide-secrets
  (with-agent-run (ui (props-view
                       (text-input "p" :label "P" :value "hunter2" :on-change :p
                                       :a11y '(:secret t) :key "p")
                       (text-input "i" :label "I" :initial-value "hunter2"
                                       :a11y '(:secret t) :key "i")
                       (combobox "c" nil :label "C" :value "hunter2" :text "hunter2" :free t
                                         :on-change :c :a11y '(:secret t) :key "c")
                       (text-input "e" :label "E" :on-change :e :a11y '(:secret t) :key "e")))
    (let ((p (ui-node-props '("w" "p") :run ui))
          (i (ui-node-props '("w" "i") :run ui))
          (c (ui-node-props '("w" "c") :run ui)))
      (ok (eq :redacted (getf p :value)))
      (ok (equal "P" (getf p :label)) "the rest is shown")
      (ok (eq :redacted (getf i :initial-value)))
      (ok (eq :redacted (getf c :value)))
      (ok (eq :redacted (getf c :text)))
      (ok (null (search "hunter2" (prin1-to-string (list p i c)))))
      (ok (null (getf (ui-node-props '("w" "e") :run ui) :value)) "no value: NIL"))
    (ui-fire ui '("w" "p") :change "typed-secret")
    (ok (eq :redacted (getf (ui-node-props '("w" "p") :run ui) :value)) "a reported value too")))

(deftest node-props-refusals
  (with-agent-run (ui (props-view
                       (stack (list (text "x" :key "x")) :a11y '(:hidden t) :key "h")
                       (stack (list (text "y" :key "y")) :a11y '(:merge t) :key "m")
                       (collection (list (text "r" :key 0)) :total 100 :key "c")))
    (flet ((reason (&rest path)
             (props-reason (lambda () (ui-node-props path :run ui)))))
      (ok (eq :missing (reason "w" "nope")))
      (ok (eq :missing (reason)) "NIL names no node")
      (ok (eq :outside-window (reason "w" "c" 7)))
      (ok (eq :hidden (reason "w" "h")))
      (ok (eq :hidden (reason "w" "h" "x")))
      (ok (eq :hidden (reason "w" "m" "y")))))
  (with-agent-run (ui (props-view (text "x" :key "x")) :access :none)
    (ok (equal '(:denied :read ("w" "x"))
               (refusal-facts (refusal (lambda () (ui-node-props '("w" "x") :run ui))))))
    (ok (eq :denied (props-reason (lambda () (ui-node-props '("w" "nope") :run ui))))
        "a refused reader does not learn what is mounted")))

(deftest node-props-are-fresh
  (with-agent-run (ui (props-view (kv-list (list (cons "k" "v")) :key "kv")))
    (let* ((before (ui-node-props '("w" "kv") :run ui))
           (text (prin1-to-string before))
           (pairs (getf before :pairs)))
      (setf (char (car (first pairs)) 0) #\X
            (cdr (first pairs)) "changed"
            (getf before :pairs) nil)
      (ok (equal text (prin1-to-string (ui-node-props '("w" "kv") :run ui)))
          "what the caller does to the answer stays with the caller"))))

(deftest node-props-from-another-thread
  (call-with-threaded-run
   (lambda (model)
     (declare (ignore model))
     (window (list (text "Hi" :key "t")) :key "w"))
   (lambda (run)
     (ok (equal "Hi" (getf (ui-node-props '("w" "t") :run run) :string)))
     (ok (eq :missing (props-reason (lambda () (ui-node-props '("w" "no") :run run))))
         "signalled in the calling thread"))))
