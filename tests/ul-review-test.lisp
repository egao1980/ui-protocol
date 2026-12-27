(in-package #:ui-protocol/tests)

;;; ul-review-test: what the review of slice UL found and no sealed suite
;;; covered (.team-solve/review.md; brief: "UL contract", "Tests (slice UL,
;;; headless)").
;;;   F1  the headless backend, and a headless view, apply the ops of a commit
;;;       in time linear in the ops: a first mount of N siblings is pinned by
;;;       a ratio between two sizes, as reconcile-scale-test does, and the
;;;       order every reader sees is pinned beside it.
;;;   F2  a restoration entry of a mover below another mover gets that
;;;       mover's new path.
;;;   F3  a revalidation decides again only the chooses whose :DEPENDS covers
;;;       the changed fact.
;;;   The lint: A11Y-VIOLATIONS walks every alternative of a CHOOSE.

;;; ---- F1 ----

(defparameter +mount-small+ 800
  "The small size of the mount cases; the large one is +SCALE-FACTOR+ times it.
At 200 siblings the quadratic part of 0.6.0 before the fix was still hidden
behind the linear one.")

(defun keyed-rows (keys)
  "A window \"w\" of one keyed text per element of KEYS."
  (window (loop for key in keys collect (text (format nil "r~A" key) :key key))
          :key "w"))

(defun row-keys (n)
  (loop for i below n collect i))

(defun mount-seconds (n)
  "The first mount of a window of N keyed children through the headless backend. TREES-OF
mounts are alive together, and the time is that of one (see SCALE-RATIO)."
  (let ((keys (row-keys n))
        (count (trees-of n +mount-small+)))
    (/ (least-seconds 5 (lambda ()
                          (mapc #'ui-stop
                                (loop repeat count
                                      collect (make-headless-ui
                                               (fixed-view (lambda (model)
                                                             (declare (ignore model))
                                                             (keyed-rows keys))))))))
       count)))

(defun review-rows-program ()
  "The model is the list of row keys; a message is the next model."
  (make-program :model '()
                :update (lambda (model message) (declare (ignore model)) message)
                :view #'keyed-rows))

(defun followed-mount-seconds (n)
  "One commit that mounts N keyed children under a window, with a connected
headless view that takes the commit as a frame. Timed once per run: a second
call with the same keys would change nothing (ui-protocol#63). The time is that of one of
TREES-OF runs (see SCALE-RATIO)."
  (let ((keys (row-keys n))
        (count (trees-of n +mount-small+)))
    (loop repeat 5
          minimize (let ((uis (loop repeat count collect (make-headless-ui (review-rows-program)))))
                     (unwind-protect
                          (progn (dolist (ui uis) (make-headless-view ui :id "v"))
                            (let ((start (get-internal-real-time)))
                              (dolist (ui uis)
                                (ui-send keys ui)
                                (ui-step ui))
                              (/ (- (get-internal-real-time) start)
                                 count
                                 (float internal-time-units-per-second 1d0))))
                       (mapc #'ui-stop uis))))))

(defun mount-ratio (time-of)
  (scale-ratio time-of +mount-small+))

(deftest first-mount-is-linear-in-siblings
  (let ((ratio (mount-ratio #'mount-seconds)))
    (ok (< ratio +scale-bound+)
        (format nil "a first mount of ~D siblings costs ~,1F times one of ~D (linear: ~D)"
                (* +scale-factor+ +mount-small+) ratio +mount-small+ +scale-factor+))))

(deftest followed-mount-is-linear-in-siblings
  (let ((ratio (mount-ratio #'followed-mount-seconds)))
    (ok (< ratio +scale-bound+)
        (format nil "a commit of ~D inserts that a view follows costs ~,1F times one of ~D (linear: ~D)"
                (* +scale-factor+ +mount-small+) ratio +mount-small+ +scale-factor+))))

(deftest child-order-after-inserts-and-removes
  (let* ((ui (make-headless-ui (review-rows-program)))
         (view (make-headless-view ui :id "v")))
    (unwind-protect
         (dolist (keys '((0 1 2 3 4 5 6 7)             ; appended one by one
                         (0 1 a b c 2 3 4 5 6 7)       ; a run in the middle
                         (x y 0 1 a b c 2 3 4 5 6 7 z) ; the front and the end
                         (x 0 a c 2 4 6 z)             ; removals, in order
                         (z 6 4 2 c a 0 x)             ; every child moves
                         (z 6 n 4 2 m c a 0)           ; the last one leaves, two arrive
                         (6)                           ; all but one
                         ()
                         (p q r)))                     ; into an empty parent again
           (send-step ui keys)
           (ok (equal keys (child-keys ui "w"))
               (format nil "the backend's tree has ~S" keys))
           (ok (equal keys
                      (mapcar #'snap-key
                              (snap-children (find-snapshot (headless-view-snapshot view)
                                                            '("w")))))
               (format nil "the view's tree has ~S" keys)))
      (ui-stop ui))))

;;; ---- F2 ----

(defun nest-view (model)
  "MODEL :nested: w/a/@A/@B. Else: w/b/@A and w/c/@B (both move, B out of A)."
  (let ((inner (text-input "body" :key (run-key "B"))))
    (window (if (eq model :nested)
                (list (stack (list (stack (list inner) :key (run-key "A"))) :key "a")
                      (stack nil :key "b")
                      (stack nil :key "c"))
                (list (stack nil :key "a")
                      (stack (list (stack nil :key (run-key "A"))) :key "b")
                      (stack (list inner) :key "c")))
            :key "w")))

(defparameter +nest-a+ '("w" "a" (:run-key "A")))
(defparameter +nest-b+ '("w" "a" (:run-key "A") (:run-key "B")))

(deftest record-follows-a-mover-inside-a-mover
  (with-agent-run (ui (make-program :model :nested
                                    :update (lambda (model message)
                                              (declare (ignore model))
                                              message)
                                    :view #'nest-view))
    (ok (equal +nest-b+ (ui-run-key-path "B" :run ui)))
    (ui-report-restoration ui :display
                           (list (list* +nest-a+ '(:scroll 1))
                                 (list* +nest-b+ '(:caret 2))
                                 (list* (append +nest-b+ '("inner")) '(:open t))
                                 (list* (append +nest-a+ '("side")) '(:scroll 4))
                                 (list* '("w" "a") '(:scroll 9))))
    (send-step ui :apart)
    (let ((a (ui-run-key-path "A" :run ui))
          (b (ui-run-key-path "B" :run ui)))
      (ok (equal '("w" "b" (:run-key "A")) a))
      (ok (equal '("w" "c" (:run-key "B")) b))
      (ok (equal (list (list* a '(:scroll 1))
                       (list* b '(:caret 2))
                       (list* (append b '("inner")) '(:open t))
                       (list* (append a '("side")) '(:scroll 4))
                       (list* '("w" "a") '(:scroll 9)))
                 (ui-restoration ui :display))
          "an entry follows the innermost mover at or above it"))))

;;; ---- F3 ----

(defun two-chooses (model)
  "\"a\" reads the view fact :width (through :wide); \"b\" reads (:commit 1),
a fact the first commit writes after it decided."
  (declare (ignore model))
  (window (list (choose (list (alternative (text "wide") :when '(:wide ?view) :name :wide)
                              (alternative (text "narrow") :name :narrow))
                        :key "a")
                (choose (list (alternative (text "late") :when '(:commit 1) :name :late)
                              (alternative (text "early") :name :early))
                        :key "b"))
          :key "w"))

(deftest revalidation-decides-only-the-chooses-that-read-the-fact
  (with-layout (ui (make-program :view #'two-chooses))
    (flet ((chosen ()
             (mapcar (lambda (choice) (getf choice :chosen)) (ui-choices :run ui))))
      (ok (equal '(:narrow :early) (chosen)) "the first mount decides before commit 1")
      (ok (equal '((:commit)) (getf (second (ui-choices :run ui)) :depends)))
      (let ((commit (ui-run-commit ui)))
        (ui-set-view-fact ui :display :width 800)
        (ok (= (1+ commit) (ui-run-commit ui)) "the width changes the choice of \"a\"")
        (ok (equal '(:wide :early) (chosen))
            "\"b\" does not read the width: it is not decided again")
        (ok (equal "early" (snap-prop ui '("w" "b") :string)))))))

;;; ---- the lint ----

(deftest a11y-lint-walks-every-alternative
  (flet ((lint (&rest alternatives)
           (a11y-violations (window (list (text "t" :key "t")
                                          (choose alternatives :key "c")
                                          (button "" :key "after"))
                                    :key "w"))))
    (ok (equal '((:kind :unnamed :key-path ("w" "c"))
                 (:kind :unnamed :key-path ("w" "after")))
               (lint (alternative (button "Save") :when '(:wide ?view) :name :wide)
                     (alternative (button "") :name :narrow)))
        "the second alternative's node, at the key path it would be mounted at")
    (ok (equal '((:kind :unnamed :key-path ("w" "c" "deep"))
                 (:kind :unnamed :key-path ("w" "c"))
                 (:kind :unnamed :key-path ("w" "after")))
               (lint (alternative (stack (list (button nil :key "deep"))) :name :first)
                     (alternative (button "Save") :name :second)
                     (alternative (button nil) :name :third)))
        "alternatives in order, each walked to its leaves"))
  (ok (null (a11y-violations
             (window (list (choose (list (alternative (button "Save") :name :a)
                                         (alternative (stack (list (button "Close"))) :name :b))
                                   :key "c"))
                     :key "w")))
      "every alternative is named: nothing to report")
  (ok (equal '((:kind :unnamed :key-path ("w" (choose 0))))
             (a11y-violations (window (list (choose (list (alternative (button "")))))
                                      :key "w")))
      "a choose without :key: the positional key")
  (ok (eq :choose
          (construction-reason
           (lambda ()
             (reconcile nil (window (list (choose (list (alternative (button ""))) :key "c"))
                                    :key "w")))))
      "RECONCILE still refuses the tree"))
