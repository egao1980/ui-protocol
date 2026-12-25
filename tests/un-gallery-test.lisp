(in-package #:ui-protocol/tests)

;;; Slice UN (0.8.0), contract tests: the gallery programs :vocabulary and
;;; :selection. Brief: "UN contract", "Gallery". The programs are the
;;; solver's to write; these tests pin what the brief says of them, by what an
;;; agent can see, and that each script holds its checks both ways.
;;;
;;; (gallery-names :all t) is not pinned here: tests/collection-test.lisp
;;; (sealed, gallery-catalog) expects the eight names of 0.6.0, the brief says
;;; the two new names follow :catalog. See .team-solve/task.md, "Conflict".

(defun un-gallery-run (name)
  (make-headless-ui (stack-ui-gallery:gallery-program name) :agent-access :act))

(defun un-walk (run function)
  "Call FUNCTION on every agent node of RUN."
  (labels ((walk (node)
             (funcall function node)
             (mapc #'walk (getf node :children))))
    (mapc #'walk (ui-tree :run run))))

(defun un-some-node (run predicate)
  (un-walk run (lambda (node)
                 (when (funcall predicate node)
                   (return-from un-some-node node))))
  nil)

(defun un-run-agent-script (run script)
  "SCRIPT as an agent does it: (:act key-path action [value]) through UI-ACT,
every other step as RUN-SCRIPT does it."
  (dolist (step script)
    (if (eq (first step) :act)
        (destructuring-bind (key-path action &optional (value nil value-p)) (rest step)
          (apply #'ui-act key-path action :run run (and value-p (list :value value))))
        (run-script run (list step)))))

(defun un-gallery-holds (name)
  "The script of NAME, then its checks: as the display does it and as an agent
does it."
  (let ((script (stack-ui-gallery:gallery-script name))
        (checks (stack-ui-gallery:gallery-checks name))
        (agent-script (stack-ui-gallery:gallery-agent-script name)))
    (ok (consp script) "a script")
    (ok (consp checks) "checks")
    (ok (= (length script) (length agent-script)) "the agent script has the same steps")
    (ok (find :act agent-script :key #'first) "some of them agent actions")
    (let ((ui (un-gallery-run name)))
      (unwind-protect
           (progn
             (run-script ui script)
             (let ((failed (failed-checks ui checks)))
               (ok (null failed) (format nil "failed checks ~S" failed))))
        (ui-stop ui)))
    (let ((ui (un-gallery-run name)))
      (unwind-protect
           (progn
             (un-run-agent-script ui agent-script)
             (let ((failed (failed-checks ui checks)))
               (ok (null failed) (format nil "as an agent: failed checks ~S" failed))))
        (ui-stop ui)))))

(deftest un-gallery-names
  (ok (equal '(:counter :form :todo :browser :windows :clock :unlabelled)
             (stack-ui-gallery:gallery-names))
      "(gallery-names) keeps its seven names")
  (dolist (name '(:vocabulary :selection))
    (ok (typep (stack-ui-gallery:gallery-program name) 'standard-object)
        (format nil "the program ~(~S~)" name))))

(deftest un-gallery-vocabulary
  (let ((ui (un-gallery-run :vocabulary))
        (seen '()))
    (unwind-protect
         (flet ((note ()
                  (un-walk ui (lambda (node) (pushnew (getf node :class) seen)))))
           (note)
           (ok (null (a11y-violations
                      (ui-view (stack-ui-gallery:gallery-program :vocabulary) (ui-model ui))))
               "no accessibility violation")
           (ok (un-some-node ui (lambda (node) (member :menu (getf node :actions))))
               "a context menu")
           (ok (un-some-node ui (lambda (node) (getf node :read-only))) "field states: read-only")
           (ok (un-some-node ui (lambda (node) (getf node :error))) "field states: an error")
           (ok (un-some-node ui (lambda (node) (getf node :busy))) "field states: busy")
           (run-script ui (stack-ui-gallery:gallery-script :vocabulary))
           (note)
           (dolist (class '(heading separator progress image link item-list toolbar status-bar
                            scroll split slider switch radio-group popover))
             (ok (member class seen) (format nil "shows a ~(~A~)" class))))
      (ui-stop ui)))
  (un-gallery-holds :vocabulary))

(deftest un-gallery-selection
  (let ((ui (un-gallery-run :selection)))
    (unwind-protect
         (progn
           (dolist (class '(listbox tree combobox option tree-item))
             (ok (ui-find :run ui :class class) (format nil "shows a ~(~A~)" class)))
           (ok (null (a11y-violations
                      (ui-view (stack-ui-gallery:gallery-program :selection) (ui-model ui)))))
           (ok (un-some-node ui (lambda (node)
                                  (and (eq (getf node :class) 'tree-item)
                                       (null (getf node :expanded :absent))
                                       (member :range (getf node :actions)))))
               "a lazy tree: a collapsed item that takes :range")
           (ok (ui-facts ui :drag) "something to drag")
           (ok (un-some-node ui (lambda (node) (member :drop (getf node :actions))))
               "and somewhere to drop it")
           (ok (= 2 (length (ui-facts ui :selection-mode))) "the listbox and the tree"))
      (ui-stop ui)))
  (un-gallery-holds :selection))
