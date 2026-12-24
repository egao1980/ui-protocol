(in-package #:ui-protocol/tests)

;;; collection-test: the windowed collection (slice UL; brief: "UL contract",
;;; "Collections"). A COLLECTION is a stack that holds a window of the rows of
;;; a larger list: the program gives the rows it shows, the total and where
;;; the window stands; the view asks for another window with a :range event.
;;; The tree, the commit and the fact base cost the window, not the list.

(defun item-row (i)
  (button (format nil "Item ~D" i) :key (format nil "item-~D" i) :on-click (list :pick i)))

(defun item-rows (from count)
  (loop for i from from below (+ from count) collect (item-row i)))

(defun item-keys (from count)
  (loop for i from from below (+ from count) collect (format nil "item-~D" i)))

(defun windowed (collection)
  (window (list collection) :key "w"))

(defun construction-reason (thunk)
  "The reason of the UI-TREE-ERROR THUNK signals, or :NO-ERROR."
  (handler-case (progn (setf *ul-sink* (funcall thunk)) :no-error)
    (ui-tree-error (c) (ui-error-reason c))))

;;; ---- the node ----

(deftest collection-is-a-stack
  (let ((c (collection (item-rows 40 3) :key "items" :total 100 :offset 40)))
    (ok (typep c 'collection))
    (ok (typep c 'stack))
    (ok (eql 100 (collection-total c)))
    (ok (eql 40 (collection-offset c)))
    (ok (null (collection-indices c)))
    (ok (eq :list (node-role c)))))

(deftest collection-props
  (testing "a window by offset"
    (ok (equal '((:gap . :m) (:direction . :vertical) (:total . 100) (:offset . 40) (:indices)
                 (:on-range . :range) (:enabled . t) (:visible . t) (:a11y))
               (node-props (collection (item-rows 40 3) :total 100 :offset 40 :on-range :range)))))
  (testing "the defaults: the total is not known, the window starts at 0"
    (ok (equal '((:gap . :m) (:direction . :vertical) (:total) (:offset . 0) (:indices)
                 (:on-range) (:enabled . t) (:visible . t) (:a11y))
               (node-props (collection (item-rows 0 3))))))
  (testing "a window by indices has no offset"
    (let ((c (collection (list (item-row 3) (item-row 40) (item-row 41)) :total 100 :indices '(3 40 41))))
      (ok (equal '((:gap . :s) (:direction . :vertical) (:total . 100) (:offset) (:indices 3 40 41)
                   (:on-range) (:enabled . t) (:visible . t) (:a11y))
                 (node-props (collection (list (item-row 3) (item-row 40) (item-row 41))
                                         :total 100 :indices '(3 40 41) :gap :s))))
      (ok (null (collection-offset c)))
      (ok (equal '(3 40 41) (collection-indices c))))))

(deftest-parametrize collection-checks
    ((reason thunk)
     :ids ("negative total" "fractional total" "negative offset" "offset and indices"
           "indices that do not increase" "indices of another length" "a window beyond the total"
           "an index beyond the total" "a handler that is not data")
     (:total (lambda () (collection (item-rows 0 2) :total -1)))
     (:total (lambda () (collection (item-rows 0 2) :total 1.5)))
     (:offset (lambda () (collection (item-rows 0 2) :offset -1)))
     (:indices (lambda () (collection (item-rows 0 2) :offset 0 :indices '(0 1))))
     (:indices (lambda () (collection (item-rows 0 2) :indices '(3 3))))
     (:indices (lambda () (collection (item-rows 0 2) :indices '(3 4 5))))
     (:window (lambda () (collection (item-rows 99 2) :total 100 :offset 99)))
     (:window (lambda () (collection (item-rows 0 2) :total 100 :indices '(3 100))))
     (:handler (lambda () (collection (item-rows 0 2) :on-range #'car))))
  (ok (eq reason (construction-reason thunk))))

(deftest collection-window-may-end-at-the-total
  (ok (eq :no-error (construction-reason (lambda () (collection (item-rows 98 2) :total 100 :offset 98)))))
  (ok (eq :no-error (construction-reason (lambda () (collection nil :total 0))))))

(deftest rows-need-keys
  (let* ((row (text "no key"))
         (c (handler-case (progn (setf *ul-sink*
                                       (reconcile nil (windowed (collection (list (item-row 0) row)
                                                                             :key "items"))))
                                 nil)
              (ui-tree-error (c) c))))
    (ok (typep c 'ui-tree-error) "a positional key would change with the window")
    (ok (eq :row-key (ui-error-reason c)))
    (ok (eq row (ui-error-node c)))))

(deftest window-shift-ops
  ;; window 1, collection 2, rows 0..4 are 3..7
  (let ((old (mirror-of (windowed (collection (item-rows 0 5) :key "items" :total 100 :offset 0)))))
    (ok (equal '((:set 2 :offset 2)
                 (:remove 2 3) (:destroy 3) (:remove 2 4) (:destroy 4)
                 (:create 8 button) (:insert 2 8 3) (:create 9 button) (:insert 2 9 4))
               (op-heads (reconcile old (windowed (collection (item-rows 2 5) :key "items"
                                                                               :total 100 :offset 2)))))
        "the rows that stay keep their handles: the ops are the rows that changed")))

;;; ---- in a run ----

(defun rows-view (model)
  (destructuring-bind (&key offset picked handler) model
    (window (list (text (if picked (format nil "Picked ~D" picked) "Picked none") :key "picked")
                  (collection (item-rows offset 5)
                              :key "items" :total 100 :offset offset :on-range handler
                              :a11y '(:label "Items")))
            :key "w")))

(defun rows-update (model message)
  (let ((model (copy-list model)))
    (case (first message)
      ((:range :scrolled)
       (setf (getf model :offset) (max 0 (min 95 (first (last message 2)))))
       model)
      (:pick (setf (getf model :picked) (second message)) model)
      (t model))))

(defun rows-program (&optional (handler :range))
  (make-program :model (list :offset 0 :picked nil :handler handler)
                :update #'rows-update :view #'rows-view))

(defparameter +items+ '("w" "items"))

(defun same-facts-p (a b)
  (null (set-exclusive-or a b :test #'equal)))

(deftest range-event
  (with-agent-run (ui (rows-program))
    (ok (equal '(:range 40 5) (fire-step ui +items+ :range 40 5))
        "the handler, then the offset and the count the view asks for")
    (ok (eql 40 (getf (ui-model ui) :offset)))
    (ok (equal (item-keys 40 5) (child-keys ui "w" "items")))
    (ok (eql 40 (snap-prop ui +items+ :offset)))
    (ok (eql 100 (snap-prop ui +items+ :total))))
  (testing "a handler that is a list"
    (with-agent-run (ui (rows-program '(:scrolled "items")))
      (ok (equal '(:scrolled "items" 40 5) (fire-step ui +items+ :range 40 5)))
      (ok (eql 40 (getf (ui-model ui) :offset)))))
  (testing "no handler: the event is dropped"
    (with-agent-run (ui (rows-program nil))
      (ok (null (fire-step ui +items+ :range 40 5)))
      (ok (eql 0 (getf (ui-model ui) :offset))))))

(deftest range-is-dropped-offline-by-default
  (with-agent-run (ui (rows-program))
    (ok (eq :drop (ui-offline-rule ui 'collection +items+ :range))
        "a range asked while away is a position, not an edit")
    (ok (eq :queue (ui-offline-rule ui 'button '("w" "items" "item-1") :click)))))

(deftest collection-facts
  (with-agent-run (ui (rows-program))
    (let ((c (ui-handle ui +items+)))
      (flet ((rows (from)
               (loop for i from from below (+ from 5)
                     collect (list :row c (ui-handle ui (append +items+ (item-keys i 1))) i))))
        (ok (equal (list (list :total c 100)) (ui-facts ui :total)))
        (ok (same-facts-p (rows 0) (ui-facts ui :row)))
        (ok (has-fact-p ui (list :handler c :range)))
        (fire-step ui +items+ :range 3 5)
        (ok (same-facts-p (rows 3) (ui-facts ui :row))
            "one fact per row of the window, whatever the total")
        (ok (equal (list (list :total c 100)) (ui-facts ui :total)))))))

(deftest row-that-left-is-gone
  (with-agent-run (ui (rows-program))
    (let ((old (ui-handle ui '("w" "items" "item-1")))
          (commit (ui-run-commit ui))
          (view (ui-attach-view ui :id "v")))
      (fire-step ui +items+ :range 40 5)
      (ok (null (ui-handle ui '("w" "items" "item-1"))))
      (ok (equal '((:id 1 :status :refused :reason :gone))
                 (ui-deliver ui view (list (uev 1 old :click :commit commit))))
          "an event of a view against a row that left the window")
      (fire-step ui +items+ :range 0 5)
      (let ((back (ui-handle ui '("w" "items" "item-1"))))
        (ok (and (integerp back) (/= back old)) "the row is back as a new node")
        (ok (equal '((:id 2 :status :refused :reason :gone))
                   (ui-deliver ui view (list (uev 2 old :click :commit commit))))
            "the old handle stays gone"))
      (ok (null (getf (ui-model ui) :picked))))))

(deftest headless-view-follows-the-window
  (with-agent-run (ui (rows-program))
    (let ((view (make-headless-view ui :id "v")))
      (flet ((rows ()
               (mapcar #'snap-key
                       (snap-children (find-snapshot (headless-view-snapshot view) +items+)))))
        (fire-step ui +items+ :range 40 5)
        (ok (= (ui-run-commit ui) (headless-view-commit view)))
        (ok (equal (item-keys 40 5) (rows)) "a window shift is a commit of ordinary ops")
        (testing "a view that was away resyncs to the window as it is"
          (headless-view-drop view)
          (fire-step ui +items+ :range 10 5)
          (headless-view-return view)
          (ok (= (ui-run-commit ui) (headless-view-commit view)))
          (ok (equal (item-keys 10 5) (rows)))
          (ok (eql 10 (cdr (assoc :offset (snap-props (find-snapshot (headless-view-snapshot view)
                                                                     +items+)))))))))))

(deftest find-sees-the-window
  (with-agent-run (ui (rows-program))
    (fire-step ui +items+ :range 40 5)
    (ok (equal '(("w" "items" "item-42")) (ui-find :name "Item 42" :run ui)))
    (ok (null (ui-find :name "Item 2" :run ui)) "nothing is materialised to answer")))

;;; ---- the agent ----

(deftest collection-in-the-agent-tree
  (with-agent-run (ui (rows-program))
    (fire-step ui +items+ :range 40 5)
    (let ((node (ui-tree :run ui :root +items+)))
      (ok (eq :list (getf node :role)))
      (ok (equal "Items" (getf node :name)))
      (ok (eql 100 (getf node :total)))
      (ok (eql 40 (getf node :offset)))
      (ok (equal '(:range) (getf node :actions)))
      (ok (equal '(:role :name :class :path :total :offset :actions :children)
                 (loop for key in node by #'cddr collect key))
          "the total, then the offset, where a node's state goes")
      (let ((row (third (getf node :children))))
        (ok (equal '("w" "items" "item-42") (getf row :path)))
        (ok (eql 42 (getf row :index)))
        (ok (equal '(:role :name :class :path :index :actions)
                   (loop for key in row by #'cddr collect key))
            "the index right after the path")))
    (testing "a row read as a root has its index too"
      (ok (eql 42 (getf (ui-tree :run ui :root '("w" "items" "item-42")) :index))))
    (testing "a node outside a collection has none"
      (ok (not (member :index (ui-tree :run ui :root '("w" "picked"))))))))

(deftest collection-by-indices-in-the-agent-tree
  (let ((view (lambda (model)
                (declare (ignore model))
                (windowed (collection (list (item-row 3) (item-row 40) (item-row 41))
                                       :key "items" :indices '(3 40 41))))))
    (with-agent-run (ui (make-program :view view))
      (let ((node (ui-tree :run ui :root +items+)))
        (ok (equal '(3 40 41) (getf node :indices)))
        (ok (not (member :offset node)))
        (ok (not (member :total node)) "a total that is not known is not shown")
        (ok (equal '(3 40 41) (mapcar (lambda (row) (getf row :index)) (getf node :children))))))))

(deftest collection-in-the-tree-text
  (with-agent-run (ui (rows-program))
    (fire-step ui +items+ :range 40 2)
    (ok (equal (format nil "list \"Items\" [w items] rows 40-44 of 100~@
                            ~2Tbutton \"Item 40\" [w items item-40] #40~@
                            ~2Tbutton \"Item 41\" [w items item-41] #41~@
                            ~2Tbutton \"Item 42\" [w items item-42] #42~@
                            ~2Tbutton \"Item 43\" [w items item-43] #43~@
                            ~2Tbutton \"Item 44\" [w items item-44] #44~%")
               (ui-tree-text (ui-tree :run ui :root +items+))))
    (ok (equal (format nil "list \"Items\" [w items] rows 40-44 of 100 (5 children not shown)~%")
               (ui-tree-text (ui-tree :run ui :root +items+ :depth 0)))))
  (flet ((line (collection)
           (with-agent-run (ui (make-program :view (lambda (model)
                                                     (declare (ignore model))
                                                     (windowed collection))))
             (ui-tree-text (ui-tree :run ui :root +items+ :depth 0)))))
    (ok (equal (format nil "list [w items] rows 3, 40-41 of 100 (3 children not shown)~%")
               (line (collection (list (item-row 3) (item-row 40) (item-row 41))
                                 :key "items" :total 100 :indices '(3 40 41))))
        "indices print as runs")
    (ok (equal (format nil "list [w items] rows 7-8 (2 children not shown)~%")
               (line (collection (item-rows 7 2) :key "items" :offset 7)))
        "a total that is not known is not printed")
    (ok (equal (format nil "list [w items] no rows of 100~%")
               (line (collection nil :key "items" :total 100))))))

(deftest ui-row-finds-a-row
  (with-agent-run (ui (rows-program))
    (fire-step ui +items+ :range 40 5)
    (ok (equal '(("w" "items" "item-42") 100)
               (multiple-value-list (ui-row +items+ 42 :run ui))))
    (ok (equal '(nil 100) (multiple-value-list (ui-row +items+ 2 :run ui)))
        "an item outside the window: no path, and the total to ask a range with")
    (ok (signals (setf *ul-sink* (ui-row '("w" "picked") 0 :run ui)) 'ui-error)
        "the path names a mounted collection")
    (ok (signals (setf *ul-sink* (ui-row '("w" "nothing") 0 :run ui)) 'ui-error))))

(deftest agent-asks-for-a-range
  (with-agent-run (ui (rows-program))
    (let ((report (ui-act +items+ :range :value '(40 5) :run ui)))
      (ok (eql 40 (getf (ui-model ui) :offset)))
      (ok (equal (list +items+) (getf report :changed)))
      (ok (equal (loop for key in (item-keys 0 5) collect (append +items+ (list key)))
                 (getf report :closed))))
    (ok (equal '("w" "items" "item-42") (ui-row +items+ 42 :run ui)))
    (ok (plist-same-p '(:ops 1 :changed (("w" "picked")) :closed nil)
                      (ui-act '("w" "items" "item-42") :click :run ui))
        "then acts on the row")
    (ok (eql 42 (getf (ui-model ui) :picked)))
    (testing "the value is (offset count)"
      (ok (signals (setf *ul-sink* (ui-act +items+ :range :value 40 :run ui)) 'type-error))
      (ok (signals (setf *ul-sink* (ui-act +items+ :range :value '(-1 5) :run ui)) 'type-error))
      (ok (signals (setf *ul-sink* (ui-act +items+ :range :value '(40 5 1) :run ui)) 'type-error)))))

(deftest outside-the-window
  (with-agent-run (ui (rows-program))
    (let ((c (refusal (lambda () (ui-act '("w" "items" "item-42") :click :run ui)))))
      (ok (equal '(:outside-window :click ("w" "items" "item-42")) (refusal-facts c))
          "not :missing: the item may exist, the window does not hold it")
      (ok (equal +items+ (ui-error-collection c)) "the collection to ask a range of"))
    (testing "a read too"
      (let ((c (refusal (lambda () (ui-tree :run ui :root '("w" "items" "item-42"))))))
        (ok (eq :outside-window (ui-error-reason c)))
        (ok (equal +items+ (ui-error-collection c)))))
    (testing "elsewhere a path that is not mounted is :missing, with no collection"
      (let ((c (refusal (lambda () (ui-act '("w" "nothing") :click :run ui)))))
        (ok (eq :missing (ui-error-reason c)))
        (ok (null (ui-error-collection c)))))
    (testing "like :missing, it is not logged"
      (ok (null (agent-log-lines
                 (captured-log (lambda ()
                                 (refusal (lambda ()
                                            (ui-act '("w" "items" "item-42") :click :run ui)))))))))))

(deftest whole-list-in-the-window-is-missing
  (let ((view (lambda (model)
                (declare (ignore model))
                (windowed (collection (item-rows 0 3) :key "items" :total 3)))))
    (with-agent-run (ui (make-program :view view))
      (ok (eq :missing
              (ui-error-reason (refusal (lambda () (ui-act '("w" "items" "item-7") :click :run ui)))))
          "the collection holds all its items: there is no window to move"))))

;;; ---- the gallery ----

(deftest gallery-catalog
  (ok (equal '(:counter :form :todo :browser :windows :clock :unlabelled)
             (stack-ui-gallery:gallery-names))
      "the 0.5.0 names: what a published backend probe iterates")
  (ok (equal '(:counter :form :todo :browser :windows :clock :unlabelled :catalog)
             (stack-ui-gallery:gallery-names :all t)))
  (let ((ui (make-headless-ui (stack-ui-gallery:gallery-program :catalog))))
    (unwind-protect
         (progn
           (ok (equal (item-keys 0 20) (child-keys ui "main" "items")) "a window of 20 of 5000")
           (run-script ui (stack-ui-gallery:gallery-script :catalog))
           (let ((failed (failed-checks ui (stack-ui-gallery:gallery-checks :catalog))))
             (ok (null failed) (format nil "failed checks ~S" failed)))
           (ok (equal "Picked: Item 41" (snap-prop ui '("main" "picked") :string)))
           (ok (eql 4980 (snap-prop ui '("main" "items") :offset)) "a range past the end is clamped")
           (ok (equal (item-keys 4980 20) (child-keys ui "main" "items"))))
      (ui-stop ui)))
  (testing "the script as an agent does it"
    (ok (equal '((:act ("main" "items" "item-3") :click)
                 (:act ("main" "items") :range (40 20))
                 (:act ("main" "items" "item-41") :click)
                 (:act ("main" "items") :range (4990 20)))
               (stack-ui-gallery:gallery-agent-script :catalog)))))
