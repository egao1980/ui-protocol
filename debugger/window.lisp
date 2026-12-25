(in-package #:stack-ui-debugger)

;;; The tool window: a ui-protocol program whose model is a snapshot of the target
;;; (brief: "UT contract", The tool window).
;;;
;;; The model, a plist, never mutated:
;;;   :snapshot  the snapshot shown
;;;   :stop      the pending stop at the last look, or NIL: the card
;;;   :seen      the target's (commit state pending-id) at the last ask; the follow
;;;              timer asks only when they differ from it
;;;   :failed    why the target could not be read, or NIL
;;;   :active    the name of the panel shown
;;;   :panels    an alist (name . state), a panel's own state (panels.lisp)
;;;   :value     the text of Value; :error, the refusal shown on the card. Both
;;;              belong to one stop and go with it.
;;; The messages:
;;;   (:refresh) (:tick CLOCK) (:inspection)   look at the target again
;;;   (:snapshot (SNAPSHOT . CONDITION))       the answer from another thread
;;;   (:tab KEY) (:value TEXT)
;;;   (:restart STOP-ID INDEX) (:decline STOP-ID)
;;;   (:close)                                 the window's close: %CLOSE
;;;   (:set PANEL KEY VALUE)                   one entry of a panel's state
;;;   and those of the panels: %PANEL-UPDATE (panels.lisp)
;;;
;;; - The window asks for a snapshot inside its update. On the target's UI thread
;;;   the answer is there at once, so a refresh shows in its own batch; an EFFECT
;;;   would run after the commit. From another thread the answer is a message.
;;;   Nothing blocks here, and nothing is asked in a trial update.
;;; - A choice goes through UI-CHOOSE-RESTART and Decline through UI-DECLINE-STOP,
;;;   like everybody's; an agent's click, by UI-ACT or from a view whose principal is
;;;   an agent, is judged by the target's policy there. The restart itself is invoked
;;;   by the handler. A close while a stop is pending gives the stop up, so an agent's
;;;   is judged as its Decline.

(defclass debugger ()
  ((inspection :initarg :inspection :reader debugger-inspection
               :documentation "The inspection the tool window shows.")
   (panels :initarg :panels :reader %panels)
   (rows :initarg :rows :reader %rows)
   (follow :initarg :follow :reader %follow)
   (value-restarts :initarg :value-restarts :reader %value-restarts))
  (:documentation "The program of a tool window (MAKE-DEBUGGER)."))

(setf (documentation 'debugger-inspection 'function)
      "The inspection that DEBUGGER, the program of a tool window, shows.")

(defun debugger-panels ()
  "The names of the built-in panels, in the order of the tabs."
  (list :tree :facts :changes :views :choices :log :stops))

(defgeneric debugger-panel (name snapshot state)
  (:documentation "The nodes, a list, of the panel NAME (a keyword) for SNAPSHOT
(UI-INSPECTION-SNAPSHOT) and STATE, the panel's own plist: :ROWS, the rows a windowed
list may show, and what the messages (:set NAME KEY VALUE) put there. A program adds a
panel with a method on (EQL NAME) and names it in MAKE-DEBUGGER's PANELS. The window
puts the nodes under one stack keyed by the name in lower case. A target that has ended
gives a snapshot without the parts."))

(defun make-debugger (inspection &key panels (rows 50) (follow 1)
                                   (value-restarts '(use-value store-value)))
  "The program of a tool window of INSPECTION: run it with RUN-UI or
MAKE-HEADLESS-UI on any backend.

PANELS: the panels to show, in order (default (DEBUGGER-PANELS)). ROWS: the most
rows a list of nodes or facts mounts. FOLLOW: the seconds between two looks at the
target, or NIL for none. VALUE-RESTARTS: the names of the restarts called with one
argument, the text of Value read with *READ-EVAL* off."
  (check-type inspection ui-inspection)
  (check-type panels list)
  (check-type rows (integer 1))
  (check-type follow (or null (real (0))))
  (check-type value-restarts list)
  (make-instance 'debugger :inspection inspection
                           :panels (copy-list (or panels (debugger-panels)))
                           :rows rows :follow follow :value-restarts value-restarts))

;;; ---- The model ----

(defun %put (plist &rest keys-and-values)
  "PLIST with KEYS-AND-VALUES; PLIST itself is not changed."
  (let ((new (copy-list plist)))
    (loop for (key value) on keys-and-values by #'cddr
          do (setf (getf new key) value))
    new))

(defun %panel-state (model name)
  (cdr (assoc name (getf model :panels))))

(defun %put-panel (model name &rest keys-and-values)
  (%put model :panels
        (loop for (panel . state) in (getf model :panels)
              collect (cons panel (if (eq panel name)
                                      (apply #'%put state keys-and-values)
                                      state)))))

(defun %key (name)
  (string-downcase name))

(defun %panel-named (program key)
  (find key (%panels program) :key #'%key :test #'equal))

(defun %ended-state-p (state)
  (member state '(:done :aborted)))

(defun %seen (inspection stop)
  (let ((run (ui-inspection-run inspection)))
    (list (stack-ui:ui-run-commit run) (stack-ui:ui-run-state run) (getf stop :id))))

(defun %show (program model taken)
  "MODEL with the snapshot TAKEN, (snapshot . condition), and what the panels ask the
target besides it."
  (%panels-look program
                (%put model :snapshot (car taken)
                            :failed (and (cdr taken) (%text-of (cdr taken))))))

(defun %look (program model)
  "Look at the target: the pending stop now, and a new snapshot, at once or by a
message. A trial update looks at nothing."
  (if stack-ui:*ui-speculating*
      model
      (let* ((inspection (debugger-inspection program))
             (window stack-ui:*ui*)
             (stop (ui-inspection-pending inspection))
             (same (eql (getf stop :id) (getf (getf model :stop) :id)))
             (model (%put model :seen (%seen inspection stop)
                                :stop stop
                                :value (if same (getf model :value) "")
                                :error (and same (getf model :error))))
             (taken (%request-snapshot
                     inspection (or (getf (%panel-state model :changes) :since) 0)
                     (lambda (taken) (stack-ui:ui-send (list :snapshot taken) window)))))
        (if taken (%show program model taken) model))))

(defmethod stack-ui:ui-init ((program debugger))
  (let ((inspection (debugger-inspection program)))
    (%add-window inspection stack-ui:*ui*)
    (values (%look program
                   (list :snapshot (%head inspection 0)
                         :active (first (%panels program))
                         :panels (loop for name in (%panels program)
                                       collect (list name :rows (%rows program)))
                         :value ""))
            nil)))

;;; ---- The update ----

(defun %blank-p (text)
  (every (lambda (char) (member char '(#\Space #\Tab #\Newline #\Return))) text))

(defun %refused-text (condition)
  "The refusal CONDITION as the card shows it, the reason first."
  (format nil "~(~A~): ~A" (stack-ui:ui-error-reason condition) (%text-of condition)))

(defun %event-agent ()
  "The name of the agent the event being handled is from, or NIL for a person: UI-ACT's
caller, or the principal of a view."
  (destructuring-bind (&optional kind name) stack-ui:*ui-event-principal*
    (and (eq kind :agent) name)))

(defun %answer-text (function)
  "Call FUNCTION, which answers a stop, with the agent whose event this is or NIL for
a person -> the refusal to show, or NIL."
  (handler-case
      (progn (funcall function (%event-agent))
        nil)
    (stack-ui:ui-not-actionable (condition)
      (%refused-text condition))
    (ui-stale-stop (condition)
      (format nil "stale: ~A" (%text-of condition)))))

(defun %invoke (program model id index)
  "Answer the stop ID with its restart INDEX -> the refusal to show, or NIL."
  (let* ((name (getf (find index (getf (getf model :stop) :restarts)
                           :key (lambda (restart) (getf restart :index)))
                     :name))
         (takes-value (and name (member name (%value-restarts program))))
         (text (getf model :value))
         (arguments '()))
    (when takes-value
      (when (%blank-p text)
        (return-from %invoke
          (format nil "no value: ~(~A~) takes the text of Value" name)))
      (handler-case (setf arguments (list (%read-text text)))
        (error (condition)
          (return-from %invoke (format nil "unreadable value: ~A" (%text-of condition))))))
    (%answer-text (lambda (agent)
                    (ui-choose-restart (debugger-inspection program) id index
                                       :arguments arguments :agent agent)))))

(defun %decline (program id)
  "Decline the stop ID -> the refusal to show, or NIL."
  (%answer-text (lambda (agent)
                  (ui-decline-stop (debugger-inspection program) id :agent agent))))

(defun %close (program model)
  "The close of the window -> (values model command): the quit, or for an agent the
target's policy refuses it, the refusal on the card of the stop."
  (handler-case
      (progn (%check-close (debugger-inspection program) (%event-agent))
        (values model :quit))
    (stack-ui:ui-not-actionable (condition)
      ;; the window may not have shown the stop yet
      (values (%put (%look program model) :error (%refused-text condition))
              nil))))

(defmethod stack-ui:ui-update ((program debugger) model message)
  (values
   (destructuring-bind (&optional name . arguments) (if (consp message) message (list message))
     (case name
       ((:refresh :inspection) (%look program model))
       (:tick
        (let ((inspection (debugger-inspection program)))
          (if (equal (getf model :seen)
                     (%seen inspection (ui-inspection-pending inspection)))
              model
              (%look program model))))
       (:snapshot (%show program model (first arguments)))
       (:tab
        (let ((panel (%panel-named program (first arguments))))
          (if panel (%put model :active panel) model)))
       (:value (%put model :value (or (first arguments) "")))
       (:restart
        (if stack-ui:*ui-speculating*
            model
            (%put model :error (%invoke program model (first arguments) (second arguments)))))
       (:decline
        (if stack-ui:*ui-speculating*
            model
            (%put model :error (%decline program (first arguments)))))
       ;; the one message with a command
       (:close
        (if stack-ui:*ui-speculating*
            model
            (return-from stack-ui:ui-update (%close program model))))
       (:set
        (destructuring-bind (panel key &optional value &rest more) arguments
          (declare (ignore more))
          (%put-panel model panel key value)))
       (t (%panel-update program model name arguments))))
   nil))

(defmethod stack-ui:ui-subscriptions ((program debugger) model)
  (when (and (%follow program)
             (not (%ended-state-p (getf (getf model :snapshot) :state))))
    (list (stack-ui:every (%follow program) '(:tick)))))

;;; ---- The view ----

(defun %status (model)
  (let ((snapshot (getf model :snapshot)))
    (format nil "~A: ~(~A~), commit ~D"
            (getf snapshot :run)
            (if (getf model :stop) :stopped (getf snapshot :state))
            (getf snapshot :commit))))

(defun %restart-label (restart)
  (format nil "~@[~(~A~): ~]~A" (getf restart :name) (getf restart :report)))

(defun %stop-card (stop value error)
  (let ((id (getf stop :id)))
    (stack-ui:card
     (list* (stack-ui:text (getf stop :report) :key "report")
            (stack-ui:stack
             (loop for restart in (getf stop :restarts)
                   for index = (getf restart :index)
                   collect (stack-ui:button (%restart-label restart)
                                            :key (format nil "r~D" index)
                                            :on-click (list :restart id index)))
             :key "restarts")
            (stack-ui:text-input "value" :label "Value" :value value :key "value"
                                         :on-change '(:value))
            (stack-ui:button "Decline" :key "decline" :on-click (list :decline id))
            (and error (list (stack-ui:text error :key "error"))))
     :key "stop"
     :title (format nil "Stopped: ~(~A~)" (getf stop :condition)))))

(defmethod stack-ui:ui-view ((program debugger) model)
  (let* ((snapshot (getf model :snapshot))
         (stop (getf model :stop))
         (active (getf model :active)))
    (stack-ui:window
     (append
      (list (stack-ui:stack
             (list* (stack-ui:text (%status model) :key "status")
                    (stack-ui:button "Refresh" :key "refresh" :on-click '(:refresh)
                                               :enabled (not (%ended-state-p
                                                              (getf snapshot :state))))
                    (and (getf model :failed)
                         (list (stack-ui:text (getf model :failed) :key "failed"))))
             :direction :horizontal :key "bar"))
      (and stop
           (list (%stop-card stop (getf model :value) (getf model :error))))
      (list (stack-ui:tabs (loop for name in (%panels program)
                                 collect (cons (%key name) (string-capitalize name)))
                           :key "panels" :active (%key active) :on-select '(:tab)
                           :content (stack-ui:stack
                                     (debugger-panel active snapshot (%panel-state model active))
                                     :key (%key active)))))
     :key "debugger"
     :title (format nil "Debugger: ~A" (getf snapshot :run)) :on-close '(:close))))
