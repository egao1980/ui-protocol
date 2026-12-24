(in-package #:ui-protocol)

;;; Transports (slice UV, 0.7.0; brief: "UV contract", "Transports").
;;;
;;; A view attached with :TRANSPORT is pushed its frames; a view without one
;;; asks with UI-RESYNC, as in 0.5.0. A transport is an object per view (one
;;; object may serve several views: every call names the view) and two generic
;;; functions the run calls. The rules:
;;; - The run calls both on the UI thread, never inside an op, and never waits
;;;   for a view. A method must not block: it hands the frame to its own
;;;   thread or queue.
;;; - (transport-link transport run view link) after each transition of the
;;;   view, right after BACKEND-VIEW-LINK: :CONNECTED (attach, back), :AWAY,
;;;   :DETACHED (closed, timed out, the run ended). The default method does
;;;   nothing.
;;; - (transport-frame transport run view kind ops commit), required:
;;;     at the attach, after the link                  :TREE
;;;     after each commit, after BACKEND-COMMIT, for each
;;;     connected view with a transport, in attach order   :OPS (also none)
;;;     each time the view goes from :AWAY to :CONNECTED,
;;;     after the link          what (ui-resync run commit :view view) answers:
;;;                             from UI-VIEW-BACK's :COMMIT, else from the last
;;;                             frame the run handed to the transport
;;;     at the end of the run                          :END
;;;   An away view is pushed nothing.
;;; - The other way a transport uses what exists, from its own threads:
;;;   (ui-call (lambda () (ui-deliver run view events)) :run run :wait t),
;;;   UI-RUN-ENQUEUE-CALL when it does not wait; UI-VIEW-AWAY, UI-VIEW-BACK and
;;;   UI-DETACH-VIEW the same way.
;;; - An error in a method is signalled as UI-TRANSPORT-ERROR with the restarts
;;;   CONTINUE (skip that call) and DETACH-VIEW (give the view up; the give-up
;;;   runs when the run is done with the transition or the commit at hand, so
;;;   no other view's frame is skipped or repeated). The commit stands.
;;; - LOCAL-TRANSPORT is the in-process transport: a thread-safe queue of what
;;;   the run pushed, with a blocking take. It is how a view on another thread
;;;   of the image (a local worker, an agent, a test) follows a run.

(defclass ui-transport ()
  ()
  (:documentation "What a view attached with :TRANSPORT (UI-ATTACH-VIEW) is
pushed its frames through: the run calls TRANSPORT-LINK and TRANSPORT-FRAME on
it, on the UI thread. A backend that serves views itself inherits it."))

(defgeneric transport-frame (transport run view kind ops commit)
  (:documentation "UI thread, called by the run, never inside an op: the view
VIEW (an id) of RUN is owed the frame (KIND OPS COMMIT). KIND is :TREE (the
attach, or a view that fell behind the kept commits: OPS mount what it
shows), :OPS (a commit, also with no op; or what a returning view missed) or
:END (the run ended: OPS empty the view's tree). Required: there is no
default method. A method must not block; an error is signalled as
UI-TRANSPORT-ERROR, with the restarts CONTINUE and DETACH-VIEW."))

(defgeneric transport-link (transport run view link)
  (:documentation "UI thread, called by the run right after BACKEND-VIEW-LINK:
the link of the view VIEW (an id) of RUN is LINK now, :CONNECTED, :AWAY or
:DETACHED. The default method does nothing. A method must not block; an error
is signalled as UI-TRANSPORT-ERROR, with the restarts CONTINUE and
DETACH-VIEW.")
  (:method (transport run view link)
    (declare (ignore transport run view link))
    nil))

(defun %transport-call (run transport view operation &rest args)
  "UI thread: call OPERATION (TRANSPORT-FRAME or TRANSPORT-LINK) on TRANSPORT
for the view VIEW (an id) of RUN with ARGS -> T; NIL when the call was skipped
(the restart CONTINUE); :DETACH when the view is to be given up (the restart
DETACH-VIEW: the caller does it when it is safe). An error of the method is
signalled as UI-TRANSPORT-ERROR."
  (restart-case
      (handler-bind ((error (lambda (c)
                              (unless (typep c 'ui-transport-error)
                                (error 'ui-transport-error
                                       :run run :transport transport :view view
                                       :operation operation :cause c)))))
        (apply operation transport run view args)
        t)
    (continue ()
      :report "Skip this call of the transport."
      nil)
    (detach-view ()
      :report "Give the view up."
      :detach)))

;;; ---- The in-process transport ----

(defclass local-transport (ui-transport)
  ((lock :initform (bt:make-lock "ui-protocol local transport") :reader %local-lock)
   (cv :initform (bt:make-condition-variable :name "ui-protocol local transport")
       :reader %local-cv)
   (items :initform nil :accessor %local-items)
   (tail :initform nil :accessor %local-tail))
  (:documentation "The in-process transport (MAKE-LOCAL-TRANSPORT): a
thread-safe queue of what the run pushed, oldest first, read with
LOCAL-TRANSPORT-TAKE from any thread. Items: (:link VIEW LINK) and (:frame
VIEW KIND OPS COMMIT). ITEMS and TAIL are touched only under LOCK."))

(defun make-local-transport ()
  "A fresh LOCAL-TRANSPORT, for UI-ATTACH-VIEW's :TRANSPORT. Any thread."
  (make-instance 'local-transport))

(defun %local-put (transport item)
  "Any thread: ITEM is the newest item of TRANSPORT; a waiting take is woken.
Never blocks on a reader."
  (bt:with-lock-held ((%local-lock transport))
    (let ((cell (list item)))
      (if (%local-items transport)
          (setf (cdr (%local-tail transport)) cell)
          (setf (%local-items transport) cell))
      (setf (%local-tail transport) cell))
    (bt:condition-notify (%local-cv transport)))
  nil)

(defmethod transport-frame ((transport local-transport) run view kind ops commit)
  (declare (ignore run))
  (%local-put transport (list :frame view kind ops commit)))

(defmethod transport-link ((transport local-transport) run view link)
  (declare (ignore run))
  (%local-put transport (list :link view link)))

(defun local-transport-take (transport &key (timeout 0))
  "Any thread: the oldest item the run pushed to TRANSPORT (a LOCAL-TRANSPORT)
and nobody took yet, (:link VIEW LINK) or (:frame VIEW KIND OPS COMMIT); with
none, wait up to TIMEOUT seconds of real time (default 0: not at all) for one
-> the item, or NIL."
  (check-type transport local-transport)
  (check-type timeout (real 0))
  (let ((deadline (+ (get-internal-real-time)
                     (round (* timeout internal-time-units-per-second)))))
    (bt:with-lock-held ((%local-lock transport))
      (loop
        (when (%local-items transport)
          (return (pop (%local-items transport))))
        (let ((left (/ (- deadline (get-internal-real-time))
                       internal-time-units-per-second)))
          (when (<= left 0)
            (return nil))
          (bt:condition-wait (%local-cv transport) (%local-lock transport)
                             :timeout left))))))
