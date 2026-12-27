(in-package #:ui-protocol/commands)

;;; The palette (brief: "UC contract, the ui half", "The palette").
;;;
;;; - Its messages: (%palette :open), (%palette :close), (%palette :line TEXT),
;;;   (%palette :enter [TEXT]), (%palette :row NAME), and (%palette :refused), which the run
;;;   itself sends when the program refused the command.
;;; - A line is data. PARSE-INVOCATION is the only reader of one; what is done here before
;;;   it is to find which declared name a line begins with. No symbol is made.
;;; - A line that names a command with a secret argument is cut behind the name before it
;;;   enters a state, whether that command is listed or not.
;;; - The error of a line is one fixed text per reason.

(defconstant +palette-line-limit+ 4096
  "How many characters a line of the palette, or one for UI-RUN-COMMAND, has at most.")

(defun open-palette ()
  "The message that opens the palette."
  (list '%palette :open))

(defun close-palette ()
  "The message that closes the palette."
  (list '%palette :close))

;;; ---- The command a line names ----

(defun blank-p (char)
  (or (not (graphic-char-p char)) (member char '(#\Space #\No-break_space))))

(defun name-char-p (char)
  "May CHAR stand in a name that is written without quotes?"
  (or (alphanumericp char) (find char "-_+*/<>=.!?$%&^~@:#[]{}")))

(defun plain-line (line)
  "LINE from its first name on, without the characters that only quote: PARSE-INVOCATION
reads (NAME, \"NAME\", |NAME| and N\\AME as NAME."
  (let ((start (position-if-not (lambda (char) (or (blank-p char) (find char "(\"|\\")))
                                line)))
    (if start
        (remove-if (lambda (char) (find char "|\\")) (subseq line start))
        "")))

(defun named-command (line commands)
  "-> (values command more): the one of COMMANDS whose external name LINE begins with, or
NIL; and does anything follow the name?"
  (let ((line (plain-line line))
        (best nil)
        (end 0))
    (dolist (command commands)
      (let* ((name (command-protocol:command-external-name command))
             (length (length name)))
        (when (and (> length end)
                   (<= length (length line))
                   (string-equal name line :end2 length)
                   (or (= length (length line))
                       (not (name-char-p (char line length)))))
          (setf best command end length))))
    (values best (and best (find-if-not #'blank-p line :start end) t))))

(defun cut-line (line)
  "LINE as a state may have it -> (values line cut). When it names a command with a secret
argument and goes on, it is that name and a space: the next letter that is typed must not
make another word of the name. A line that begins with a comment is cut when it has such
a name anywhere."
  (let ((secret (remove-if-not #'secret-command-p (command-protocol:all-commands)))
        (plain (plain-line line)))
    (multiple-value-bind (command more) (named-command line secret)
      (when (and (null command) (plusp (length plain)) (find (char plain 0) "#;"))
        (setf command (find-if (lambda (command)
                                 (search (command-protocol:command-external-name command)
                                         plain :test #'char-equal))
                               secret)
              more t))
      (if (and command more)
          (values (format nil "~A " (command-protocol:command-external-name command)) t)
          (values line nil)))))

(defun read-line-invocation (line)
  "LINE read by PARSE-INVOCATION -> (values invocation problem), as EXAMINE."
  (if (> (length line) +palette-line-limit+)
      (values nil :unreadable)
      (examine (lambda () (command-protocol:parse-invocation line)))))

;;; ---- What is listed ----

(defun permitted-commands (program model facts)
  "The listed commands a person may run or ask for, by the kept answers."
  (remove-if (lambda (command)
               (eq :forbid (answer-effect
                            (availability program (list (command-protocol:command-name command))
                                          "person" facts))))
             (listed-commands model)))

(defun line-words (line)
  (loop with end = 0
        for start = (position-if-not #'blank-p line :start end)
        while start
        do (setf end (or (position-if #'blank-p line :start start) (length line)))
        collect (subseq line start end)))

(defun matching-commands (line commands)
  "Those of COMMANDS that LINE names or whose label or name has each of its words."
  (if (> (length line) +palette-line-limit+)
      '()
      (multiple-value-bind (named more) (named-command line commands)
        (if more
            (list named)
            (let ((words (line-words line)))
              (remove-if-not
               (lambda (command)
                 (every (lambda (word)
                          (or (search word (command-protocol:command-label command)
                                      :test #'char-equal)
                              (search word (command-protocol:command-external-name command)
                                      :test #'char-equal)))
                        words))
               commands))))))

(defun command-row (command)
  (let ((about (remove nil (list (command-protocol:command-shortcut command)
                                 (command-protocol:command-documentation command)))))
    (ui-protocol:option (command-protocol:command-label command)
                        :key (command-protocol:command-external-name command)
                        :description (and about (format nil "~{~A~^ - ~}" about)))))

(defun palette-dialog (palette model)
  (destructuring-bind (program facts)
      ;; COMMAND-SURFACES is also called outside a view: nothing is kept then
      (if (and *command-view* (eq model (second *command-view*)))
          (list (first *command-view*) (third *command-view*))
          (list nil (model-facts model)))
    (let ((line (palette-line palette)))
      (ui-protocol:dialog
       (list (ui-protocol:text-input "line" :key "line" :label "Command" :value line
                                            :error (palette-error palette)
                                            :on-change '(%palette :line)
                                            :on-submit '(%palette :enter))
             (ui-protocol:listbox
              (mapcar #'command-row
                      (matching-commands line (permitted-commands program model facts)))
              :key "commands" :label "Commands" :initial-selected '()
              :on-activate '(%palette :row)))
       :key "command-palette" :title "Commands" :modal t :on-close (close-palette)))))

;;; ---- Its messages ----

(defun line-invocation (line cut commands)
  "What Enter runs of COMMANDS for LINE -> (values invocation problem). CUT: the arguments
of the line were taken away."
  (let ((named (named-command line commands)))
    (cond ((> (length line) +palette-line-limit+) (values nil :unreadable))
          ((and named (or cut (secret-command-p named)))
           (list (command-protocol:command-name named)))
          (named
           (multiple-value-bind (invocation problem) (read-line-invocation line)
             (cond (problem (values nil problem))
                   ((eq (first invocation) (command-protocol:command-name named)) invocation)
                   (t (values nil :invalid)))))
          (t
           (let ((match (first (matching-commands line commands))))
             (if match
                 (list (command-protocol:command-name match))
                 (values nil :no-match)))))))

(defun run-line (program model state line invocation problem next)
  "INVOCATION, from the palette with LINE, through the gate. A refusal stays at the line."
  (flet ((refused (reason missing)
           (declare (ignore missing))
           (with-state model
             (change-state state :palette
                           (make-palette line (reason-text reason ui-protocol:*ui*))))))
    (if problem
        (refused problem nil)
        (enter program model (change-state state :palette nil) invocation (current-caller) next
               :refused #'refused :abandoned '(%palette :refused)))))

(defun run-row (program model state line name commands next)
  "The row NAME of COMMANDS: with the arguments of LINE when it names that command."
  (let ((command (find name commands :test #'equal
                                     :key #'command-protocol:command-external-name)))
    (unless command
      (ui-protocol:ui-refuse :gone))
    (multiple-value-bind (invocation problem)
        (if (eq command (named-command line commands))
            (line-invocation line nil commands)
            (list (command-protocol:command-name command)))
      (run-line program model state line invocation problem next))))

(defun update-palette (program model next action &optional text)
  "UI-UPDATE on a message of the palette."
  (let* ((state (read-state model))
         (palette (state-palette state)))
    (labels ((show (palette) (with-state model (change-state state :palette palette)))
             (commands () (permitted-commands program model (model-facts model))))
      (unless (or palette (member action '(:open :close)))
        (ui-protocol:ui-refuse :gone))
      (unless (typep text '(or null string))
        (ui-protocol:ui-refuse :invalid))
      (ecase action
        (:open (cond (palette model)
                     ;; it would open behind them, unseen
                     ((or (state-form state) (state-questions state))
                      (ui-protocol:ui-refuse :busy))
                     (t (values (show (make-palette))
                                (focus-on program "command-palette" "line")))))
        (:close (show nil))
        (:line
         (multiple-value-bind (line cut) (cut-line (or text ""))
           (show (make-palette
                  line
                  (cond (cut "The values of this command are asked for in a form")
                        ((> (length line) +palette-line-limit+)
                         (reason-text :unreadable ui-protocol:*ui*)))))))
        (:enter
         ;; TEXT: a view may send what no :change reported
         (multiple-value-bind (line cut) (cut-line (or text (palette-line palette)))
           (multiple-value-bind (invocation problem) (line-invocation line cut (commands))
             (run-line program model state line invocation problem next))))
        (:row (run-row program model state (palette-line palette) text (commands) next))
        (:refused (show (make-palette (palette-line palette)
                                      (reason-text :refused ui-protocol:*ui*))))))))
