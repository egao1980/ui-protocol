(in-package #:ui-protocol/tests)

;;; drawing-view-test (ui-protocol#106): the props and events of DRAWING-VIEW, and what an
;;; agent, a view and a condition are told of a drawing.

(defun dv-square (&optional (size 10))
  (list (canvas:draw-rect 0 0 size size '(:rgba 1 2 3 1))))

(defun dv-program (view)
  "The model is (:log MESSAGES :args ARGUMENTS); (:set . PLIST) changes the arguments that
VIEW, a function, is called with."
  (make-program :model (list :log '() :args '())
                :update (lambda (model message)
                          (if (eq (first message) :set)
                              (list :log (getf model :log) :args (rest message))
                              (list :log (cons message (getf model :log))
                                    :args (getf model :args))))
                :view (lambda (model) (in-window (apply view (getf model :args))))))

(defun dv-set (run &rest args)
  "Give the view ARGS -> the props the commit set, or :NO-COMMIT."
  (let ((commit (ui-run-commit run)))
    (ui-send (cons :set args) run)
    (ui-step run)
    (if (= commit (ui-run-commit run))
        :no-commit
        (loop for op in (nth-value 1 (ui-resync run commit))
              when (eq (first op) :set) collect (third op)))))

(deftest dv-props
  (ok (equal (node-props (drawing-view)) (node-props (drawing-view :pointer-rate 60)))
      "without arguments it has the props it had; the default rate is not written")
  (let ((node (drawing-view :draw-list (dv-square) :width 40 :height 30 :pointer-rate 10
                            :on-pointer :p :on-key '(:k 1))))
    (ok (equal (last (node-props node) 6)
               (list (cons :draw-list (dv-square)) '(:width . 40) '(:height . 30)
                     '(:pointer-rate . 10) '(:on-pointer . :p) '(:on-key :k 1))))
    (ok (eq :p (node-handler node :pointer)))
    (ok (equal '(:k 1) (node-handler node :key)))))

(deftest dv-refused-arguments
  (flet ((reason (&rest args)
           (handler-case (progn (apply #'drawing-view args) nil)
             (ui-tree-error (e) (ui-error-reason e)))))
    (ok (eq :width (reason :width -1)))
    (ok (eq :width (reason :width "40")))
    (ok (eq :height (reason :height :all)))
    (ok (eq :pointer-rate (reason :pointer-rate 0)))
    (ok (eq :pointer-rate (reason :pointer-rate nil)))
    (ok (eq :handler (reason :on-pointer #'car)))
    (ok (eq :handler (reason :on-key #'car)))
    (ok (null (reason :width 0 :height 1/2 :pointer-rate 0.5)))))

(deftest dv-an-unchanged-list-sends-no-op
  (with-agent-run (ui (dv-program (lambda (&key (size 10) (height 5) version)
                                    (drawing-view :key "d" :draw-list (dv-square size)
                                                  :height height :draw-version version))))
    (ok (eq :no-commit (dv-set ui :size 10)) "an equal list")
    (ok (equal '(:draw-list) (dv-set ui :size 20)))
    (ok (eq :no-commit (dv-set ui :size 20 :version 1)))
    (ok (eq :no-commit (dv-set ui :size 30 :version 1))
        "the same :draw-version: the list is taken as unchanged")
    (ok (equal '(:height) (dv-set ui :size 30 :version 1 :height 9)) "the other props are not")
    (ok (equal '(:draw-list) (dv-set ui :size 40 :version 2 :height 9)))
    (ok (equal (dv-square 40) (snap-prop ui '("w" "d") :draw-list)))
    (ok (eq :absent (getf (ui-node-props '("w" "d") :run ui) :draw-version :absent))
        "the version stays between the program and the reconciler")))

(deftest dv-a-list-that-is-none
  (dolist (list (list '((:nonsense)) (list (canvas:draw-save)) 3))
    (let ((e (handler-case
                 (with-agent-run (ui (dv-program (lambda () (drawing-view :key "d" :draw-list list))))
                   nil)
               (ui-backend-error (e) e))))
      (ok (typep (and e (ui-error-cause e)) 'canvas:invalid-draw-list) (format nil "~S" list)))))

(deftest dv-events
  (with-agent-run (ui (dv-program (lambda (&key (enabled t))
                                    (drawing-view :key "d" :draw-list (dv-square) :enabled enabled
                                                  :on-pointer '(:p 1) :on-key :k))))
    (ui-fire ui '("w" "d") :pointer :down 5 11 :left '(:shift))
    (ui-fire ui '("w" "d") :pointer :move 180 -3 nil nil)
    (ui-fire ui '("w" "d") :pointer :up 180 -3 :left nil)
    (ui-fire ui '("w" "d") :key :press "Ctrl+K")
    (ui-step ui)
    (ok (equal '((:p 1 :down 5 11 :left (:shift)) (:p 1 :move 180 -3 nil nil)
                 (:p 1 :up 180 -3 :left nil) (:k :press "Ctrl+K"))
               (reverse (getf (ui-model ui) :log))))
    (dv-set ui :enabled nil)
    (ok (null (ui-fire ui '("w" "d") :pointer :down 1 1 :left nil)) "disabled")))

(deftest dv-press-leave-reaches-a-disabled-or-hidden-drawing
  (dolist (prop '(:enabled :visible))
    (with-agent-run (ui (dv-program (lambda (&key (enabled t) (visible t))
                                      (drawing-view :key "d" :draw-list (dv-square)
                                                    :enabled enabled :visible visible
                                                    :on-pointer '(:p 1)))))
      (ok (equal '(:p 1 :down 5 11 :left (:shift))
                 (ui-fire ui '("w" "d") :pointer :down 5 11 :left '(:shift))))
      (dv-set ui prop nil)
      (ok (equal '(:p 1 :leave 7 5 nil nil)
                 (ui-fire ui '("w" "d") :pointer :leave 7 5 nil nil))
          (string prop))
      (ok (null (ui-fire ui '("w" "d") :pointer :move 8 5 nil nil))
          "other events stay dropped")
      (ok (null (ui-fire ui '("w" "d") :pointer :leave 7 5 nil nil))
          "the press ended with the leave")))
  (with-agent-run (ui (dv-program (lambda (&key (enabled t))
                                    (drawing-view :key "d" :draw-list (dv-square)
                                                  :enabled enabled
                                                  :on-pointer '(:p 1)))))
    (dv-set ui :enabled nil)
    (ok (null (ui-fire ui '("w" "d") :pointer :leave 7 5 nil nil))
        "a leave with no press stays dropped")))

(deftest dv-for-an-agent
  (with-agent-run (ui (dv-program (lambda (&key keys)
                                    (drawing-view :key "d" :draw-list (dv-square) :height 30
                                                  :a11y '(:label "A plan") :on-pointer :p
                                                  :on-key (and keys :k)))))
    (let ((node (un-node ui "w" "d")))
      (ok (eq :image (getf node :role)))
      (ok (equal "A plan" (getf node :name)))
      (ok (null (getf node :actions)))
      (ok (not (search "RGBA" (prin1-to-string node))) "the tree has no draw list"))
    (ok (eq :no-handler (un-reason (lambda () (ui-act '("w" "d") :focus :run ui)))))
    (dv-set ui :keys t)
    (ok (equal '(:focus) (getf (un-node ui "w" "d") :actions)) "it takes keys: it takes the focus")
    (ui-act '("w" "d") :focus :run ui)
    (ok (eql (ui-handle ui '("w" "d")) (headless-focus (ui-run-backend ui))))))

(deftest dv-lint
  (flet ((kinds (&rest args)
           (mapcar (lambda (v) (getf v :kind))
                   (a11y-violations (in-window (apply #'drawing-view :key "d" args))))))
    (ok (equal '(:unnamed-image) (kinds :draw-list (dv-square))))
    (ok (null (kinds :a11y '(:label "A plan"))))
    (ok (null (kinds :a11y '(:hidden t))))))

(defun dv-secret-list (&optional bad)
  (append (list (canvas:draw-text "hunter2" 1 9 (canvas:make-text-style)))
          (and bad (list '(:rect 1 2 3 "hunter2" nil)))))

(defun dv-secret-view (where bad)
  (stack (list (drawing-view :key "d" :draw-list (dv-secret-list bad) :height 4321
                             :on-pointer :p :on-key :k
                             :a11y (and (eq where :own) '(:secret t))))
         :key "s" :a11y (and (eq where :above) '(:secret t))))

(deftest-parametrize dv-secret ((where) (:own) (:above))
  (un-with-run (run (dv-program (lambda (&key bad) (dv-secret-view where bad))))
    (ui-attach-view run :id :phone)
    (let ((path '("w" "s" "d")))
      (flet ((clean-p (object)
               (let ((text (prin1-to-string object)))
                 (not (or (search "hunter2" text) (search "4321" text))))))
        (ok (clean-p (ui-tree :run run)))
        (ok (eq :image (getf (un-node run "w" "s" "d") :role)))
        (ok (clean-p (ui-node-props path :run run)))
        (ok (eq :redacted (getf (ui-node-props path :run run) :draw-list)))
        (ok (clean-p (multiple-value-list (ui-resync run 0 :view :phone))) "what a view is sent")
        (ok (equal (dv-secret-list) (snap-prop run path :draw-list)) "the display has it")
        (ui-fire run path :pointer :down 1234 1 :left nil)
        (ui-step run)
        (ok (equal '((:p :down 1234 1 :left nil)) (getf (ui-model run) :log)))
        (ok (not (search "1234" (prin1-to-string (list (ui-tree :run run) (ui-act-log :run run)
                                                       (ui-facts run)
                                                       (multiple-value-list
                                                        (ui-changes-since 0 :run run))))))
            "where it was pressed is not told")
        (ui-send '(:set :bad t) run)
        (let ((e (handler-case (progn (ui-step run) nil) (ui-backend-error (e) e))))
          (ok (and e (clean-p (princ-to-string e))) "nor is the drawing in the report of a bad list"))))))
