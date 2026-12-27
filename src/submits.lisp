(in-package #:ui-protocol)

;;; A view's :submit and the read-only fields (0.19.0, ui-protocol#96).
;;;
;;; The payload of a :submit is what the view says is in its fields: a form's
;;; field plist, an input's string. It reports no prop, so %SUBMIT-EDITS reads it:
;;; the read-only fields it gives a value that the program did not put there. Each
;;; is assumed (:edits ID F), and the rule of a changed read-only field judges it
;;; (+READ-ONLY-RULES+, src/rules.lisp).
;;; - What a field may give: its value now, or the one it had at the commit the
;;;   view showed, as far as the kept commits say. A string stands for a number.
;;; - A field left out changes nothing, but a checkbox or a switch left out is off.
;;;   One that is disabled or hidden may be left out (HTML does).
;;; - Fields of one name: each value must come from one of them.
;;; - No view is told a secret, so a secret read-only field gives "" (a checkbox
;;;   nothing), and any other value is an edit, a right guess too.
;;; - What does not read as a field plist is an edit of every read-only field.

(defun %owned-field-p (mnode prop)
  "Does the view own PROP of MNODE (an :INITIAL-P made it so)?"
  (and (assoc (cdr (assoc prop +initial-keys+)) (mnode-props mnode)) t))

(defun %owned-value (run view-id mirror mnode prop)
  "UI thread: what the view VIEW-ID has in PROP, which it owns, of MNODE of MIRROR:
what it last reported, else the initial value. A secret node's may be sealed."
  (let ((state (cdr (assoc (%mirror-path mirror (mnode-handle mnode))
                           (gethash view-id (%run-restoration run))
                           :test #'equal))))
    (getf state prop (%ext-prop (mnode-node mnode) (cdr (assoc prop +initial-keys+))))))

(defun %field-value (run view-id mirror mnode prop)
  "UI thread: the value of PROP of MNODE for the view VIEW-ID."
  (if (%owned-field-p mnode prop)
      (%owned-value run view-id mirror mnode prop)
      (%current-prop mirror mnode prop)))

(defun %shown-field-value (run view-id mirror mnode prop)
  "UI thread: %FIELD-VALUE as an explanation shows it: :REDACTED for a :SECRET node."
  (let ((value (%field-value run view-id mirror mnode prop)))
    (if (and (%secrecy mirror mnode) (not (%open-p prop value)))
        :redacted
        value)))

(defun %value-at (run handle prop commit)
  "UI thread: what the kept commits say PROP of the node HANDLE was at COMMIT ->
(values value :known), (values nil :absent) when the node was made later, or NIL."
  (loop for (n . ops) in (%run-commit-log run)
        for extra = (cdr (assoc n (%run-extras run)))
        for op = (find-if (lambda (op)
                            (and (eql (second op) handle)
                                 (or (eq (first op) :create)
                                     (and (eq (first op) :set) (eq (third op) prop)))))
                          (append ops (and extra (loop for (nil . class-ops) in (%extra-mirrors extra)
                                                       append class-ops)))
                          :from-end t)
        do (cond ((null op))
                 ((<= n commit)
                  (return (values (if (eq (first op) :create)
                                      (cdr (assoc prop (fourth op)))
                                      (fourth op))
                                  :known)))
                 ((eq (first op) :create)
                  (return (values nil :absent))))))

(defun %same-field-value-p (a b)
  "Do A and B stand for the same content of a field? NIL is the empty string, and a
string stands for the number it shows."
  (flet ((text (value)
           (typecase value
             (null "")
             (float (let ((*read-default-float-format* (type-of value)))
                      (princ-to-string value)))
             (rational (princ-to-string value))
             (t value))))
    (or (equal (text a) (text b))
        (and (realp a) (realp b) (= a b)))))

;;; ---- The fields of a form (0.24.0, ui-protocol#53) ----
;;;
;;; UI-FORM-FIELDS is the one statement of what a :submit of a form carries: the fields
;;; below it in tree order, each a keyword and a value.
;;; - A field is a CANVAS:INPUT-COMPONENT with a name, at any depth. A submit button is
;;;   none, and neither is a combobox (a view may send one all the same).
;;; - The keyword is the field's name in upper case.
;;; - The value is what the field shows, unconverted; "" for an empty one.
;;; - A checkbox or a switch is in it only while it is checked, with its :VALUE.
;;; A payload is judged by it (%SUBMIT-FAULT): one that is no plist, or has a name that is
;;; no keyword or no field of the form, is refused: the program would find no value.
;;; The names of a payload are compared and never interned.

(defun %field-keyword (name)
  "The keyword a field called NAME, a name of the program's tree, has in a :submit."
  (if (keywordp name) name (intern (string-upcase name) :keyword)))

(defun %prop-as-written (node prop)
  "PROP of NODE, a node as the program wrote it, as a view first shows it."
  (let ((props (node-props node)))
    (cdr (or (assoc (cdr (assoc prop +initial-keys+)) props)
             (assoc prop props)))))

(defun ui-form-fields (form &key (class #'type-of) (prop #'%prop-as-written)
                              (children #'node-children))
  "What a :submit of FORM carries: the plist (KEYWORD value ...) of the fields below it,
in tree order. By default FORM is a node as the program wrote it. For any other
representation of the tree give its readers: (CLASS node), a class or its name,
(PROP node prop) with PROP one of :NAME, :CHECKED and :VALUE, and (CHILDREN node). A
name PROP gives as a keyword is taken as it is."
  (labels ((fields (node)
             (loop for child in (funcall children node)
                   append (field child)
                   append (fields child)))
           (field (node)
             (let ((class (funcall class node)))
               (when (subtypep class 'canvas:input-component)
                 (let ((name (funcall prop node :name)))
                   (when (and name
                              (or (not (subtypep class '(or canvas:checkbox canvas:switch)))
                                  (funcall prop node :checked)))
                     (list (%field-keyword name) (or (funcall prop node :value) ""))))))))
    (fields form)))

(defun %form-fields (run mirror mnode redact)
  "UI thread: UI-FORM-FIELDS of the form MNODE of MIRROR as the display shows it, what a
view owns too. REDACT: :REDACTED for the value of a secret field, and for its name when
that is not told either."
  (ui-form-fields
   mnode
   :class (lambda (field) (class-of (mnode-node field)))
   :children #'mnode-children
   :prop (lambda (field prop)
           (let ((value (%unsealed (%field-value run :display mirror field prop))))
             (cond ((or (not redact) (eq prop :checked)) value)
                   ((eq prop :name)
                    (%told (%secrecy mirror field) (mnode-node field) :name value))
                   ((%secrecy mirror field) :redacted)
                   (t value))))))

(defun %fields-changed-since-p (run commit)
  "UI thread: may a field have left a form of RUN, or changed its name, after COMMIT?"
  (loop for (n . ops) in (%run-commit-log run)
        thereis (and (> n commit)
                     (or (assoc n (%run-extras run))
                         (find-if (lambda (op)
                                    (or (member (first op) '(:remove :destroy))
                                        (and (eq (first op) :set) (eq (third op) :name))))
                                  ops)))))

(defun %submit-fault (run mirror mnode event payload commit)
  "UI thread: why PAYLOAD, of an EVENT made on MNODE of MIRROR at COMMIT, names no fields
of a form -> (KIND N), or NIL when it does or EVENT is no :submit of a form with a
payload. KIND: :SHAPE, it is no plist; :NAMES, N names are no keywords; :FIELDS, N names
are no fields. No :FIELDS for a field that may have left the form since COMMIT, nor for a
form with no field known here: nodes of another system may be its fields."
  (when (and (eq event :submit) payload mnode (typep (mnode-node mnode) 'canvas:form))
    (let ((fields (first payload)))
      (if (or (rest payload) (not (%proper-list-p fields)) (oddp (length fields)))
          (list :shape 0)
          (let ((names (loop for (name) on fields by #'cddr collect name)))
            (flet ((fault (kind test)
                     (let ((n (count-if-not test names)))
                       (and (plusp n) (list kind n)))))
              (or (fault :names #'keywordp)
                  (let ((known (mapcar #'car (%fields-below mirror mnode))))
                    (and known
                         (notevery (lambda (name) (member name known)) names)
                         (not (%fields-changed-since-p run commit))
                         (fault :fields (lambda (name) (member name known))))))))))))

(defun %submit-fault-text (run handle fault)
  "FAULT, of %SUBMIT-FAULT on the node HANDLE, for a person: nothing of the payload."
  (destructuring-bind (kind n) fault
    (let ((form (%node-text run handle)))
      (if (eq kind :shape)
          (format nil "the payload for ~A is no plist of field names and values" form)
          (format nil "~D of the names in the payload for ~A ~:[are~;is~] ~A"
                  n form (= n 1)
                  (if (eq kind :names)
                      (if (= n 1) "not a keyword" "not keywords")
                      (if (= n 1) "no field of the form" "no fields of the form")))))))

(defmethod ui-refusal-text ((reason (eql :submit)) because run)
  (let ((event (%because because :event))
        (fault (%because because :submit-fault)))
    (if (and event fault)
        (format nil "submit: ~A" (%submit-fault-text run (fourth event) (cddr fault)))
        (call-next-method))))

;;; ---- The read-only fields ----

(defun %submitted-pairs (payload)
  "The field plist that is PAYLOAD's one element -> (values ((NAME . value) ...) t),
or NIL when it is no such thing."
  (let ((fields (first payload)))
    (when (and (null (rest payload)) (%proper-list-p fields) (evenp (length fields))
               (loop for (key) on fields by #'cddr
                     always (typep key '(or string symbol))))
      (values (loop for (key value) on fields by #'cddr
                    collect (cons (string-upcase key) value))
              t))))

(defun %switched-p (mnode)
  "Does the field MNODE have a state beside its value: a checkbox, a switch?"
  (typep (mnode-node mnode) '(or canvas:checkbox canvas:switch)))

(defun %fields-below (mirror mnode)
  "((KEYWORD . mnode) ...) of the fields below MNODE of MIRROR, in tree order: every one a
view may send, a combobox and an unchecked checkbox too."
  (loop for child in (mnode-children mnode)
        for name = (and (typep (mnode-node child) '(or canvas:input-component combobox))
                        (%current-prop mirror child :name))
        when name
          collect (cons (%field-keyword name) child)
        append (%fields-below mirror child)))

(defun %submit-edits (run view-id mirror mnode payload commit)
  "UI thread: the read-only fields (mnodes of MIRROR) that PAYLOAD, of a :submit the
view VIEW-ID made on MNODE when it showed COMMIT, gives another value."
  (labels ((read-only-p (field)
             (cdr (assoc :read-only (mnode-props field))))
           (values-of (field prop)
             ;; what an honest view may show
             (cons (%field-value run view-id mirror field prop)
                   (unless (%owned-field-p field prop)
                     (multiple-value-bind (value status)
                         (%value-at run (mnode-handle field) prop commit)
                       (and (eq status :known) (list value))))))
           (gives-p (field value)
             (let ((switched (%switched-p field))
                   (secret (%secrecy mirror field)))
               (cond ((not (read-only-p field))
                      (or (not switched) secret
                          (%same-field-value-p value (%current-prop mirror field :value))))
                     (secret (and (not switched) (%same-field-value-p value nil)))
                     (t (and (or (not switched) (some #'identity (values-of field :checked)))
                             (find value (values-of field :value) :test #'%same-field-value-p)
                             t)))))
           (may-be-off-p (field)
             (or (%secrecy mirror field)
                 (%inactive mirror field)
                 (eq :absent (nth-value 1 (%value-at run (mnode-handle field) :checked commit)))
                 (member nil (values-of field :checked))))
           (edited-p (name field fields given)
             ;; GIVEN: the values under NAME
             (or (and (if (%switched-p field) (not (may-be-off-p field)) given)
                      (notany (lambda (value) (gives-p field value)) given))
                 (notevery (lambda (value)
                             (loop for (other . peer) in fields
                                     thereis (and (equal other name) (gives-p peer value))))
                           given))))
    (if (typep (mnode-node mnode) 'canvas:form)
        (let ((fields (%fields-below mirror mnode)))
          (multiple-value-bind (pairs readable) (%submitted-pairs payload)
            (loop for (name . field) in fields
                  when (and (read-only-p field)
                            (or (not readable)
                                (edited-p name field fields
                                          (loop for (key . value) in pairs
                                                when (string= key name)
                                                  collect value))))
                    collect field)))
        (and (read-only-p mnode)
             (or (rest payload) (not (gives-p mnode (first payload))))
             (list mnode)))))

(defun %submit-current (run view-id mirror mnode fields)
  "UI thread: what the program has in FIELDS (%SUBMIT-EDITS of a :submit on MNODE), as
an explanation shows it: a form's as a plist (name value ...), the state of a checkbox
and a switch; an input's own value."
  (flet ((shown (field)
           (%shown-field-value run view-id mirror field
                               (if (%switched-p field) :checked :value))))
    (if (typep (mnode-node mnode) 'canvas:form)
        (loop for field in fields
              for name = (%told (%secrecy mirror field) (mnode-node field) :name
                                (%current-prop mirror field :name))
              append (list (%field-keyword name) (shown field)))
        (shown mnode))))
