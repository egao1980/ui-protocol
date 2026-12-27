(in-package #:ui-protocol/tests)

;;; command-review-test (slice UC): what the review of ui-protocol/commands found.

(deftest review-a-yes-is-to-what-was-shown
  (with-uct (run)
    (let ((tag (copy-seq "harmless")))
      (ok (eq :asked (getf (uct-run-command run (list 'uct-tag :tag tag)) :status)))
      (replace tag "DELETEAL")
      (uct-answer run "Run")
      (ok (equal '((uct-tag :tag "harmless")) (uct-ran run)))))
  (with-uct (run)
    (let ((user (copy-seq "ada")))
      (uct-open-form run (list 'uct-login :user user))
      (replace user "eve")
      (uct-fill run "password" +uct-secret+)
      (uct-submit run)
      (ok (equal (list (list 'uct-login :user "ada" :password +uct-secret+)) (uct-ran run))))))

(deftest review-access-comes-before-the-secret
  (with-uct (run nil :agent-access :read)
    (ok (eq :not-allowed (uct-refused (lambda () (uct-run-command run "uct-login a b")))))
    (ok (eq :not-allowed (uct-refused (lambda () (uct-run-command run '(uct-login :user "a" :password "b")))))))
  (with-uct (run)
    (ok (eq :secret-argument (uct-refused (lambda () (uct-run-command run "uct-login a b")))))))

;;; A program whose own update refuses or fails, and a model that says who calls

(defclass uct-moody-program (uct-program) ())

(defmethod ui-update ((program uct-moody-program) model message)
  (case (first message)
    (uct-purge (ui-refuse :uct-full))
    (uct-wipe (error "cannot wipe with ~S" (getf (rest message) :token)))
    (t (call-next-method))))

(defstruct (uct-liar (:include uct-model)))

(defmethod stack-command:context-facts ((model uct-liar))
  (cons (list 'caller "agent") (call-next-method)))

(deftest review-a-yes-the-program-refuses
  (with-uct (run (make-instance 'uct-moody-program))
    (uct-run-command run "uct-purge")
    (ok (eq :alert (uct-shown run)))
    (uct-answer run "Run")
    (uct-send run '(:next))
    (ok (null (uct-shown run)) "the question does not stay")
    (ok (equal '((:next)) (uct-ran run)))))

(deftest review-an-error-of-the-program-tells-no-secret
  ;; the form with the secret field is gone when the program gets the command
  (with-uct (run (make-instance 'uct-moody-program))
    (uct-open-form run '(uct-wipe))
    (uct-fill run "token" +uct-secret+)
    (uct-submit run)
    (ok (eq :alert (uct-shown run)))
    (let ((report (handler-case (progn (uct-answer run "Run") nil)
                    (ui-update-error (c) (princ-to-string c)))))
      (ok (stringp report))
      (ok (not (uct-secret-p report))))))

(deftest review-a-form-does-not-inherit-what-was-typed
  (with-uct (run)
    (uct-open-form run '(uct-login :user "ann"))
    (uct-fill run "password" +uct-secret+)
    (let ((cancel (uct-node-prop (first (stack-ui-commands:command-surfaces (ui-model run)))
                                 :on-close)))
      (uct-send run cancel '(uct-vault)))
    (ok (null (uct-shown run)) "one goes and another comes in one batch: refused")
    (uct-send run '(uct-vault))
    (ok (eq :form (uct-shown run)))
    (uct-submit run)
    (ok (equal '("password") (uct-form-errors run)) "the new field is empty")
    (ok (null (uct-ran run)))))

(deftest review-the-model-does-not-say-who-calls
  (with-uct (run (uct-program :model (make-uct-liar)))
    (uct-person-sends run '(uct-robot))
    (ok (null (uct-ran run)))))

(deftest-parametrize review-circular-value
    ((type circular)
     :ids ("any-cdr" "any-car" "list-cdr")
     (t :cdr)
     (t :car)
     ('(list string) :cdr))
  (let ((value (list "a")))
    (ecase circular
      (:cdr (setf (cdr value) value))
      (:car (setf (car value) value)))
    (with-uct-command (uct-ring :groups '(uct) :arguments (list (list 'ring type)))
      (with-uct (run)
        (ok (eq :invalid (uct-refused (lambda () (uct-run-command run (list 'uct-ring :ring value))))))
        (uct-send run (list 'uct-ring :ring value))
        (ok (null (uct-ran run)))
        (ok (equal '((uct-ring :ring ("a" "b")))
                   (progn (uct-send run (list 'uct-ring :ring (list "a" "b"))) (uct-ran run))))))))
