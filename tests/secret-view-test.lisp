(in-package #:ui-protocol/tests)

;;; secret-view-test (0.12.0, ui-protocol#65): the value of a node marked
;;; :a11y (:secret t) goes from a view to the program and to the backend's own
;;; display, and to no view: not in a frame, a resync or a restoration record,
;;; not to the view it was typed in either.

(defclass vault (test-program) ()
  (:documentation "A login form, with a tree of its own for :compact."))

(defmethod ui-view-classes ((program vault))
  '(:compact))

(defun vault-view (model)
  (destructuring-bind (&key value (secret t) (note "")) model
    (window (list (form (list (text-input "p" :label "P" :value value :on-change '(:typed)
                                              :a11y (and secret '(:secret t)) :key "p")
                              (text-input "o" :label "O" :initial-value +secret+
                                              :a11y '(:secret t) :key "o"))
                        :on-submit '(:login) :key "f")
                  (text-input "n" :label "N" :value note :on-change '(:note) :key "n"))
            :key "w")))

(defmethod ui-view-as ((program vault) model (class (eql :compact)))
  (vault-view model))

(defun vault-update (model message)
  "(:typed V), (:note V) and (:put PROP V ...)."
  (destructuring-bind (kind &rest args) message
    (ecase kind
      (:typed (list* :value (first args) model))
      (:note (list* :note (first args) model))
      (:put (append args model)))))

(defmacro with-vault ((var model &rest options) &body body)
  `(let ((,var (make-headless-ui (make-instance 'vault :model ,model :view #'vault-view
                                                       :update #'vault-update)
                                 :view-access :act ,@options)))
     (unwind-protect (progn ,@body)
       (ui-stop ,var))))

(defun taken (transport)
  "Everything the run pushed to TRANSPORT."
  (loop for item = (local-transport-take transport)
        while item
        collect item))

(defun sent-to (run view)
  "Everything a view can ask RUN for or was given: frames, resyncs, records, results."
  (let ((id (headless-view-id view)))
    (list (headless-view-frames view)
          (loop for commit from 0 to (ui-run-commit run)
                collect (multiple-value-list (ui-resync run commit :view id)))
          (multiple-value-list (ui-resync run nil :view id))
          (headless-view-restoration view)
          (ui-restoration run id)
          (headless-view-results view))))

(deftest-parametrize secret-goes-to-no-view
    ((options)
     :ids '("default-audience" "echo-per-view" "no-history")
     :rows '((()) ((:audience-rules t)) ((:commit-history 0))))
  (with-vault (run (list :value +secret+)
                   :audience-rules (if (getf options :audience-rules)
                                       (per-view)
                                       (ui-audience-rules))
                   :commit-history (getf options :commit-history 32))
    (let* ((transport (make-local-transport))
           (ada (make-headless-view run :principal "Ada"))
           (views (list ada
                        (make-headless-view run :principal "Bo")
                        (make-headless-view run :principal "Cy" :class :compact)
                        (make-headless-view run :principal "Di" :root '("w" "f"))
                        (make-headless-view run :principal "Ed" :class :compact
                                                :root '("w" "f")))))
      (ui-attach-view run :principal "Fay" :transport transport)
      (flet ((clean-p (what)
               (ok (not (secret-in-p (list (taken transport)
                                           (mapcar (lambda (view) (sent-to run view)) views))))
                   what)))
        (clean-p "attach")
        (headless-view-fire ada '("w" "f" "p") :change (concatenate 'string +secret+ "-1"))
        (ui-step run)
        (ok (equal (concatenate 'string +secret+ "-1") (getf (ui-model run) :value)))
        (clean-p "typed in a view")
        (headless-view-fire (third views) '("w" "f" "p") :change (concatenate 'string +secret+ "-2"))
        (ui-step run)
        (clean-p "typed in a view of another class")
        (fire-step run '("w" "f" "p") :change (concatenate 'string +secret+ "-3"))
        (clean-p "typed in the display")
        (send-step run (list :put :value (concatenate 'string +secret+ "-4")))
        (clean-p "set by the program")
        (headless-view-fire ada '("w" "f" "o") :change (concatenate 'string +secret+ "-5"))
        (ui-step run)
        (clean-p "a view-owned value")
        (headless-view-drop ada)
        (send-step run (list :put :value (concatenate 'string +secret+ "-6")))
        (headless-view-return ada)
        (clean-p "back after an absence")
        (send-step run (list :put :secret nil :value (concatenate 'string +secret+ "-7")))
        (let ((sent (prin1-to-string (taken transport))))
          (ok (search "-7" sent) "told as the mark goes (#78)")
          (ok (not (search "-6" sent)) "but not what it was before"))
        (ok (equal (concatenate 'string +secret+ "-7") (snap-prop run '("w" "f" "p") :value))
            "the backend's own display has every value")))))

(deftest secret-is-cleared-in-every-view
  (with-vault (run (list :value +secret+))
    (let ((ada (make-headless-view run))
          (bo (make-headless-view run)))
      (ok (null (view-value bo '("w" "f" "p") :value)) "nothing at the attach")
      (headless-view-fire ada '("w" "f" "p") :change "abc")
      (ui-step run)
      (ok (equal "abc" (view-value ada '("w" "f" "p") :value)) "what its user typed stays")
      (send-step run '(:put :value ""))
      (ok (equal "" (view-value ada '("w" "f" "p") :value)))
      (ok (equal "" (view-value bo '("w" "f" "p") :value)))
      (headless-view-fire ada '("w" "f" "p") :change "abc")
      (send-step run '(:put :value nil))
      (ok (null (view-value ada '("w" "f" "p") :value))))))

;;; The mark goes (ui-protocol#78): the commit that removes it sends the value the
;;; field has then.

(deftest the-value-is-told-when-the-mark-goes
  (with-vault (run (list :value +secret+))
    (let ((ada (make-headless-view run))
          (bo (make-headless-view run))
          (form (make-headless-view run :root '("w" "f")))
          (away (make-headless-view run))
          (field '("w" "f" "p")))
      (headless-view-fire ada field :change "abc")
      (ui-step run)
      (headless-view-drop away)
      (send-step run '(:put :secret nil))
      (ok (equal "abc" (view-value ada field :value)) "the view it was typed in")
      (ok (equal "abc" (view-value bo field :value)) "another view")
      (ok (equal "abc" (view-value form '("f" "p") :value)) "a view of the form")
      (headless-view-return away)
      (ok (equal "abc" (view-value away field :value)) "a view that was away")
      ;; it is an ordinary field now, and a secret one when the mark is back
      (send-step run '(:put :value "next"))
      (ok (equal "next" (view-value bo field :value)))
      (send-step run '(:put :secret t))
      (ok (null (view-value bo field :value)))
      (ok (null (view-value ada field :value))))))

(deftest a-value-set-as-the-mark-goes
  (with-vault (run (list :value +secret+))
    (let ((bo (make-headless-view run)))
      (headless-view-frames bo :clear t)
      (send-step run '(:put :secret nil :value "new"))
      (ok (equal "new" (view-value bo '("w" "f" "p") :value)))
      (ok (not (leak-p (headless-view-frames bo))) "not what it was before"))))

(deftest a-view-that-shows-something-else-as-the-mark-goes
  ;; the program keeps the box off and the field empty, whatever the user does; a
  ;; view is not told of a box the program turned back
  (with-agent-run (run (make-program
                        :model '(:secret t)
                        :update (lambda (model message)
                                  (if (eq (first message) :mark) (rest message) model))
                        :view (lambda (model)
                                (window (list (stack (checkbox "c" :label "C" :checked nil
                                                                   :on-change '(:box) :key "c")
                                                     :key "s"
                                                     :a11y (and (getf model :secret) '(:secret t))))
                                        :key "w"))))
    (let ((ada (make-headless-view run))
          (box '("w" "s" "c")))
      (headless-view-fire ada box :change t)
      (ui-step run)
      (ok (eq t (view-value ada box :checked)) "it is not told that the program keeps it off")
      (send-step run '(:mark :secret nil))
      (ok (null (view-value ada box :checked)) "now it is"))))

(deftest what-a-view-owns-stays-when-the-mark-goes
  (with-agent-run (run (make-program
                        :model t
                        :update (lambda (model message) (declare (ignore model)) (second message))
                        :view (lambda (secret)
                                (window (list (text-input "o" :label "O" :initial-value +secret+ :key "o"
                                                              :a11y (and secret '(:secret t))))
                                        :key "w"))))
    (let ((ada (make-headless-view run))
          (field '("w" "o")))
      (headless-view-fire ada field :change "mine")
      (send-step run '(:mark nil))
      (ok (equal "mine" (view-value ada field :value)) "the view's own text")
      (ok (equal +secret+ (view-value ada field :initial-value)))
      (ok (equal +secret+ (view-value (make-headless-view run) field :value)) "a new view"))))

(deftest an-ordinary-value-is-told-as-before
  (with-vault (run (list :value "abc" :secret nil :note "x"))
    (let ((bo (make-headless-view run)))
      (ok (equal "abc" (view-value bo '("w" "f" "p") :value)))
      (send-step run '(:put :value "def"))
      (ok (equal "def" (view-value bo '("w" "f" "p") :value)))
      (send-step run '(:put :secret t))
      (headless-view-drop bo)
      (send-step run '(:put :value "ghi"))
      (headless-view-return bo)
      (ok (not (equal "ghi" (view-value bo '("w" "f" "p") :value))) "marked: told no more")
      (send-step run '(:put :secret nil))
      (ok (equal "ghi" (view-value (make-headless-view run) '("w" "f" "p") :value))
          "the mark is gone, a new view is told"))))

;;; A view that comes back, or a new one, shows an empty field. That is no news
;;; of the user's: the program keeps its value, and typing works.
(deftest an-empty-field-does-not-overwrite-the-program
  (with-vault (run (list :value +secret+))
    (let ((ada (make-headless-view run :id "ada")))
      (headless-view-drop ada)
      (headless-view-return ada)
      (headless-view-close ada)
      (let* ((bo (make-headless-view run))
             (handle (ui-handle run '("w" "f" "p"))))
        (headless-view-fire bo '("w" "n") :change "hello")
        (ui-step run)
        (ok (equal +secret+ (getf (ui-model run) :value)) "the program's value stands")
        (ok (equal "hello" (getf (ui-model run) :note)))
        ;; a real view sends what it saw with each change: it saw nothing
        (ok (equal '((:id 9 :status :applied))
                   (ui-deliver run (headless-view-id bo)
                               (list (list :id 9 :commit (ui-run-commit run) :handle handle
                                           :event :change :payload '("new") :saw nil :queued t))))
            "what it saw is not held against it")
        (ui-step run)
        (ok (equal "new" (getf (ui-model run) :value)))
        (let ((commit (ui-run-commit run)))
          (send-step run '(:put :value "newer"))
          (ok (equal '((:id 10 :status :refused :reason :stale))
                     (ui-deliver run (headless-view-id bo)
                                 (list (list :id 10 :commit commit :handle handle
                                             :event :change :payload '("old") :saw "new" :queued t))))
              "a change it has not heard of still is"))))))

;;; Restoration records

(deftest secret-in-a-record
  (with-vault (run (list :value nil))
    (let* ((ada (make-headless-view run :id "ada"))
           (path '("w" "f" "o"))
           (typed (list path :value "abc"))
           (state (list path :value "abc" :caret 2 :focus t))
           (told (list (list path :focus t))))
      (ok (null (ui-report-restoration run "ada" (list typed))) "a report's answer")
      (headless-view-fire ada path :change "abc")
      (ok (null (ui-restoration run "ada")))
      (ok (equal (list typed) (ui-restoration run "ada" :secrets t)) "for the program")
      (ok (equal '(:value :redacted) (ui-node-state path :run run :view "ada")))
      (ui-report-restoration run "ada" (list state))
      (ok (equal told (ui-restoration run "ada")) "that it has the focus stays")
      (ok (equal (list state) (ui-restoration run "ada" :secrets t)))
      (testing "handed on"
        (let ((bo (make-headless-view run :id "bo")))
          (ok (equal told (ui-hand-off run "ada" "bo")))
          (ok (equal told (headless-view-restoration bo)))
          (ok (equal told (ui-restoration run "bo" :secrets t))
              "BO does not show it, so its record has none")
          (ok (equal (list state) (ui-hand-off run "ada" :display)) "the backend's own display")
          (ui-forget-restoration run "bo")
          (ui-report-restoration run :display (list typed) :replace t)
          (ok (null (ui-hand-off run :display "bo")))))
      (testing "back"
        (headless-view-drop ada)
        (headless-view-return ada)
        (ok (equal told (headless-view-restoration ada)))))))

(deftest secret-in-a-record-of-a-node-that-is-gone
  (let ((run (mount (make-program :model '(t)
                                  :update (lambda (model message)
                                            (declare (ignore model))
                                            (list message))
                                  :view (lambda (model)
                                          (window (and (first model)
                                                       (list (text-input "o" :label "O"
                                                                             :initial-value ""
                                                                             :a11y '(:secret t)
                                                                             :key "o")))
                                                  :key "w"))))))
    (unwind-protect
         (let ((ada (make-headless-view run :id "ada")))
           (headless-view-fire ada '("w" "o") :change "abc")
           (send-step run nil)
           (ok (null (ui-restoration run "ada")) "the record knows what it holds")
           (ok (not (search "abc" (prin1-to-string (ui-hand-off run "ada" "ada")))))
           (ok (equal '((("w" "o") :value "abc")) (ui-restoration run "ada" :secrets t))))
      (ui-stop run))))
