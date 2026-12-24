(in-package #:ui-protocol)

;;; Audiences (slice UV, 0.7.0; brief: "UV contract", "Reported values" and
;;; "Which view is asked").
;;;
;;; Two questions are answered by the run's audience rules (:AUDIENCE-RULES,
;;; src/rules.lisp section 5), and by nothing else: this file builds the facts
;;; of one question and reads the answers.
;;; - Who is owed a reported value (%OWED-ECHOES): asked with the commit being
;;;   made, once per node and prop reported since the last one, and only in a
;;;   run whose rules can derive :echo-to (%RUN-ECHO-RULED). The audience gets
;;;   the op (:set H PROP VALUE) in that commit; the reporter is not in it
;;;   unless a rule says so.
;;; - Which view is asked about a node (UI-REQUEST-VIEW): the :ask rules give
;;;   ranks, +ASK-RULES+ pick the lowest and within it the first turn (the
;;;   display, then the views in attach order).
;;; A view shows a node when the node is in the tree it is shown: its mirror,
;;; under its root (%VIEW-HOLDS-P, src/frames.lisp).

(defun %owed-echoes (run)
  "UI thread, from %COMMIT-TREE, on the mirrors as they stand before the
commit: the values reported since the last commit that someone is owed ->
((handle prop value audience) ...), AUDIENCE the view ids and :DISPLAY the
rules derive (:echo-to V) for. Assumed per value: (:echo SOURCE H PROP), and
(:shows V) for each view not given up on whose tree holds the node, and for
:DISPLAY when the run's own mirror holds it. Nothing stays owed."
  (let ((owed (%run-owed run)))
    (setf (%run-owed run) nil)
    (loop for (handle prop value source class) in owed
          for mirror = (%mirror-of run class)
          for audience
            = (and (%mirror-node mirror handle)
                   (loop for answer
                           in (%answers
                               (%run-base run) '(:echo-to ?v)
                               (list* `(:echo ,source ,handle ,prop)
                                      (append
                                       (and (null class) '((:shows :display)))
                                       (loop for view in (%run-views run)
                                             when (and (eq class (%view-mclass view))
                                                       (%view-holds-p run view handle))
                                               collect `(:shows ,(%view-id view))))))
                         collect (cdr (assoc '?v answer))))
          when audience
            collect (list handle prop value audience))))

(defun %shows-path-p (run view key-path)
  "UI thread: does VIEW show a node at KEY-PATH (a path from the window root):
its mirror has one there, at or under the view's root?"
  (let ((root (%view-root view)))
    (and (%mirror-lookup (%view-mirror run view) key-path)
         (or (null root)
             (let ((end (mismatch root key-path :test #'equal)))
               (or (null end) (= end (length root))))))))

(defun ui-request-view (run key-path &key view (cause *ui-event-view*))
  "UI thread: the view a request about the node at KEY-PATH is addressed to ->
a view id, :DISPLAY, or NIL: nobody shows the node, and the request is
answered with NIL at once (slice UV). A view shows the node when its own tree
has a node at KEY-PATH (a path from the window root, also for a view of a
subtree) and its link is :CONNECTED; :DISPLAY when the run's mirror has it.
VIEW given: that view, or :DISPLAY, when it shows the node, else NIL; a named
view is never replaced by another. Else the :ask rules of the run's audience
rules decide, with (:shows V) for each one that shows the node and (:causing
CAUSE), CAUSE being the view that caused the message being handled: the
lowest rank, and within it the display first, then the views in attach order."
  (%check-ui-thread run 'ui-request-view)
  (check-type key-path list)
  (let ((shows (append (and (%mirror-lookup (%run-mirror run) key-path) (list :display))
                       (loop for candidate in (%run-views run)
                             when (and (eq :connected (%view-link candidate))
                                       (%shows-path-p run candidate key-path))
                               collect (%view-id candidate)))))
    (if view
        (and (member view shows :test #'equal) view)
        (%answer '?v
                 (%answers (%run-base run) '(:ask-first ?v)
                           (append (loop for v in shows
                                         for turn from 0
                                         collect `(:shows ,v)
                                         collect `(:turn ,v ,turn))
                                   (and cause `((:causing ,cause)))))))))
