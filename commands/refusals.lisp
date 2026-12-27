(in-package #:ui-protocol/commands)

;;; Refusals (brief: "UC contract, the ui half", "The gate" and "Agents").
;;;
;;; - Inside the run a refusal is data: a reason, a keyword, given to UI-REFUSE, or
;;;   shown as the :ERROR of the palette's line or of a field.
;;; - One fixed text per reason. No text has a value, a word of a line, or anything of a
;;;   library's condition; :INCOMPLETE may name the arguments that are missing.
;;; - The texts of UI-REFUSAL-TEXT are for the runs of a COMMAND-PROGRAM only: another
;;;   program may have a reason of the same name.
;;; - UI-RUN-COMMAND signals UI-COMMAND-REFUSED in the calling thread.

(define-condition ui-command-refused (ui-protocol:ui-error)
  ((reason :initarg :reason :reader ui-command-refused-reason)
   (text :initarg :text :reader ui-command-refused-text)
   (command :initarg :command :initform nil :reader ui-command-refused-command))
  (:documentation "UI-RUN-COMMAND did not run the command. REASON: a keyword; TEXT: for a person, without
a value; COMMAND: the external name, or NIL when there is none to tell.")
  (:report (lambda (condition stream)
             (format stream "The command~@[ ~A~] was refused: ~A"
                     (ui-command-refused-command condition)
                     (ui-command-refused-text condition)))))

(defun command-run-p (run)
  (and (typep run 'ui-protocol:ui-run)
       (typep (ui-protocol:ui-run-program run) 'command-program)))

(macrolet ((define-texts (&rest texts)
             `(progn
                ,@(loop for (reason text) in texts
                        collect `(defmethod ui-protocol:ui-refusal-text
                                     ((reason (eql ,reason)) because run)
                                   (declare (ignorable because))
                                   (if (command-run-p run) ,text (call-next-method)))))))
  (define-texts
    (:unavailable "The command is not available now")
    (:not-allowed "The access policy of this run does not allow it")
    (:incomplete "Arguments of the command are missing")
    (:person-only "Only a person at the window may answer this")
    (:busy "Something else must be answered first")
    (:unreadable "The line cannot be read as a command")
    (:secret-argument "A secret argument is asked for in the window: it is not taken from here")
    (:unknown-command "There is no such command here")
    (:refused "The program refused the command")))

(defun reason-text (reason run &optional missing)
  "The text of REASON for the line of the palette and for an agent. MISSING: arguments to
name with :INCOMPLETE."
  (cond ((eq reason :invalid) "An argument does not fit the command")
        ((eq reason :no-match) "No command matches")
        ((and (eq reason :incomplete) missing)
         (format nil "Arguments of the command are missing: ~{~A~^, ~}"
                 (mapcar #'argument-text-name missing)))
        (t (ui-protocol:ui-refusal-text reason nil run))))
