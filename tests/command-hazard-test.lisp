(in-package #:ui-protocol/tests)

;;; command-hazard-test (slice UC): what the design of ui-protocol/commands found
;;; before it was built. One form at a time and before a question; every spelling
;;; of a secret command's name in the line; invocations no library may see; the
;;; names of arguments.

(deftest hazard-a-question-waits-for-the-form
  (with-uct (run)
    (uct-open-form run '(uct-rename :note 1))
    (uct-fill run "title" "typed")
    (ok (eq :asked (getf (uct-run-command run "uct-purge") :status)))
    (ok (eq :form (uct-shown run)) "the person goes on typing")
    (uct-submit run)
    (ok (equal '((uct-rename :note 1 :title "typed")) (uct-ran run)) "nothing was lost")
    (ok (eq :alert (uct-shown run)) "now the question")))

(deftest hazard-one-form-at-a-time
  (with-uct (run)
    (uct-open-form run '(uct-login :user "ann"))
    (uct-fill run "password" +uct-secret+)
    (uct-person-sends run '(uct-vault))
    (uct-send run '(uct-rename))
    (ok (eq :busy (uct-refused (lambda () (uct-run-command run "uct-vault")))))
    (ok (equal '("password" "run" "cancel") (apply #'child-keys run +uct-form+))
        "the first one")
    (uct-submit run)
    (ok (equal (list (list 'uct-login :user "ann" :password +uct-secret+)) (uct-ran run)))))

(deftest-parametrize hazard-spellings-of-a-secret-command
    ((before)
     :ids ("parenthesis" "quotes" "bars" "space-in-parenthesis")
     ("(uct-login ")
     ("\"uct-login\" ")
     ("|uct-login| ")
     ("( UCT-LOGIN ann "))
  (with-uct (run)
    (uct-open-palette run)
    (ui-ops run :clear t)
    (uct-type run (concatenate 'string before +uct-secret+))
    (ok (not (uct-secret-p (ui-ops run))) "no commit has it")
    (ok (not (uct-secret-p (uct-readable run))))
    (ok (stringp (uct-line-error run)))
    (uct-fire run +uct-line+ :submit (concatenate 'string before +uct-secret+))
    (ok (null (uct-ran run)))
    (ok (not (uct-secret-p (uct-readable run))))
    (ok (not (uct-secret-p (ui-model run))))))

(defun uct-circular ()
  (let ((plist (list :tag "a")))
    (setf (cddr plist) plist)
    (cons 'uct-tag plist)))

(deftest-parametrize hazard-invocation-that-is-no-invocation
    ((invocation)
     :ids ("odd" "dotted" "dotted-later" "circular" "member-misfit")
     ((list 'uct-tag :tag))
     ((cons 'uct-tag 3))
     ((list* 'uct-tag :tag "a" 3))
     ((uct-circular))
     ((list 'uct-fill :count "abc")))
  (with-uct (run)
    (ok (eq :invalid (uct-refused (lambda () (uct-run-command run invocation)))))
    (uct-send run invocation)
    (ok (null (uct-ran run)))
    (ok (null (uct-shown run)))))

(deftest hazard-misfit-in-the-line
  (with-uct (run)
    (uct-open-palette run)
    (uct-enter run "uct-fill :count abc")
    (ok (eq :palette (uct-shown run)))
    (ok (stringp (uct-line-error run)))))

(deftest hazard-names-of-arguments
  (with-uct-command (uct-named :groups '(uct)
                               :arguments '((done? string) (run string) (cancel string)
                                            (a*b string)))
    (with-uct (run)
      (uct-open-form run '(uct-named))
      (let ((keys (apply #'child-keys run +uct-form+)))
        (ok (= 6 (length keys) (length (remove-duplicates keys :test #'equal))))
        (loop for key in keys
              for text in '("1" "2" "3" "4")
              do (uct-fill run key text)))
      (uct-submit run)
      (ok (equal '((uct-named :done? "1" :run "2" :cancel "3" :a*b "4")) (uct-ran run))))))
