(in-package #:ui-protocol/tests)

;;; gallery-test: every gallery program mounts, takes its script, ends in its checks.
;;; Brief: proposed decision "Headless backend in the protocol repo" (the
;;; gallery), "Testing / Later slices" (backends run the same programs);
;;; gallery/gallery.lisp header.

(defun run-script (run script)
  (dolist (step script)
    (ecase (first step)
      (:fire (destructuring-bind (path event &rest payload) (rest step)
               (apply #'ui-fire run path event payload)
               (ui-step run)))
      (:advance (ui-advance run (second step))))))

(defun failed-checks (run checks)
  "The checks that do not hold, each with what was found."
  (let ((roots (ui-snapshot run)))
    (loop for check in checks
          for found = (ecase (first check)
                        (:prop (destructuring-bind (path prop value) (rest check)
                                 (let* ((node (find-snapshot roots path))
                                        (cell (and node (assoc prop (snap-props node)))))
                                   (unless (and cell (equal value (cdr cell)))
                                     (list :found (if node (cdr cell) :no-node))))))
                        (:children (destructuring-bind (path keys) (rest check)
                                     (let* ((node (find-snapshot roots path))
                                            (got (and node (mapcar #'snap-key (snap-children node)))))
                                       (unless (and node (equal keys got))
                                         (list :found (if node got :no-node))))))
                        (:absent (when (find-snapshot roots (second check))
                                   (list :found :present)))
                        (:quit-p (unless (eq (and (ui-quit-p run) t) (second check))
                                   (list :found (ui-quit-p run)))))
          when found collect (list check found))))

(deftest gallery-names-listed
  (ok (equal '(:counter :form :todo :browser :windows :clock :unlabelled)
             (stack-ui-gallery:gallery-names))))

(deftest-parametrize gallery-programs
    ((name) :ids ("counter" "form" "todo" "browser" "windows" "clock" "unlabelled")
     (:counter) (:form) (:todo) (:browser) (:windows) (:clock) (:unlabelled))
  (let ((ui (make-headless-ui (stack-ui-gallery:gallery-program name))))
    (ok (typep ui 'ui-run) "it mounts")
    (ok (ui-snapshot ui) "it shows something")
    (run-script ui (stack-ui-gallery:gallery-script name))
    (let ((failed (failed-checks ui (stack-ui-gallery:gallery-checks name))))
      (ok (null failed) (format nil "~S: failed checks ~S" name failed)))))
