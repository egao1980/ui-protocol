(in-package #:stack-ui-debugger)

;;; The snapshot: what the target's public read functions answer at one moment on
;;; its UI thread, as one plist of plain data (brief: "UT contract", The
;;; snapshot).
;;;
;;; - One reader, %READ-SNAPSHOT, for the caller at the REPL, the windows and the
;;;   stops.
;;; - %CALL-TARGET never blocks: in place on the target's UI thread, else UI-CALL
;;;   without :WAIT and the answer comes to a function. Only
;;;   UI-INSPECTION-SNAPSHOT waits, and it stops waiting when the target stops or
;;;   ends.
;;; - The access policy was asked at the attach. A read it guards with :ASK takes
;;;   the restart APPROVE here: it is asked once.

(defun %call-target (inspection function later)
  "FUNCTION on the target's UI thread: in place -> (values its-value T); from
another thread -> NIL and NIL, and LATER gets the value on the target's thread.
FUNCTION handles its own errors: they are not the target's."
  (let ((run (ui-inspection-run inspection)))
    (cond ((eq (bt:current-thread) (stack-ui:ui-run-ui-thread run))
           (values (funcall function) t))
          (t (stack-ui:ui-call (lambda () (funcall later (funcall function))) :run run)
             (values nil nil)))))

(defun %handles (run tree)
  "((key-path . handle) …) for every node of TREE, in tree order."
  (let ((handles '()))
    (labels ((walk (node)
               (let ((path (getf node :path)))
                 (push (cons path (stack-ui:ui-handle run path)) handles))
               (mapc #'walk (getf node :children))))
      (mapc #'walk tree))
    (nreverse handles)))

(defun %view-plists (run)
  (loop for plist in (stack-ui:ui-views run)
        for id = (getf plist :id)
        for transport = (stack-ui:ui-view-transport run id)
        collect (append plist
                        (list :principal (stack-ui:ui-view-principal run id)
                              :root (stack-ui:ui-view-root run id)
                              :transport (and transport (class-name (class-of transport)))))))

(defun %results (run)
  "((view-id . explanations) …), without the views that have none."
  (loop for view in (stack-ui:ui-views run)
        for id = (getf view :id)
        for explanations = (loop for result in (stack-ui:ui-view-results run id)
                                 collect (values (stack-ui:ui-explain run id (getf result :id))))
        when explanations
          collect (cons id explanations)))

(defun %head (inspection since)
  (let ((run (ui-inspection-run inspection)))
    (list :run (stack-ui:ui-run-name run) :state (stack-ui:ui-run-state run)
          :commit (stack-ui:ui-run-commit run) :since since)))

(defun %short-snapshot (inspection since)
  "The snapshot of a target that cannot be read: it has ended."
  (append (%head inspection since) (list :stops (ui-inspection-stops inspection))))

(defun %read-snapshot (inspection since stopped)
  "The target's UI thread. STOPPED: the id of the pending stop, or NIL."
  (let ((run (ui-inspection-run inspection))
        (stack-ui:*ui-agent* (%agent inspection)))
    (if (not (stack-ui:ui-run-live-p run))
        (%short-snapshot inspection since)
        (handler-bind ((stack-ui:ui-action-needs-approval
                         (lambda (condition)
                           (invoke-restart (find-restart 'stack-ui:approve condition)))))
          (let ((tree (values (stack-ui:ui-tree :run run))))
            (multiple-value-bind (changes commit complete)
                (stack-ui:ui-changes-since since :run run)
              (declare (ignore commit))
              (append
               (%head inspection since)
               (list :stopped stopped
                     :tree tree
                     :handles (%handles run tree)
                     :facts (stack-ui:ui-facts run)
                     :changes changes
                     :complete complete
                     :views (%view-plists run)
                     :view-class (stack-ui:ui-run-view-class run)
                     :mirrors (stack-ui:ui-run-mirrors run)
                     :view-facts (stack-ui:ui-view-facts run)
                     :choices (stack-ui:ui-choices :run run)
                     :results (%results run)
                     :acts (stack-ui:ui-act-log :run run)
                     :stops (ui-inspection-stops inspection)))))))))

(defun %take-snapshot (inspection since &optional stopped)
  "The target's UI thread -> (snapshot . NIL), or, when a read signalled,
(what-can-be-said . condition). Nothing goes through the target's handlers."
  (handler-case (cons (%read-snapshot inspection since stopped) nil)
    (error (condition)
      (cons (append (%head inspection since)
                    (list :stopped stopped :stops (ui-inspection-stops inspection)))
            condition))))

(defun %stop-taken (inspection)
  "(snapshot) of the pending stop, or NIL."
  (%with-lock (inspection)
    (let ((stop (%pending inspection)))
      (when (and stop (%stop-snapshot stop))
        (list (%stop-snapshot stop))))))

(defun %request-snapshot (inspection since later)
  "Any thread, never blocks -> (snapshot . condition) when it is there now, else
NIL and LATER gets it on the target's UI thread."
  (or (%stop-taken inspection)
      (if (stack-ui:ui-run-live-p (ui-inspection-run inspection))
          (values (%call-target inspection
                                (lambda () (%take-snapshot inspection since))
                                later))
          (list (%short-snapshot inspection since)))))

(defun ui-inspection-snapshot (inspection &key (since 0))
  "Any thread. What the target's public read functions answer at one moment on its
UI thread -> a plist: :run :state :commit :since :stopped :tree :handles :facts
:changes :complete :views :view-class :mirrors :view-facts :choices :results :acts
:stops; for a target that has ended :run :state :commit :since :stops. SINCE: the
commit :CHANGES counts from.

On another thread it waits for the target's loop. While the target is stopped it is
the snapshot the stop took, and no call goes into the target."
  (check-type since (integer 0))
  (let ((taken nil))
    (flet ((answer (snapshot)
             (when (cdr snapshot) (error (cdr snapshot)))
             (return-from ui-inspection-snapshot (copy-tree (car snapshot)))))
      (let ((now (%request-snapshot inspection since
                                    (lambda (snapshot)
                                      (%with-lock (inspection)
                                        (setf taken snapshot)
                                        (%wake inspection))))))
        (when now (answer now)))
      (loop
        (let ((there (or (%with-lock (inspection) taken) (%stop-taken inspection))))
          (cond (there (answer there))
                ((not (stack-ui:ui-run-live-p (ui-inspection-run inspection)))
                 (answer (list (%short-snapshot inspection since))))
                (t (%pause inspection (lambda () taken)))))))))
