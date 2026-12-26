(in-package #:ui-protocol/tests)

;;; reconcile-scale-test: a commit costs time linear in the siblings of a
;;; parent (slice UL, ui-protocol#29; brief: "UL contract", "The reconciler
;;; is linear"). Each case times one size and eight times that size and pins
;;; the ratio. Linear work gives about 8, the 0.5.0 reconciler 30 to 60.
;;; The times are the least of several rounds on this thread: no sleep, no
;;; clock but the run time of the calls.

(defparameter +scale-small+ 200)
(defparameter +scale-factor+ 8)
(defparameter +scale-bound+ 16
  "The largest ratio a linear reconciler is allowed between the two sizes.")

(defparameter +scale-round+ 1/20 "How long a round of LEAST-SECONDS runs, in seconds.")

(defun many-inputs (n tick &optional (first 0))
  "A window of a text and N keyed text inputs, the keys FIRST and up."
  (window (cons (text (format nil "~D" tick) :key "tick")
                (loop for i from first below (+ first n)
                      collect (text-input (format nil "f~D" i) :key i)))
          :key "w"))

(defun least-seconds (rounds thunk)
  "The least real time of a call of THUNK over ROUNDS rounds, in seconds. A round
repeats the call for +SCALE-ROUND+ seconds: GET-INTERNAL-REAL-TIME moves once a
millisecond on Linux, and one call can take less (ui-protocol#63)."
  (let ((units (* +scale-round+ internal-time-units-per-second)))
    (loop repeat rounds
          minimize (let ((start (get-internal-real-time))
                         (calls 0)
                         (elapsed 0))
                     (loop while (< elapsed units)
                           do (funcall thunk)
                              (incf calls)
                              (setf elapsed (- (get-internal-real-time) start)))
                     (/ elapsed calls (float internal-time-units-per-second 1d0))))))

(defun scale-ratio (time-of)
  "(funcall TIME-OF n) at the large size over the small one."
  (let ((small (funcall time-of +scale-small+))
        (large (funcall time-of (* +scale-factor+ +scale-small+))))
    (/ large small)))

(defun commit-seconds (n)
  "One commit of a headless run: a message, the view, the reconcile, the ops."
  (let ((ui (make-headless-ui
             (make-program :model 0
                           :update (lambda (model message) (declare (ignore message)) (1+ model))
                           :view (lambda (model) (many-inputs n model))))))
    (unwind-protect
         (least-seconds 5 (lambda ()
                            (dotimes (i 5)
                              (ui-send :tick ui)
                              (ui-step ui))))
      (ui-stop ui))))

(defun reconcile-seconds (n)
  "RECONCILE alone: one prop changes among N siblings."
  (let ((mirror (mirror-of (many-inputs n 0)))
        (tree (many-inputs n 1)))
    (least-seconds 5 (lambda () (dotimes (i 5) (reconcile mirror tree))))))

(defun shift-seconds (n)
  "RECONCILE alone: eight siblings leave at the front, eight arrive at the end."
  (let ((mirror (mirror-of (many-inputs n 0)))
        (tree (many-inputs n 0 8)))
    (least-seconds 5 (lambda () (dotimes (i 5) (reconcile mirror tree))))))

(deftest short-call-has-a-time
  (ok (plusp (least-seconds 1 (lambda () nil)))
      "a call shorter than a step of the clock is not measured as 0"))

(deftest commit-time-is-linear-in-siblings
  (let ((ratio (scale-ratio #'commit-seconds)))
    (ok (< ratio +scale-bound+)
        (format nil "a commit among ~D siblings costs ~,1F times one among ~D (linear: ~D)"
                (* +scale-factor+ +scale-small+) ratio +scale-small+ +scale-factor+))))

(deftest reconcile-time-is-linear-in-siblings
  (let ((ratio (scale-ratio #'reconcile-seconds)))
    (ok (< ratio +scale-bound+)
        (format nil "one changed prop: ~,1F times the time for ~D times the siblings"
                ratio +scale-factor+))))

(deftest window-shift-is-linear-in-siblings
  (let ((ratio (scale-ratio #'shift-seconds)))
    (ok (< ratio +scale-bound+)
        (format nil "eight out, eight in: ~,1F times the time for ~D times the siblings"
                ratio +scale-factor+))))

;;; The ops do not change with the size: these two hold on 0.5.0 too and keep
;;; the linear reconciler to the same op order.

(deftest many-siblings-same-ops
  (let* ((n 50)
         (row (lambda (i) (text (format nil "r~D" i) :key i)))
         (old (mirror-of (window (loop for i below n collect (funcall row i)) :key "w")))
         (rotated (window (append (loop for i from 1 below n collect (funcall row i))
                                  (list (funcall row 0)))
                          :key "w")))
    ;; window 1, row i is handle i+2; the first row stays where L[i] looks, so
    ;; every other row moves in front of it, in order
    (ok (equal (loop for i from 1 below n
                     collect (list :remove 1 (+ i 2))
                     collect (list :insert 1 (+ i 2) (1- i)))
               (reconcile old rotated)))
    (testing "removals first, in old order, then the new ones where they stand"
      (let ((ops (reconcile old (window (append (loop for i from 2 below n by 2
                                                      collect (funcall row i))
                                                (list (funcall row n)))
                                        :key "w"))))
        (ok (equal (loop for i from 0 below n
                         unless (and (evenp i) (>= i 2))
                           collect (list :remove 1 (+ i 2))
                           and collect (list :destroy (+ i 2)))
                   (butlast ops 2)))
        (ok (equal (list (list :create (+ n 2) 'text (props 'text :string (format nil "r~D" n)))
                         (list :insert 1 (+ n 2) (1- (floor n 2))))
                   (last ops 2)))))))

(deftest many-siblings-same-duplicate
  (let* ((keys (loop for i below 30
                     collect (case i ((0 29) "a") ((5 6) "b") (t i))))
         (tree (window (loop for key in keys collect (text "x" :key key)) :key "w")))
    (ok (equal "a"
               (handler-case (progn (setf *ul-sink* (reconcile nil tree)) :no-error)
                 (ui-duplicate-key (c) (ui-error-key c))))
        "the first key, in sibling order, that another sibling has")
    (ok (= (* 2 31)
           (length (handler-bind ((ui-duplicate-key
                                    (lambda (c)
                                      (declare (ignore c))
                                      (invoke-restart 'use-positions))))
                     (reconcile nil tree))))
        "USE-POSITIONS: every sibling mounted")))
