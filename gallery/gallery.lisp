(in-package #:stack-ui-gallery)

;;; ui-protocol/gallery: the programs every backend probe runs (Toga's testbed
;;; idea). Plain ui-protocol programs; no backend code. The probes (headless
;;; in U0, webview in U1, IUP in U2) mount each one, apply its script and
;;; compare their state with its checks.
;;;
;;; (gallery-names)        -> the program names, keywords, in order
;;; (gallery-program name) -> a fresh program instance
;;; (gallery-script name)  -> a list of steps:
;;;   (:fire key-path event . payload)  a native event (key path NIL: the app),
;;;                                     then one batch
;;;   (:advance seconds)                the clock moves (each due timer fires,
;;;                                     a batch after each)
;;; (gallery-agent-script name) -> the script as an agent does it: each
;;;   (:fire key-path event . payload) that an agent action covers becomes
;;;   (:act key-path action [value]) (for UI-ACT; :button label becomes
;;;   :dismiss label). Steps on the app (key path NIL), :resize, :focus,
;;;   :drop and :advance stay.
;;; (gallery-checks name)  -> a list of checks on the final state:
;;;   (:prop key-path prop value)       the node's prop is EQUAL to VALUE
;;;   (:children key-path keys)         its children's effective keys, in order
;;;   (:absent key-path)                no node there
;;;   (:quit-p boolean)                 whether the run has quit
;;; Unknown NAME -> ERROR.

;;; Slice UL (0.6.0): (gallery-names) keeps the seven names of 0.5.0, which a
;;; published probe iterates; (gallery-names :all t) adds :catalog, a window
;;; of 20 on a list of 5000 (COLLECTION, :ON-RANGE). A script step
;;; (:fire key-path :range offset count) is (:act key-path :range (offset
;;; count)) for an agent.

(defun put (plist key value)
  "A copy of PLIST with KEY set to VALUE."
  (let ((copy (copy-list plist)))
    (setf (getf copy key) value)
    copy))

;;; ---- counter: text, buttons, a disabled button ----

(defclass counter () ())

(defmethod ui-init ((p counter))
  (values 0 nil))

(defmethod ui-update ((p counter) model message)
  (values (case message
            (:inc (1+ model))
            (:dec (1- model))
            (t model))
          nil))

(defmethod ui-view ((p counter) model)
  (window (list (text (format nil "Count: ~D" model) :key "count")
                (button "+" :key "inc" :on-click :inc)
                (button "-" :key "dec" :on-click :dec :enabled (plusp model)))
          :key "main" :title "Counter"))

;;; ---- form: controlled inputs, a submitted field plist ----

(defclass form-demo () ())

(defmethod ui-init ((p form-demo))
  (values (list :name "" :age nil :news nil :color "red" :saved nil) nil))

(defmethod ui-update ((p form-demo) model message)
  (values (if (consp message)
              (destructuring-bind (kind &optional value) message
                (case kind
                  (:name (put model :name value))
                  (:age (put model :age value))
                  (:news (put model :news value))
                  (:color (put model :color value))
                  (:save (put model :saved value))
                  (t model)))
              model)
          nil))

(defmethod ui-view ((p form-demo) model)
  (let ((saved (getf model :saved)))
    (window (list (form (list (text-input "name" :key "name" :label "Name"
                                                 :value (getf model :name) :on-change :name)
                              (number-input "age" :key "age" :label "Age"
                                                  :value (getf model :age) :on-change :age)
                              (checkbox "news" :key "news" :label "Newsletter"
                                               :checked (getf model :news) :on-change :news)
                              (select-input "color" '("red" "green" "blue") :key "color"
                                                    :label "Colour" :value (getf model :color)
                                                    :on-change :color)
                              (submit-button "Save" :key "save"))
                        :key "profile" :on-submit :save)
                  (text (if saved
                            (format nil "Saved ~A, ~A, ~A, ~A" (getf saved :name)
                                    (getf saved :age) (getf saved :news) (getf saved :color))
                            "Not saved")
                        :key "status"))
            :key "main" :title "Form")))

;;; ---- todo: a keyed list, removal and reordering ----

(defclass todo () ())

(defmethod ui-init ((p todo))
  (values (list :next 1 :draft "" :items '()) nil))

(defun add-item (model title)
  (if (plusp (length title))
      (let ((next (getf model :next)))
        (put (put (put model :items (append (getf model :items) (list (cons next title))))
                  :next (1+ next))
             :draft ""))
      model))

(defmethod ui-update ((p todo) model message)
  (values (cond ((eq message :add) (add-item model (getf model :draft)))
                ((eq message :reverse) (put model :items (reverse (getf model :items))))
                ((and (consp message) (eq (first message) :draft))
                 (put model :draft (second message)))
                ((and (consp message) (eq (first message) :add))
                 (add-item model (second message)))
                ((and (consp message) (eq (first message) :remove))
                 (put model :items (remove (second message) (getf model :items) :key #'car)))
                (t model))
          nil))

(defmethod ui-view ((p todo) model)
  (window (list (text-input "new" :key "new" :label "New item" :value (getf model :draft)
                                  :on-change :draft :on-submit :add)
                (button "Add" :key "add" :on-click :add)
                (button "Reverse" :key "reverse" :on-click :reverse)
                (stack (mapcar (lambda (item)
                                 (stack (list (text (cdr item) :key "title")
                                              (button "Remove" :key "remove"
                                                               :on-click (list :remove (car item))
                                                               :a11y (list :label (format nil "Remove ~A"
                                                                                          (cdr item)))))
                                        :key (car item) :direction :horizontal))
                               (getf model :items))
                       :key "items"))
          :key "main" :title "Todo"))

;;; ---- browser: tabs, a sorted and paged table, details ----

(defparameter +people+
  '((:name "Ada" :age 36) (:name "Bob" :age 25) (:name "Cy" :age 41)))

(defclass browser () ())

(defmethod ui-init ((p browser))
  (values (list :tab "people" :open nil :sort nil :page 1 :picked nil) nil))

(defmethod ui-update ((p browser) model message)
  (values (if (consp message)
              (destructuring-bind (kind &optional value) message
                (case kind
                  (:tab (put model :tab value))
                  (:open (put model :open value))
                  (:sort (put (put model :sort value) :page 1))
                  (:page (put model :page value))
                  (:pick (put model :picked (getf (nth value +people+) :name)))
                  (t model)))
              model)
          nil))

(defmethod ui-view ((p browser) model)
  (window (list (tabs '(("people" . "People") ("about" . "About"))
                      :key "tabs" :active (getf model :tab) :on-select :tab
                      :content (if (equal (getf model :tab) "people")
                                   (table +people+
                                          (list (canvas:column "Name" :name :name "name" :sortable t)
                                                (canvas:column "Age" :age :name "age" :sortable t))
                                          :key "people" :sort (getf model :sort)
                                          :page (getf model :page) :page-size 2 :caption "People"
                                          :on-sort :sort :on-page :page :on-activate :pick)
                                   (code-block "ui-protocol gallery" :key "about-text")))
                (details "More" (list (text "Hidden text" :key "hidden"))
                         :key "more" :open (getf model :open) :on-toggle :open)
                (text (format nil "Picked: ~A" (or (getf model :picked) "nobody")) :key "picked"))
          :key "main" :title "Browser"))

;;; ---- windows: menus, dialog, alert, file chooser, tray, window events ----

(defclass windows () ())

(defmethod ui-init ((p windows))
  (values (list :dialog nil :alert nil :chooser nil :files nil :size nil :focused nil
                :answer nil)
          nil))

(defmethod ui-update ((p windows) model message)
  (values (let ((kind (if (consp message) (first message) message))
                (args (if (consp message) (rest message) nil)))
            (case kind
              (:open (put model :chooser t))
              (:chosen (put (put model :files (first args)) :chooser nil))
              (:cancelled (put model :chooser nil))
              (:about (put model :dialog t))
              (:close-dialog (put model :dialog nil))
              (:resized (put model :size args))
              (:focused (put model :focused (first args)))
              (:dropped (put model :files (first args)))
              (:quit-clicked (put model :alert t))
              (:quit-yes (put (put model :answer :yes) :alert nil))
              (:quit-no (put (put model :answer :no) :alert nil))
              (t model)))
          nil))

(defmethod ui-view ((p windows) model)
  (list
   (window (append
            (list (menu-bar (list (menu "File"
                                        (list (menu-item "Open..." :key "open" :shortcut "Ctrl+o"
                                                                 :on-click :open)
                                              (menu-separator :key "sep")
                                              (menu-item "About" :key "about" :on-click :about))
                                        :key "file"))
                            :key "bar")
                  (text (format nil "size=~A focus=~A files=~D answer=~A"
                                (getf model :size) (getf model :focused)
                                (length (getf model :files)) (getf model :answer))
                        :key "status"))
            (when (getf model :dialog)
              (list (dialog (list (text "Dialog body" :key "body")
                                  (button "Close" :key "close" :on-click :close-dialog))
                            :key "about-dialog" :title "About" :on-close :close-dialog)))
            (when (getf model :alert)
              (list (alert "Really quit?" :key "confirm" :title "Quit" :kind :question
                                          :buttons '(("Yes" . :quit-yes) ("No" . :quit-no))
                                          :on-close :quit-no)))
            (when (getf model :chooser)
              (list (file-chooser :key "chooser" :mode :open :title "Open"
                                  :filters '(("Lisp" "*.lisp" "*.asd")) :multiple t
                                  :on-choose :chosen :on-cancel :cancelled))))
           :key "main" :title "Windows" :on-resize :resized :on-focus :focused
           :on-drop :dropped :on-close :close-main)
   (tray :key "tray" :icon "app-icon" :tooltip "Gallery" :on-click :tray-click
         :menu (menu "Tray" (list (menu-item "Quit" :key "quit" :on-click :quit-clicked))
                     :key "tray-menu"))))

;;; ---- clock: every, app events, shortcuts ----

(defclass clock () ())

(defmethod ui-init ((p clock))
  (values (list :ticks 0 :time nil :running t :theme :light :saved 0) nil))

(defmethod ui-update ((p clock) model message)
  (values (let ((kind (if (consp message) (first message) message)))
            (case kind
              (:tick (put (put model :ticks (1+ (getf model :ticks))) :time (second message)))
              (:theme (put model :theme (second message)))
              (:save (put model :saved (1+ (getf model :saved))))
              (:toggle (put model :running (not (getf model :running))))
              (t model)))
          nil))

(defmethod ui-subscriptions ((p clock) model)
  (append (when (getf model :running) (list (every 1 :tick)))
          (list (app-event :appearance :theme)
                (shortcut "Ctrl+s" :save))))

(defmethod ui-view ((p clock) model)
  (window (list (text (format nil "~D" (getf model :ticks)) :key "ticks")
                (text (string-downcase (symbol-name (getf model :theme))) :key "theme")
                (text (format nil "~D" (getf model :saved)) :key "saved")
                (button (if (getf model :running) "Stop" "Start") :key "toggle" :on-click :toggle))
          :key "main" :title "Clock"))

;;; ---- unlabelled: accessibility violations on purpose ----

(defclass unlabelled () ())

(defmethod ui-init ((p unlabelled))
  (values nil nil))

(defmethod ui-view ((p unlabelled) model)
  (declare (ignore model))
  (window (list (button "" :key "icon-button" :on-click :noop)
                (text-input "q" :key "search" :on-change :q)
                (text-input "q2" :key "labelled-by-a11y" :a11y '(:label "Search"))
                (drawing-view :key "canvas")
                (drawing-view :key "named-canvas" :a11y '(:label "Plot")))
          :key "main" :title "Unlabelled"))

;;; ---- catalog: a windowed collection, range requests (slice UL) ----

(defparameter +catalog-total+ 5000)

(defparameter +catalog-window+ 20)

(defclass catalog () ())

(defmethod ui-init ((p catalog))
  (values (list :offset 0 :picked nil) nil))

(defmethod ui-update ((p catalog) model message)
  (values (if (consp message)
              (case (first message)
                ;; a view asks for rows: the window moves, clamped to the list
                (:range (put model :offset (max 0 (min (second message)
                                                       (- +catalog-total+ +catalog-window+)))))
                (:pick (put model :picked (second message)))
                (t model))
              model)
          nil))

(defmethod ui-view ((p catalog) model)
  (let ((offset (getf model :offset))
        (picked (getf model :picked)))
    (window (list (text (if picked (format nil "Picked: Item ~D" picked) "Picked: nothing")
                        :key "picked")
                  ;; the rows of the window only: the tree holds 20 of the 5000
                  (collection (loop for i from offset below (+ offset +catalog-window+)
                                    collect (button (format nil "Item ~D" i)
                                                    :key (format nil "item-~D" i)
                                                    :on-click (list :pick i)))
                              :key "items" :total +catalog-total+ :offset offset
                              :on-range :range :a11y '(:label "Items")))
            :key "main" :title "Catalog")))

;;; ---- the table ----

(defparameter *gallery*
  '((:counter counter
     ((:fire ("main" "dec") :click)
      (:fire ("main" "inc") :click)
      (:fire ("main" "inc") :click)
      (:fire ("main" "inc") :click)
      (:fire ("main" "dec") :click))
     ((:prop ("main" "count") :string "Count: 2")
      (:prop ("main" "dec") :enabled t)
      (:children ("main") ("count" "inc" "dec"))
      (:quit-p nil)))
    (:form form-demo
     ((:fire ("main" "profile" "name") :change "Ada")
      (:fire ("main" "profile" "age") :change "36")
      (:fire ("main" "profile" "news") :change t)
      (:fire ("main" "profile" "color") :change "green")
      (:fire ("main" "profile") :submit))
     ((:prop ("main" "status") :string "Saved Ada, 36, on, green")
      (:prop ("main" "profile" "name") :value "Ada")
      (:prop ("main" "profile" "news") :checked t)
      (:prop ("main" "profile" "color") :value "green")))
    (:todo todo
     ((:fire ("main" "new") :change "a")
      (:fire ("main" "add") :click)
      (:fire ("main" "new") :change "b")
      (:fire ("main" "new") :submit)
      (:fire ("main" "new") :change "c")
      (:fire ("main" "add") :click)
      (:fire ("main" "items" 2 "remove") :click)
      (:fire ("main" "reverse") :click))
     ((:children ("main" "items") (3 1))
      (:prop ("main" "items" 3 "title") :string "c")
      (:prop ("main" "items" 1 "title") :string "a")
      (:absent ("main" "items" 2))
      (:prop ("main" "new") :value "")))
    (:browser browser
     ((:fire ("main" "tabs" "people") :sort "-age")
      (:fire ("main" "tabs" "people") :page 2)
      (:fire ("main" "tabs" "people") :activate 1)
      (:fire ("main" "more") :toggle t)
      (:fire ("main" "tabs") :select "about")
      (:fire ("main" "tabs") :select "people"))
     ((:prop ("main" "picked") :string "Picked: Bob")
      (:prop ("main" "more") :open t)
      (:prop ("main" "tabs") :active "people")
      (:prop ("main" "tabs" "people") :rows ((1 "Bob" "25")))
      (:prop ("main" "tabs" "people") :sort "-age")
      (:prop ("main" "tabs" "people") :page 2)
      (:prop ("main" "tabs" "people") :page-count 2)
      (:absent ("main" "tabs" "about-text"))))
    (:windows windows
     ((:fire ("main") :resize 800 600)
      (:fire ("main") :focus t)
      (:fire ("main" "bar" "file" "about") :click)
      (:fire ("main" "about-dialog" "close") :click)
      (:fire ("main") :drop ("/tmp/x.txt"))
      (:fire ("main" "bar" "file" "open") :click)
      (:fire ("main" "chooser") :choose ("/tmp/a.lisp" "/tmp/b.asd"))
      (:fire ("tray" "tray-menu" "quit") :click)
      (:fire ("main" "confirm") :button "No")
      (:fire ("main") :close))
     ((:prop ("main" "status") :string "size=(800 600) focus=T files=2 answer=NO")
      (:absent ("main" "about-dialog"))
      (:absent ("main" "chooser"))
      (:absent ("main" "confirm"))
      (:children ("main") ("bar" "status"))
      (:prop ("main" "bar" "file" "open") :shortcut "Ctrl+o")
      (:prop ("tray") :tooltip "Gallery")
      (:quit-p nil)))
    (:clock clock
     ((:advance 3)
      (:fire nil :appearance :dark)
      (:fire nil :shortcut "Ctrl+s")
      (:fire ("main" "toggle") :click)
      (:advance 2))
     ((:prop ("main" "ticks") :string "3")
      (:prop ("main" "theme") :string "dark")
      (:prop ("main" "saved") :string "1")
      (:prop ("main" "toggle") :label "Start")))
    (:unlabelled unlabelled
     ()
     ((:children ("main") ("icon-button" "search" "labelled-by-a11y" "canvas" "named-canvas"))))
    (:catalog catalog
              ((:fire ("main" "items" "item-3") :click)
               (:fire ("main" "items") :range 40 20)
               (:fire ("main" "items" "item-41") :click)
               (:fire ("main" "items") :range 4990 20))
              ((:prop ("main" "picked") :string "Picked: Item 41")
               (:prop ("main" "items") :total 5000)
               (:prop ("main" "items") :offset 4980)
               (:children ("main") ("picked" "items"))
               (:absent ("main" "items" "item-41"))
               (:prop ("main" "items" "item-4999") :label "Item 4999")
               (:quit-p nil))))
  "(name class script checks) per gallery program.")

(defparameter +later-names+ '(:catalog)
  "The programs added after 0.5.0: (gallery-names) leaves them out, so a
published probe that iterates it meets no node class it does not know.")

(defparameter +un-names+ '(:vocabulary :selection)
  "The programs slice UN (0.8.0) adds, by name: GALLERY-PROGRAM, GALLERY-SCRIPT,
GALLERY-CHECKS and GALLERY-AGENT-SCRIPT take them. Whether (gallery-names :all
t) lists them is open: the brief says so, a sealed test of 0.6.0 expects the
eight names it has (.team-solve/task.md, \"Conflict\").")

(defun %entry (name)
  (when (member name +un-names+)
    ;; the skeleton of slice UN: the two programs are named, not written
    (error "ui-protocol 0.8.0 (slice UN) is not built yet: the gallery program ~S" name))
  (or (assoc name *gallery*)
      (error "no gallery program named ~S (one of ~S)" name (gallery-names :all t))))

(defun gallery-names (&key all)
  "The program names, in order. Without ALL, the names of 0.5.0: what a
published backend probe iterates. With ALL, also the programs later slices
added."
  (let ((names (mapcar #'first *gallery*)))
    (if all
        names
        (remove-if (lambda (name) (member name +later-names+)) names))))

(defun gallery-program (name)
  (make-instance (second (%entry name))))

(defun gallery-script (name)
  (copy-tree (third (%entry name))))

(defun %agent-step (step)
  "STEP of a script as an agent does it: (:act key-path action [value]) for a
:fire that an agent action covers, else STEP as it is."
  (if (and (eq (first step) :fire) (second step))
      (destructuring-bind (key-path event &rest payload) (rest step)
        (cond ((member event '(:click :change :toggle :select :sort :page :activate
                               :submit :choose :cancel :close))
               (list* :act key-path event payload))
              ((eq event :button) (list* :act key-path :dismiss payload))
              ;; the two numbers of a range request are the action's one value
              ((eq event :range) (list :act key-path :range payload))
              (t step)))
      step))

(defun gallery-agent-script (name)
  (mapcar #'%agent-step (gallery-script name)))

(defun gallery-checks (name)
  (copy-tree (fourth (%entry name))))
