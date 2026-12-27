(in-package #:ui-protocol/tests)

;;; :DATA of UI-TREE-TEXT (0.25.0, ui-protocol#46 and #24): the rows of a table
;;; and the pairs of a kv-list in the outline, bounded, with secrecy kept.

(defun data-text (node &rest options)
  "The outline of NODE, mounted as [w n], with OPTIONS for UI-TREE-TEXT."
  (with-agent-run (run (fixed-view (lambda (model)
                                     (declare (ignore model))
                                     (window (list node) :key "w"))))
    (apply #'ui-tree-text (ui-tree :run run :root '("w" "n")) options)))

(defun data-lines (&rest lines)
  (format nil "~{~A~%~}" lines))

(defun people-columns ()
  (list (canvas:column "Name" (lambda (row) (getf row :name)) :name "name" :sortable t)
        (canvas:column "Id" (lambda (row) (getf row :id)))))

(defparameter *data-people* '((:id 7 :name "Ada") (:id 9 :name "Bob") (:id 11 :name "Cy")))

(deftest the-outline-without-data-is-as-before
  (ok (string= (data-lines "list [w n]")
               (data-text (kv-list '(("Status" . "ok")) :key "n"))))
  (ok (string= (data-lines "table [w n]")
               (data-text (table *data-people* (people-columns) :key "n" :sort "-name")))))

(deftest the-pairs-of-a-kv-list
  (ok (string= (data-lines "list [w n]" "  \"Status\": \"ok\"" "  \"Pid\": 12")
               (data-text (kv-list '(("Status" . "ok") ("Pid" . 12)) :key "n") :data t)))
  (testing "bounded, and it says how many are left"
    (ok (string= (data-lines "list [w n]" "  \"a\": 1" "  2 pairs not shown")
                 (data-text (kv-list '(("a" . 1) ("b" . 2) ("c" . 3)) :key "n") :data 1)))))

(deftest the-rows-of-a-table
  (ok (string= (data-lines "table [w n] (sort \"-name\", 3 rows)"
                           "  columns \"Name\" | \"Id\""
                           "  #2 \"Cy\" | \"11\""
                           "  #1 \"Bob\" | \"9\""
                           "  #0 \"Ada\" | \"7\"")
               (data-text (table *data-people* (people-columns) :key "n" :sort "-name")
                          :data t)))
  (testing "the page, a key where rows have one, and what is selected"
    (ok (string= (data-lines "table [w n] (page 1 of 2, 2 rows)"
                             "  columns \"Name\" | \"Id\""
                             "  #0 key 7 \"Ada\" | \"7\""
                             "  #1 key 9 \"Bob\" | \"9\" (selected)")
                 (data-text (table *data-people* (people-columns)
                                   :key "n" :page 1 :page-size 2
                                   :row-key (lambda (row) (getf row :id))
                                   :selection-mode :single :selected '(9))
                            :data t))))
  (testing "the key is the one of its row on a sorted page"
    (ok (string= (data-lines "table [w n] (sort \"-name\", page 2 of 2, 1 row)"
                             "  columns \"Name\" | \"Id\""
                             "  #0 key 7 \"Ada\" | \"7\"")
                 (data-text (table *data-people* (people-columns)
                                   :key "n" :sort "-name" :page 2 :page-size 2
                                   :row-key (lambda (row) (getf row :id)))
                            :data t))))
  (testing "bounded; 0 gives the line only"
    (ok (string= (data-lines "table [w n] (3 rows)" "  columns \"Name\" | \"Id\""
                             "  #0 \"Ada\" | \"7\"" "  2 rows not shown")
                 (data-text (table *data-people* (people-columns) :key "n") :data 1)))
    (ok (string= (data-lines "table [w n] (3 rows)")
                 (data-text (table *data-people* (people-columns) :key "n") :data 0)))))

(deftest the-data-of-a-secret-node-is-not-in-the-outline
  (let ((a11y '(:secret t)))
    (ok (string= (data-lines "list <redacted> [w n]")
                 (data-text (kv-list '(("Pin" . "1234")) :key "n" :a11y a11y) :data t)))
    (ok (string= (data-lines "table <redacted> [w n]")
                 (data-text (table *data-people* (people-columns)
                                   :key "n" :a11y a11y :sort "-name" :page 1 :page-size 2
                                   :selection-mode :single :selected '(1))
                            :data t)))))

(deftest a-cell-is-one-short-line
  (testing "a text cannot make a line of the outline"
    (ok (string= (data-lines "list [w n]" "  \"a\": \"x\\n  button \\\"Go\\\" [w go]\"")
                 (data-text (kv-list (list (cons "a" (format nil "x~%  button \"Go\" [w go]")))
                                     :key "n")
                            :data t))))
  (testing "a long one is cut"
    (let ((text (data-text (kv-list (list (cons "a" (make-string 5000 :initial-element #\y)))
                                    :key "n")
                           :data t)))
      (ok (< (length text) 150))
      (ok (search "..." text))))
  (testing "many columns are cut"
    (let ((text (data-text (table '(1)
                                  (loop for i below 40
                                        collect (canvas:column (format nil "c~D" i) #'identity))
                                  :key "n")
                           :data t)))
      (ok (search "24 columns not shown" text))
      (ok (null (search "c16" text))))))

(deftest data-is-checked
  (dolist (bad '(-1 1.5 :all))
    (ok (signals (ui-tree-text '() :data bad) 'type-error))))
