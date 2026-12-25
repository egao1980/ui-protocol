(in-package #:ui-protocol/tests)

;;; tool-gallery-test (slice UT; brief: "UT contract", The gallery tool
;;; windows): the two tool programs of ui-protocol/gallery. Each is a tool
;;; window on a live target that runs on a thread of its own, so a script has
;;; the steps of every gallery script and three more:
;;;   (:target-send message)    a message to the target (UI-SEND)
;;;   (:await key-path)         batches of the tool window until a node is
;;;                             mounted there
;;;   (:await-absent key-path)  ... until none is

(defun run-tool-script (window target script)
  "Apply SCRIPT (a tool's script or agent script) to the tool WINDOW and its TARGET."
  (dolist (step script)
    (ecase (first step)
      (:fire (destructuring-bind (path event &rest payload) (rest step)
               (apply #'ui-fire window path event payload)
               (ui-step window)))
      (:act (destructuring-bind (path action &optional (value nil value-p)) (rest step)
              (if value-p
                  (ui-act path action :value value :run window)
                  (ui-act path action :run window))))
      (:advance (ui-advance window (second step)))
      (:target-send (ui-send (second step) target))
      (:await (unless (step-until window (lambda ()
                                           (find-snapshot (ui-snapshot window) (second step))))
                (error "no node at ~S after ten seconds" (second step))))
      (:await-absent (unless (step-until window
                                         (lambda ()
                                           (not (find-snapshot (ui-snapshot window)
                                                               (second step)))))
                       (error "still a node at ~S after ten seconds" (second step)))))))

(defun step-kinds (script)
  (remove-duplicates (mapcar #'first script)))

(deftest tools-are-listed-apart
  (ok (equal '(:debugger :restarts) (stack-ui-gallery:gallery-names :tools t)))
  (ok (equal '(:counter :form :todo :browser :windows :clock :unlabelled)
             (stack-ui-gallery:gallery-names))
      "the list published probes iterate does not change")
  (ok (null (intersection '(:debugger :restarts) (stack-ui-gallery:gallery-names :all t)))
      "nor does the list of every program"))

(defun call-with-tool (name function)
  "FUNCTION on the tool NAME's program, its target and a headless run of the tool
window; both runs are always stopped."
  (let* ((program (stack-ui-gallery:gallery-program name))
         (target (stack-ui-gallery:gallery-tool-target program))
         (window (agent-mount program)))
    (unwind-protect (funcall function program target window)
      (when (ui-run-live-p window)
        (ui-stop window))
      (when (and target (ui-run-live-p target))
        (ignore-errors (ui-stop target))))))

(deftest-parametrize tool-targets
    ((name title) :ids ("debugger" "restarts")
     (:debugger "Todo")
     (:restarts nil))
  (call-with-tool
   name
   (lambda (program target window)
     (ok (typep program 'debugger) "a tool is the tool window")
     (ok (and target (ui-run-live-p target)) "its target is a live run")
     (ok (not (eq (ui-run-ui-thread target) (bt:current-thread)))
         "on a thread of its own")
     (ok (eq :act (ui-run-agent-access target)))
     (ok (functionp (ui-run-debugger target)) "with the inspection's debugger")
     (when title
       (ok (equal title (getf (first (ui-tree :run target :depth 0)) :name))
           "the gallery's todo"))
     (ok (equal (format nil "Debugger: ~A" (ui-run-name target))
                (getf (first (ui-tree :run window :depth 0)) :name))))))

(deftest tool-scripts-use-the-tool-steps
  (ok (member :target-send (step-kinds (stack-ui-gallery:gallery-script :debugger)))
      "the debugger's script changes its target")
  (ok (subsetp '(:target-send :await :await-absent)
               (step-kinds (stack-ui-gallery:gallery-script :restarts)))
      "the restarts' script sends the message that breaks, waits for the card and for its end")
  (dolist (name '(:debugger :restarts))
    (ok (stack-ui-gallery:gallery-checks name))
    (ok (not (member :fire (step-kinds (stack-ui-gallery:gallery-agent-script name))))
        "an agent does every step of the window by UI-ACT")
    (ok (member :act (step-kinds (stack-ui-gallery:gallery-agent-script name))))))

(deftest-parametrize tool-programs
    ((name agent) :ids ("debugger" "debugger-agent" "restarts" "restarts-agent")
     (:debugger nil)
     (:debugger t)
     (:restarts nil)
     (:restarts t))
  (multiple-value-bind (failed status)
      (call-with-deadline
       (lambda ()
         (call-with-tool
          name
          (lambda (program target window)
            (declare (ignore program))
            (run-tool-script window target
                             (if agent
                                 (stack-ui-gallery:gallery-agent-script name)
                                 (stack-ui-gallery:gallery-script name)))
            (failed-checks window (stack-ui-gallery:gallery-checks name)))))
       :timeout 60)
    (ok (eq :ok status) "the script ran to its end")
    (ok (and (eq :ok status) (null failed)) "every check holds")))
