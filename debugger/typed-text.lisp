(in-package #:stack-ui-debugger)

;;; What is typed into Query and Value -> one datum. The text is anybody's, an
;;; agent's among them, so reading it may neither run code, nor hang or exhaust the
;;; tool window, nor leave a symbol in a package of the image.
;;;
;;; It is read twice, both times by the standard reader:
;;; - First with *READ-SUPPRESS*, which interns nothing, and a readtable that refuses
;;;   what must not reach the second time: a symbol with a package (a colon that does
;;;   not begin a token), a label (#1= and #1#, so nothing is circular), #. and the
;;;   feature expressions, a vector of a given length, and nesting deeper than
;;;   +NESTING-LIMIT+.
;;; - Then for the datum, in a package that uses COMMON-LISP and lives as long as the
;;;   read: a symbol without a package is one of COMMON-LISP or, afterwards, of no
;;;   package. Only KEYWORD can grow.
;;; +TEXT-LIMIT+ bounds the rest: the length of a list, the digits of a number.

(defparameter +text-limit+ 10000
  "The most characters of a text that is read.")

(defparameter +nesting-limit+ 100
  "How deep the lists, quotes and the like of a text may nest.")

(defvar *%nesting* 0
  "While a text is judged: how many nested forms the reader is in.")

(defvar *%judged-text* ""
  "While a text is judged: the text.")

(defun %nested (function)
  "The reader macro FUNCTION, which reads forms in its form, with the limit on nesting."
  (lambda (stream &rest arguments)
    (let ((*%nesting* (1+ *%nesting*)))
      (when (> *%nesting* +nesting-limit+)
        (error "more than ~D levels of nesting" +nesting-limit+))
      (apply function stream arguments))))

(defun %judge-colon (stream char)
  "The macro function of the colon: it begins a token (a keyword), or it is refused."
  (declare (ignore char))
  (flet ((before (count)
           (let ((index (- (file-position stream) 1 count)))
             (and (>= index 0) (char *%judged-text* index)))))
    (let ((previous (before 1)))
      (unless (or (null previous)
                  (and (find previous '(#\Space #\Tab #\Newline #\Return #\Page
                                        #\( #\) #\' #\` #\,))
                       (not (eql #\\ (before 2)))))
        (error "a symbol with a package is not read here"))))
  (values))

(defun %judging-readtable ()
  (let ((table (copy-readtable nil)))
    (labels ((standard (sub-char)
               (%nested (get-dispatch-macro-character #\# sub-char table)))
             (dispatch (sub-char macro)
               (set-dispatch-macro-character #\# sub-char macro table))
             (refuse (stream sub-char argument)
               (declare (ignore stream argument))
               (error "#~A is not read here" sub-char))
             (without-length (macro)
               (lambda (stream sub-char length)
                 (when length
                   (error "a vector of a given length is not read here"))
                 (funcall macro stream sub-char length))))
      (loop for char across "('`,"
            do (set-macro-character char (%nested (get-macro-character char table)) nil table))
      (loop for char across "'ACPS"
            do (dispatch char (standard char)))
      (loop for char across "(*"
            do (dispatch char (without-length (standard char))))
      (loop for char across "=#.+-"
            do (dispatch char #'refuse)))
    (set-macro-character #\: #'%judge-colon nil table)
    table))

(defparameter +judging-readtable+ (%judging-readtable)
  "The standard readtable, less what a typed text may not hold. For *READ-SUPPRESS*.")

(defun %judge-text (text)
  "Signal an error when TEXT holds what is not read, in any of its data."
  (when (> (length text) +text-limit+)
    (error "more than ~D characters" +text-limit+))
  (let ((*readtable* +judging-readtable+)
        (*read-suppress* t)
        (*%nesting* 0)
        (*%judged-text* text)
        (end '#:end))
    (with-input-from-string (stream text)
      (loop until (eq end (read stream nil end))))))

(defparameter +typing-package-name+ "STACK-UI-DEBUGGER/TYPED-TEXT"
  "The name of the package a text is read in. It exists during the read.")

(defvar *%typing-lock* (bt:make-lock "ui-protocol typed text")
  "Held during a read: there is one package of that name.")

(defun %call-in-typing-package (function)
  "FUNCTION with *PACKAGE* a new package that uses COMMON-LISP and is deleted after."
  (flet ((drop ()
           (let ((package (find-package +typing-package-name+)))
             (when package (delete-package package)))))
    (bt:with-lock-held (*%typing-lock*)
      ;; a thread destroyed in its read may have left one
      (drop)
      (unwind-protect
           (let ((*package* (make-package +typing-package-name+ :use '(#:common-lisp))))
             (funcall function))
        (drop)))))

(defun %read-text (text)
  "The one datum TEXT prints: standard syntax, *READ-EVAL* off, no symbol of another
package, nothing circular, a bounded size. Anything else is an error. A symbol that
is not COMMON-LISP's or a keyword has no package."
  (with-standard-io-syntax
    (let ((*read-eval* nil) (end '#:end))
      (%judge-text text)
      (%call-in-typing-package
       (lambda ()
         (with-input-from-string (stream text)
           (let ((datum (read stream)))
             (unless (eq end (read stream nil end))
               (error "one datum is expected"))
             datum)))))))
