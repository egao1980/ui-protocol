(in-package #:ui-protocol/tests)

;;; events-test: handler payload rules, dropped events, closing the last window.
;;; Brief: "The reconciler" (Events), proposed decisions "Handlers are data" and
;;; "Window events are window slots", the canvas component table (handlers and
;;; payloads); src/run.lisp header (UI-DISPATCH).

(defun in-window (&rest children)
  (window children :key "w"))

(defun last-message (run)
  (car (last (ui-model run))))

;;; One row per handler: (builder key-path event payload expected-message).
;;; The node under test has the key "n"; the program records every message.
(defparameter +payload-rows+
  (list
   (list (lambda () (in-window (button "B" :key "n" :on-click :hit))) '("w" "n") :click '() :hit)
   (list (lambda () (in-window (button "B" :key "n" :on-click '(:hit 1)))) '("w" "n") :click '() '(:hit 1))
   (list (lambda () (in-window (text-input "q" :key "n" :on-change :name))) '("w" "n") :change '("Bob") '(:name "Bob"))
   (list (lambda () (in-window (text-input "q" :key "n" :on-change '(:field "q")))) '("w" "n") :change '("Bob") '(:field "q" "Bob"))
   (list (lambda () (in-window (text-input "q" :key "n" :on-submit :go))) '("w" "n") :submit '("q!") '(:go "q!"))
   (list (lambda () (in-window (textarea "t" :key "n" :on-change :body))) '("w" "n") :change '("a
b") '(:body "a
b"))
   (list (lambda () (in-window (checkbox "c" :key "n" :on-change :news))) '("w" "n") :change '(t) '(:news t))
   (list (lambda () (in-window (select-input "s" '("a" "b") :key "n" :on-change :pick))) '("w" "n") :change '("b") '(:pick "b"))
   (list (lambda () (in-window (number-input "a" :key "n" :on-change :age))) '("w" "n") :change '("4.5") '(:age "4.5"))
   (list (lambda () (in-window (date-input "d" :key "n" :on-change :day))) '("w" "n") :change '("2026-11-28") '(:day "2026-11-28"))
   (list (lambda () (in-window (details "D" nil :key "n" :on-toggle :open))) '("w" "n") :toggle '(t) '(:open t))
   (list (lambda () (in-window (tabs '("a" "b") :key "n" :on-select :tab))) '("w" "n") :select '("b") '(:tab "b"))
   (list (lambda () (in-window (table nil nil :key "n" :on-sort :sort))) '("w" "n") :sort '("-name") '(:sort "-name"))
   (list (lambda () (in-window (table nil nil :key "n" :on-page :page))) '("w" "n") :page '(2) '(:page 2))
   (list (lambda () (in-window (table nil nil :key "n" :on-activate :row))) '("w" "n") :activate '(1) '(:row 1))
   (list (lambda () (in-window (form nil :key "n" :on-submit :save))) '("w" "n") :submit '((:name "Ada")) '(:save (:name "Ada")))
   (list (lambda () (in-window (submit-button "Go" :key "n" :on-click :submit))) '("w" "n") :click '() :submit)
   (list (lambda () (in-window (file-chooser :key "n" :on-choose :files))) '("w" "n") :choose '(("a" "b")) '(:files ("a" "b")))
   (list (lambda () (in-window (file-chooser :key "n" :on-cancel :cancel))) '("w" "n") :cancel '() :cancel)
   (list (lambda () (window nil :key "w" :on-resize :size)) '("w") :resize '(800 600) '(:size 800 600))
   (list (lambda () (window nil :key "w" :on-focus :focus)) '("w") :focus '(nil) '(:focus nil))
   (list (lambda () (window nil :key "w" :on-drop :drop)) '("w") :drop '(("x")) '(:drop ("x")))
   (list (lambda () (window nil :key "w" :on-close :closing)) '("w") :close '() :closing)
   (list (lambda () (in-window (menu-bar (list (menu "M" (list (menu-item "I" :key "n" :on-click :open))
                                                     :key "m"))
                                         :key "bar")))
         '("w" "bar" "m" "n") :click '() :open)
   (list (lambda () (in-window (dialog nil :key "n" :on-close :dismiss))) '("w" "n") :close '() :dismiss)
   (list (lambda () (in-window (alert "A" :key "n" :buttons '(("OK" . :ok) ("No" . (:no 1))))))
         '("w" "n") :button '("No") '(:no 1))
   (list (lambda () (list (in-window) (tray :key "n" :on-click :tray))) '("n") :click '() :tray))
  "Brief: the handler (payload) column of the canvas component and new node tables.")

(deftest handler-payload-rules
  (loop for (builder path event payload expected) in +payload-rows+
        do (let ((run (make-headless-ui (fixed-view (lambda (m) (declare (ignore m)) (funcall builder))))))
             (ok (equal expected (apply #'ui-fire run path event payload))
                 (format nil "~S ~S ~S: UI-FIRE returns the queued message" path event payload))
             (ui-step run)
             (ok (equal (list expected) (ui-model run))
                 (format nil "~S ~S -> ~S" event payload expected)))))

;;; Headless UI-FIRE :submit with no payload collects the form's fields.
(deftest form-submit-collects-fields
  (let ((run (make-headless-ui
              (fixed-view (lambda (m)
                            (declare (ignore m))
                            (in-window (form (list (text-input "name" :key "name" :value "Ada")
                                                   (stack (list (checkbox "news" :key "news")
                                                                (select-input "c" '("x" "y") :key "c"
                                                                                             :value "y")))
                                                   (number-input "n" :key "n")
                                                   (submit-button "Go"))
                                             :key "f" :on-submit :save)))))))
    (fire-step run '("w" "f") :submit)
    (ok (equal '((:save (:name "Ada" :c "y" :n ""))) (ui-model run))
        "tree order; an unchecked checkbox is left out; NIL is \"\"")
    (ui-fire run '("w" "f" (stack 1) "news") :change t)
    (fire-step run '("w" "f") :submit)
    (ok (equal '(:save (:name "Ada" :news "on" :c "y" :n "")) (last-message run))
        "a checked checkbox sends its value")))

(deftest text-input-submit-payload
  (let ((run (make-headless-ui
              (fixed-view (lambda (m)
                            (declare (ignore m))
                            (in-window (text-input "q" :key "q" :value "start" :on-submit :search)))))))
    (fire-step run '("w" "q") :submit)
    (ok (equal '(:search "start") (last-message run)))
    (ui-fire run '("w" "q") :change "typed")
    (fire-step run '("w" "q") :submit)
    (ok (equal '(:search "typed") (last-message run)) "the current (native) value")))

;;; Brief "Events": a handle that no longer exists is dropped.
(deftest stale-handles-dropped
  (let* ((program (make-program
                   :model '()
                   :update (lambda (m msg) (values (append m (list msg)) nil))
                   :view (lambda (m)
                           (in-window (if (member :hide m)
                                          (text "gone" :key "t")
                                          (button "B" :key "b" :on-click :hit))))))
         (run (make-headless-ui program))
         (old (ui-handle run '("w" "b"))))
    (ok (integerp old))
    (send-step run :hide)
    (ok (null (ui-handle run '("w" "b"))))
    (ok (null (ui-dispatch run old :click)) "UI-DISPATCH returns NIL for a stale handle")
    (ui-step run)
    (ok (equal '(:hide) (ui-model run)))
    (ok (null (ui-dispatch run 9999 :click)) "and for a handle never mounted")))

;;; Brief "Events": a NIL handler and a disabled node drop the event.
(deftest nil-handler-and-disabled-dropped
  (let ((run (make-headless-ui
              (fixed-view (lambda (m)
                            (declare (ignore m))
                            (in-window (button "None" :key "none")
                                       (button "Off" :key "off" :on-click :off :enabled nil)
                                       (button "On" :key "on" :on-click :on)))))))
    (ok (null (ui-fire run '("w" "none") :click)))
    (ok (null (ui-fire run '("w" "off") :click)))
    (ok (null (ui-fire run '("w" "on") :change "x")) "an event the node has no handler slot for")
    (ok (eq :on (ui-fire run '("w" "on") :click)))
    (ui-step run)
    (ok (equal '(:on) (ui-model run)))))

;;; ui-protocol#61: what no user can click does not run when its event is sent
;;; directly. One row per node: (key-path reason), reason NIL for one that runs.
(defun inactive-view (model)
  (declare (ignore model))
  (in-window
   (button "On" :key "on" :on-click :on)
   (button "Off" :key "off" :on-click :ran :enabled nil)
   (button "Hidden" :key "hidden" :on-click :ran :visible nil)
   (button "Both" :key "both" :on-click :ran :enabled nil :visible nil)
   (stack (list (button "In" :key "in" :on-click :ran)
                (stack (list (button "Deep" :key "deep" :on-click :ran)) :key "inner"))
          :key "off-panel" :enabled nil)
   (stack (list (button "In" :key "in" :on-click :ran)
                (text-input "q" :key "q" :label "Q" :on-change :ran))
          :key "hidden-panel" :visible nil)
   (button "Decorative" :key "a11y" :on-click :on :a11y '(:hidden t))))

(defparameter +inactive-rows+
  '(("off") :click :disabled "disabled: w/off is disabled"
    ("hidden") :click :hidden "hidden: w/hidden is hidden"
    ("both") :click :disabled "disabled: w/both is disabled"
    ("off-panel" "in") :click :disabled
    "disabled: w/off-panel/in is inside w/off-panel, which is disabled"
    ("off-panel" "inner" "deep") :click :disabled
    "disabled: w/off-panel/inner/deep is inside w/off-panel, which is disabled"
    ("hidden-panel" "in") :click :hidden
    "hidden: w/hidden-panel/in is inside w/hidden-panel, which is hidden"
    ("hidden-panel" "q") :change :hidden
    "hidden: w/hidden-panel/q is inside w/hidden-panel, which is hidden")
  "Key path below the window, event, the reason a view is told, its text.")

(deftest events-of-inactive-nodes-are-refused
  (let* ((run (make-headless-ui (fixed-view #'inactive-view)))
         (view (make-headless-view run :principal "Eve")))
    (loop for (path event reason text) on +inactive-rows+ by #'cddddr
          for key-path = (cons "w" path)
          for payload = (and (eq event :change) '("x"))
          do (testing (format nil "~S from a view" path)
               (let ((result (apply #'headless-view-fire view key-path event payload)))
                 (ok (eq :refused (getf result :status)))
                 (ok (eq reason (getf result :reason)))
                 (ok (equal text
                            (getf (ui-explain run (headless-view-id view) (getf result :id))
                                  :text)))))
             (testing (format nil "~S from the display" path)
               (ok (null (apply #'ui-fire run key-path event payload)))))
    (ui-step run)
    (ok (null (ui-model run)) "no handler ran")
    (testing "what is on screen runs"
      (ok (eq :applied (getf (headless-view-fire view '("w" "on") :click) :status)))
      (ok (eq :applied (getf (headless-view-fire view '("w" "a11y") :click) :status))
          "hidden from assistive technology only")
      (ui-step run)
      (ok (equal '(:on :on) (ui-model run))))))

(deftest a-run-s-own-event-rules-do-not-open-inactive-nodes
  ;; :EVENT-RULES replaces the default set; the run still drops the event
  (let* ((run (make-headless-ui (fixed-view #'inactive-view) :event-rules '()))
         (view (make-headless-view run :principal "Eve")))
    (loop for (path event nil nil) on +inactive-rows+ by #'cddddr
          do (testing (format nil "~S" path)
               (ok (eq :refused
                       (getf (apply #'headless-view-fire view (cons "w" path) event
                                    (and (eq event :change) '("x")))
                             :status)))))
    (ui-step run)
    (ok (null (ui-model run)))))

;;; Brief "New nodes" (window): with no :on-close, closing the last window quits.
(deftest close-last-window-quits
  (let ((run (make-headless-ui (fixed-view (lambda (m) (declare (ignore m)) (window nil :key "w"))))))
    (ok (eq :quit (ui-fire run '("w") :close)))
    (ui-step run)
    (ok (ui-quit-p run))
    (ok (null (ui-snapshot run))))
  (let ((run (make-headless-ui
              (fixed-view (lambda (m) (declare (ignore m)) (window nil :key "w" :on-close :closing))))))
    (fire-step run '("w") :close)
    (ng (ui-quit-p run) "with :on-close the program decides")
    (ok (equal '(:closing) (ui-model run)))))

;;; Headless UI-FIRE: a key path with no mounted node is a UI-ERROR.
(deftest fire-unknown-path
  (let ((run (make-headless-ui (fixed-view (lambda (m) (declare (ignore m)) (window nil :key "w"))))))
    (ok (signals (ui-fire run '("w" "nope") :click) 'ui-error))))
