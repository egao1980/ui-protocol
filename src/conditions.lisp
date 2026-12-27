(in-package #:ui-protocol)

;;; Conditions and restarts (brief: "Conditions and restarts").
;;;
;;; GIVEN by the contract: the classes, slots, readers and reports below.
;;; The restart names are exported symbols of this package; CONTINUE and
;;; USE-VALUE are CLHS's.
;;;
;;; | Condition            | Slots (readers)                                   | Restarts (established where)          |
;;; |----------------------|---------------------------------------------------|---------------------------------------|
;;; | ui-error             | message (ui-error-message): a description string  | --                                    |
;;; | ui-tree-error        | node, reason (ui-error-node, ui-error-reason)     | -- (constructors, RECONCILE)          |
;;; | ui-duplicate-key     | key-path (of the parent), key                      | USE-POSITIONS (in RECONCILE)          |
;;; | ui-unsupported-node  | backend, node                                     | USE-PLACEHOLDER, SKIP-NODE (the run,   |
;;; |                      |                                                   |   before the ops reach the backend)   |
;;; | ui-update-error      | program, ui-message (the program's message),      | RETRY-MESSAGE, SKIP-MESSAGE           |
;;; |                      |   cause (ui-error-program, -ui-message, -cause)   |                                       |
;;; | ui-view-error        | program, model, cause                             | RETRY-VIEW, USE-PREVIOUS-VIEW         |
;;; | ui-backend-error     | backend, operation, cause                         | CONTINUE (skip the op), ABORT-RUN     |
;;; | ui-wrong-thread      | operation, thread, expected                       | --                                    |
;;; | ui-not-main-thread   | (ui-wrong-thread's)                               | RUN-ON-MAIN-THREAD                    |
;;; | ui-no-backend        | --                                                | USE-VALUE (a backend)                 |
;;;
;;; A UI-UPDATE-ERROR or UI-VIEW-ERROR wraps the program's condition (CAUSE);
;;; it is signalled with ERROR on the UI thread with the restarts around it:
;;; RETRY-MESSAGE calls UI-UPDATE again with the same model and message (after
;;; the method was redefined), SKIP-MESSAGE keeps the model and goes on with
;;; the next message; RETRY-VIEW calls UI-VIEW again, USE-PREVIOUS-VIEW keeps
;;; the previous tree (no ops for this batch). ABORT-RUN ends the run:
;;; RUN-UI returns NIL, BACKEND-STOP still runs.

;;; 0.20.0 (ui-protocol#103): UI-BACKEND-WARNING, a WARNING and no UI-ERROR, with the
;;; slots message, backend, operation and cause under UI-ERROR's readers. The backend
;;; went on. UI-BACKEND-WARN (src/engine.lisp) signals it; restarts: MUFFLE-WARNING and
;;; ABORT-RUN.

(define-condition ui-error (error)
  ((message :initarg :message :initform nil :reader ui-error-message))
  (:report (lambda (c s)
             (format s "ui-protocol: ~A" (or (ui-error-message c) (type-of c))))))

(define-condition ui-tree-error (ui-error)
  ((node :initarg :node :initform nil :reader ui-error-node)
   (reason :initarg :reason :initform nil :reader ui-error-reason))
  (:report (lambda (c s)
             (format s "ui-protocol: invalid tree: ~A~@[ (~S)~]"
                     (or (ui-error-message c) (ui-error-reason c)) (ui-error-node c)))))

(define-condition ui-duplicate-key (ui-tree-error)
  ((key-path :initarg :key-path :initform nil :reader ui-error-key-path)
   (key :initarg :key :initform nil :reader ui-error-key))
  (:report (lambda (c s)
             (if (eq (ui-error-reason c) :duplicate-run-key)
                 (format s "ui-protocol: the run key ~S is used twice in one tree: again among the children of ~S"
                         (ui-error-key c) (ui-error-key-path c))
                 (format s "ui-protocol: duplicate key ~S among the children of ~S"
                         (ui-error-key c) (ui-error-key-path c))))))

(define-condition ui-unsupported-node (ui-error)
  ((backend :initarg :backend :initform nil :reader ui-error-backend)
   (node :initarg :node :initform nil :reader ui-error-node)
   ;; 0.27.0 (#117): what of a node it otherwise shows the backend does not draw, NIL: all
   (features :initarg :features :initform nil :reader ui-error-features))
  (:report (lambda (c s)
             (format s "ui-protocol: the backend ~S does not ~:[support ~S~;draw ~:*~{~S~^, ~} of ~S~]"
                     (ui-error-backend c) (ui-error-features c) (ui-error-node c)))))

(define-condition ui-update-error (ui-error)
  ((program :initarg :program :initform nil :reader ui-error-program)
   (ui-message :initarg :ui-message :initform nil :reader ui-error-ui-message)
   (cause :initarg :cause :initform nil :reader ui-error-cause)
   ;; true: UI-MESSAGE has :REDACTED for what a :SECRET node reported, and the
   ;; report names CAUSE by its type (its text may hold the value)
   (secret :initarg :secret :initform nil :reader %update-error-secret-p))
  (:report (lambda (c s)
             (format s "ui-protocol: UI-UPDATE of ~S on the message ~S failed: ~:[~A~;~S (its text is left out: the message holds a secret)~]"
                     (ui-error-program c) (ui-error-ui-message c)
                     (%update-error-secret-p c)
                     (if (%update-error-secret-p c)
                         (type-of (ui-error-cause c))
                         (ui-error-cause c))))))

(define-condition ui-view-error (ui-error)
  ((program :initarg :program :initform nil :reader ui-error-program)
   (model :initarg :model :initform nil :reader ui-error-model)
   (cause :initarg :cause :initform nil :reader ui-error-cause)
   ;; true: the run shows a secret node, and the report names CAUSE by its type
   (secret :initarg :secret :initform nil :reader %view-error-secret-p))
  (:report (lambda (c s)
             (format s "ui-protocol: UI-VIEW of ~S failed: ~:[~A~;~S (its text is left out: the run shows a secret)~]"
                     (ui-error-program c)
                     (%view-error-secret-p c)
                     (if (%view-error-secret-p c)
                         (type-of (ui-error-cause c))
                         (ui-error-cause c))))))

(define-condition ui-backend-error (ui-error)
  ((backend :initarg :backend :initform nil :reader ui-error-backend)
   (operation :initarg :operation :initform nil :reader ui-error-operation)
   (cause :initarg :cause :initform nil :reader ui-error-cause))
  (:report (lambda (c s)
             (format s "ui-protocol: backend ~S failed in ~S: ~A"
                     (ui-error-backend c) (ui-error-operation c) (ui-error-cause c)))))

;;; 0.20.0 (ui-protocol#103): a part of a backend that not everybody needs is lost
;;; (the accessibility tree, say) and the run goes on. A WARNING and no UI-ERROR, so
;;; that a program that ends on errors does not end on this one. UI-BACKEND-WARN
;;; (src/engine.lisp) hands it to the program; the readers are UI-BACKEND-ERROR's.
;;; Its text is made to be logged: the class of the backend, the operation, the type
;;; of the cause and MESSAGE. The cause's own text may hold what a person typed, so
;;; it is read from UI-ERROR-CAUSE and is not in the report.
(define-condition ui-backend-warning (warning)
  ((message :initarg :message :initform nil :reader ui-error-message)
   (backend :initarg :backend :initform nil :reader ui-error-backend)
   (operation :initarg :operation :initform nil :reader ui-error-operation)
   (cause :initarg :cause :initform nil :reader ui-error-cause))
  (:documentation "A backend lost something in OPERATION and goes on. MESSAGE: NIL, or what
was lost in the backend's fixed words. CAUSE: the condition, or NIL.")
  (:report (lambda (c s)
             (format s "ui-protocol: backend ~S goes on after trouble in ~S~@[: ~A~]~@[ (~S)~]"
                     (type-of (ui-error-backend c)) (ui-error-operation c)
                     (ui-error-message c)
                     (and (ui-error-cause c) (type-of (ui-error-cause c)))))))

(define-condition ui-wrong-thread (ui-error)
  ((operation :initarg :operation :initform nil :reader ui-error-operation)
   (thread :initarg :thread :initform nil :reader ui-error-thread)
   (expected :initarg :expected :initform nil :reader ui-error-expected))
  (:report (lambda (c s)
             (format s "ui-protocol: ~S called on ~S, not on the UI thread ~S"
                     (ui-error-operation c) (ui-error-thread c) (ui-error-expected c)))))

(define-condition ui-not-main-thread (ui-wrong-thread)
  ()
  (:report (lambda (c s)
             (format s "ui-protocol: ~S needs the main thread ~S, not ~S"
                     (ui-error-operation c) (ui-error-expected c) (ui-error-thread c)))))

(define-condition ui-dead-thread (ui-error)
  ((run :initarg :run :initform nil :reader ui-error-run)
   (operation :initarg :operation :initform nil :reader ui-error-operation)
   (thread :initarg :thread :initform nil :reader ui-error-thread))
  (:documentation "0.21.0 (ui-protocol#17): a call that waits for the UI thread of RUN, and
THREAD, that thread, has ended, before the call or while it waited. The call did not
run. Restart: ADOPT-RUN, where the backend can go on with another UI thread
(BACKEND-ADOPTABLE-P).")
  (:report (lambda (c s)
             (format s "ui-protocol: ~S on ~S: the UI thread of the run has ended, so ~
                        nobody answers. ~:[UI-STOP ends the run.~;The restart ADOPT-RUN (or ~
                        UI-ADOPT-RUN) goes on with the run on the calling thread; UI-STOP ~
                        ends it.~]"
                     (ui-error-operation c) (ui-error-run c)
                     (and (ui-error-run c)
                          (backend-adoptable-p (ui-run-backend (ui-error-run c))))))))

(define-condition ui-no-backend (ui-error)
  ()
  (:report (lambda (c s)
             (declare (ignore c))
             (format s "ui-protocol: no backend (pass :backend or bind *UI-BACKEND*)"))))

;;; ---- Agent access (slice UA; src/agent.lisp) ----
;;;
;;; | Condition                | Readers                                        | Restarts                            |
;;; |--------------------------|------------------------------------------------|-------------------------------------|
;;; | ui-not-actionable        | ui-error-run, -key-path, -action, -reason      | SKIP-ACTION, USE-VALUE (another key |
;;; |   (a ui-error)           |   (:missing :hidden :disabled :no-handler      |   path); UI-ACT only                |
;;; |                          |   :denied :unsupported :filling-in), -text,    |                                     |
;;; |                          |   -payload, -decision                          |                                     |
;;; | ui-action-needs-approval | ui-error-run, -key-path, -action, -payload,    | APPROVE, DENY                       |
;;; |   (a condition)          |   -decision, -reason, -text                    |                                     |
;;; | ui-wait-timeout          | ui-error-spec, ui-error-seconds                | --                                  |
;;; |   (a ui-error)           |                                                |                                     |
;;;
;;; PAYLOAD is a list (NIL, or the one value; (:redacted) for a node whose
;;; :A11Y has :SECRET). DECISION is the policy-protocol decision of the access
;;; check (NIL when the check was not reached). UI-ACTION-NEEDS-APPROVAL is
;;; signalled with SIGNAL in the calling thread: no handler taking APPROVE
;;; means the action is refused. Its REASON and TEXT (0.28.0) are NIL when only the
;;; access policy asks; :filling-in when a person is typing in what the action closes or
;;; sends (src/filling.lisp), which TEXT says without telling what was typed.
;;;
;;; Slice UN (0.8.0) adds no condition. UI-NOT-ACTIONABLE has two more
;;; reasons: :selection (the selection rules refused a :select) and
;;; :not-draggable (the source of a :drop is not mounted or has no :DRAG), and with
;;; 0.21.0 :missing-row (a table with :ROW-KEY has no row with the key named).
;;; UI-TREE-ERROR has the reasons :tooltip :context-menu :drag :dismiss :kind
;;; :selection-mode :selected :initial :row :row-key (src/nodes.lisp,
;;; src/vocabulary.lisp). Inside the run a refusal stays data: a view's event
;;; is refused with the reason :selection or :drop.

;;; 0.17.0: UI-NOT-ACTIONABLE has the reason :outside-text: a :select-text names a
;;; place that the text of the field does not have.

(define-condition ui-not-actionable (ui-error)
  ((run :initarg :run :initform nil :reader ui-error-run)
   (key-path :initarg :key-path :initform nil :reader ui-error-key-path)
   (action :initarg :action :initform nil :reader ui-error-action)
   (reason :initarg :reason :initform nil :reader ui-error-reason)
   (payload :initarg :payload :initform nil :reader ui-error-payload)
   (decision :initarg :decision :initform nil :reader ui-error-decision)
   (collection :initarg :collection :initform nil :reader ui-error-collection)
   (text :initarg :text :initform nil :reader ui-error-text))
  (:report (lambda (c s)
             (format s "ui-protocol: ~S~@[ at ~S~] is not actionable: ~A~@[ (ask the collection at ~S for a range)~]"
                     (ui-error-action c) (ui-error-key-path c)
                     (or (ui-error-text c) (format nil "~(~A~)" (ui-error-reason c)))
                     (ui-error-collection c)))))

(define-condition ui-action-needs-approval (condition)
  ((run :initarg :run :initform nil :reader ui-error-run)
   (key-path :initarg :key-path :initform nil :reader ui-error-key-path)
   (action :initarg :action :initform nil :reader ui-error-action)
   (payload :initarg :payload :initform nil :reader ui-error-payload)
   (decision :initarg :decision :initform nil :reader ui-error-decision)
   (reason :initarg :reason :initform nil :reader ui-error-reason)
   (text :initarg :text :initform nil :reader ui-error-text))
  (:report (lambda (c s)
             (format s "ui-protocol: ~S~@[ at ~S~] needs approval~@[: ~A~]"
                     (ui-error-action c) (ui-error-key-path c) (ui-error-text c)))))

(define-condition ui-wait-timeout (ui-error)
  ((spec :initarg :spec :initform nil :reader ui-error-spec)
   (seconds :initarg :seconds :initform nil :reader ui-error-seconds))
  (:report (lambda (c s)
             (format s "ui-protocol: nothing matched ~S within ~A second~:P"
                     (ui-error-spec c) (ui-error-seconds c)))))

;;; ---- Views (slice UD; src/views.lisp) ----
;;;
;;; | Condition        | Readers                      | Restarts                   |
;;; |------------------|------------------------------|----------------------------|
;;; | ui-unknown-view  | ui-error-run, ui-error-view  | USE-VALUE (another view id)|
;;; |   (a ui-error)   |                              |                            |
;;;
;;; Signalled by UI-VIEW-AWAY, UI-VIEW-BACK and UI-DETACH-VIEW for a view the
;;; run does not have (never attached, or given up on), and by UI-ATTACH-VIEW
;;; for an id the run gave up on. Inside the run a refusal is data: UI-DELIVER
;;; answers with a result and UI-VIEW-LINK with :DETACHED, neither signals.
;;;
;;; ---- Stale changes (slice UR; src/agent.lisp) ----
;;;
;;; | Condition              | Readers                       | Restarts            |
;;; |------------------------|-------------------------------|---------------------|
;;; | ui-stale-change        | ui-not-actionable's, and      | USE-CURRENT, REBASE,|
;;; |   (a ui-not-actionable,| ui-stale-change-text,         | FORCE, SKIP-ACTION, |
;;; |   reason :stale)       | -current, -commit             | USE-VALUE           |
;;;
;;; Signalled by UI-ACT called with :COMMIT or :SAW when the event rules refuse
;;; the action :stale. UI-REFUSE outside UI-UPDATE, and a run made on a logic
;;; backend without the features its rules need, are UI-ERRORs.

(define-condition ui-unknown-view (ui-error)
  ((run :initarg :run :initform nil :reader ui-error-run)
   (view :initarg :view :initform nil :reader ui-error-view)
   (gave-up :initarg :gave-up :initform nil :reader %ui-error-gave-up))
  (:report (lambda (c s)
             (let ((name (and (ui-error-run c) (ui-run-name (ui-error-run c)))))
               (if (%ui-error-gave-up c)
                   (format s "ui-protocol: the run~@[ ~S~] gave up the view ~S: a view id is not used again in a run"
                           name (ui-error-view c))
                   (format s "ui-protocol: the run~@[ ~S~] has no view ~S"
                           name (ui-error-view c)))))))

(define-condition ui-stale-change (ui-not-actionable)
  ((text :initarg :text :initform nil :reader ui-stale-change-text)
   (current :initarg :current :initform nil :reader ui-stale-change-current)
   (commit :initarg :commit :initform nil :reader ui-stale-change-commit))
  (:report (lambda (c s)
             (format s "ui-protocol: ~S~@[ at ~S~] is not actionable: ~A"
                     (ui-error-action c) (ui-error-key-path c)
                     (or (ui-stale-change-text c) "stale")))))

;;; ---- Slice UL (0.6.0) ----
;;; UI-TREE-ERROR gains the reasons :run-key (RUN-KEY), :row-key (a row of a
;;; COLLECTION without an explicit key; RECONCILE), :total :offset :indices
;;; :window (COLLECTION), :alternative :when (CHOOSE, ALTERNATIVE) and :choose
;;; (RECONCILE on a tree with a CHOOSE: a choice needs a run's facts).
;;; UI-DUPLICATE-KEY gains the REASON :duplicate-run-key: two nodes of one tree
;;; with one run key under different parents; KEY-PATH is the parent of the
;;; second one, KEY the key form; restart USE-PLAIN-KEYS (in RECONCILE): run
;;; keys are plain keys for this reconcile, nothing moves between parents. Two
;;; siblings with one run key stay the 0.5.0 condition (:duplicate-key,
;;; USE-POSITIONS).
;;; UI-NOT-ACTIONABLE gains the REASON :outside-window: the path is not
;;; mounted and the deepest mounted node on it is a collection that does not
;;; hold all its items. UI-ERROR-COLLECTION is that collection's key path (NIL
;;; for every other reason). Restarts as for :missing; not logged.
;;; UI-UNKNOWN-VIEW says "gave up the view" for an id the run gave up on
;;; (ui-protocol#32); an id the run never saw keeps "has no view".

;;; ---- Slice UV (0.7.0; src/views.lisp, src/transport.lisp) ----
;;; UI-VIEW-DENIED: the run's :VIEW-ACCESS policy did not permit an attach
;;; (UI-ATTACH-VIEW). Readers UI-ERROR-RUN, UI-ERROR-VIEW (the id asked for, or
;;; NIL), UI-ERROR-DECISION (policy-protocol's). Restart USE-VALUE (another
;;; root, asked again). Nothing is attached. A denied event of a view is not
;;; a condition: it is a result, refused :denied.
;;; UI-TRANSPORT-ERROR: a method of TRANSPORT-FRAME or TRANSPORT-LINK signalled
;;; an error. Readers UI-ERROR-RUN, UI-ERROR-TRANSPORT, UI-ERROR-VIEW,
;;; UI-ERROR-OPERATION (TRANSPORT-FRAME or TRANSPORT-LINK), UI-ERROR-CAUSE.
;;; Restarts CONTINUE (skip that call) and DETACH-VIEW (give the view up). The
;;; commit stands either way.

(define-condition ui-view-denied (ui-error)
  ((run :initarg :run :initform nil :reader ui-error-run)
   (view :initarg :view :initform nil :reader ui-error-view)
   (decision :initarg :decision :initform nil :reader ui-error-decision))
  (:report (lambda (c s)
             (format s "ui-protocol: the run~@[ ~S~] does not let the view~@[ ~S~] attach: its view access does not permit the read"
                     (and (ui-error-run c) (ui-run-name (ui-error-run c)))
                     (ui-error-view c))))
  (:documentation "The :VIEW-ACCESS policy of a run did not permit an attach.
UI-ERROR-RUN, UI-ERROR-VIEW (the id asked for, or NIL) and UI-ERROR-DECISION
(the policy-protocol decision). Restart USE-VALUE: another root."))

(define-condition ui-transport-error (ui-error)
  ((run :initarg :run :initform nil :reader ui-error-run)
   (transport :initarg :transport :initform nil :reader ui-error-transport)
   (view :initarg :view :initform nil :reader ui-error-view)
   (operation :initarg :operation :initform nil :reader ui-error-operation)
   (cause :initarg :cause :initform nil :reader ui-error-cause))
  (:report (lambda (c s)
             (format s "ui-protocol: the transport ~S of the view ~S failed in ~S: ~A"
                     (ui-error-transport c) (ui-error-view c) (ui-error-operation c)
                     (ui-error-cause c))))
  (:documentation "A method of TRANSPORT-FRAME or TRANSPORT-LINK signalled an
error (UI-ERROR-CAUSE) for the view UI-ERROR-VIEW of UI-ERROR-RUN, on the
transport UI-ERROR-TRANSPORT; UI-ERROR-OPERATION names the generic function.
Restarts CONTINUE (skip that call) and DETACH-VIEW (give the view up)."))

(setf (documentation 'ui-error-transport 'function)
      "The transport whose method failed, of a UI-TRANSPORT-ERROR.")
