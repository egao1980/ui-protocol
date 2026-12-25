(in-package #:ui-protocol)

;;; Accessibility lint (brief: "Accessibility fields").
;;;
;;; (a11y-violations tree) -> a fresh list of (:kind K :key-path P), in tree
;;; order (depth first, children in order). TREE is a view (a WINDOW, a TRAY
;;; or a list of them); key paths use effective keys, as RECONCILE does.
;;; - :unnamed: an interactive node -- BUTTON, SUBMIT-BUTTON, MENU-ITEM,
;;;   TEXT-INPUT, TEXTAREA, NUMBER-INPUT, DATE-INPUT, CHECKBOX, SELECT-INPUT
;;;   (ui or plain canvas), and since slice UN SLIDER, SWITCH, RADIO-GROUP
;;;   (its legend counts) and COMBOBOX -- whose label is NIL or "" and whose
;;;   :A11Y has no non-empty :LABEL.
;;; - :unnamed-image: a CHART (ui or plain canvas) with no title and no
;;;   description, or a DRAWING-VIEW, without a non-empty :A11Y :LABEL or
;;;   :DESCRIPTION. (A chart's title or description counts as its name.)
;;;   Slice UN: an IMAGE with no alt and no :A11Y :LABEL. An ICON with no
;;;   label is decoration: its constructor hides it, so it is skipped.
;;; - :context-menu (slice UN): a node whose :CONTEXT-MENU names no MENU that
;;;   is a direct child of its window. Reported after the node's own kind.
;;; A node whose :A11Y has :HIDDEN true is skipped (its children are not).
;;; A CHOOSE (slice UL): the lint is static and has no run to choose with, so
;;; it checks the node of every alternative, in order, each under the
;;; choose's key (the key path the chosen node would have, placement checked
;;; as for a chosen node), and reports the violations of any of them: one
;;; key path may be reported once per alternative. RECONCILE on such a tree
;;; still signals UI-TREE-ERROR :choose.

(defun %named-p (string)
  (and (stringp string) (plusp (length string))))

(defun %a11y-of (node)
  (and (typep node 'ui-node) (node-a11y node)))

(defun %a11y-violation (node)
  "The violation kind of NODE alone, or NIL."
  (let ((a11y (%a11y-of node)))
    (flet ((label () (typecase node
                       (button (button-label node))
                       (menu-item (menu-item-label node))
                       (canvas:submit-button (canvas:submit-label node))
                       (canvas:radio-group (or (canvas:radio-group-legend node)
                                               (canvas:input-label node)))
                       (canvas:input-component (canvas:input-label node))
                       (combobox (slot-value node 'label)))))
      (cond ((typep node '(or button menu-item canvas:submit-button canvas:text-input
                           canvas:textarea canvas:number-input canvas:date-input
                           canvas:checkbox canvas:select-input
                           canvas:slider canvas:switch canvas:radio-group combobox))
             (unless (or (%named-p (label)) (%named-p (getf a11y :label)))
               :unnamed))
            ((typep node 'canvas:image)
             ;; slice UN: an image's name is its alt
             (unless (or (%named-p (canvas:image-alt node)) (%named-p (getf a11y :label)))
               :unnamed-image))
            ((typep node '(or canvas:chart drawing-view))
             (unless (or (and (typep node 'canvas:chart)
                              (or (%named-p (canvas:chart-title node))
                                  (%named-p (canvas:chart-description node))))
                         (%named-p (getf a11y :label))
                         (%named-p (getf a11y :description)))
               :unnamed-image))))))

(defun a11y-violations (tree)
  (let ((found '()))
    (labels ((lint (node node-path menus)
               (unless (getf (%a11y-of node) :hidden)
                 (let ((kind (%a11y-violation node)))
                   (when kind
                     (push (list :kind kind :key-path node-path) found))))
               ;; slice UN: a :context-menu names a menu child of the window
               (let ((menu (and (typep node 'ui-node)
                                (assoc :context-menu (%node-ext node)))))
                 (when (and menu (not (member (cdr menu) menus :test #'equal)))
                   (push (list :kind :context-menu :key-path node-path) found)))
               (walk node (node-children node) node-path menus))
             (walk (parent nodes path menus)
               ;; the sibling pass of RECONCILE; a CHOOSE is noted, with the
               ;; key path its chosen node would have, and gives no node
               (let* ((items '())
                      (entries (%sibling-entries
                                parent nodes path nil
                                (lambda (choose key-path position)
                                  (push (list position key-path choose) items)
                                  nil)))
                      (menus (if (typep parent 'window)
                                 (loop for (key node) in entries
                                       when (typep node 'menu) collect key)
                                 menus)))
                 (loop for (key node position) in entries
                       do (push (list position (append path (list key)) node) items))
                 (loop for (nil node-path node) in (sort items #'< :key #'first)
                       do (if (typep node 'choose)
                              (dolist (alternative (choose-alternatives node))
                                (let ((chosen (alternative-node alternative)))
                                  (%check-placement parent chosen)
                                  (lint chosen node-path menus)))
                              (lint node node-path menus))))))
      (walk :app (%view-roots tree) nil nil))
    (nreverse found)))
