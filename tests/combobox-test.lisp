(in-package #:ui-protocol/tests)

;;; Slice UN (0.8.0), contract tests: combobox. Brief: "UN contract",
;;; "Collections with rows (O3)": a text field with a list of option rows.

(defparameter +un-fruit+ '("apple" "apricot" "banana" "cherry"))

(defun un-combobox (&rest keys)
  "A combobox \"Fruit\" with two option rows; KEYS win over :label and :key \"cb\"."
  (apply #'combobox "fruit" (apply #'un-options (subseq +un-fruit+ 0 2))
         (append keys (list :label "Fruit" :key "cb"))))

(deftest un-combobox-props
  (ok (equal (node-props (combobox "fruit" (un-options "apple" "banana")
                                   :label "Fruit" :value "apple" :placeholder "Pick"
                                   :on-change :fruit :on-search :search :total 10))
             (list* '(:name . "fruit") '(:label . "Fruit") '(:value . "apple")
                    '(:placeholder . "Pick") '(:required) '(:error) '(:on-change . :fruit)
                    '(:gap . :m) '(:direction . :vertical) '(:total . 10) '(:offset . 0)
                    '(:indices) '(:on-range) '(:text) '(:free) '(:on-search . :search)
                    (un-tail)))
      "the input props, collection's, then :text :free :on-search")
  (ok (equal (un-ext (un-combobox :description "Any fruit" :read-only t))
             '((:read-only . t) (:description . "Any fruit"))))
  (ok (equal "Unknown fruit" (cdr (assoc :error (node-props (un-combobox :error "Unknown fruit"))))))
  (ok (eq t (cdr (assoc :free (node-props (un-combobox :free t :text "ki"))))))
  (ok (equal "ki" (cdr (assoc :text (node-props (un-combobox :free t :text "ki"))))))
  (ok (typep (un-combobox) 'collection))
  (ok (equal '("apple" "apricot") (mapcar #'node-key (node-children (un-combobox))))))

(deftest un-combobox-checks
  (ok (eq :row (construction-reason (lambda () (combobox "f" (list (text "a" :key "a")))))))
  (ok (eq :handler (construction-reason (lambda () (un-combobox :on-search #'car)))))
  (ok (eq :handler (construction-reason (lambda () (un-combobox :on-change #'car)))))
  (ok (equal (a11y-violations (un-win (list (combobox "f" nil :key "cb"))))
             '((:kind :unnamed :key-path ("w" "cb")))))
  (ok (null (a11y-violations (un-win (list (un-combobox)))))))

(deftest un-combobox-agent-tree
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (un-combobox :value "apple" :total 10
                                                     :on-change :fruit :on-search :search
                                                     :on-range :more)
                                        (un-combobox :key "plain")))))
    (let ((node (un-node ui "w" "cb")))
      (ok (eq :combobox (getf node :role)))
      (ok (equal "Fruit" (getf node :name)))
      (ok (equal "apple" (getf node :value)))
      (ok (eql 10 (getf node :total)) "collection's state")
      (ok (equal '(:change :range :search) (un-actions node)) "in the fixed order"))
    (ok (null (un-actions (un-node ui "w" "plain"))))
    (ok (eq :option (getf (un-node ui "w" "cb" "apricot") :role)))
    (ok (equal (un-line ui "w" "cb")
               "combobox \"Fruit\" [w cb] rows 0-1 of 10 = \"apple\" (2 children not shown)"))
    (ok (eq :no-handler (un-reason (lambda ()
                                     (ui-act '("w" "plain") :search :value "a" :run ui)))))))

(deftest un-combobox-change
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (un-combobox :value "apple" :on-change :fruit)
                                        (un-combobox :free t :on-change :any :key "free")))))
    (ok (equal '(:fruit "apricot") (ui-fire ui '("w" "cb") :change "apricot")))
    (ok (equal "apricot" (getf (un-node ui "w" "cb") :value)) ":value is reported: the echo")
    (ok (equal "apricot" (snap-prop ui '("w" "cb") :value)))
    (ui-step ui)
    (ui-act '("w" "cb") :change :value "apple" :run ui)
    (ui-act '("w" "free") :change :value "kiwi" :run ui)
    (ok (equal (ui-model ui) '((:fruit "apricot") (:fruit "apple") (:any "kiwi")))
        "an option's key, or with :free the text")))

(deftest un-combobox-search-rewindows
  (with-agent-run (ui (make-program
                       :model ""
                       :update (lambda (model message)
                                 (if (eq (first message) :search) (second message) model))
                       :view (lambda (model)
                               (un-win
                                (list (combobox "fruit"
                                                (apply #'un-options
                                                       (remove-if-not
                                                        (lambda (name)
                                                          (eql 0 (search model name)))
                                                        +un-fruit+))
                                                :label "Fruit" :text model
                                                :on-search :search :on-change :fruit
                                                :key "cb"))))))
    (ok (equal +un-fruit+ (child-keys ui "w" "cb")))
    (ui-act '("w" "cb") :search :value "ap" :run ui)
    (ok (equal '("apple" "apricot") (child-keys ui "w" "cb"))
        "the program filters and re-windows")
    (ok (equal "ap" (getf (un-node ui "w" "cb") :text)))
    (ok (equal "ap" (snap-prop ui '("w" "cb") :text)))
    (ui-fire ui '("w" "cb") :search "b")
    (ok (equal "b" (snap-prop ui '("w" "cb") :text)) "the native text follows the typing")
    (ui-step ui)
    (ok (equal '("banana") (child-keys ui "w" "cb")))))

(deftest un-combobox-offline-defaults
  (with-agent-run (ui (un-fixed (lambda () (list (un-combobox :on-search :search
                                                               :on-change :fruit)))))
    (ok (eq :drop (ui-offline-rule ui 'combobox '("w" "cb") :search))
        "a search typed while away is not worth sending later")
    (ok (eq :queue (ui-offline-rule ui 'combobox '("w" "cb") :change)))
    (ok (eq :drop (ui-offline-rule ui 'combobox '("w" "cb") :range)) "UL's default")))
