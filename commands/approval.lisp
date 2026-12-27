(in-package #:ui-protocol/commands)

;;; The approval (brief: "UC contract, the ui half", "The approval").
;;;
;;; - (%answer ID :run) and (%answer ID :no) are the messages of the alert. Only a person's
;;;   counts, and only for the question ID.
;;; - A yes is judged again, for the caller who asked. It takes the question away, also when
;;;   the command is refused by then.
;;; - (%withdraw ID), of the run itself, takes away a question whose command the program
;;;   refused: UI-REFUSE keeps the old model, which has the question.
;;; - An argument cannot write a line of its own, nor hide or turn round a part of the text.

(defparameter +shown-text-limit+ 200
  "How many characters of an invocation the alert shows.")

(defun one-line (string limit)
  "STRING on one line of at most LIMIT characters, what does not print and what changes the
direction of a text as spaces."
  (let ((line (substitute-if #\Space
                             (lambda (char)
                               (let ((code (char-code char)))
                                 (or (not (graphic-char-p char))
                                     (= code #x061C) (= code #xFEFF)
                                     (<= #x200B code #x200F) (<= #x2028 code #x202E)
                                     (<= #x2060 code #x2069))))
                             string)))
    (if (> (length line) limit)
        (concatenate 'string (subseq line 0 (- limit 3)) "...")
        line)))

(defun invocation-text (invocation)
  "The text form of INVOCATION, <hidden> for a secret argument."
  (handler-bind ((command-protocol:unprintable-argument
                   (lambda (condition) (use-value "<not shown>" condition))))
    (command-protocol:unparse-invocation (hide-invocation invocation))))

(defun question-text (invocation caller)
  (format nil "~A asked for the command ~S.~%~A"
          (cond ((agent-p caller)
                 (format nil "The agent \"~A\""
                         (one-line (princ-to-string (second (caller-principal caller))) 80)))
                ((string= "program" (caller-kind caller)) "The program")
                (t "You"))
          (command-protocol:command-label (command-protocol:find-command (first invocation)))
          (one-line (invocation-text invocation) +shown-text-limit+)))

(defun ask-person (model state invocation caller)
  "MODEL with one more question at the end -> (values model command)."
  (let ((question (make-pending :id (new-id) :invocation (seal-invocation invocation)
                                :caller caller :text (question-text invocation caller))))
    (values (with-state model
              (change-state state :questions (append (state-questions state)
                                                     (list question))))
            (settle caller :asked))))

(defun question-key (question)
  (format nil "command-approval-~D" (pending-id question)))

(defun approval-alert (question)
  "The alert of QUESTION. Its key is its own (#131): the next question is another node, so no
view keeps a choice for it and no late answer reaches it."
  (let ((id (pending-id question)))
    (ui-protocol:alert (pending-text question)
                       :key (question-key question) :title "Run this command?" :kind :question
                       ;; the safe answer first: an alert starts there
                       :buttons (list (cons "Do not run" (list '%answer id :no))
                                      (cons "Run" (list '%answer id :run)))
                       :on-close (list '%answer id :no))))

(defun find-question (state id)
  (find id (state-questions state) :key #'pending-id))

(defun without-question (state question)
  (change-state state :questions (remove question (state-questions state))))

(defun answer-question (program model next id answer)
  "UI-UPDATE on (%answer ID ANSWER)."
  (let* ((state (read-state model))
         (question (find-question state id)))
    (unless (string= "person" (principal-kind ui-protocol:*ui-event-principal*))
      (ui-protocol:ui-refuse :person-only))
    (unless question
      (ui-protocol:ui-refuse :gone))
    (let ((caller (pending-caller question))
          (state (without-question state question)))
      (if (eq answer :run)
          (enter program model state (pending-invocation question) caller next
                 :approved t
                 :abandoned (list '%withdraw id)
                 :refused (lambda (reason missing)
                            (values (with-state model state)
                                    (settle caller :refused reason missing))))
          (values (with-state model state) (settle caller :denied))))))

(defun withdraw-question (model id)
  "UI-UPDATE on (%withdraw ID)."
  (let* ((state (read-state model))
         (question (find-question state id)))
    (if question
        (values (with-state model (without-question state question))
                (settle (pending-caller question) :refused :refused))
        model)))
