(in-package #:ui-protocol/commands)

;;; Availability (brief: "UC contract, the ui half", "Nodes" and step 3 of "The gate").
;;;
;;; - command-protocol decides. Ours is only which answers count (the strictest does) and
;;;   when an answer is asked for again.
;;; - An answer is kept per command, supplied arguments and kind of caller. It holds while
;;;   the declarations, the policy object and the facts of the relations the policy reads
;;;   are those it was given for.
;;; - The fact (caller KIND) is ours: one that the model supplies is dropped.
;;; - A secret argument is in no question, no kept answer and no explanation.
;;; - The kept answers are bounded: two tables of +ANSWER-LIMIT+. A full young one becomes
;;;   the old one; an answer that is used moves to the young one.

(defconstant +answer-limit+ 1024)

(defstruct (answers (:copier nil))
  (lock (bt:make-lock "ui-protocol/commands answers") :read-only t)
  (young (make-hash-table :test #'equal))
  (old (make-hash-table :test #'equal))
  (questions 0))

(defstruct (answer (:copier nil))
  "EFFECT: :permit, :ask or :forbid. TEXT: why it is forbidden. The rest is what it was
given for."
  (effect nil :read-only t)
  (text nil :read-only t)
  (generation nil :read-only t)
  (policy nil :read-only t)
  (relations nil :read-only t)
  (facts nil :read-only t))

(defun availability-questions (program)
  "How many times command-protocol was asked whether a command is available, for the nodes,
the palette, the gate and the agents of PROGRAM."
  (let ((answers (program-answers program)))
    (bt:with-lock-held ((answers-lock answers))
      (answers-questions answers))))

;;; ---- Facts ----

(defun fact-name (fact)
  (let ((name (if (consp fact) (first fact) fact)))
    (if (typep name '(or string symbol)) (string-downcase name) "")))

(defun model-facts (model)
  "The facts of MODEL without a CALLER of its own."
  (remove "caller" (command-protocol:context-facts model) :key #'fact-name :test #'string=))

(defun copy-facts (object)
  "A copy that a program which changes its facts in place does not change."
  (typecase object
    (cons (cons (copy-facts (car object)) (copy-facts (cdr object))))
    (string (copy-seq object))
    (t object)))

(defun facts-of (relations facts)
  "Those of FACTS a rule that reads RELATIONS depends on."
  (remove-if-not (lambda (fact) (member (fact-name fact) relations :test #'string=)) facts))

;;; ---- One answer ----

(defun ask-availability (invocation kind facts)
  "-> (values effect text), from command-protocol. INVOCATION has no secret argument."
  (multiple-value-bind (effect reason decision)
      (command-protocol:command-availability
       invocation
       (command-protocol:make-command-context :facts (cons (list 'caller kind) facts)))
    (values effect
            (and (eq effect :forbid)
                 ;; the text of EXPLAIN-AVAILABILITY, from the decision that is here
                 ;; already: asking for it would be another question
                 (or reason
                     (string-right-trim '(#\Newline)
                                        (policy-protocol:policy-explain decision)))))))

(defun answer-key (invocation kind)
  "INVOCATION as a policy sees it: strings, reals and keywords; anything else, which may be
circular, is no fact and counts as one value."
  (list* (first invocation) kind
         (loop for (key value) on (rest invocation) by #'cddr
               collect key
               collect (typecase value
                         (string (copy-seq value))
                         ((or real keyword) value)
                         (t 'no-fact)))))

(defun kept-answer (answers key)
  "Under the lock of ANSWERS."
  (or (gethash key (answers-young answers))
      (let ((answer (gethash key (answers-old answers))))
        (and answer (keep-answer answers key answer)))))

(defun keep-answer (answers key answer)
  "Under the lock of ANSWERS -> ANSWER."
  (when (>= (hash-table-count (answers-young answers)) +answer-limit+)
    (setf (answers-old answers) (answers-young answers)
          (answers-young answers) (make-hash-table :test #'equal)))
  (setf (gethash key (answers-young answers)) answer))

(defun availability (program invocation kind facts)
  "The ANSWER for INVOCATION, a normalized one, for a caller of KIND: a kept one of PROGRAM
while it holds. PROGRAM NIL: none is kept."
  (let* ((invocation (public-invocation invocation))
         (command (command-protocol:find-command (first invocation)))
         (rule (command-protocol:command-enabled-when command))
         ;; read before the question: what is replaced meanwhile is asked for again
         (generation (command-protocol:registry-generation))
         (policy (and rule (policy-protocol:find-policy (second rule))))
         (answers (and program (program-answers program)))
         (key (answer-key invocation kind))
         (kept (and answers
                    (bt:with-lock-held ((answers-lock answers))
                      (kept-answer answers key)))))
    (if (and kept
             (eql generation (answer-generation kept))
             (eq policy (answer-policy kept))
             (equal (facts-of (answer-relations kept) facts) (answer-facts kept)))
        kept
        (let ((relations (command-protocol:command-dependencies command)))
          (when answers
            (bt:with-lock-held ((answers-lock answers))
              (incf (answers-questions answers))))
          (multiple-value-bind (effect text) (ask-availability invocation kind facts)
            (let ((answer (make-answer :effect effect :text text
                                       :generation generation :policy policy
                                       :relations relations
                                       :facts (copy-facts (facts-of relations facts)))))
              (when answers
                (bt:with-lock-held ((answers-lock answers))
                  (keep-answer answers key answer)))
              answer))))))

;;; ---- The strictest answer ----

(defun effect-fact (command)
  "The fact of COMMAND's effect for the access policy of a run."
  (list 'effect (string-downcase (command-protocol:command-effect command))))

(defun access-answer (run command granted)
  "What the :AGENT-ACCESS policy of RUN says of COMMAND: :permit, :ask or :forbid. GRANTED:
its question was answered with yes already. The signal of an :ask ends here, before a
handler of the harness sees it: nobody can ask it from inside an update."
  (handler-case
      (progn
        (ui-protocol:ui-check-access run :command
                                     :resource (command-protocol:command-external-name command)
                                     :context (list (effect-fact command)))
        :permit)
    (ui-protocol:ui-action-needs-approval () (if granted :permit :ask))
    (ui-protocol:ui-not-actionable () :forbid)))

(defun strictest-answer (program run facts invocation caller)
  "-> (values effect reason): the strictest of what a person may do, what CALLER may do,
and, for an agent, what the access policy of RUN says."
  (let* ((kind (caller-kind caller))
         (effects (list (answer-effect (availability program invocation "person" facts))
                        (answer-effect (availability program invocation kind facts)))))
    (if (member :forbid effects)
        (values :forbid :unavailable)
        (let ((access (if (string= kind "agent")
                          (access-answer run
                                         (command-protocol:find-command (first invocation))
                                         (caller-granted caller))
                          :permit)))
          (cond ((eq access :forbid) (values :forbid :not-allowed))
                ((or (eq access :ask) (member :ask effects)) :ask)
                (t :permit))))))
