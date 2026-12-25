(in-package #:ui-protocol/tests)

;;; ut-review-test: what the review of slice UT found and no sealed suite covered
;;; (.team-solve/ut-review.md; brief: "UT contract"). The numbers are the review's.
;;;   1   the windows of an inspection, in start order
;;;   2   text typed into Query and Value: circular, deep, long or huge data
;;;   3   the same text interns nothing outside KEYWORD
;;;   4   DEBUG-UI on a target that has a debugger already
;;;   5   an answered stop that is left before its restart ran
;;;   6   the run's debugger function and the condition of another run
;;;   10  a docstring for every exported function
;;; The helpers of inspection-test, stop-test, debugger-window-test and
;;; restart-window-test are used here. What may exhaust a stack or never end runs on
;;; a thread of its own, under CALL-WITH-DEADLINE.

;;; ---- 1 ----

(deftest inspection-windows-are-in-start-order
  (with-bench (run)
    (let* ((inspection (ui-inspect run))
           (windows (loop repeat 5 collect (debugger-run inspection))))
      (unwind-protect
           (progn
             (ok (equal windows (ui-inspection-windows inspection))
                 "five windows, in start order")
             ;; one that ended leaves the order of the others
             (ui-stop (second windows))
             (setf windows (append (remove (second windows) windows)
                                   (list (debugger-run inspection))))
             (ok (equal windows (ui-inspection-windows inspection))
                 "one ended and one started"))
        (dolist (window windows)
          (when (ui-run-live-p window)
            (ui-stop window)))))))

;;; ---- 2 ----

(defun call-guarded (function)
  "FUNCTION on a thread of its own, under a deadline -> its value; or the type of the
SERIOUS-CONDITION it signalled, a stack exhausted among them; or :TIMEOUT."
  (multiple-value-bind (value status)
      (call-with-deadline (lambda ()
                            (handler-case (funcall function)
                              (serious-condition (condition) (type-of condition)))))
    (if (eq status :ok) value status)))

(defun type-query (text)
  "TEXT typed into Query -> (:rows-kept BOOLEAN :live BOOLEAN), or what CALL-GUARDED
says."
  (call-guarded
   (lambda ()
     (with-bench (run)
       (with-debugger (window (ui-inspect run))
         (show-panel window "facts")
         (let ((before (panel-row-keys window "facts")))
           (ui-act (panel-path "facts" "query") :change :value text :run window)
           (list :rows-kept (equal before (panel-row-keys window "facts"))
                 :live (and (ui-run-live-p window) t))))))))

(defun type-value (text)
  "TEXT typed into Value and given to the restart USE-VALUE of a stop -> (:error
BOOLEAN :outcome OUTCOME :count TEXT-OF-THE-BENCH), or what CALL-GUARDED says. A
refused text leaves the stop pending; SKIP-MESSAGE ends it."
  (call-guarded
   (lambda ()
     (with-bench (run :access :act)
       (let ((refused nil))
         (with-stop-window (window inspection run
                            :on-stop
                            (lambda (inspection stop)
                              (ui-act (stop-path "value") :change :value text :run window)
                              (ui-act (restart-button (stop-restart stop 'use-value))
                                      :click :run window)
                              (when (stop-error window)
                                (setf refused t)
                                (ui-choose-restart inspection (getf stop :id)
                                                   (stop-restart stop 'skip-message)))))
           (with-ui-debugger (inspection)
             (send-step run :ask))
           (list :error refused
                 :outcome (getf (first (ui-inspection-stops inspection)) :outcome)
                 :count (bench-count run))))))))

(defun repeated (count text)
  (with-output-to-string (out)
    (loop repeat count do (write-string text out))))

(defparameter +unbounded-data+
  (list (list "#1=(:prop . #1#)")
        (list "#1=(#1# ?x)")
        (list "(:prop #1=(#1#))")
        (list (repeated 100000 "("))
        (list (concatenate 'string (repeated 1000 "(") "?x" (repeated 1000 ")")))
        (list (concatenate 'string "(" (repeated 100000 "'") "?x)"))
        (list (concatenate 'string "(" (repeated 100000 "#'") "?x)"))
        (list (concatenate 'string "(:prop" (repeated 100000 " ?") ")"))
        (list "(:prop #100000000000(1))")
        (list "(:prop #100000000000*1)"))
  "Texts of data that are circular, or too deep, long or large to walk.")

(defparameter +unbounded-ids+
  '("circular-cdr" "circular-car" "circular-inside" "deep-open" "deep" "deep-quote"
    "deep-function" "long" "vector" "bit-vector"))

(deftest-parametrize query-refuses-unbounded-data
    ((text) :ids +unbounded-ids+ :rows +unbounded-data+)
  (ok (equal '(:rows-kept t :live t) (type-query text))
      "as any text that does not read: the rows stay, and so does the window"))

(deftest-parametrize value-refuses-unbounded-data
    ((text) :ids +unbounded-ids+ :rows +unbounded-data+)
  (ok (equal '(:error t :outcome (:invoked skip-message) :count "0") (type-value text))
      "the card says so and the stop stays pending"))

;;; ---- 3 ----

;;; The names below are in strings only, so that no reader but the window's could
;;; have made a symbol of them.
(defun review-symbols ()
  "Every symbol of every package that has the mark of these cases in its name."
  (apropos-list "RV3-"))

(deftest-parametrize typed-text-interns-no-symbol
    ((text) :ids ("internal" "external" "plain" "second-datum" "feature" "escaped"
                  "inside" "structure")
     ("(ui-protocol::rv3-internal ?rv3-a ?)")
     ("(ui-protocol:rv3-external ?rv3-b)")
     ("(rv3-plain ?rv3-c rv3-constant)")
     ("(:prop ?rv3-d) ui-protocol::rv3-second")
     ("(:prop #+ui-protocol::rv3-feature ?rv3-e)")
     ("(|UI-PROTOCOL|::|RV3-ESCAPED| ui\\-protocol::rv3-escape)")
     ("(:prop (\"a\" . ui-protocol::rv3-dotted) 'ui-protocol::rv3-quoted)")
     ("#S(ui-protocol::rv3-structure :a 1)"))
  (ok (null (review-symbols)) "none before")
  (type-query text)
  (ok (null (review-symbols)) "none after Query")
  (type-value text)
  (ok (null (review-symbols)) "none after Value"))

(deftest-parametrize value-refuses-a-symbol-of-a-package
    ((text) ("ui-protocol::rv3-value") ("stack-ui:button") ("(1 cl-user::rv3-value)"))
  (ok (equal '(:error t :outcome (:invoked skip-message) :count "0") (type-value text))))

;;; What is no symbol of another package reads as before, a colon in it or not.
(deftest-parametrize value-reads-plain-data
    ((text count)
     ("42" "42")
     (" -7 " "-7")
     ("\"http://a:b\"" "http://a:b")
     (":key" "KEY")
     ("nil" "NIL")
     ("(1 (2 . 3) :key)" "(1 (2 . 3) KEY)")
     ("(1 . :key)" "(1 . KEY)")
     ("#(1 2)" "#(1 2)")
     ("; a:b
42" "42"))
  (ok (equal (list :error nil :outcome '(:invoked use-value) :count count)
             (type-value text))))

(deftest query-reads-keywords-and-variables
  (let ((run (ut-layout-run)))
    (unwind-protect
         (progn
           (ui-set-view-fact run :display :width 800)
           (with-debugger (window (ui-inspect run))
             (show-panel window "facts")
             (dolist (text '("(:view-fact ?view :width ?width)" "(:view-fact ? :width ?)"))
               (ui-act (panel-path "facts" "query") :change :value text :run window)
               (ok (equal (list (ut-print '(:view-fact :display :width 800)))
                          (panel-row-keys window "facts"))
                   text))
             ;; one variable twice is one variable
             (ui-act (panel-path "facts" "query") :change
                     :value "(:view-fact ?same ?same ?width)" :run window)
             (ok (null (panel-row-keys window "facts")))))
      (ui-stop run))))

;;; ---- 4 ----

(defun call-with-debugged-target (function)
  "FUNCTION on a live run with a UI thread of its own, whose debugger function is a
program's, and on two functions: the program's, and one that answers how often it was
called. It skips the message."
  (let* ((calls 0)
         (own (skipping-debugger (lambda (condition run)
                                   (declare (ignore condition run))
                                   (incf calls)))))
    (call-with-threaded-run
     #'live-view
     (lambda (run)
       (setf (ui-run-debugger run) own)
       (funcall function run own (lambda () calls)))
     :name (unique-run-name "debugged") :agent-access :act :update #'live-update)))

(defun open-tool (run)
  "DEBUG-UI on RUN -> (inspection window)."
  (multiple-value-list (debug-ui run :backend (make-instance 'headless-backend))))

(defun close-tool (tool)
  "Stop the window of TOOL -> true once its inspection is closed."
  (when (ui-run-live-p (second tool))
    (ui-stop (second tool)))
  (wait-until (lambda () (not (ui-inspection-live-p (first tool))))))

(defun answer-stop (tool answer)
  "Wait for a stop of TOOL and give it ANSWER, a restart's name or NIL to decline ->
true, or NIL when there was none."
  (let* ((inspection (first tool))
         (stop (wait-until (lambda () (ui-inspection-pending inspection)))))
    (when stop
      (if answer
          (ui-choose-restart inspection (getf stop :id) (stop-restart stop answer))
          (ui-decline-stop inspection (getf stop :id))))))

(deftest-parametrize debug-ui-windows-close-in-either-order
    ((closed-first) :ids ("older-first" "newer-first") (0) (1))
  (call-with-debugged-target
   (lambda (run own calls)
     (let* ((tools (list (open-tool run) (open-tool run)))
            (closing (nth closed-first tools))
            (staying (nth (- 1 closed-first) tools)))
       (unwind-protect
            (progn
              (ok (close-tool closing))
              (ui-send :boom run)
              (ok (answer-stop staying 'skip-message)
                  "the window that stays receives the stop")
              (ok (wait-until (lambda ()
                                (equal '(:invoked skip-message)
                                       (getf (first (ui-inspection-stops (first staying)))
                                             :outcome)))))
              (ok (zerop (funcall calls)) "it was answered: the program was not asked")
              (ok (close-tool staying))
              (ok (eq own (ui-run-debugger run)) "the program's own function is back")
              (ui-send :boom run)
              (ok (wait-until (lambda () (= 1 (funcall calls)))) "and is called")
              (ok (ui-run-live-p run)))
         (mapc #'close-tool tools))))))

(deftest declined-stop-goes-to-the-debugger-before
  (call-with-debugged-target
   (lambda (run own calls)
     (declare (ignore own))
     (let ((older (open-tool run))
           (newer (open-tool run)))
       (unwind-protect
            (progn
              (ui-send :boom run)
              (ok (answer-stop newer nil) "the newer window is asked first")
              (ok (answer-stop older nil) "then the older one")
              (ok (wait-until (lambda () (= 1 (funcall calls)))) "then the program's function")
              (ok (ui-run-live-p run)))
         (close-tool newer)
         (close-tool older))))))

(deftest debug-ui-leaves-a-function-set-since
  (call-with-debugged-target
   (lambda (run own calls)
     (declare (ignore own calls))
     (let ((tool (open-tool run))
           (later (skipping-debugger (lambda (condition run)
                                       (declare (ignore condition run))))))
       (setf (ui-run-debugger run) later)
       (ok (close-tool tool))
       (ok (eq later (ui-run-debugger run)))))))

;;; ---- 5 ----

(deftest answered-stop-left-by-on-stop-is-declined
  (with-bench (run)
    (let ((inspection (ui-inspect run :on-stop
                                  (lambda (inspection stop)
                                    (ui-choose-restart inspection (getf stop :id)
                                                       (stop-restart stop 'skip-message))
                                    (error 'worker-failure)))))
      (ok (signals (with-ui-debugger (inspection)
                     (send-step run :boom))
                   'worker-failure))
      (ok (null (ui-inspection-pending inspection)))
      (ok (equal '(:declined) (mapcar (lambda (stop) (getf stop :outcome))
                                      (ui-inspection-stops inspection)))
          "no restart was invoked"))))

;;; A window on the target's thread that breaks when it is shown the outcome: after
;;; the answer was taken, before the restart is invoked.
(defmethod debugger-panel ((name (eql :ut-breaks-after)) snapshot state)
  (declare (ignore state))
  (when (and (getf snapshot :stops) (null (getf snapshot :stopped)))
    (error 'worker-failure))
  (list (text "fine" :key "fine")))

(deftest answered-stop-left-by-a-window-is-declined
  (with-bench (run)
    (let ((inspection (ui-inspect run :on-stop (answer-with 'skip-message))))
      (with-debugger (window inspection :panels '(:ut-breaks-after))
        (ok (signals (with-ui-debugger (inspection)
                       (send-step run :boom))
                     'ui-view-error))
        (ok (null (ui-inspection-pending inspection)))
        (ok (equal '(:declined) (mapcar (lambda (stop) (getf stop :outcome))
                                        (ui-inspection-stops inspection)))
            "no restart was invoked")))))

;;; ---- 6 ----

(deftest debugger-function-gets-its-own-runs-conditions
  (with-bench (inner)
    (let* ((seen '())
           (outer (make-headless-ui
                   (make-program :model '()
                                 :update (lambda (model message)
                                           (if (eq message :inner)
                                               (send-step inner :boom)
                                               (error 'ut-boom))
                                           (values model nil))
                                 :view #'live-view)
                   :name (unique-run-name "outer")
                   :debugger (skipping-debugger
                              (lambda (condition run)
                                (push (list (ui-error-ui-message condition) (eq *ui* run))
                                      seen))))))
      (unwind-protect
           (progn
             (ok (signals (send-step outer :inner) 'ui-update-error)
                 "the condition of the run stepped inside goes on")
             (ok (null seen) "and is not the outer run's")
             (send-step outer :own)
             (ok (equal '((:own t)) seen)))
        (when (ui-run-live-p outer)
          (ui-stop outer))))))

;;; ---- 10 ----

(deftest debugger-exports-have-docstrings
  (let ((without '()))
    (do-external-symbols (name '#:stack-ui-debugger)
      (when (and (fboundp name) (null (documentation name 'function)))
        (push name without)))
    (ok (null without) "every exported function has a docstring")))
