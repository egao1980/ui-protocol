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
;;;
;;; Slice UN (0.8.0): two programs reached by name and listed by neither
;;; (gallery-names) nor (gallery-names :all t): :vocabulary (the leaves, the
;;; containers, a popover, a context menu, the field states) and :selection
;;; (a listbox, a lazy tree and a combobox on one model, with a drag from the
;;; list to the tree). For an agent a step (:fire menu-path :open node-path)
;;; is (:act node-path :menu), and :search is an action; a :drop stays a
;;; :fire (the agent's :drop names its source by key path, an event carries
;;; the payload).

;;;
;;; Slice UT (0.9.0): two tool windows, listed by (gallery-names :tools t) only:
;;; :debugger (the tool window of ui-protocol/debugger on a live run of :todo)
;;; and :restarts (its panel :stops on a run whose update signals on :boom).
;;; GALLERY-PROGRAM starts the target, a run on its own thread and a headless
;;; backend, and returns the tool window's program; (gallery-tool-target
;;; program) is the target, which the caller stops with UI-STOP. Three more
;;; script steps, for tools only: (:target-send message), a UI-SEND to the
;;; target; (:await key-path) and (:await-absent key-path), batches of the tool
;;; window in real time, for at most ten seconds, until a node is mounted there
;;; or none is. The target answers on its own thread, so a step that depends on
;;; it comes after an :await.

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

;;; ---- vocabulary (slice UN): the leaves, the containers, a popover, a
;;; context menu, the field states ----

(defclass vocabulary () ())

(defmethod ui-init ((p vocabulary))
  (values (list :volume 3 :dark nil :size "s" :split 30 :tip t :docs 0 :menu nil) nil))

(defmethod ui-update ((p vocabulary) model message)
  (values (if (consp message)
              (case (first message)
                (:volume (put model :volume (second message)))
                (:dark (put model :dark (second message)))
                (:size (put model :size (second message)))
                (:split (put model :split (second message)))
                ;; the context menu was opened on a node: its key path
                (:opened (put model :menu (car (last (second message)))))
                (t model))
              (case message
                (:docs (put model :docs (1+ (getf model :docs))))
                (:close-tip (put model :tip nil))
                (:mute (put model :volume 0))
                (t model)))
          nil))

(defmethod ui-view ((p vocabulary) model)
  (let ((volume (getf model :volume)))
    (window
     (list (heading "Vocabulary" :level 1 :key "title")
           (toolbar (list (link "Docs" :href "https://example.org/docs" :on-click :docs
                                       :key "docs")
                          (button "Info" :context-menu "ctx" :tooltip "More about this page"
                                         :key "info")
                          (icon "save" :label "Saved" :key "saved"))
                    :label "Tools" :key "tools")
           (separator :key "rule")
           (progress :value volume :max 10 :label "Volume" :key "level")
           (image "logo.png" :alt "Logo" :width 32 :height 32 :key "logo")
           (item-list (list (text "Leaves" :key "leaves") (text "Containers" :key "containers"))
                      :key "parts")
           (scroll (list (text "Line 1" :key "l1") (text "Line 2" :key "l2"))
                   :label "Log" :key "log")
           (split (list (stack (list (slider "volume" :label "Volume" :value volume
                                                      :min 0 :max 10 :step 1
                                                      :on-change :volume :key "volume")
                                     (switch "dark" :label "Dark" :checked (getf model :dark)
                                       :on-change :dark :key "dark")
                                     (radio-group "size" '(("s" . "Small") ("l" . "Large"))
                                                  :legend "Size" :value (getf model :size)
                                                  :on-change :size :key "size"))
                               :key "controls")
                        ;; the field states: read-only, an error, busy
                        (stack (list (text-input "owner" :label "Owner" :value "Ada"
                                                         :read-only t
                                                         :description "Set by the account"
                                                         :key "owner")
                                     (text-input "code" :label "Code" :value "x"
                                                        :error "Too short" :key "code")
                                     (button "Save" :busy t :key "save"))
                               :key "fields"))
                  :position (getf model :split) :on-change :split :key "panes")
           (status-bar (list (text (format nil "docs=~D menu=~A" (getf model :docs)
                                           (or (getf model :menu) "none"))
                                   :key "status"))
                       :key "foot")
           (and (getf model :tip)
                (popover (list (text "Right-click Info for its menu." :key "text"))
                         :anchor "tools" :on-close :close-tip :key "tip"))
           (menu "Info" (list (menu-item "Mute" :on-click :mute :key "mute"))
                 :on-open :opened :key "ctx"))
     :key "main" :title "Vocabulary")))

;;; ---- selection (slice UN): a listbox, a lazy tree and a combobox on one
;;; model, with a drag from the list to the tree ----

(defparameter +fruit+ '("apple" "apricot" "banana" "cherry"))

(defclass selection () ())

(defmethod ui-init ((p selection))
  (values (list :picked '("b") :open nil :loaded nil :folder nil :query "" :fruit nil
                :filed nil)
          nil))

(defmethod ui-update ((p selection) model message)
  (values (if (consp message)
              (case (first message)
                (:picked (put model :picked (second message)))
                (:folder (put model :folder (second message)))
                (:toggled (put model :open (second message)))
                ;; a view asks for the item's rows: they are loaded now
                (:kids (put model :loaded t))
                (:search (put model :query (second message)))
                (:fruit (put model :fruit (second message)))
                ;; (:filed FOLDER (:file KEY) POSITION CHILD-KEY)
                (:filed (put model :filed (list (second (third message)) (second message))))
                (t model))
              model)
          nil))

(defmethod ui-view ((p selection) model)
  (let ((query (getf model :query))
        (filed (getf model :filed)))
    (window
     (list (listbox (loop for (key label) in '(("a" "a.txt") ("b" "b.txt") ("c" "c.txt"))
                          collect (option label :key key :drag (list :file key)))
                    :label "Files" :selection-mode :multiple
                    :selected (getf model :picked) :on-select :picked :key "files")
           (tree (list ;; lazy: its rows come when a view asks for them
                  (tree-item "Inbox"
                             (and (getf model :loaded)
                                  (list (tree-item "Mail 1" nil :key "mail-1")
                                        (tree-item "Mail 2" nil :key "mail-2")))
                             :total (and (getf model :loaded) 2)
                             :expanded (getf model :open)
                             :on-toggle :toggled :on-range :kids :key "inbox")
                  (tree-item "Archive" nil :on-drop '(:filed "archive") :key "archive"))
                 :label "Folders" :selected (getf model :folder) :on-select :folder
                 :key "folders")
           (combobox "fruit"
                     (loop for name in +fruit+
                           when (eql 0 (search query name))
                             collect (option (string-capitalize name) :key name))
                     :label "Fruit" :value (getf model :fruit) :text query
                     :on-search :search :on-change :fruit :key "fruit")
           (text (if filed
                     (format nil "filed ~A in ~A" (first filed) (second filed))
                     "nothing filed")
                 :key "status"))
     :key "main" :title "Selection")))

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

(defparameter *un-gallery*
  '((:vocabulary vocabulary
                 ((:fire ("main" "tools" "docs") :click)
                  (:fire ("main" "panes" "controls" "volume") :change 7)
                  (:fire ("main" "panes" "controls" "dark") :change t)
                  (:fire ("main" "panes" "controls" "size") :change "l")
                  (:fire ("main" "panes") :change 55)
                  (:fire ("main" "tip") :close)
                  (:fire ("main" "ctx") :open ("main" "tools" "info"))
                  (:fire ("main" "ctx" "mute") :click))
                 ((:prop ("main" "panes" "controls" "volume") :value 0)
                  (:prop ("main" "level") :value 0)
                  (:prop ("main" "panes" "controls" "dark") :checked t)
                  (:prop ("main" "panes" "controls" "size") :value "l")
                  (:prop ("main" "panes") :position 55)
                  (:absent ("main" "tip"))
                  (:prop ("main" "foot" "status") :string "docs=1 menu=info")
                  (:prop ("main" "panes" "fields" "owner") :read-only t)
                  (:prop ("main" "panes" "fields" "code") :error "Too short")
                  (:prop ("main" "panes" "fields" "save") :busy t)
                  (:quit-p nil)))
    (:selection selection
                ((:fire ("main" "files") :select ("a" "c"))
                 (:fire ("main" "folders" "inbox") :toggle t)
                 (:fire ("main" "folders" "inbox") :range 0 20)
                 (:fire ("main" "folders") :select (("inbox" "mail-1")))
                 (:fire ("main" "fruit") :search "ap")
                 (:fire ("main" "fruit") :change "apricot")
                 (:fire ("main" "folders" "archive") :drop (:file "a") :on nil))
                ((:prop ("main" "files") :selected ("a" "c"))
                 (:prop ("main" "folders" "inbox") :expanded t)
                 (:prop ("main" "folders" "inbox") :total 2)
                 (:children ("main" "folders" "inbox") ("mail-1" "mail-2"))
                 (:prop ("main" "folders") :selected (("inbox" "mail-1")))
                 (:prop ("main" "fruit") :value "apricot")
                 (:prop ("main" "fruit") :text "ap")
                 (:children ("main" "fruit") ("apple" "apricot"))
                 (:prop ("main" "status") :string "filed a in archive")
                 (:quit-p nil))))
  "(name class script checks) per program of slice UN (0.8.0): reached by name
(GALLERY-PROGRAM, GALLERY-SCRIPT, GALLERY-CHECKS, GALLERY-AGENT-SCRIPT) and
listed by neither (gallery-names) nor (gallery-names :all t). The brief leaves
the listing to the owner: a sealed test of 0.6.0 pins (gallery-names :all t)
to its eight names, and published backend probes iterate (gallery-names).")

;;; ---- tools (slice UT): the debugger on a live run ----

(defclass breakable ()
  ()
  (:documentation "The target of :restarts: its update signals on the message :BOOM."))

(defmethod ui-init ((p breakable))
  (values 0 nil))

(defmethod ui-update ((p breakable) model message)
  (values (case message
            (:boom (error "the scripted condition of the gallery"))
            (:count (1+ model))
            (t model))
          nil))

(defmethod ui-view ((p breakable) model)
  (window (list (text (format nil "~D" model) :key "count")
                (button "Count" :key "add" :on-click :count)
                (button "Break" :key "break" :on-click :boom))
          :key "main" :title "Breakable"))

(defparameter *tool-gallery*
  '((:debugger (todo)
               ((:await ("debugger" "panels" "tree" "rows" 1))
                (:fire ("debugger" "panels" "tree" "rows" 1) :click)
                (:target-send (:add "milk"))
                (:fire ("debugger" "panels") :select "facts")
                ;; the answer passes the target's loop after the message
                (:fire ("debugger" "panels" "facts" "rows" "(:ENABLED 1)") :click)
                (:await ("debugger" "panels" "facts" "why"))
                (:fire ("debugger" "bar" "refresh") :click)
                (:advance 1)
                (:await ("debugger" "panels" "facts" "rows" "(:COMMIT 2)")))
               ((:prop ("debugger" "panels") :active "facts")
                (:prop ("debugger" "panels" "facts" "relation") :value "all")
                (:prop ("debugger" "bar" "refresh") :enabled t)
                (:absent ("debugger" "panels" "facts" "rows" "(:COMMIT 1)"))
                (:absent ("debugger" "stop"))
                (:quit-p nil)))
    (:restarts (breakable :panels (:stops))
               ((:target-send :boom)
                (:await ("debugger" "stop" "restarts" "r1"))
                ;; the second restart of a UI-UPDATE-ERROR is SKIP-MESSAGE
                (:fire ("debugger" "stop" "restarts" "r1") :click)
                (:await-absent ("debugger" "stop")))
               ((:prop ("debugger" "panels") :active "stops")
                (:absent ("debugger" "stop"))
                (:quit-p nil))))
  "(name (target-class . make-debugger-options) script checks) per tool window
of slice UT (0.9.0), listed by (gallery-names :tools t).")

(defun %entry (name)
  (or (assoc name *gallery*)
      (assoc name *un-gallery*)
      (assoc name *tool-gallery*)
      (error "no gallery program named ~S (one of ~S, or of ~S)" name
             (gallery-names :all t)
             (append (mapcar #'first *un-gallery*) (gallery-names :tools t)))))

(defun gallery-names (&key all tools)
  "The program names, in order. Without ALL, the names of 0.5.0: what a
published backend probe iterates. With ALL, also the programs later slices
added. With TOOLS, the tool windows instead: each has a target of its own
(GALLERY-TOOL-TARGET), and script steps the other programs do not use."
  (if tools
      (mapcar #'first *tool-gallery*)
      (let ((names (mapcar #'first *gallery*)))
        (if all
            names
            (remove-if (lambda (name) (member name +later-names+)) names)))))

(defun %start-target (program)
  "A live run of PROGRAM on a thread of its own, on a headless backend, with
:AGENT-ACCESS :ACT. The thread ends with the run. A stop nobody answers skips the
message: a probe does not reach the Lisp debugger."
  (let ((lock (bt:make-lock "gallery target"))
        (known (bt:make-condition-variable))
        (answer nil))
    (flet ((tell (run)
             (bt:with-lock-held (lock)
               (unless answer
                 (setf answer (list run))
                 (bt:condition-notify known)))))
      (bt:make-thread
       (lambda ()
         (unwind-protect
              (handler-bind ((ui-update-error
                               (lambda (condition)
                                 (let ((skip (find-restart 'skip-message condition)))
                                   ;; none: the condition goes on
                                   (when skip (invoke-restart skip))))))
                (let* ((backend (make-instance 'stack-ui-headless:headless-backend))
                       (run (make-ui-run program backend :agent-access :act)))
                  (unwind-protect (progn (ui-run-start run)
                                    (tell run)
                                    (backend-run-loop backend run))
                    (backend-stop backend))))
           ;; it did not start
           (tell nil)))
       :name "ui-protocol gallery target")
      (bt:with-lock-held (lock)
        (loop until answer do (bt:condition-wait known lock)))
      (or (first answer)
          (error "the gallery target ~S did not start" program)))))

(defun %tool-program (target-class &rest options)
  "The tool window's program on a new target, which has the inspection's debugger."
  (let* ((target (%start-target (make-instance target-class)))
         (inspection (stack-ui-debugger:ui-inspect target)))
    (setf (ui-run-debugger target) (stack-ui-debugger:ui-inspection-debugger inspection))
    (apply #'stack-ui-debugger:make-debugger inspection options)))

(defun gallery-program (name)
  "A new program of the gallery. A tool's comes with its target, a live run on its own
thread: stop that run (GALLERY-TOOL-TARGET, UI-STOP) when the tool is done."
  (let ((maker (second (%entry name))))
    (if (consp maker)
        (apply #'%tool-program maker)
        (make-instance maker))))

(defun gallery-tool-target (program)
  "The target run of PROGRAM, a tool of the gallery (GALLERY-PROGRAM); NIL for a
program that is no tool window."
  (when (typep program 'stack-ui-debugger:debugger)
    (stack-ui-debugger:ui-inspection-run (stack-ui-debugger:debugger-inspection program))))

(defun gallery-script (name)
  (copy-tree (third (%entry name))))

(defun %agent-step (step)
  "STEP of a script as an agent does it: (:act key-path action [value]) for a
:fire that an agent action covers, else STEP as it is."
  (if (and (eq (first step) :fire) (second step))
      (destructuring-bind (key-path event &rest payload) (rest step)
        (cond ((member event '(:click :change :toggle :select :sort :page :activate
                               :search :submit :choose :cancel :close))
               (list* :act key-path event payload))
              ((eq event :button) (list* :act key-path :dismiss payload))
              ;; the two numbers of a range request are the action's one value
              ((eq event :range) (list :act key-path :range payload))
              ;; a context menu opened on a node is that node's :menu action
              ((eq event :open) (list :act (first payload) :menu))
              (t step)))
      step))

(defun gallery-agent-script (name)
  (mapcar #'%agent-step (gallery-script name)))

(defun gallery-checks (name)
  (copy-tree (fourth (%entry name))))
