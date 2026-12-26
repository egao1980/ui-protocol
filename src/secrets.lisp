(in-package #:ui-protocol)

;;; What a secret node may tell (0.13.0, ui-protocol#71)
;;;
;;; A node marked :A11Y (:SECRET T) is secret, and so is every node below it.
;;; Its text is for the program and for a display, for nobody else. This file is
;;; the one place that says what the others get: the agent's tree and its names,
;;; UI-NODE-PROPS and UI-NODE-STATE, UI-RUNS, the act log, conditions and
;;; explanations, and the facts views report about nodes. All of them ask %TOLD,
;;; %TOLD-STATE or %TOLD-NAME.
;;;
;;; The rule hides what it does not know. A prop is told as it is only when it is
;;; one of +OPEN-PROPS+ and its value holds no text; any other prop that has a
;;; value is :REDACTED, so a new class, or a class of another system, leaks
;;; nothing by being forgotten. The words a program says in public are the :A11Y
;;; :LABEL and, for a field marked itself, its caption (:LABEL, :LEGEND) and its
;;; :NAME: the mark on a field is about what is in the field. A field below a
;;; secret container has no such exception.
;;;
;;; Told on purpose: that the node is there, with its role, class, key path, run
;;; key and row index; its children; its actions; the states of +OPEN-PROPS+; and
;;; whether a hidden prop holds something or nothing (NIL stays NIL). Keys are
;;; public: never make one from a secret. No length and no count of a hidden
;;; value is told.

(defparameter +open-props+
  '(:enabled :visible :busy :required :read-only :checked :initial-checked
    :open :initial-open :expanded :initial-expanded :modal :multiple :resizable
    :selection-mode :kind :mode :level :direction :orientation :gap :dismiss
    :total :offset :indices)
  "The props a secret node tells: they say how it is built and used. A value with
a text in it is hidden all the same (%TEXTLESS-P).")

(defun %non-empty (value)
  (and (stringp value) (plusp (length value)) value))

(defun %textless-p (value)
  "Can VALUE hold no text: NIL, T, a keyword, a real or a list of integers?"
  (or (typep value '(or boolean keyword real))
      (and (%proper-list-p value) (cl:every #'integerp value))))

(defun %secrecy (mirror mnode)
  "Why MNODE of MIRROR is secret: :INSIDE, a node above it is marked; :OWN, only it
is itself; NIL, it is not (or MNODE is NIL)."
  (when mnode
    (cond ((loop for m = (%mirror-node mirror (mnode-parent mnode))
                   then (%mirror-node mirror (mnode-parent m))
                 while m
                   thereis (%secret-mnode-p m))
           :inside)
          ((%secret-mnode-p mnode) :own))))

(defun %secret-path-p (mirror key-path)
  "Is a node mounted on the way to KEY-PATH marked secret, so that what is or was
at KEY-PATH is not told?"
  (let ((nodes (and mirror (mirror-roots mirror))))
    (dolist (key key-path nil)
      (let ((mnode (find key nodes :key #'mnode-key :test #'equal)))
        (cond ((null mnode) (return nil))
              ((%secret-mnode-p mnode) (return t)))
        (setf nodes (mnode-children mnode))))))

(defun %field-p (node)
  "Is NODE a field, whose caption stands beside its value?"
  (typep node '(or canvas:input-component combobox)))

(defun %caption (node)
  "The caption of the field NODE, or NIL."
  (%non-empty (typecase node
                (canvas:radio-group (or (%non-empty (canvas:radio-group-legend node))
                                        (canvas:input-label node)))
                (canvas:input-component (canvas:input-label node))
                (combobox (slot-value node 'label)))))

(defun %told-a11y (a11y)
  "The :A11Y plist of a secret node: the :LABEL, and no other text."
  (loop for (key value) on a11y by #'cddr
        collect key
        collect (if (or (eq key :label) (%textless-p value)) value :redacted)))

(defun %told (secrecy node prop value)
  "VALUE, of PROP of NODE whose %SECRECY is SECRECY, as anyone but the program and
a display is told it."
  (cond ((or (null secrecy) (null value)) value)
        ((eq prop :a11y) (%told-a11y value))
        ((and (member prop +open-props+) (%textless-p value)) value)
        ((and (eq secrecy :own) (member prop '(:label :legend :name)) (%field-p node))
         value)
        (t :redacted)))

(defun %told-state (secrecy node state)
  "STATE, a plist of NODE's state, as %TOLD tells each value."
  (if secrecy
      (loop for (key value) on state by #'cddr
            collect key
            collect (%told secrecy node key value))
      state))

(defun %public-name (secrecy node)
  "The words a secret NODE is called by in public, or NIL."
  (or (%non-empty (getf (and (typep node 'ui-node) (node-a11y node)) :label))
      (and (eq secrecy :own) (%field-p node) (%caption node))))

(defun %told-name (secrecy node)
  "NODE's name as an agent is told it: a string, :REDACTED, or NIL. A secret node
with no public name is :REDACTED also when it has no text."
  (if secrecy
      (or (%public-name secrecy node) :redacted)
      (node-name node)))

(defun %told-act (mirror record)
  "RECORD of the act log as it may be read now: the payload is hidden when the node
has become secret since."
  (if (and (getf record :payload) (%secret-path-p mirror (getf record :path)))
      (%without-payload record)
      record))

(defun %without-payload (record)
  (let ((record (copy-list record)))
    (setf (getf record :payload) (list :redacted))
    record))
