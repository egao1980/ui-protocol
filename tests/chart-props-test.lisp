(in-package #:ui-protocol/tests)

;;; What a chart has arrives in its props (0.27.0, ui-protocol#117): a backend that
;;; makes the chart again from them draws the same picture, and one that cannot draw
;;; an option refuses the node.

(defun cp-axis (plist)
  (and plist (apply #'canvas:make-axis plist)))

(defun cp-chart-again (node)
  "The canvas chart that NODE's props describe, made as a backend makes it."
  (let ((props (loop for (key . value) in (node-props node)
                     collect key collect value)))
    (destructuring-bind (&key kind title description legend width height bins series
                              x-axis y-axis color-axis (orientation :vertical)
                              value-labels value-lines &allow-other-keys)
        props
      (canvas:make-chart
       kind
       :series (loop for plist in series
                     collect (destructuring-bind (&key name points color labels mark
                                                       (markers :auto))
                                 plist
                               (canvas:make-series name points :color color :labels labels
                                                               :mark mark :markers markers)))
       :x-axis (cp-axis x-axis) :y-axis (cp-axis y-axis) :color-axis (cp-axis color-axis)
       :title title :description description :legend legend :width width :height height
       :bins bins :orientation orientation :value-labels value-labels
       :value-lines value-lines))))

(defun cp-bars (&rest args)
  (apply #'chart :bar :series (list (canvas:make-series "s" '(("a" . 1) ("b" . 3)))) args))

(defun cp-charts ()
  "(LABEL NODE) for each kind and each option."
  (let ((numbers (list (canvas:make-series "s" '((0 . 1) (1 . 4) (2 . 2)))))
        (names '(("a" . 1) ("b" . 3))))
    `(("line" ,(chart :line :series numbers))
      ("scatter" ,(chart :scatter :series numbers))
      ("bar" ,(cp-bars))
      ("stacked" ,(chart :stacked-bar :series (list (canvas:make-series "s" names)
                                                    (canvas:make-series "t" names))))
      ("box" ,(chart :box :series (list (canvas:make-series "s" '(("a" 1 2 3 9))))))
      ("histogram" ,(chart :histogram :bins 3 :series (list (canvas:make-series "s" '(1 2 2 5)))))
      ("heatmap" ,(chart :heatmap :series (list (canvas:make-series
                                                 "s" '((("a" . "x") . 1) (("b" . "x") . 5))))))
      ("a colour axis" ,(chart :heatmap :color-axis (canvas:make-axis :min 0 :max 20 :label "C")
                               :series (list (canvas:make-series
                                              "s" '((("a" . "x") . 1) (("b" . "x") . 5))))))
      ("horizontal" ,(cp-bars :orientation :horizontal))
      ("horizontal, a height" ,(cp-bars :orientation :horizontal :height 300))
      ("value labels" ,(cp-bars :value-labels t))
      ("value lines" ,(cp-bars :value-lines t))
      ("marks" ,(chart :line :series (list (canvas:make-series "s" '((0 . 1) (1 . 4)) :mark :area)
                                           (canvas:make-series "t" '((0 . 2) (1 . 1))
                                                               :markers nil))))
      ("a format" ,(chart :line :series numbers
                                :x-axis (canvas:make-axis :format "~D s")
                                :y-axis (canvas:make-axis :format (lambda (v) (format nil "~D!" v))))))))

(deftest chart-props-make-the-same-picture
  (loop for (label node) in (cp-charts)
        do (ok (equal (canvas:chart-draw-list node)
                      (canvas:chart-draw-list (cp-chart-again node)))
               label)))

(deftest chart-props-of-a-canvas-chart
  (let ((plain (canvas:make-chart :bar :orientation :horizontal :value-labels t
                                       :series (list (canvas:make-series "s" '(("a" . 1)))))))
    (ok (equal (canvas:chart-draw-list plain) (canvas:chart-draw-list (cp-chart-again plain))))))

(deftest chart-height-of-rows
  (let ((series (list (canvas:make-series "s" (loop for i below 30 collect (cons (princ-to-string i) i))))))
    (ok (= (canvas:chart-height (canvas:make-chart :bar :orientation :horizontal :series series))
           (canvas:chart-height (chart :bar :orientation :horizontal :series series)))
        "without :HEIGHT it is as high as its rows need, as canvas's")
    (ok (= 360 (canvas:chart-height (chart :bar :series series))))))

;;; Default options give the props of before: frozen trees do not change.
(deftest chart-props-at-the-defaults
  (let ((keys (mapcar #'car (node-props (cp-bars)))))
    (ok (equal '(:kind :title :description :legend :width :height :bins :series :x-axis :y-axis)
               (subseq keys 0 10)))
    (ok (null (intersection '(:orientation :value-labels :value-lines :color-axis) keys))))
  (let ((props (node-props (cp-bars))))
    (ok (equal '((:name "s" :points (("a" . 1) ("b" . 3)) :color nil :labels nil))
               (cdr (assoc :series props))))
    (ok (equal '(:label nil :scale :linear :min nil :max nil :ticks nil)
               (cdr (assoc :x-axis props))))))

;;; The list of props cannot go stale in silence: every reader canvas exports for a
;;; chart, a series or an axis is known here, as a prop or as something worked out.
(defun cp-readers (prefix object)
  "The generic functions canvas exports under PREFIX that take OBJECT, as keywords."
  (let ((found '()))
    (do-external-symbols (symbol '#:canvas-protocol (sort found #'string<))
      (let ((name (symbol-name symbol)))
        (when (and (eql 0 (search prefix name)) (fboundp symbol)
                   (typep (fdefinition symbol) 'generic-function)
                   (handler-case (progn (funcall symbol object) t) (error () nil)))
          (push (intern (subseq name (length prefix)) :keyword) found))))))

(deftest chart-props-know-every-reader
  (let* ((axis (canvas:make-axis :format "~D"))
         (series (canvas:make-series "s" '(("a" . 1)) :color "red" :markers nil))
         (node (chart :bar :series (list series) :x-axis axis :orientation :horizontal
                           :value-labels t :value-lines t
                           :color-axis (canvas:make-axis :max 1)))
         (line (chart :line :series (list (canvas:make-series "s" '((0 . 1)) :mark :area
                                                                             :markers nil))))
         (props (node-props node)))
    (flet ((plist-keys (plist) (loop for key in plist by #'cddr collect key)))
      (ok (null (set-difference (cp-readers "CHART-" node) (mapcar #'car props))))
      (ok (null (set-difference (cp-readers "SERIES-" series)
                                (plist-keys (first (cdr (assoc :series (node-props line))))))))
      (ok (null (set-difference (cp-readers "AXIS-" axis)
                                (plist-keys (cdr (assoc :x-axis props)))))))))

;;; A backend says what it draws: :CHARTS of BACKEND-CAPABILITIES, in the words of
;;; CANVAS:CHART-BACKEND-CAPABILITIES.
(defun cp-program (&rest chart-args)
  (fixed-view (lambda (m) (declare (ignore m))
                (window (list (apply #'cp-bars :key "c" chart-args)) :key "w"))))

(deftest chart-option-a-backend-cannot-draw
  (loop for (args word) in '(((:orientation :horizontal) :horizontal-bars)
                             ((:value-labels t) :value-labels)
                             ((:value-lines t) :value-lines))
        for program = (apply #'cp-program args)
        do (let ((text (handler-case (progn (mount program :capabilities '(:tray t)) nil)
                         (ui-unsupported-node (c) (princ-to-string c)))))
             (ok (and text (search (format nil "~S" word) text)) "refused, and the report names it"))
           (ok (typep (mount program :capabilities (list :charts (list word))) 'ui-run)
               "a backend that says it draws it gets the node"))
  (ok (typep (mount (cp-program) :capabilities '()) 'ui-run) "a plain chart needs nothing")
  (ok (typep (mount (cp-program :orientation :horizontal :value-labels t :value-lines t)) 'ui-run)
      "the headless backend has them all"))

(deftest chart-option-restarts
  (let ((run (handler-bind ((ui-unsupported-node
                              (lambda (c) (declare (ignore c)) (invoke-restart 'use-placeholder))))
               (mount (cp-program :orientation :horizontal) :capabilities '()))))
    (ok (eq 'text (snap-class (snap run "w" "c"))))))

;;; An option that goes back to its default is told with the default, as the extension
;;; props are.
(deftest chart-option-changes
  (let* ((run (mount (make-program
                      :model :horizontal
                      :update (lambda (m msg) (declare (ignore m)) (values msg nil))
                      :view (lambda (m)
                              (window (list (cp-bars :key "c" :height 200 :orientation m
                                                     :value-labels (eq m :horizontal)))
                                      :key "w")))))
         (path '("w" "c")))
    (ok (eq :horizontal (snap-prop run path :orientation)))
    (ok (eq t (snap-prop run path :value-labels)))
    (ui-send :vertical run)
    (ui-run-step run)
    (ok (eq :vertical (snap-prop run path :orientation)))
    (ok (null (snap-prop run path :value-labels)))
    (ui-send :horizontal run)
    (ui-run-step run)
    (ok (eq :horizontal (snap-prop run path :orientation)))))

(defclass cp-own-chart (chart) ())

(deftest chart-class-of-a-program
  (let ((series (list (canvas:make-series "s" '(("a" . 1))))))
    (ok (equal (node-props (chart :bar :series series :value-labels t))
               (node-props (make-instance 'cp-own-chart :kind :bar :series series :value-labels t))))))
