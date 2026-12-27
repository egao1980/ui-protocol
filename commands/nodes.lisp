(in-package #:ui-protocol/commands)

;;; Buttons and menu items of commands (brief: "UC contract, the ui half", "Nodes").
;;;
;;; - A node follows the answer for a person, whoever looks at it. It is no gate: its
;;;   message is judged again when it arrives.
;;; - A program can disable or hide a node of an available command, and cannot enable or
;;;   show one of a forbidden command.

(defvar *command-view* nil
  "Inside WITH-COMMAND-VIEW: (program model facts).")

(defun call-with-command-view (function program model)
  (let ((*command-view* (list program model (model-facts model))))
    (funcall function)))

(defmacro with-command-view ((program model) &body body)
  "BODY with what COMMAND-BUTTON and COMMAND-ITEM need: the COMMAND-PROGRAM that keeps the
answers and the MODEL they are for. UI-VIEW of a COMMAND-PROGRAM runs inside it."
  `(call-with-command-view (lambda () ,@body) ,program ,model))

(defun command-initargs (command arguments unavailable initargs)
  "The keys for the constructor of a node of COMMAND; the first of a key counts."
  (check-type unavailable (member :disable :hide))
  (unless *command-view*
    (error 'ui-protocol:ui-error
           :message "A node of a command is made in UI-VIEW of a COMMAND-PROGRAM, or inside WITH-COMMAND-VIEW"))
  (destructuring-bind (program model facts) *command-view*
    (declare (ignore model))
    (let* ((name (command-protocol:command-name command))
           (answer (availability program
                                 (or (normalize (cons name arguments)) (list name))
                                 "person" facts)))
      (append (list :on-click (cons name arguments))
              (cond ((not (eq :forbid (answer-effect answer))) '())
                    ((eq unavailable :hide) (list :visible nil))
                    (t (list :enabled nil :tooltip (answer-text answer))))
              (loop for (key value) on initargs by #'cddr
                    unless (member key '(:key :arguments :label :unavailable))
                      collect key and collect value)
              (list :key (or (getf initargs :key)
                             (command-protocol:command-external-name command))
                    :tooltip (command-protocol:command-documentation command))))))

(defun command-button (command &rest initargs
                       &key key arguments label (unavailable :disable) &allow-other-keys)
  "A BUTTON for COMMAND (a command, its symbol or its external name; none: UNKNOWN-COMMAND),
whose message is the invocation with ARGUMENTS, a plist. KEY defaults to the external
name, LABEL to the command's. A command the person may not run gives a disabled node with
the reason as its tooltip, or, with :UNAVAILABLE :HIDE, a hidden one. Other keys go to
the constructor."
  (declare (ignore key))
  (let ((command (command-protocol:find-command command)))
    (apply #'ui-protocol:button (or label (command-protocol:command-label command))
           (command-initargs command arguments unavailable initargs))))

(defun command-item (command &rest initargs
                     &key key arguments label (unavailable :disable) &allow-other-keys)
  "A MENU-ITEM for COMMAND, as COMMAND-BUTTON makes a button. :SHORTCUT defaults to the
command's."
  (declare (ignore key))
  (let ((command (command-protocol:find-command command)))
    (apply #'ui-protocol:menu-item (or label (command-protocol:command-label command))
           (append (command-initargs command arguments unavailable initargs)
                   (list :shortcut (command-protocol:command-shortcut command))))))
