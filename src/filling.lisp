(in-package #:ui-protocol)

;;; What a person is filling in (0.28.0, ui-protocol#129; brief: "A form a person is filling
;;; in"). An agent does not close, or send, a node with text of a person at or below it that
;;; was not sent.
;;;
;;; Whether it may is a default event rule (%FILLING-RULES, in UI-EVENT-RULES), beside the
;;; stale rules. Here is what the rule is told: the run keeps a %TYPING per value a person
;;; reported (%NOTE-REPORT, from UI-DISPATCH), and an agent's event that may close something
;;; is judged with these facts assumed (%FILLING-FACTS):
;;;   (:closes ID H)         the node H goes, or is sent, by the event ID
;;;   (:typed ID H SECONDS)  a person has text at or below H, in a display or a view that has
;;;                          been away for SECONDS (0: it is there)
;;; No fact names the field, its value or the view: a refusal's facts are told to the agent.
;;;
;;; A %TYPING goes when the program sets the prop to something else, when an agent's :change
;;; replaces the value, when its node goes and when its view is given up. It counts
;;; (%TYPING-COUNTS-P) while the field has another value than before the person began.

(defstruct (%typing (:constructor %make-typing (view handle prop before secret)))
  "A person changed PROP of the node HANDLE in VIEW (a view id, or :DISPLAY). BEFORE: what
it was before. SECRET: the node was secret then, and BEFORE is NIL. FRESH: reported in the
batch that is not committed yet. SENT: a :submit carried it."
  view handle prop before secret (fresh t) (sent nil))

(defparameter +closing-events+ '(:close :submit :click)
  "The events an agent may close, or send, a node by.")

(defun %ancestors-or-self (mirror mnode)
  "MNODE and the nodes above it, the nearest first."
  (loop for m = mnode then (%mirror-node mirror (mnode-parent m))
        while m collect m))

(defun %form-of (mirror mnode)
  "The nearest form at or above MNODE, or NIL."
  (find-if (lambda (m) (typep (mnode-node m) 'canvas:form)) (%ancestors-or-self mirror mnode)))

;;; ---- What the run keeps ----

(defun %drop-typings (run test)
  (setf (%run-typings run) (remove-if test (%run-typings run))))

(defun %forget-view-typings (run view-id)
  "UI thread: the view VIEW-ID was given up, and what was typed in it with it."
  (%drop-typings run (lambda (typing) (equal view-id (%typing-view typing)))))

(defun %note-report (run mirror handle prop owned)
  "UI thread, from UI-DISPATCH before the value is recorded: the event's sender reports a
new value of PROP of the node HANDLE of MIRROR. OWNED: the view owns the prop. An agent's
:change replaces what a person typed; its :INSERT-TEXT leaves it there."
  (let* ((mnode (%mirror-node mirror handle))
         (view (or *%view* :display))
         (kind (first *%sender*)))
    (labels ((prop-p (typing)
               (and (eql handle (%typing-handle typing)) (eq prop (%typing-prop typing))))
             (mine-p (typing)
               (and (prop-p typing) (equal view (%typing-view typing)))))
      (cond ((not (typep (mnode-node mnode) '(or canvas:input-component combobox))))
            ((eq kind :person)
             (let ((known (find-if #'mine-p (%run-typings run)))
                   (secret (and (%secrecy mirror mnode) t)))
               (if (and known (not (%typing-sent known)))
                   (setf (%typing-fresh known) t)
                   (setf (%run-typings run)
                         (cons (%make-typing view handle prop
                                             (cond (secret nil)
                                                   (owned (%owned-value run view mirror mnode prop))
                                                   (t (%current-prop mirror mnode prop)))
                                             secret)
                               (remove known (%run-typings run)))))))
            ((null (%run-typings run)))
            ((and *%ticket* (null *%view*) (eq :insert-text (%ticket-action *%ticket*)))
             (dolist (typing (%run-typings run))
               (when (prop-p typing)
                 (setf (%typing-fresh typing) t))))
            (t (%drop-typings run (if owned #'mine-p #'prop-p)))))))

(defun %typing-node (run typing)
  "(values mnode mirror) of the field of TYPING; NIL when it is gone."
  (let ((mirror (%handle-mirror run (%typing-handle typing))))
    (values (and mirror (%mirror-node mirror (%typing-handle typing))) mirror)))

(defun %note-submit (run handle)
  "UI thread, from UI-DISPATCH: a :submit of the node HANDLE was sent to the program. What it
carries of the sender's, and what the program holds, was sent."
  (dolist (typing (%run-typings run))
    (multiple-value-bind (mnode mirror) (%typing-node run typing)
      (when (and mnode
                 (member handle (%ancestors-or-self mirror mnode) :key #'mnode-handle)
                 (or (equal (%typing-view typing) (or *%view* :display))
                     (not (%owned-field-p mnode (%typing-prop typing)))))
        (setf (%typing-sent typing) t)))))

(defun %typings-after-commit (run ops)
  "UI thread, the batch is over: OPS, of every mirror, are its commit's. A :set of the prop
is the program's own value, except of a value reported in this batch, which the program
spelled otherwise."
  (flet ((replaced-p (typing op)
           (and (eq :set (first op))
                (eql (second op) (%typing-handle typing))
                (eq (third op) (%typing-prop typing))
                (or (not (%typing-fresh typing))
                    (member (fourth op) '(nil "") :test #'equal)))))
    (%drop-typings run (lambda (typing)
                         (or (null (%typing-node run typing))
                             (some (lambda (op) (replaced-p typing op)) ops))))
    (dolist (typing (%run-typings run))
      (setf (%typing-fresh typing) nil))))

;;; ---- What counts ----

(defun %corrected-p (mirror mnode)
  "Does the form of MNODE, a field in it, or MNODE itself show an :ERROR?"
  (some (lambda (m) (%current-prop mirror m :error))
        (%subtree-mnodes (or (%form-of mirror mnode) mnode))))

(defun %typing-counts-p (run typing)
  "UI thread: is what a person typed there, and not sent? A text field counts anywhere, any
other field in a form. A secret one counts whatever it holds now: the answer must not tell."
  (multiple-value-bind (mnode mirror) (%typing-node run typing)
    (flet ((value (prop)
             (if (%owned-field-p mnode prop)
                 (%owned-value run (%typing-view typing) mirror mnode prop)
                 (%current-prop mirror mnode prop))))
      (cond ((null mnode) nil)
            ((not (or (typep (mnode-node mnode)
                             '(or canvas:text-input canvas:textarea canvas:date-input
                               canvas:number-input canvas:combobox combobox))
                      (%form-of mirror mnode)))
             nil)
            ((%typing-sent typing) (%corrected-p mirror mnode))
            ((or (%typing-secret typing) (%secrecy mirror mnode)) t)
            (t (not (%same-field-value-p (%typing-before typing)
                                         (value (%typing-prop typing)))))))))

(defun %seconds-away (run typing)
  "For how long the view of TYPING has been away, in whole seconds; 0 when it is there."
  (let ((view (%find-view run (%typing-view typing))))
    (if (and view (%view-away-since view))
        (max 0 (ceiling (- (backend-clock (ui-run-backend run)) (%view-away-since view))))
        0)))

(defun %filling-facts (run id mirror mnode name)
  "UI thread: the facts (file header) of the event ID, NAME on MNODE of MIRROR, an agent's. A
node of another mirror of the run stands for the one at its key path in MIRROR. A :click
closes the form of a submit button, and each node above a field in question whose :ON-CLOSE is
the handler of the :click."
  (when (and mnode (%run-typings run) (member name +closing-events+))
    (let ((facts '())
          (handler (and (eq name :click) (node-handler (mnode-node mnode) name))))
      (flet ((closes (m) (pushnew (list :closes id (mnode-handle m)) facts :test #'equal)))
        (dolist (typing (%run-typings run))
          (when (%typing-counts-p run typing)
            (multiple-value-bind (field own) (%typing-node run typing)
              (dolist (above (%ancestors-or-self own field))
                (let ((m (if (eq own mirror)
                             above
                             (values (%locate mirror (%mirror-path own (mnode-handle above)))))))
                  (when m
                    (pushnew (list :typed id (mnode-handle m) (%seconds-away run typing))
                             facts :test #'equal)
                    (when (and handler (equal handler (node-handler (mnode-node m) :close)))
                      (closes m))))))))
        (when facts
          (case name
            ((:close :submit) (closes mnode))
            (:click (let ((form (and (typep (mnode-node mnode) 'canvas:submit-button)
                                     (%form-of mirror mnode))))
                      (when form (closes form)))))))
      (nreverse facts))))

(defun %filling-refusal (run mnode action agent)
  "UI thread: do the rules refuse the ACTION of AGENT on MNODE, of the run's mirror, because a
person is filling in what it closes or sends? -> (:filling-in text), or NIL. UI-ACT asks this
also of an action that names no read, which no other rule judges."
  (let ((filling (%filling-facts run :act (%run-mirror run) mnode action)))
    (when filling
      (%note-principal run (list :agent agent))
      (let* ((facts (append (%event-facts run :agent :act (mnode-handle mnode) action
                                          (%run-commit run) nil :author agent)
                            filling))
             (rank (%answer '?rank (%answers (%run-base run) '(:refused :act ?rank :filling-in)
                                             facts))))
        (when rank
          (list :filling-in
                (ui-refusal-text :filling-in
                                 (%explain-refusal run :act :filling-in rank facts)
                                 run)))))))

(defmethod ui-refusal-text ((reason (eql :filling-in)) because run)
  (let ((typed (%because because :typed)))
    (if typed
        (format nil "filling-in: a person is filling in ~A" (%node-text run (third typed)))
        (call-next-method))))
