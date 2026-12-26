(in-package #:ui-protocol)

;;; Mirrors, subtrees and frames of several views (slice UV, 0.7.0; brief:
;;; "UV contract").
;;;
;;; What a view is shown is three things, all on the %VIEW (src/views.lisp):
;;; - its mirror: the run's own, or the mirror of its class (MCLASS) when the
;;;   program lists the class (UI-VIEW-CLASSES) and it is not the run's;
;;; - its root: the node mounted at ROOT in that mirror as its one root, under
;;;   the run's handles, inserted under handle 0 at index 0; no node there, an
;;;   empty tree;
;;; - the reported values it is owed (src/audience.lisp), not its own.
;;; The rules of this file:
;;; - A class mirror is made when the first view of its class attaches (one
;;;   UI-VIEW-AS, reconciled from nothing) and dropped with the last. Neither
;;;   is a commit; its facts enter and leave the base with it (%BASE-MOUNT,
;;;   %BASE-UNMOUNT).
;;; - Every mirror takes its handles from the run's one sequence
;;;   (%RECONCILE-NEXT), so a handle names one node of the run.
;;; - A commit is kept with what each audience is owed (%COMMIT-EXTRA): the
;;;   ops of each class mirror, the projection of the commit onto each root in
;;;   use (%PROJECT), the reported values with their audience. A frame is read
;;;   back from that (%VIEW-FRAME-OPS), at the commit and in a resync alike.
;;;   The cost of a commit is its ops once per mirror and once per distinct
;;;   root, whatever the number of views.
;;; - A view is owed one frame per commit, also with no op. Nothing kept
;;;   before a view attached was made for it: a resync from before answers
;;;   :TREE.
;;; - The run pushes to transports after BACKEND-COMMIT, in attach order, and
;;;   never waits. A view the restart DETACH-VIEW named is given up when the
;;;   push (or the transition) is over (%REAP-DOOMED).
;;; - At the end of a run each connected view is owed (:end OPS N), the ops
;;;   that empty what it shows; then every view is given up, quietly: no
;;;   message, no cancel, no decision (%END-VIEWS).

;;; ---- Mirrors ----

(defun ui-run-mirrors (run)
  "UI thread: the view classes that have a mirror in RUN now: the run's own
class first, then the others in the order their mirrors were made (slice UV)."
  (%check-ui-thread run 'ui-run-mirrors)
  (cons (ui-run-view-class run) (mapcar #'car (%run-class-mirrors run))))

(defun %view-mirror (run view)
  "UI thread: the mirror VIEW is shown: that of its class, else RUN's own."
  (%mirror-of run (%view-mclass view)))

(defun %view-root-mnode (run view)
  "UI thread: the mnode mounted at VIEW's root in its mirror, or NIL (also for
a view of the whole tree)."
  (and (%view-root view)
       (%mirror-lookup (%view-mirror run view) (%view-root view))))

(defun %under-p (mirror handle root)
  "Is the node HANDLE of MIRROR the node ROOT (a handle) or below it? The cost
is the depth."
  (loop for mnode = (%mirror-node mirror handle) then (%mirror-node mirror (mnode-parent mnode))
        while mnode
        when (eql (mnode-handle mnode) root)
          return t))

(defun %view-holds-p (run view handle)
  "UI thread: is the node HANDLE in the tree VIEW is shown: a node of its
mirror, under its root?"
  (let ((mirror (%view-mirror run view)))
    (and (%mirror-node mirror handle)
         (or (null (%view-root view))
             (let ((root (%view-root-mnode run view)))
               (and root (%under-p mirror handle (mnode-handle root))))))))

(defun %attach-mirror (run class)
  "UI thread, from UI-ATTACH-VIEW: the class of the mirror a view of CLASS is
shown when that is not RUN's own (the program lists the class, and it is not
the run's), else NIL. The first view of such a class makes the mirror: one
UI-VIEW-AS, reconciled from nothing with handles of the run's sequence. That
is no commit."
  (when (and (not (eq class (ui-run-view-class run)))
             (member class (ui-view-classes (ui-run-program run))))
    (unless (assoc class (%run-class-mirrors run))
      (let ((tree (%call-view run class)))
        (multiple-value-bind (resolve choices) (%choice-resolver run)
          (multiple-value-bind (ops mirror) (%reconcile-next run nil tree nil resolve)
            (let ((entry (%make-class-mirror mirror tree (%base-mount run class ops mirror))))
              (setf (%class-mirror-choices entry) (funcall choices)
                    (%run-class-mirrors run)
                    (append (%run-class-mirrors run) (list (cons class entry)))))))))
    class))

(defun %drop-unused-mirror (run class)
  "UI thread, after a view was given up: the mirror of CLASS (NIL: the run's
own, which stays) goes when no view RUN has is shown it. That is no commit."
  (let ((entry (and class (cdr (assoc class (%run-class-mirrors run))))))
    (when (and entry
               (notany (lambda (view) (eq class (%view-mclass view))) (%run-views run)))
      (%base-unmount run class (%class-mirror-mirror entry) (%class-mirror-made-facts entry))
      (setf (%run-class-mirrors run)
            (remove class (%run-class-mirrors run) :key #'car)))))

(defun %reconcile-classes (run class-trees decided)
  "UI thread, from %COMMIT-TREE: reconcile each class mirror of RUN with its
tree of CLASS-TREES ((class . tree); a tree that is %PREVIOUS keeps the
mounted one), or, CLASS-TREES being :KEPT, with its kept tree again (a
revalidation, DECIDED its decisions) -> (class ops old new) per mirror, in
the order made. The backend's filter is not theirs."
  (loop for (class . entry) in (%run-class-mirrors run)
        for old = (%class-mirror-mirror entry)
        for tree = (if (eq class-trees :kept)
                       (%class-mirror-tree entry)
                       (let ((given (assoc class class-trees)))
                         (if given (cdr given) '%previous)))
        collect (if (eq tree '%previous)
                    (list class nil old old)
                    (multiple-value-bind (resolve choices) (%choice-resolver run decided)
                      (multiple-value-bind (ops mirror)
                          (%reconcile-next run old tree nil resolve)
                        (setf (%class-mirror-mirror entry) mirror
                              (%class-mirror-tree entry) tree
                              (%class-mirror-choices entry) (funcall choices))
                        (list class ops old mirror))))))

;;; ---- The projection of a commit onto a subtree ----

(defun %project (ops old new root)
  "The ops a view of the subtree at ROOT (a key path) is owed for OPS, which
took its mirror from OLD to NEW (fresh conses, shared leaves).
- No node at ROOT before or after: none.
- A node came, went, or is another one: (:remove 0 H) (:destroy H) for the
  one that was there, then the mount ops of the one that is.
- The same node: the ops about nodes at or below it, in their order.
  - A node the view has and that stays inside keeps its ops, wherever it
    moves: it is never created again.
  - A node that moved in from outside (an arrival) comes as the mount ops of
    what is below it now, before its insert, without the nodes the view has:
    those follow with their own inserts, in sibling order. No other op names
    a node that such a mount brought.
  - A node that moved out is destroyed for the view after the last op, in the
    order of the removes: the reconciler takes a node out of its place before
    it takes out what is below it, and a view's :destroy is of the whole
    subtree, so an earlier one would take a node that stays.
The cost is the ops, each with a walk up its parents (memoised per handle)."
  (let* ((before (%mirror-lookup old root))
         (after (%mirror-lookup new root))
         (r (and after (mnode-handle after))))
    (cond ((and (null before) (null after)) '())
          ((or (null before) (null after)
               (not (eql (mnode-handle before) r)))
           (append (and before
                        (list (list :remove 0 (mnode-handle before))
                              (list :destroy (mnode-handle before))))
                   (and after (%mount-ops new after))))
          (t
           (let ((was (make-hash-table))
                 (is (make-hash-table))
                 (arrivals (make-hash-table))
                 (result '())
                 (left '()))
             (labels ((inside (mirror table h)
                        ;; :IN, :OUT (in the mirror, not under the root) or
                        ;; NIL (not in the mirror)
                        (multiple-value-bind (known found) (gethash h table)
                          (if found
                              known
                              (setf (gethash h table)
                                    (let ((mnode (%mirror-node mirror h)))
                                      (cond ((null mnode) nil)
                                            ((eql h r) :in)
                                            ((eql 0 (mnode-parent mnode)) :out)
                                            (t (inside mirror table (mnode-parent mnode)))))))))
                      (was-in (h) (eq :in (inside old was h)))
                      (is-in (h) (eq :in (inside new is h)))
                      (mounted-p (h)
                        ;; did the mount of an arrival bring H: is H an
                        ;; arrival, or below one in NEW with no node between
                        ;; that the view had?
                        (loop for mnode = (%mirror-node new h)
                                then (%mirror-node new (mnode-parent mnode))
                              until (or (null mnode) (was-in (mnode-handle mnode)))
                              when (gethash (mnode-handle mnode) arrivals)
                                return t))
                      (out (op) (push op result)))
               ;; the arrivals first: what they bring is mounted at once
               (loop for (kind p h) in ops
                     when (and (eq kind :insert) (not (eql h r)) (is-in p)
                               (%mirror-node old h) (not (was-in h)))
                       do (setf (gethash h arrivals) t))
               (dolist (op ops)
                 (destructuring-bind (kind h &rest args) op
                   (ecase kind
                     ((:create :set)
                      (when (and (is-in h) (not (mounted-p h)))
                        (out (copy-list op))))
                     (:insert
                      (let ((child (first args)))
                        (cond ((eql child r))
                              ((not (is-in h)))
                              ((was-in child) (out (copy-list op)))
                              ((mounted-p h))
                              (t
                               (when (gethash child arrivals)
                                 ;; the mount of the arrival, without its
                                 ;; insert under 0, then this insert
                                 (dolist (mount (butlast (%mount-ops new (%mirror-node new child)
                                                                     #'was-in)))
                                   (out mount)))
                               (out (copy-list op))))))
                     (:remove
                      (let ((child (first args)))
                        (when (and (was-in h) (was-in child) (not (eql child r)))
                          (out (copy-list op))
                          ;; moved out of the subtree: gone, for this view
                          (when (and (%mirror-node new child) (not (is-in child)))
                            (push (list :destroy child) left)))))
                     (:destroy
                      (when (and (was-in h) (not (eql h r)))
                        (out (copy-list op)))))))
               (nreconc result (nreverse left))))))))

;;; ---- What a commit keeps for its audiences ----

(defun %roots-in-use (run)
  "UI thread: (class . root) of each subtree RUN's views are shown, once each
(CLASS NIL: the run's own mirror)."
  (let ((roots '()))
    (dolist (view (%run-views run) (nreverse roots))
      (when (%view-root view)
        (pushnew (cons (%view-mclass view) (%view-root view)) roots :test #'equal)))))

(defstruct (%hush (:constructor %make-hush (node secrecy was turned)))
  "What the ops about a node must not tell a view. SECRECY: %SECRECY after the
commit, or a stricter one since. WAS: it was secret before the commit. TURNED:
the props whose :SETs of the reconciler are left out: %TURN-OPS tells them, or
they say nothing new (%SAME-TOLD)."
  node secrecy was turned)

(defun %secrecy-asker (mirror)
  "A function of a handle that answers %SECRECY of its node in MIRROR (NIL: nothing
is mounted). It remembers what it asked, so the cost for many nodes is linear."
  (let ((seen (make-hash-table)))
    (labels ((marked-p (handle)
               ;; is the node, or one above it, marked?
               (multiple-value-bind (answer found) (gethash handle seen)
                 (if found
                     answer
                     (setf (gethash handle seen)
                           (let ((mnode (%mirror-node mirror handle)))
                             (and mnode
                                  (or (marked-p (mnode-parent mnode))
                                      (and (%secret-mnode-p mnode) t)))))))))
      (lambda (handle)
        (let ((mnode (%mirror-node mirror handle)))
          (cond ((null mnode) nil)
                ((marked-p (mnode-parent mnode)) :inside)
                ((marked-p handle) :own)))))))

(defun %turned (ops old new was is)
  "The handles of the nodes, mounted in OLD and in NEW, whose secrecy OPS changed,
by a mark or a move at or above them. WAS and IS are the askers of the mirrors."
  (let ((found '())
        (done (make-hash-table)))
    (labels ((visit (mnode)
               (let ((handle (mnode-handle mnode)))
                 (unless (gethash handle done)
                   (setf (gethash handle done) t)
                   (when (and (%mirror-node old handle)
                              (not (eq (funcall was handle) (funcall is handle))))
                     (push handle found))
                   (mapc #'visit (mnode-children mnode))))))
      (dolist (op ops (nreverse found))
        (let ((handle (case (first op)
                        (:set (and (eq (third op) :a11y) (second op)))
                        (:insert (and (%moved-p old op) (third op))))))
          (when handle
            (let ((mnode (%mirror-node new handle)))
              (when (and mnode (not (eq (funcall was handle) (funcall is handle))))
                (visit mnode)))))))))

(defun %withheld-p (hush prop value)
  "Is VALUE of PROP what was in a field while it was secret? That is not told
because the mark goes, only what comes after it."
  (and (%hush-was hush)
       (%field-p (%hush-node hush))
       (%secret-prop-p prop value)))

(defun %turn-ops (handles old new was is)
  "The :SETs that take a view of the nodes HANDLES from what it was told of them in
OLD to what it may be told in NEW: what became secret is cleared, and what is
public again is told, but for what is %WITHHELD-P."
  (loop for handle in handles
        for before = (%mirror-node old handle)
        for mnode = (%mirror-node new handle)
        for hush = (%make-hush (mnode-node mnode) (funcall is handle) (funcall was handle) nil)
        append (loop for (prop) in (mnode-props mnode)
                     for value = (%current-prop new mnode prop)
                     for told = (%view-told (%hush-secrecy hush) (mnode-node mnode) prop value)
                     unless (or (equal told
                                       (%view-told (%hush-was hush) (mnode-node before) prop
                                                   (%current-prop old before prop)))
                                (%withheld-p hush prop told))
                       collect (list :set handle prop told))))

(defun %same-told (secrecy before mnode)
  "The handlers and :BUTTONS of the secret node MNODE of which a view is told what it
was told of BEFORE, the node as it was: only a hidden message changed, and an op
per change would count what is typed into it."
  (loop for (prop . value) in (mnode-props mnode)
        when (and (or (eq prop :buttons) (eql 0 (search "ON-" (symbol-name prop))))
                  (equal (%view-told secrecy (mnode-node mnode) prop value)
                         (%view-told secrecy (mnode-node before) prop
                                     (cdr (assoc prop (mnode-props before))))))
          collect prop))

(defun %hushes (ops old new was is &optional turned)
  "((handle . %hush) ...) of the nodes OPS creates or sets that are secret in NEW, or
were in OLD (NIL: the ops are a mount). TURNED: the handles %TURN-OPS tells of."
  (let ((seen (make-hash-table))
        (turned-p (make-hash-table)))
    (dolist (handle turned)
      (setf (gethash handle turned-p) t))
    (loop for (kind handle) in ops
          for new-p = (and (member kind '(:create :set))
                           (not (gethash handle seen))
                           (setf (gethash handle seen) t))
          for before = (and new-p (funcall was handle))
          for after = (and new-p (funcall is handle))
          when (or before after)
            collect (let* ((then (and old (%mirror-node old handle)))
                           (now (%mirror-node new handle))
                           (mnode (or now then)))
                      (cons handle
                            (%make-hush (mnode-node mnode)
                                        (if now after before)
                                        before
                                        (cond ((gethash handle turned-p)
                                               (mapcar #'car (mnode-props mnode)))
                                              ((and then now (eq before after))
                                               (%same-told after then now)))))))))

(defun %for-view (ops hushes &optional turns)
  "OPS as a view may have them (0.12.0, #65; the whole rule since 0.14.0, #77):
nothing of a secret node but what %VIEW-TOLD tells, whoever typed it. HUSHES
(%HUSHES) names the nodes. A hidden prop is NIL in a :CREATE, and its :SET is left
out; in TURNS (%TURN-OPS), which clear what a view has, it is NIL. The backend's
own display is not a view."
  (loop with table = (let ((table (make-hash-table)))
                       (loop for (handle . hush) in hushes
                             do (setf (gethash handle table) hush))
                       table)
        for op in ops
        for (kind handle what value) = op
        for hush = (and (member kind '(:create :set)) (gethash handle table))
        append (flet ((told (prop value)
                        (multiple-value-bind (told shown)
                            (%view-told (%hush-secrecy hush) (%hush-node hush) prop value)
                          (if (and shown (not (%withheld-p hush prop told)))
                              (values told t)
                              (values nil nil)))))
                 (cond ((null hush) (list op))
                       ((eq kind :create)
                        (list (list :create handle what
                                    (loop for (prop . held) in value
                                          collect (cons prop (values (told prop held)))))))
                       ((and (not turns) (member what (%hush-turned hush))) '())
                       (t (multiple-value-bind (told shown) (told what value)
                            (and (or shown turns)
                                 (list (list :set handle what told)))))))))

(defun %commit-extra (run skip ops old new parts echoes)
  "UI thread, from %NOTE-COMMIT: what the commit being made has beside the
display's ops -> a %EXTRA. SKIP: how many reported values lead the display's
ops; OPS took the run's mirror from OLD to NEW; PARTS: (class ops old new)
per class mirror; ECHOES: the reported values owed."
  (let ((subtrees (loop for use in (%roots-in-use run)
                        for (class . root) = use
                        for part = (and class (assoc class parts))
                        collect (cons use
                                      (cond ((null class) (%project ops old new root))
                                            (part (%project (second part) (third part)
                                                            (fourth part) root))))))
        (reported (loop for (handle prop value) in echoes
                        collect (list :set handle prop value)))
        (secrets '())
        (turns '()))
    (loop for (class class-ops before after) in (cons (list nil ops old new) parts)
          for was = (%secrecy-asker before)
          for is = (%secrecy-asker after)
          for turned = (%turned class-ops before after was is)
          for shown = (loop for (use . more) in subtrees
                            when (eq (car use) class)
                              collect (cons use more))
          do (setf secrets
                   (append (%hushes (append class-ops
                                            ;; the creates of nodes that come into a
                                            ;; view's root
                                            (loop for (nil . more) in shown append more)
                                            reported)
                                    before after was is turned)
                           secrets))
             (when turned
               (push (cons (list class) (%turn-ops turned before after was is)) turns)
               (loop for (use) in shown
                     for root = (%mirror-lookup after (cdr use))
                     when root
                       do (push (cons use
                                      (%turn-ops (remove-if-not
                                                  (lambda (handle)
                                                    (and (%under-p before handle
                                                                   (mnode-handle root))
                                                         (%under-p after handle
                                                                   (mnode-handle root))))
                                                  turned)
                                                 before after was is))
                                turns))))
    (%make-extra skip
                 (loop for (class class-ops) in parts
                       when class-ops
                         collect (cons class class-ops))
                 subtrees
                 echoes
                 secrets
                 turns)))

(defun %view-frame-ops (run view ops extra)
  "UI thread: the ops VIEW is owed for one commit of RUN (fresh): OPS is the
commit's log entry, EXTRA its %EXTRA or NIL. The reported values it is owed
first, then the ops of its mirror, inside its root, without the secrets, then
what became secret or public."
  (declare (ignore run))
  (let ((id (%view-id view))
        (secrets (and extra (%extra-secrets extra))))
    (copy-tree
     (append
      (%for-view
       (append (and extra
                    (loop for (handle prop value audience) in (%extra-echoes extra)
                          when (member id audience :test #'equal)
                            collect (list :set handle prop value)))
               (cond ((%view-root view)
                      (and extra
                           (cdr (assoc (cons (%view-mclass view) (%view-root view))
                                       (%extra-subtrees extra) :test #'equal))))
                     ((%view-mclass view)
                      (and extra (cdr (assoc (%view-mclass view) (%extra-mirrors extra)))))
                     (extra (nthcdr (%extra-skip extra) ops))
                     (t ops)))
       secrets)
      (and extra
           (%for-view (cdr (assoc (cons (%view-mclass view) (%view-root view))
                                  (%extra-turns extra) :test #'equal))
                      secrets t))))))

(defun %view-mount-ops (run view)
  "UI thread: the mount ops of what VIEW is shown now (fresh): its mirror, or
the subtree at its root (none while no node is mounted there), without the
secrets."
  (let* ((mirror (%view-mirror run view))
         (ops (if (%view-root view)
                  (let ((root (%view-root-mnode run view)))
                    (and root (%mount-ops mirror root)))
                  (%mount-ops mirror))))
    (copy-tree (%for-view ops (%hushes ops nil mirror (constantly nil)
                                       (%secrecy-asker mirror))))))

(defun %view-resync (run view commit)
  "UI thread: what VIEW, which has COMMIT (or NIL: nothing), is owed to be at
RUN's commit -> (values kind ops current), as UI-RESYNC answers. :OPS while
the run keeps every commit after COMMIT and COMMIT is not from before the
view attached, else :TREE."
  (let* ((n (%run-commit run))
         (log (%run-commit-log run))
         (kind (%resync-kind run commit (max (- n (length log)) (%view-since view)))))
    (values kind
            (if (eq kind :ops)
                (loop for (m . ops) in (reverse log)
                      when (> m commit)
                        append (%view-frame-ops run view ops
                                                (cdr (assoc m (%run-extras run)))))
                (%view-mount-ops run view))
            n)))

;;; ---- Pushing to transports ----

(defun %push (run view kind ops commit)
  "UI thread: hand VIEW's transport the frame (KIND OPS COMMIT). The view is
at COMMIT from here on, whatever the transport does with it."
  (setf (%view-pushed view) commit)
  (when (eq :detach (%transport-call run (%view-transport view) (%view-id view)
                                     'transport-frame kind ops commit))
    (setf (%view-doomed view) t)))

(defun %push-link-frame (run view kind commit)
  "UI thread, from %LINK-CHANGED, after the link: the frame a connected view
with a transport is owed for its transition KIND: the tree at the :ATTACH;
when it is :BACK, what it missed since COMMIT, else since the last frame it
was handed."
  (when (and (%view-transport view) (eq :connected (%view-link view)))
    (if (eq kind :attach)
        (%push run view :tree (%view-mount-ops run view) (%run-commit run))
        (multiple-value-bind (frame ops current)
            (%view-resync run view (or commit (%view-pushed view)))
          (%push run view frame ops current)))))

(defun %reap-doomed (run)
  "UI thread: give up each view the restart DETACH-VIEW named."
  (dolist (view (copy-list (%run-views run)))
    (when (and (%view-doomed view) (member view (%run-views run)))
      (setf (%view-doomed view) nil)
      (%give-up run view))))

(defun %push-frames (run)
  "UI thread, from %COMMIT-TREE, after BACKEND-COMMIT: each connected view of
RUN that has a transport is pushed its frame of the commit just made, in
attach order."
  (destructuring-bind (n ops extra) (%run-last-commit run)
    (dolist (view (copy-list (%run-views run)))
      (when (and (%view-transport view)
                 (eq :connected (%view-link view))
                 (member view (%run-views run))
                 (or (null (%view-pushed view)) (< (%view-pushed view) n)))
        (%push run view :ops (%view-frame-ops run view ops extra) n))))
  (%reap-doomed run))

;;; ---- The end of a run ----

(defun %end-frames (run)
  "UI thread, from %QUIT, before anything is emptied: (view-id . ops) for each
connected view of RUN: the removes and destroys of the roots it shows."
  (loop for view in (%run-views run)
        when (eq :connected (%view-link view))
          collect (cons (%view-id view)
                        (loop for root in (if (%view-root view)
                                              (let ((root (%view-root-mnode run view)))
                                                (and root (list root)))
                                              (let ((mirror (%view-mirror run view)))
                                                (and mirror (mirror-roots mirror))))
                              collect (list :remove 0 (mnode-handle root))
                              collect (list :destroy (mnode-handle root))))))

(defun %end-views (run quit)
  "UI thread, RUN has ended: give every view up, the away ones too. QUIT: the
connected views with a transport are pushed their (:end OPS N) frame first,
in attach order. Then each link reads :DETACHED and the backend and the
transport hear it; a backend that asks for its views' frames finds the :end
frame of the view it is told about (UI-RESYNC). No message, no cancel form
and no decision follows the end of a run."
  (let ((views (copy-list (%run-views run)))
        (n (%run-commit run)))
    (when quit
      (dolist (view views)
        (when (and (%view-transport view) (eq :connected (%view-link view)))
          (%push run view :end
                 (copy-tree (cdr (assoc (%view-id view) (%run-end-frames run)
                                        :test #'equal)))
                 n))))
    (dolist (view views)
      (setf (%run-views run) (remove view (%run-views run)))
      (%disarm-away-timer run view)
      (setf (%view-link view) :detached
            (%view-doomed view) nil)
      (%link-told run view :detached)
      (setf (%run-end-frames run)
            (remove (%view-id view) (%run-end-frames run) :key #'car :test #'equal)))
    (setf (%run-end-frames run) nil)))

;;; ---- The offline rules of a view's tree, as data ----

(defun ui-view-offline-rules (run view)
  "UI thread: the offline rules of the tree VIEW (an id RUN has, else
UI-UNKNOWN-VIEW) is shown, as data -> ((HANDLE EVENT RULE) ...): for each
node, in tree order, each handler prop that is set, in prop order, with what
UI-OFFLINE-RULE answers (:QUEUE, :DROP or :BLOCK). Integers and keywords
only: a view that is not Lisp can be handed the table (slice UV)."
  (%check-ui-thread run 'ui-view-offline-rules)
  (let* ((view (%known-view run view))
         (mirror (%view-mirror run view))
         (rules '()))
    (labels ((walk (mnode path)
               (let ((path (append path (list (mnode-key mnode)))))
                 (loop for (prop . nil) in (mnode-props mnode)
                       for event = (cdr (assoc prop +handler-props+))
                       when (and event (%current-prop mirror mnode prop))
                         do (push (list (mnode-handle mnode) event
                                        (ui-offline-rule run (mnode-class mnode) path event))
                                  rules))
                 (dolist (child (mnode-children mnode))
                   (walk child path)))))
      (if (%view-root view)
          (let ((root (%view-root-mnode run view)))
            (when root
              (walk root (butlast (%view-root view)))))
          (dolist (root (and mirror (mirror-roots mirror)))
            (walk root '()))))
    (nreverse rules)))
