(in-package #:ui-protocol/tests)

;;; secret-container-test (0.14.0, ui-protocol#77): what a view is sent of a
;;; node that is secret by its own mark or by one above it, a node that moves
;;; into a secret place after it was mounted, and the question a backend asks.

(defun nested-view (class s)
  "-> (values view key-path): the sample of CLASS two levels below the mark."
  (multiple-value-bind (view path) (sample-view class s :unmarked)
    (values (window (list (stack (stack (node-children view) :key "i")
                                 :key "v" :a11y '(:secret t)))
                    :key "w")
            (list* "w" "v" "i" (rest path)))))

(defun view-roads (view paths)
  "All that attached views can get out of a run that shows VIEW: one of the whole
tree and one per subtree of PATHS."
  (with-agent-run (ui (fixed-view (lambda (model) (declare (ignore model)) view)))
    (let ((views (cons (make-headless-view ui)
                       (loop for path in paths collect (make-headless-view ui :root path)))))
      (mapcar (lambda (view) (sent-to ui view)) views))))

(deftest no-view-gets-the-text-below-a-secret-container
  (dolist (class (set-difference (vocabulary) '(menu-separator window tray)))
    (let ((*poison* +secret+)
          (*poison-captions* t))
      (multiple-value-bind (view path) (sample-view class +secret+ :inside)
        (ok (not (leak-p (view-roads view (list path)))) (string-downcase class))))
    ;; the others stand in a window only
    (unless (member class '(menu menu-bar menu-item dialog alert file-chooser))
      (multiple-value-bind (view path) (nested-view class +secret+)
        (ok (not (leak-p (view-roads view (list path (butlast path)))))
            (format nil "~(~A~), two deep" class))))))

(deftest no-view-gets-the-text-of-a-secret-node
  ;; a field keeps its caption, its options and the words that say how to fill it
  (dolist (class (remove 'menu-separator (vocabulary)))
    (multiple-value-bind (view path) (sample-view class +secret+ :own)
      (let ((fieldp (member class '(text-input textarea number-input date-input checkbox
                                    select-input slider switch radio-group combobox)))
            (sent (view-roads view (list path))))
        (labels ((strip (object)
                   (cond ((atom object) object)
                         ((and (consp (car object))
                               (member (caar object)
                                       '(:options :placeholder :description :error)))
                          (strip (cdr object)))
                         (t (cons (strip (car object)) (strip (cdr object)))))))
          (ok (not (leak-p (if fieldp (strip sent) sent))) (string-downcase class)))))))

(deftest a-view-can-still-fill-in-a-secret-field
  (with-agent-run (ui (secret-run-view
                       (select-input "s" '(("a" . "One") ("b" . "Two")) :label "Pick" :value "b"
                                     :error "Again" :on-change '(:pick "b-message") :key "s"
                                     :a11y '(:secret t))))
    (let ((view (make-headless-view ui)))
      (flet ((told (prop) (view-value view '("w" "s") prop)))
        (ok (equal '(("a" . "One") ("b" . "Two")) (told :options)))
        (ok (equal "Pick" (told :label)))
        (ok (equal "Again" (told :error)))
        (ok (null (told :value)))
        (ok (eq t (told :on-change)) "that it has a handler, not the message")))))

;;; ---- The choice ----

(defun choice-view (on)
  (window (list (stack (list (checkbox "c" :label "C" :checked on :on-change :c :key "c")
                             (switch "s" :label "S" :checked on :on-change :c :key "s")
                             (listbox (list (option "One" :key "1") (option "Two" :key "2"))
                                      :label "L" :selected (list (if on "1" "2")) :on-select :s
                                      :key "l")
                             (tabs '(("a" . "A") ("b" . "B")) :active (if on "a" "b")
                                                              :on-select :t :key "t"))
                       :key "v" :a11y '(:secret t))
                (checkbox "o" :label "O" :checked on :on-change :c :key "o"
                              :a11y '(:secret t)))
          :key "w"))

(deftest a-choice-is-a-secret-too
  (flet ((told (from to)
           (with-agent-run (ui (make-program :model from
                                             :update (lambda (model message)
                                                       (declare (ignore model))
                                                       (eq message :on))
                                             :view #'choice-view))
             (let ((view (make-headless-view ui)))
               (send-step ui (if to :on :off))
               (list (headless-view-frames view)
                     (multiple-value-list (ui-resync ui nil :view (headless-view-id view)))
                     (ui-tree :run ui)
                     (ui-node-props '("w" "o") :run ui)
                     (ui-node-props '("w" "v" "c") :run ui))))))
    (ok (equal (told t t) (told nil nil)) "on or off, the same is told")
    (ok (equal (told t nil) (told nil t)) "and when it changes")))

(deftest a-choice-in-a-record
  (with-agent-run (ui (fixed-view (lambda (model) (declare (ignore model)) (choice-view t))))
    (make-headless-view ui :id "ada")
    (ui-report-restoration ui "ada" '((("w" "o") :checked nil)
                                      (("w" "v" "l") :selected ("2"))
                                      (("w" "v" "t") :active "b")))
    (ok (null (ui-restoration ui "ada")))
    (ok (= 3 (length (ui-restoration ui "ada" :secrets t))))))

;;; ---- A node that becomes secret after it was mounted ----

(defclass mover () ()
  (:documentation "The model is the last message, a step of MOVER-VIEW."))
(defmethod ui-init ((program mover)) :open)
(defmethod ui-update ((program mover) model message) (declare (ignore model)) message)
(defmethod ui-view-classes ((program mover)) '(:compact))
(defmethod ui-view-as ((program mover) step (class (eql :compact))) (ui-view program step))

(defmethod ui-view ((program mover) step)
  "The things stand in the open; in a vault, two levels below its mark (:HIDDEN); or
there with the mark gone (:UNMARKED)."
  (let ((things (list (text +secret+ :key (run-key "t"))
                      (text-input "p" :label +secret+ :value +secret+ :key (run-key "p"))
                      (checkbox "c" :label "C" :checked t :key (run-key "c"))
                      (kv-list (list (cons "k" +secret+)) :key (run-key "k"))
                      (stack (heading +secret+ :key "h") :key (run-key "s")))))
    (window (list (stack (and (eq step :open) things) :key "open")
                  (stack (stack (and (not (eq step :open)) things) :key "i")
                         :key "vault"
                         :a11y (and (not (eq step :unmarked)) '(:secret t))))
            :key "w")))

(deftest a-node-that-moves-into-a-secret-container
  (dolist (class '(:full :compact))
    (with-agent-run (ui (make-instance 'mover))
      (let* ((view (make-headless-view ui :class class))
             (vault (make-headless-view ui :class class :root '("w" "vault")))
             (start (ui-run-commit ui)))
        (flet ((shown (name prop)
                 (view-value view (list "w" "vault" "i" (run-key name)) prop)))
          (ok (leak-p (headless-view-snapshot view)) "in the open")
          (headless-view-frames view :clear t)
          (send-step ui :hidden)
          (ok (not (leak-p (headless-view-frames view))) "what it is sent as they move")
          (ok (not (leak-p (headless-view-snapshot view))) "what it shows after the move")
          (ok (not (leak-p (headless-view-snapshot vault))) "a view of the vault")
          (ok (null (shown "c" :checked)))
          (send-step ui :unmarked)
          (ok (equal +secret+ (shown "t" :string)) "told again when the mark goes")
          (ok (equal +secret+ (shown "p" :label)))
          (ok (equal +secret+ (shown "p" :value)) "what is in a field too (#78)")
          (headless-view-frames view :clear t)
          (send-step ui :hidden)
          (ok (not (leak-p (headless-view-frames view))) "the mark comes back")
          (ok (not (leak-p (headless-view-snapshot view))))
          (ok (not (leak-p (headless-view-snapshot vault))))
          (ok (not (leak-p (multiple-value-list
                            (ui-resync ui start :view (headless-view-id view)))))
              "the commits kept"))))))

(deftest no-record-tells-the-length-of-a-secret
  ;; #81: a caret mostly stands at the end of what was typed
  (with-agent-run (ui (make-instance 'mover))
    (let* ((ada (make-headless-view ui :id "ada"))
           (bo (make-headless-view ui :id "bo"))
           (path (list "w" "vault" "i" (run-key "p")))
           (told (list (list path :focus t))))
      (flet ((note (path)
               (ui-report-restoration
                ui "ada" (list (list path :caret 7731 :selection '(0 7731) :scroll 7731
                                          :lines 7731 :focus t))))
             (length-p (thing) (search "7731" (prin1-to-string thing))))
        (note (list "w" "open" (run-key "p")))
        (ok (length-p (ui-restoration ui "ada")) "in the open it is told")
        (send-step ui :hidden)
        (ok (equal told (ui-restoration ui "ada")) "noted before the field moved in")
        (note path)
        (ok (equal told (ui-restoration ui "ada")) "noted there")
        (ok (length-p (ui-restoration ui "ada" :secrets t)) "the program has it")
        (ok (equal told (ui-hand-off ui "ada" "bo")))
        (ok (equal told (headless-view-restoration bo)))
        (headless-view-drop ada)
        (headless-view-return ada)
        (ok (equal told (headless-view-restoration ada)) "not even back to the view it is from")))))

(deftest a-view-below-the-mark-is-told-of-it
  ;; the mark is above the root of the view: its fields say it themselves
  (with-agent-run (ui (secret-run-view
                       (stack (stack (text-input "p" :label "P" :value +secret+ :key "p"
                                                     :a11y '(:label "Pin" :description "x"))
                                     :key "i")
                              :key "v" :a11y '(:secret t))))
    (let ((view (make-headless-view ui :root '("w" "v" "i"))))
      (ok (equal '(:secret t :label "Pin") (view-value view '("i" "p") :a11y)))
      (ok (null (view-value view '("i" "p") :label))))))

;;; ---- The question of a backend ----

(defclass asking-backend (headless-backend)
  ((run :initform nil :accessor asking-run)
   (answers :initform '() :accessor asking-answers)))

(defmethod backend-start :before ((backend asking-backend) run)
  (setf (asking-run backend) run))

(defmethod backend-create :after ((backend asking-backend) handle node props)
  (declare (ignore props))
  (push (list (node-key node) (ui-node-secrecy (asking-run backend) handle))
        (asking-answers backend)))

(deftest a-backend-asks-whether-a-node-is-secret
  (let ((backend (make-instance 'asking-backend)))
    (with-agent-run (ui (make-program
                         :model nil
                         :update (lambda (model message) (declare (ignore model)) message)
                         :view (lambda (marked)
                                 (window (list (stack (stack (text "x" :key "x") :key "i")
                                                      :key "v" :a11y (and marked '(:secret t)))
                                               (text-input "p" :label "P" :key "p"
                                                               :a11y '(:secret t)))
                                         :key "w")))
                      :backend backend)
      (flet ((secrecy (&rest path) (ui-node-secrecy ui (ui-handle ui path))))
        (ok (equal '("p" :own) (assoc "p" (asking-answers backend) :test #'equal))
            "inside the op")
        (ok (null (secrecy "w" "v" "i" "x")))
        (ok (eq :own (secrecy "w" "p")))
        (let ((x (ui-handle ui '("w" "v" "i" "x"))))
          (send-step ui t)
          (ok (eq :own (secrecy "w" "v")))
          (ok (eq :inside (secrecy "w" "v" "i")))
          (ok (eq :inside (ui-node-secrecy ui x)) "two below")
          (ok (null (secrecy "w")))
          (ok (null (ui-node-secrecy ui 0)) "the application")
          (ok (eq :inside (ui-node-secrecy ui 4711)) "a handle it does not know")
          (ok (eq :redacted (ui-told-prop ui x :string "x")))
          (ok (null (ui-told-prop ui x :string nil)))
          (let ((p (ui-handle ui '("w" "p"))))
            (ok (equal "P" (ui-told-prop ui p :label "P")))
            (ok (eq :redacted (ui-told-prop ui p :value "v")))
            (ok (eq :redacted (ui-told-prop ui p :checked nil)))
            (ok (eq t (ui-told-prop ui p :enabled t))))
          (ok (equal "W" (ui-told-prop ui (ui-handle ui '("w")) :title "W"))))))))
