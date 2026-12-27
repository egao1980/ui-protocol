(in-package #:ui-protocol/tests)

;;; secret-alert-test (0.15.0, ui-protocol#80): an alert that is marked secret
;;; itself tells its button labels, so that an agent can choose one; its title,
;;; its message and the messages of its buttons it does not. Below a secret
;;; container it tells nothing of them.

(defun secret-alert (mark &optional (buttons (list (list "Retry" :copy +secret+)
                                                   (cons "Later" nil))))
  "An alert whose title, message and first handler hold the secret."
  (alert (format nil "message ~A" +secret+) :title (format nil "title ~A" +secret+)
                                            :buttons buttons :key (run-key "a")
                                            :a11y (and mark '(:secret t))))

(defparameter +alert-path+ '("w" (:run-key "a")))

(defun alert-program ()
  "The model is the last keyword sent, how the alert is secret: :OPEN, not at all;
:OWN; :INSIDE, the window is marked; :BOTH; :OTHER, :OWN with other buttons;
:GONE, there is none."
  (make-program
   :model :open
   :update (lambda (model message) (if (keywordp message) message model))
   :view (lambda (step)
           (window (unless (eq step :gone)
                     (list (if (eq step :other)
                               (secret-alert t (list (cons "Close" :closed)))
                               (secret-alert (member step '(:own :both))))))
                   :key "w" :a11y (and (member step '(:inside :both)) '(:secret t))))))

(defun alert-node (run)
  (ui-tree :run run :root +alert-path+))

(defun last-payload (run)
  (getf (car (last (ui-act-log :run run))) :payload))

(deftest an-agent-reads-the-labels-of-a-marked-alert
  (with-agent-run (ui (alert-program))
    (send-step ui :own)
    (let ((node (alert-node ui))
          (props (ui-node-props +alert-path+ :run ui)))
      (ok (equal '("Retry" "Later") (getf node :options)))
      (ok (eq :redacted (getf node :name)))
      (ok (eq :redacted (getf node :text)))
      (ok (equal '(("Retry" . t) ("Later")) (getf props :buttons)))
      (ok (eq :redacted (getf props :text)))
      (ok (eq :redacted (getf props :title))))
    (ok (not (leak-p (agent-roads ui +alert-path+)))
        "not the title, the message, nor what a button sends")))

(deftest-parametrize an-alert-below-a-mark-hides-its-labels
    ((step) :ids ("container" "both") (:inside) (:both))
  (with-agent-run (ui (alert-program))
    (send-step ui step)
    (ok (eq :redacted (getf (alert-node ui) :options)))
    (ok (eq :redacted (getf (ui-node-props +alert-path+ :run ui) :buttons)))
    (ok (eq :redacted (ui-told-prop ui (ui-handle ui +alert-path+) :buttons
                                    '(("Retry" . :retry)))))
    (ui-act +alert-path+ :dismiss :value "Retry" :run ui)
    (ok (equal '(:redacted) (last-payload ui)))
    (ok (not (search "Retry" (prin1-to-string (agent-roads ui +alert-path+)))))))

(deftest a-backend-draws-the-labels-of-a-marked-alert
  (with-agent-run (ui (alert-program))
    (send-step ui :own)
    (let ((handle (ui-handle ui +alert-path+)))
      (ok (equal '(("Retry" . t) ("Later"))
                 (ui-told-prop ui handle :buttons
                               (list (list "Retry" :copy +secret+) (cons "Later" nil)))))
      (ok (eq :redacted (ui-told-prop ui handle :title "t")))
      (ok (eq :redacted (ui-told-prop ui handle :text "t"))))))

;;; ---- The record of the choice ----

(deftest the-act-log-says-which-button-was-chosen
  (with-agent-run (ui (alert-program))
    (send-step ui :own)
    (let ((lines (agent-log-lines
                  (captured-log
                   (lambda () (ui-act +alert-path+ :dismiss :value "Retry" :run ui))))))
      (ok (search "Retry" (prin1-to-string lines)))
      (ok (not (leak-p lines))))
    (ok (equal '("Retry") (last-payload ui)))
    (ok (equal '("Retry") (progn (send-step ui :other) (last-payload ui)))
        "also when the alert has other buttons since")
    (ok (equal '("Retry") (progn (send-step ui :gone) (last-payload ui))))))

(deftest what-is-no-label-is-not-recorded
  (with-agent-run (ui (alert-program))
    (send-step ui :own)
    (ui-act +alert-path+ :dismiss :value +secret+ :run ui)
    (ok (equal '(:redacted) (last-payload ui))))
  (with-agent-run (ui (alert-program))
    (ui-act +alert-path+ :dismiss :value +secret+ :run ui)
    (ok (equal (list +secret+) (last-payload ui)) "public still")
    (send-step ui :own)
    (ok (equal '(:redacted) (last-payload ui)))))

(deftest a-label-is-a-string
  (with-agent-run (ui (fixed-view
                       (lambda (model)
                         (declare (ignore model))
                         (window (make-instance 'alert :text "m" :key "n"
                                                       :buttons (list (cons (list :pw +secret+) :ok))
                                                       :enabled t :visible t
                                                       :a11y '(:secret t))
                                 :key "w"))))
    (ok (eq :redacted (getf (ui-tree :run ui :root '("w" "n")) :options)))
    (ui-act '("w" "n") :dismiss :value (list :pw +secret+) :run ui)
    (ok (equal '(:redacted) (last-payload ui)))))

;;; ---- The mark comes and goes ----

(deftest the-labels-follow-the-mark
  (with-agent-run (ui (alert-program))
    (flet ((options (step) (send-step ui step) (getf (alert-node ui) :options)))
      (ui-act +alert-path+ :dismiss :value "Retry" :run ui)
      (ok (equal '("Retry" "Later") (options :own)))
      (ok (equal '("Retry") (last-payload ui)))
      (ok (eq :redacted (options :inside)))
      (ok (equal '(:redacted) (last-payload ui)))
      (ok (equal '("Retry" "Later") (options :own)))
      (ok (equal '(:redacted) (last-payload ui)) "what was forgotten stays so"))))

(deftest an-alert-that-moves-below-a-mark
  (with-agent-run (ui (make-program
                       :model nil
                       :update (lambda (model message) (if (eq message :move) t model))
                       :view (lambda (moved)
                               (list (window (unless moved (secret-alert t)) :key "w")
                                     (window (and moved (secret-alert t))
                                             :key "v" :a11y '(:secret t))))))
    (let ((view (make-headless-view ui)))
      (ui-act +alert-path+ :dismiss :value "Retry" :run ui)
      (ok (equal '("Retry") (last-payload ui)))
      (send-step ui :move)
      (ok (eq :redacted (getf (ui-tree :run ui :root '("v" (:run-key "a"))) :options)))
      (ok (equal '(:redacted) (last-payload ui)))
      (ok (not (search "Retry" (prin1-to-string (headless-view-snapshot view))))))))

(deftest-parametrize an-act-that-moves-its-own-node-below-a-mark
    ((node action value) :ids ("alert" "field")
     ((secret-alert t) :dismiss "Retry")
     ((text-input "f" :label "F" :on-change '(:c) :key (run-key "a")) :change "typed"))
  ;; the record is written after the commit that made the node secret
  (with-agent-run (ui (make-program
                       :model nil
                       :update (lambda (model message) (declare (ignore model message)) t)
                       :view (lambda (moved)
                               (list (window (unless moved node) :key "w")
                                     (window (and moved node)
                                             :key "v" :a11y '(:secret t))))))
    (let ((lines (agent-log-lines
                  (captured-log
                   (lambda () (ui-act +alert-path+ action :value value :run ui))))))
      (ok (equal '(:redacted) (last-payload ui)))
      (ok (= 1 (length lines)))
      (ok (not (search value (prin1-to-string lines)))))))

;;; ---- Views ----

(deftest a-view-can-show-the-buttons-of-a-marked-alert
  (with-agent-run (ui (alert-program))
    (let ((start (progn (send-step ui :own) (ui-run-commit ui)))
          (view (make-headless-view ui)))
      (flet ((buttons () (view-value view +alert-path+ :buttons)))
        (ok (equal '(("Retry" . t) ("Later")) (buttons)))
        (ok (null (view-value view +alert-path+ :title)))
        (ok (null (view-value view +alert-path+ :text)))
        (send-step ui :inside)
        (ok (null (buttons)))
        (ok (not (search "Retry" (prin1-to-string
                                  (multiple-value-list
                                   (ui-resync ui nil :view (headless-view-id view)))))))
        (send-step ui :own)
        (ok (equal '(("Retry" . t) ("Later")) (buttons)))
        (send-step ui :other)
        (ok (equal '(("Close" . t)) (buttons)))
        (ok (not (leak-p (list (sent-to ui view)
                               (multiple-value-list
                                (ui-resync ui start :view (headless-view-id view)))))))))))

(deftest a-view-that-had-the-open-alert
  (with-agent-run (ui (alert-program))
    (let ((view (make-headless-view ui)))
      (send-step ui :own)
      (ok (equal '(("Retry" . t) ("Later")) (view-value view +alert-path+ :buttons)))
      (ok (not (leak-p (headless-view-snapshot view)))
          "the message of a button is taken back"))))

(deftest a-view-is-not-told-that-a-hidden-message-changed
  ;; one op per change would count what is typed into it
  (with-agent-run (ui (stepped-program
                       (lambda (typed)
                         (list (alert "m" :key "a" :buttons (list (list "Retry" :pw typed))
                                          :a11y '(:secret t))
                               (button "b" :key "b" :on-click (list :pw typed)
                                           :a11y '(:secret t))))
                       (lambda (model message) (declare (ignore model)) message)))
    (let ((view (make-headless-view ui))
          (commit (ui-run-commit ui)))
      (dolist (typed '("h" "hu" "hun"))
        (send-step ui typed))
      (ok (= 3 (- (ui-run-commit ui) commit)))
      (ok (null (nth-value 1 (ui-resync ui commit :view (headless-view-id view))))))))

;;; ---- Classes of another system ----

(defclass wordy-alert (alert) ())
(defmethod node-props ((node wordy-alert))
  (append (call-next-method)
          (list (cons :options (list +secret+)) (cons :footer +secret+))))

(defclass odd-alert (alert) ())
(defmethod node-props ((node odd-alert))
  (loop for (prop . value) in (call-next-method)
        collect (cons prop (if (eq prop :buttons) (list (list :label +secret+)) value))))

(deftest-parametrize only-labels-come-out
    ((class) :ids ("options" "buttons") ('wordy-alert) ('odd-alert))
  (with-agent-run (ui (fixed-view
                       (lambda (model)
                         (declare (ignore model))
                         (window (make-instance class :text "m" :key "n"
                                                      :buttons (list (cons "OK" :ok))
                                                      :enabled t :visible t
                                                      :a11y '(:secret t))
                                 :key "w"))))
    (ok (not (leak-p (agent-roads ui '("w" "n")))))
    (ok (not (leak-p (sent-to ui (make-headless-view ui)))))))

;;; ---- Malformed buttons (0.24.0, ui-protocol#86) ----

(deftest-parametrize malformed-buttons-of-a-secret-alert
    ((buttons mark)
     :ids ("a-string" "a-string-below" "dotted" "no-list")
     ((list "hunter2") :own)
     ((list "hunter2") :below)
     ((list* (cons "OK" :ok) "hunter2") :own)
     ("hunter2" :own))
  (let* ((a11y (and (eq mark :own) '(:secret t)))
         (condition
           (handler-case
               (with-agent-run (ui (fixed-view
                                    (lambda (model)
                                      (declare (ignore model))
                                      (window (make-instance 'alert
                                                             :text "m" :key "n" :buttons buttons
                                                             :enabled t :visible t :a11y a11y)
                                              :key "w"
                                              :a11y (and (eq mark :below) '(:secret t))))))
                 (ui-tree :run ui)
                 :mounted)
             (error (c) c))))
    (ok (typep condition 'ui-error))
    (let ((cause (if (typep condition 'ui-view-error) (ui-error-cause condition) condition)))
      (ok (typep cause 'ui-tree-error))
      (ok (eq :buttons (ui-error-reason cause)))
      (ok (not (search "hunter" (string-downcase (format nil "~A ~A" condition cause))))))))

(deftest the-constructor-does-not-say-the-buttons-of-a-secret-alert
  (let ((condition (handler-case (alert "m" :buttons (list "hunter2") :a11y '(:secret t))
                     (ui-tree-error (c) c))))
    (ok (eq :buttons (ui-error-reason condition)))
    (ok (not (search "hunter" (princ-to-string condition)))))
  (ok (equal '("OK") (handler-case (alert "m" :buttons (list "OK"))
                       (ui-tree-error (c) (ui-error-node c))))
      "of any other alert it does, as before"))
