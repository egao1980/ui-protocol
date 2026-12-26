(in-package #:ui-protocol)

;;; What a secret node may tell (0.13.0, ui-protocol#71; views since 0.14.0, #77)
;;;
;;; A node marked :A11Y (:SECRET T) is secret, and so is every node below it.
;;; Its text is for the program and for a display, for nobody else. This file is
;;; the one place that says what the others get: the agent's tree and its names,
;;; UI-NODE-PROPS and UI-NODE-STATE, UI-RUNS, the act log, conditions and
;;; explanations, and the facts views report about nodes. All of them ask %TOLD,
;;; %TOLD-STATE or %TOLD-NAME. An attached view, which may be on another machine,
;;; is sent what %VIEW-TOLD tells (src/frames.lisp).
;;;
;;; The rule hides what it does not know. A prop is told as it is only when it is
;;; one of +OPEN-PROPS+ and its value holds no text; any other prop that has a
;;; value is :REDACTED, so a new class, or a class of another system, leaks
;;; nothing by being forgotten. The words a program says in public are the :A11Y
;;; :LABEL and, for a field marked itself, its caption (:LABEL, :LEGEND) and its
;;; :NAME: the mark on a field is about what is in the field. A field below a
;;; secret container has no such exception.
;;;
;;; An alert marked itself tells its button labels (0.15.0, ui-protocol#80), so
;;; that an agent can choose one and not guess, and the act log says which one was
;;; chosen. A label of a secret alert is PUBLIC: nothing looks into it, also not
;;; for the title or the message, so never put the secret in one. The title, the
;;; message and what a button sends stay hidden. An alert below a secret container
;;; hides its labels too. (The owner decided the first; the limit to an alert
;;; marked itself is a reading of 0.14.0's rule for fields, not that decision.)
;;;
;;; Told on purpose: that the node is there, with its role, class, key path, run
;;; key and row index; its children; its actions; the states of +OPEN-PROPS+; and
;;; whether a hidden prop holds something or nothing (NIL stays NIL), but for
;;; +SWITCH-PROPS+, where nothing is an answer too. Keys are public: never make one
;;; from a secret. No length and no count of a hidden value is told.

(defparameter +open-props+
  '((:enabled . boolean) (:visible . boolean) (:busy . boolean)
    (:required . boolean) (:read-only . boolean)
    (:open . boolean) (:initial-open . boolean)
    (:expanded . boolean) (:initial-expanded . boolean)
    (:modal . boolean) (:multiple . boolean) (:resizable . boolean)
    (:selection-mode . (member :none :single :multiple))
    (:mode . (member :open :save :directory))
    (:direction . (member :vertical :horizontal :both))
    (:orientation . (member :vertical :horizontal))
    (:level . (integer 1 6))
    (:total . unsigned-byte) (:offset . unsigned-byte)
    (:indices . (satisfies %indices-p)))
  "The props a secret node tells, which say how it is built and used, each with
the type of what it may say. A value of another type is hidden like any text.")

(defparameter +switch-props+ '(:checked :initial-checked)
  "The props that are a choice between two values: NIL says as much as T, so a
secret node hides both (0.14.0).")

(defparameter +secret-props+
  '(:value :initial-value :text :checked :initial-checked
    :selected :initial-selected :active :initial-active)
  "What is typed into or chosen in a node: what a view says it saw of it is not
compared.")

(defparameter +told-states+
  '(:focus :open :initial-open :expanded :initial-expanded)
  "What a view's restoration record tells of a secret node, when it is T or NIL.")

(defparameter +layout-props+
  '((:gap . (member :none :s :m :l)) (:columns . (integer 1 24))
    (:free . boolean) (:ordered . boolean)
    (:dismiss . (member :any :request :none)) (:kind . (member :normal :check :radio)))
  "The props a view needs to lay a secret node out, beside +OPEN-PROPS+.")

(defparameter +field-words+ '(:options :placeholder :description :error :min :max :step)
  "What a view is sent of a field marked itself, beside its caption: the program's
own words, without which nobody could fill the field in.")

(defun %non-empty (value)
  (and (stringp value) (plusp (length value)) value))

(defun %indices-p (value)
  (and (%proper-list-p value) (cl:every (lambda (i) (typep i 'unsigned-byte)) value)))

(defun %open-p (prop value)
  "Does a secret node tell VALUE of PROP?"
  (let ((entry (assoc prop +open-props+)))
    (and entry (typep value (cdr entry)))))

(defun %secret-prop-p (prop value)
  "Does VALUE, of PROP of a secret node, give away what was typed or chosen? NIL and
the empty string do not, but for a switch: they clear a field."
  (and (member prop +secret-props+)
       (or (member prop +switch-props+)
           (not (or (null value) (equal value ""))))))

(defun %hidden-state-p (prop value)
  "Is VALUE, of PROP in a view's record of a secret node, kept from views? All is but
+TOLD-STATES+ and what clears a field: a caret tells how much was typed (#81)."
  (not (or (and (member prop +told-states+) (typep value 'boolean))
           (and (or (null value) (equal value "")) (not (member prop +switch-props+))))))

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

(defun %path-secrecy (mirror key-path)
  "Why what is or was at KEY-PATH is not told -> (values secrecy mnode): :INSIDE, a
node mounted on the way to it is marked; :OWN, only MNODE, the node mounted there;
or NIL."
  (loop with nodes = (and mirror (mirror-roots mirror))
        for (key . below) on key-path
        for mnode = (find key nodes :key #'mnode-key :test #'equal)
        do (cond ((null mnode) (return nil))
                 ((%secret-mnode-p mnode)
                  (return (if below :inside (values :own mnode)))))
           (setf nodes (mnode-children mnode))))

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
  "The :A11Y plist of a secret node: the :LABEL and the flags, and no other text."
  (loop for (key value) on a11y by #'cddr
        collect key
        collect (if (or (null value)
                        (case key
                          (:label t)
                          ((:secret :merge :hidden) (eq value t))
                          (:live (member value '(:polite :assertive)))))
                    value
                    :redacted)))

(defun %tells-labels-p (secrecy node)
  "Is NODE, whose %SECRECY is SECRECY, an alert that tells its button labels?"
  (and (eq secrecy :own) (typep node 'alert)))

(defun %button-label-p (node value)
  "Is VALUE the label, a string, of a button of NODE, an alert?"
  (and (stringp value)
       (typep node 'alert)
       (assoc value (alert-buttons node) :test #'equal)
       t))

(defun %payload-hidden-p (secrecy node label-p)
  "Is the payload of an act on NODE, whose %SECRECY is SECRECY, hidden? LABEL-P: it
is a button label of NODE."
  (and secrecy (not (and label-p (%tells-labels-p secrecy node)))))

(defun %told-labels (secrecy node prop value)
  "What VALUE, of PROP of a secret NODE, tells of the button labels, or NIL: of
:BUTTONS (label . T or NIL), as the message of a button is the program's; of
:OPTIONS, the state, the labels and nothing else a class may say there."
  (when (and value (%tells-labels-p secrecy node))
    (case prop
      (:buttons (and (%proper-list-p value)
                     (cl:every (lambda (button) (and (consp button) (stringp (car button))))
                               value)
                     (loop for (label . handler) in value
                           collect (cons label (and handler t)))))
      (:options (and (equal value (mapcar #'car (alert-buttons node)))
                     (cl:every #'stringp value)
                     value)))))

(defun %told (secrecy node prop value)
  "VALUE, of PROP of NODE whose %SECRECY is SECRECY, as anyone but the program and
a display is told it."
  (cond ((null secrecy) value)
        ((member prop +switch-props+) :redacted)
        ((null value) value)
        ((eq prop :a11y) (%told-a11y value))
        ((%open-p prop value) value)
        ((and (eq secrecy :own) (member prop '(:label :legend :name)) (%field-p node))
         value)
        ((%told-labels secrecy node prop value))
        (t :redacted)))

(defun %view-a11y (secrecy a11y)
  "The :A11Y plist of a secret node as a view is sent it. One below a mark carries
the mark itself: the view may be of a subtree that does not show where it is."
  (append (and (eq secrecy :inside) (list :secret t))
          (loop for (key value) on (%told-a11y a11y) by #'cddr
                unless (or (eq value :redacted)
                           (and (eq secrecy :inside) (eq key :secret)))
                  collect key and collect value)))

(defun %view-told (secrecy node prop value)
  "VALUE, of PROP of NODE whose %SECRECY is SECRECY, as an attached view is sent it
-> (values it shown-p); not shown: NIL. The rule of %TOLD, with NIL for :REDACTED,
and what a view needs to show the node and to send its events. A handler is T:
its message is the program's."
  (cond ((null secrecy) (values value t))
        ((eq prop :a11y) (values (%view-a11y secrecy value) t))
        ((member prop +switch-props+) (values nil nil))
        ((or (null value) (equal value "")) (values value t))
        ((eql 0 (search "ON-" (symbol-name prop))) (values t t))
        ((or (%open-p prop value)
             (let ((entry (assoc prop +layout-props+)))
               (and entry (typep value (cdr entry))))
             (and (eq secrecy :own) (%field-p node)
                  (or (member prop '(:label :legend :name))
                      (member prop +field-words+))))
         (values value t))
        (t (let ((told (%told-labels secrecy node prop value)))
             (values told (and told t))))))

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

(defun %told-act (mirror label-p record)
  "RECORD of the act log as it may be read now: the payload is hidden when the node
has become secret since. LABEL-P: it was a button label of the node."
  (multiple-value-bind (secrecy mnode) (%path-secrecy mirror (getf record :path))
    (if (and (getf record :payload)
             (%payload-hidden-p secrecy (and mnode (mnode-node mnode)) label-p))
        (%without-payload record)
        record)))

(defun %kept-act (mirror entry)
  "ENTRY of the act log, ((label-p . handles) . record), as it may be kept now that
MIRROR is mounted: the payload is hidden when it holds the text of a node that is
secret. Any thread: a mirror is never modified."
  (destructuring-bind (subjects . record) entry
    (destructuring-bind (&optional label-p &rest handles) subjects
      (flet ((hidden-p (mnode label-p)
               (and mnode
                    (%payload-hidden-p (%secrecy mirror mnode) (mnode-node mnode) label-p))))
        (cons subjects
              (if (and mirror
                       (getf record :payload)
                       (or (loop for handle in handles
                                   thereis (hidden-p (%mirror-node mirror handle) label-p))
                           ;; a form built again
                           (and (eq :submit (getf record :action))
                                (let ((form (%mirror-lookup mirror (getf record :path))))
                                  (and form
                                       (loop for mnode in (%subtree-mnodes form)
                                               thereis (hidden-p mnode nil)))))))
                  (%without-payload record)
                  (%told-act mirror label-p record)))))))

(defun %all-mirrors (run)
  "UI thread: every mirror of RUN."
  (cons (%run-mirror run)
        (loop for (class) in (%run-class-mirrors run)
              collect (%mirror-of run class))))

(defun %secret-mounted-p (run)
  "UI thread: is a secret node mounted in RUN?"
  (loop for mirror in (%all-mirrors run)
          thereis (and mirror
                       (loop for mnode being the hash-values of (mirror-index mirror)
                               thereis (%secret-mnode-p mnode)))))

(defun %without-payload (record)
  (let ((record (copy-list record)))
    (setf (getf record :payload) (list :redacted))
    record))
