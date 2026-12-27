(in-package #:ui-protocol/commands)

;;; Arguments and invocations (brief: "UC contract, the ui half", "The gate", step 1, and
;;; "A secret argument").
;;;
;;; - An argument is secret when its declaration has :ANNOTATIONS (:UI (:SECRET T)).
;;; - No condition of command-protocol or schema-protocol leaves this file: they hold
;;;   values. What is left of one is a reason.
;;; - The shape of an invocation is checked before anything walks it, and what is walked is a
;;;   copy with a limit: circular data ends there, and a yes is to what was shown.

(defun argument-options (argument)
  "The slot options of ARGUMENT, a plist."
  (rest (command-protocol:argument-schema argument)))

(defun secret-argument-p (argument)
  (getf (getf (getf (argument-options argument) :annotations) :ui) :secret))

(defun secret-command-p (command)
  (some #'secret-argument-p (command-protocol:command-arguments command)))

(defun argument-text-name (argument)
  (string-downcase (symbol-name (command-protocol:argument-name argument))))

(defun secret-key-p (command key)
  "Does KEY name a secret argument of COMMAND?"
  (let ((argument (find key (command-protocol:command-arguments command)
                        :key #'command-protocol:argument-name :test #'string=)))
    (and argument (secret-argument-p argument))))

(defun map-secrets (function invocation)
  "INVOCATION, a normalized one, with FUNCTION's value for each secret argument."
  (let ((command (command-protocol:find-command (first invocation))))
    (cons (first invocation)
          (loop for (key value) on (rest invocation) by #'cddr
                collect key
                collect (if (secret-key-p command key) (funcall function value) value)))))

(defun seal-invocation (invocation) (map-secrets #'seal invocation))

(defun hide-invocation (invocation) (map-secrets (constantly "<hidden>") invocation))

(defun supplies-secret-p (invocation)
  (let ((command (command-protocol:find-command (first invocation))))
    (loop for key in (rest invocation) by #'cddr
            thereis (secret-key-p command key))))

(defun public-invocation (invocation)
  "INVOCATION, a normalized one, without its secret arguments: a policy is never given one."
  (let ((command (command-protocol:find-command (first invocation))))
    (cons (first invocation)
          (loop for (key value) on (rest invocation) by #'cddr
                unless (secret-key-p command key)
                  collect key and collect value))))

(defun invocation-shape-p (object)
  "Is OBJECT a list of a name and a plist? Also of a dotted or a circular list."
  (and (consp object)
       (let ((length (handler-case (list-length object)
                       (type-error () nil))))
         (and length (oddp length)))))

(defconstant +cons-limit+ 10000
  "The most conses the arguments of one invocation may have.")

(defconstant +depth-limit+ 500
  "The deepest nesting an argument may have.")

(defun copy-arguments (arguments)
  "ARGUMENTS, a plist, with its conses and strings copied: nobody changes it afterwards.
Other objects stay as they are. An error when it is over a limit, as circular data is."
  (let ((conses 0))
    (labels ((copy (object depth)
               (typecase object
                 (string (copy-seq object))
                 (cons (copy-conses object (1+ depth)))
                 (t object)))
             (copy-conses (list depth)
               (when (> depth +depth-limit+)
                 (error "The arguments are nested too deeply."))
               (loop with copy = (list nil)
                     with last = copy
                     for rest = list then (cdr rest)
                     while (consp rest)
                     do (when (> (incf conses) +cons-limit+)
                          (error "The arguments are too long or circular."))
                        (setf (cdr last) (list (copy (car rest) depth))
                              last (cdr last))
                     finally (setf (cdr last) (copy rest depth))
                             (return (cdr copy)))))
      (copy arguments 0))))

(defun examine (reader)
  "What READER, a function that validates an invocation, returns -> (values invocation
problem). An argument that does not fit or is unknown is left out, and PROBLEM is
:SECRET-ARGUMENT when it is a secret one, else :INVALID. INVOCATION is NIL when there is
none: PROBLEM is then :UNREADABLE, :UNKNOWN-COMMAND or :INVALID."
  (let ((problem nil))
    (handler-case
        (handler-bind ((command-protocol:invalid-argument
                         (lambda (condition)
                           (if (secret-argument-p
                                (command-protocol:command-error-argument condition))
                               (setf problem :secret-argument)
                               (setf problem (or problem :invalid)))
                           (command-protocol:drop-argument condition)))
                       (command-protocol:unknown-argument
                         (lambda (condition)
                           (setf problem (or problem :invalid))
                           (command-protocol:skip-argument condition))))
          (let ((invocation (funcall reader)))
            (values invocation problem)))
      (command-protocol:invocation-parse-error () (values nil :unreadable))
      (command-protocol:unknown-command () (values nil :unknown-command))
      (storage-condition () (values nil :unreadable))
      ;; not only COMMAND-ERROR: a misfit of a (member 1 2) is a plain TYPE-ERROR
      (error () (values nil :invalid)))))

(defun normalize (invocation)
  "INVOCATION validated with coercion, its sealed values opened -> (values invocation nil),
or (values nil :invalid). It shares no list and no string with INVOCATION."
  (multiple-value-bind (normal problem)
      (if (invocation-shape-p invocation)
          (examine (lambda ()
                     (command-protocol:validate-invocation
                      (cons (first invocation)
                            (copy-arguments
                             (loop for (key value) on (rest invocation) by #'cddr
                                   collect key
                                   collect (if (sealed-p value) (sealed-value value) value))))
                      :coerce t)))
          (values nil :invalid))
    (if problem
        (values nil :invalid)
        (values normal nil))))

;;; ---- Types ----

(defun argument-type (argument)
  "The type of ARGUMENT; X for (or null X)."
  (let ((type (first (command-protocol:argument-schema argument))))
    (if (eq :or (schema-protocol:type-kind type))
        (let ((types (remove 'null (schema-protocol:type-args type))))
          (if (and types (null (rest types))) (first types) type))
        type)))

(defun argument-choices (argument)
  "The values ARGUMENT is one of, or NIL: strings, numbers and keywords of a MEMBER type,
or the members of an enum."
  (let* ((type (argument-type argument))
         (choices (case (schema-protocol:type-kind type)
                    (:member (schema-protocol:type-args type))
                    (:enum (schema-protocol:enum-members (schema-protocol:find-enum type))))))
    (and (every (lambda (choice) (typep choice '(or string number keyword))) choices)
         choices)))

(defun type-text (argument)
  "The type of ARGUMENT in lower case and without packages: \"(integer 1 9)\". An enum is
told as its members."
  (labels ((bare (form)
             (cond ((consp form) (cons (bare (car form)) (bare (cdr form))))
                   ((and (symbolp form) form (not (keywordp form)))
                    (make-symbol (symbol-name form)))
                   (t form))))
    (let* ((type (argument-type argument))
           (told (if (eq :enum (schema-protocol:type-kind type))
                     (cons 'member (argument-choices argument))
                     type)))
      (with-standard-io-syntax
        (let ((*print-readably* nil) (*print-gensym* nil) (*print-case* :downcase))
          (prin1-to-string (bare told)))))))
