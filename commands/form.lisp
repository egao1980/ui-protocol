(in-package #:ui-protocol/commands)

;;; The form for missing arguments (brief: "UC contract, the ui half", "The form for
;;; missing arguments").
;;;
;;; - (%form ID :send FIELDS) and (%form ID :cancel) are its messages; FIELDS is the plist of
;;;   the :submit, which anyone at a view may have written.
;;; - What is typed is the view's own until it is sent. The state has the errors and not the
;;;   values.
;;; - A choice goes back to the member it stands for by its position, never by coercion.
;;; - Who sends it: a person or the program sends for the caller who asked; an agent is the
;;;   caller from then on, and never sends a form with a secret field.

(defun form-arguments (form)
  "The arguments FORM asks for: those its invocation does not supply."
  (let ((supplied (rest (pending-invocation form))))
    (remove-if (lambda (argument)
                 (loop for key in supplied by #'cddr
                         thereis (string= key (command-protocol:argument-name argument))))
               (command-protocol:command-arguments (pending-command form)))))

(defun field-names (arguments)
  "The name, and key, of the field of each of ARGUMENTS: the argument's in lower case, or
another one when a form cannot have that name or it is taken, by a button for one."
  (let ((own (mapcar #'argument-text-name arguments))
        (taken (list "run" "cancel")))
    (flet ((fits (name)
             (and (plusp (length name))
                  (every (lambda (char)
                           (or (char<= #\a char #\z) (char<= #\0 char #\9) (find char "_.-")))
                         name)
                  (not (member name taken :test #'string=)))))
      (loop for name in own
            for field = (if (fits name)
                            name
                            (loop for number from 1
                                  for other = (format nil "argument-~D" number)
                                  when (and (fits other)
                                            (not (member other own :test #'string=)))
                                    return other))
            do (push field taken)
            collect field))))

(defun field-kind (argument)
  "Which input ARGUMENT has: :text, :checkbox, :select or :number."
  (cond ((secret-argument-p argument) :text)
        ((argument-choices argument) :select)
        (t (case (schema-protocol:type-kind (argument-type argument))
             (:boolean :checkbox)
             ((:integer :number) :number)
             (t :text)))))

(defun choice-texts (argument)
  "One text for each choice of ARGUMENT, all different."
  (let ((texts '()))
    (loop for choice in (argument-choices argument)
          for number from 1
          for text = (if (stringp choice) choice (string-downcase (princ-to-string choice)))
          do (push (if (member text texts :test #'string=)
                       (format nil "~A (~D)" text number)
                       text)
                   texts))
    (nreverse texts)))

(defun argument-label (argument)
  "The name of ARGUMENT as COMMAND-LABEL makes a label: \"Due date\"."
  (let ((label (substitute #\Space #\- (argument-text-name argument))))
    (if (plusp (length label))
        (concatenate 'string (string-upcase (subseq label 0 1)) (subseq label 1))
        label)))

(defun argument-range (argument)
  "-> (values min max), each a number or NIL."
  (let ((options (argument-options argument)))
    (destructuring-bind (&optional low high)
        (schema-protocol:type-args (argument-type argument))
      (flet ((bound (value option)
               (cond ((realp value) value)
                     ((realp option) option))))
        (values (bound low (getf options :minimum)) (bound high (getf options :maximum)))))))

(defun argument-field (argument name error)
  "The input NAME for ARGUMENT, with the text ERROR or NIL."
  (let* ((label (argument-label argument))
         (default (command-protocol:argument-default argument))
         (common (list :key name :label label :error error
                       :description (command-protocol:argument-documentation argument)))
         (required (not (command-protocol:argument-optional-p argument))))
    (ecase (field-kind argument)
      (:checkbox
       (apply #'ui-protocol:checkbox name :initial-checked (and default t) common))
      (:select
       (let ((texts (choice-texts argument))
             (position (position default (argument-choices argument) :test #'equal)))
         (apply #'ui-protocol:select-input name texts :required required
                :initial-value (and position (nth position texts)) common)))
      (:number
       (multiple-value-bind (min max) (argument-range argument)
         (apply #'ui-protocol:number-input name :min min :max max :required required
                :initial-value default common)))
      (:text
       (if (secret-argument-p argument)
           (apply #'ui-protocol:text-input name :initial-value "" :required required
                  :a11y (list :secret t :label label) common)
           (apply #'ui-protocol:text-input name :required required
                  :initial-value (cond ((null default) "")
                                       ((stringp default) default)
                                       (t (string-downcase (princ-to-string default))))
                  common))))))

(defun form-dialog (form)
  (let* ((arguments (form-arguments form))
         (cancel (list '%form (pending-id form) :cancel)))
    (ui-protocol:dialog
     (list (ui-protocol:form
            (append (loop for argument in arguments
                          for name in (field-names arguments)
                          collect (argument-field
                                   argument name
                                   (cdr (assoc (command-protocol:argument-name argument)
                                               (pending-errors form)))))
                    (list (ui-protocol:submit-button "Run" :key "run")
                          (ui-protocol:button "Cancel" :key "cancel" :on-click cancel)))
            :key "form" :on-submit (list '%form (pending-id form) :send)))
     :key "command-form" :modal t :on-close cancel
     :title (command-protocol:command-label (pending-command form)))))

(defun open-form (program model state invocation caller)
  "MODEL with a form for what INVOCATION lacks -> (values model command)."
  (let ((form (make-pending :id (new-id) :invocation (seal-invocation invocation)
                            :caller caller)))
    (values (with-state model (change-state state :form form))
            (both-commands
             (settle caller :form)
             (focus-on program "command-form" "form"
                       (first (field-names (form-arguments form))))))))

;;; ---- What was sent ----

(defun field-value (command argument name fields)
  "What FIELDS, a plist, has in the field NAME for ARGUMENT of COMMAND -> (values status
value). STATUS: :supplied, :empty or :misfit."
  (let ((value (loop for (key value) on fields by #'cddr
                     when (and (typep key '(or symbol string)) (string-equal key name))
                       return value)))
    (flet ((checked (value)
             (if (handler-case (command-protocol:fits-argument-p
                                command (command-protocol:argument-name argument) value
                                :coerce t)
                   (error () nil))
                 (values :supplied value)
                 (values :misfit nil))))
      (cond ((eq :checkbox (field-kind argument))
             (checked (if (equal value "on") t value)))
            ((member value '(nil "") :test #'equal) (values :empty nil))
            ((eq :select (field-kind argument))
             (let ((position (position value (choice-texts argument) :test #'equal)))
               (if position
                   (checked (nth position (argument-choices argument)))
                   (values :misfit nil))))
            (t (checked value))))))

(defun misfit-text (argument)
  (if (or (secret-argument-p argument) (argument-choices argument))
      "This value does not fit"
      (format nil "This value does not fit: ~A" (type-text argument))))

(defun read-fields (form fields)
  "FIELDS, what was sent of FORM -> (values plist errors)."
  (let ((command (pending-command form))
        (arguments (form-arguments form))
        (supplied '())
        (errors '()))
    (loop for argument in arguments
          for name in (field-names arguments)
          for key = (command-protocol:argument-name argument)
          do (multiple-value-bind (status value) (field-value command argument name fields)
               (ecase status
                 (:supplied (setf supplied (list* value key supplied)))
                 (:misfit (push (cons key (misfit-text argument)) errors))
                 (:empty (unless (command-protocol:argument-optional-p argument)
                           (push (cons key "This value is required") errors))))))
    (values (nreverse supplied) errors)))

(defun send-form (program model state form fields next)
  "UI-UPDATE on (%form ID :send FIELDS). A misfit stays at its field; any other refusal
leaves the form as it is."
  (let ((sender (current-caller)))
    (when (and (agent-p sender) (some #'secret-argument-p (form-arguments form)))
      (ui-protocol:ui-refuse :secret-argument))
    (unless (invocation-shape-p (cons nil fields))
      (ui-protocol:ui-refuse :invalid))
    (let ((caller (if (agent-p sender) sender (pending-caller form))))
      (multiple-value-bind (supplied errors) (read-fields form fields)
        (if errors
            (with-state model
              (change-state state :form (make-pending :id (pending-id form)
                                                      :invocation (pending-invocation form)
                                                      :caller caller :errors errors)))
            (enter program model (change-state state :form nil)
                   (append (pending-invocation form) supplied) caller next))))))

(defun update-form (program model next id action &optional fields)
  "UI-UPDATE on a message of the form ID."
  (let* ((state (read-state model))
         (form (state-form state)))
    (unless (and form (eql id (pending-id form)))
      (ui-protocol:ui-refuse :gone))
    (ecase action
      (:send (send-form program model state form fields next))
      (:cancel (values (with-state model (change-state state :form nil))
                       (settle (pending-caller form) :denied))))))
