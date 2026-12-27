(in-package #:ui-protocol/commands)

;;; What a COMMAND-PROGRAM adds to its program (brief: "UC contract, the ui half").
;;;
;;; - :AROUND methods: a program defines its own UI-UPDATE, UI-VIEW and UI-SUBSCRIPTIONS
;;;   without CALL-NEXT-METHOD.
;;; - Messages of ours are headed by symbols of this package. A program or an agent that
;;;   sends one gains nothing: each is judged by who sent it, and those of the run itself
;;;   (%REQUEST, %FENCE, %WITHDRAW) are taken from the program only.
;;; - A message that is the bare symbol of a command is its invocation without arguments: a
;;;   program that handles bare symbols has no way round the gate.

(defvar *in-program* nil
  "True inside UI-UPDATE and UI-VIEW of a COMMAND-PROGRAM.")

(defun command-surfaces (model)
  "A list of at most one node, for the end of the children of a window: the open form, else
the first question that waits, else the palette."
  (let ((state (read-state model)))
    (cond ((state-form state) (list (form-dialog (state-form state))))
          ((state-questions state) (list (approval-alert (first (state-questions state)))))
          ((state-palette state) (list (palette-dialog (state-palette state) model))))))

(defun command-approval-key (model)
  "The key of the alert in (COMMAND-SURFACES MODEL), \"command-approval-\" and a number; NIL when
it has none. Each question has another one."
  (let ((state (read-state model)))
    (when (and (state-questions state) (not (state-form state)))
      (question-key (first (state-questions state))))))

(defun check-own-message ()
  (unless (string= "program" (principal-kind ui-protocol:*ui-event-principal*))
    (ui-protocol:ui-refuse :not-allowed)))

(defun update-request (program model request next)
  "UI-UPDATE on (%request REQUEST), a call of UI-RUN-COMMAND."
  (check-type request request)
  ;; what holds when this call is left by a refusal of the program or by an error
  (note-outcome request :refused :refused)
  (enter program model (read-state model) (request-invocation request)
         (request-caller request) next
         :refused (lambda (reason missing)
                    (note-outcome request :refused reason missing)
                    (ui-protocol:ui-refuse reason))))

(defmethod ui-protocol:ui-update :around ((program command-program) model message)
  (let ((*in-program* t)
        (head (if (consp message) (first message) message)))
    (flet ((next (model message) (call-next-method program model message)))
      (case head
        (%palette
         (when (eq :refused (second message)) (check-own-message))
         (update-palette program model #'next (second message) (third message)))
        (%form (update-form program model #'next (second message) (third message)
                            (fourth message)))
        (%answer (answer-question program model #'next (second message) (third message)))
        (%withdraw (check-own-message)
                   (withdraw-question model (second message)))
        (%request (check-own-message)
                  (update-request program model (second message) #'next))
        (%fence (check-own-message)
                (values model (tell-outcome (second message))))
        (t (if (declared-command head)
               (enter program model (read-state model)
                      (if (consp message) message (list message))
                      (current-caller) #'next)
               (next model message)))))))

(defmethod ui-protocol:ui-view :around ((program command-program) model)
  (let ((*in-program* t))
    (multiple-value-prog1 (with-command-view (program model) (call-next-method))
      (setf (mounted-form program) (and (state-form (read-state model)) t)))))

(defmethod ui-protocol:ui-subscriptions :around ((program command-program) model)
  (append (call-next-method)
          (and (palette-chord program)
               (list (ui-protocol:shortcut (palette-chord program) (open-palette))))
          (and (command-shortcuts-p program)
               (loop for command in (listed-commands model)
                     for chord = (command-protocol:command-shortcut command)
                     when chord
                       collect (ui-protocol:shortcut
                                chord (list (command-protocol:command-name command)))))))
