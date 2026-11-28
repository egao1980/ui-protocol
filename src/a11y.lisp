(in-package #:ui-protocol)

;;; Accessibility lint (brief: "Accessibility fields").
;;;
;;; (a11y-violations tree) -> a fresh list of (:kind K :key-path P), in tree
;;; order (depth first, children in order). TREE is a view (a WINDOW, a TRAY
;;; or a list of them); key paths use effective keys, as RECONCILE does.
;;; - :unnamed: an interactive node -- BUTTON, SUBMIT-BUTTON, MENU-ITEM,
;;;   TEXT-INPUT, TEXTAREA, NUMBER-INPUT, DATE-INPUT, CHECKBOX, SELECT-INPUT
;;;   (ui or plain canvas) -- whose label is NIL or "" and whose :A11Y has no
;;;   non-empty :LABEL.
;;; - :unnamed-image: a CHART (ui or plain canvas) with no title and no
;;;   description, or a DRAWING-VIEW, without a non-empty :A11Y :LABEL or
;;;   :DESCRIPTION. (A chart's title or description counts as its name.)
;;; A node whose :A11Y has :HIDDEN true is skipped (its children are not).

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
                       (canvas:input-component (canvas:input-label node)))))
      (cond ((typep node '(or button menu-item canvas:submit-button canvas:text-input
                           canvas:textarea canvas:number-input canvas:date-input
                           canvas:checkbox canvas:select-input))
             (unless (or (%named-p (label)) (%named-p (getf a11y :label)))
               :unnamed))
            ((typep node '(or canvas:chart drawing-view))
             (unless (or (and (typep node 'canvas:chart)
                              (or (%named-p (canvas:chart-title node))
                                  (%named-p (canvas:chart-description node))))
                         (%named-p (getf a11y :label))
                         (%named-p (getf a11y :description)))
               :unnamed-image))))))

(defun a11y-violations (tree)
  (let ((found '()))
    (labels ((walk (parent nodes path)
               (loop for (key . node) in (%siblings parent nodes path nil)
                     for node-path = (append path (list key))
                     do (unless (getf (%a11y-of node) :hidden)
                          (let ((kind (%a11y-violation node)))
                            (when kind
                              (push (list :kind kind :key-path node-path) found))))
                        (walk node (node-children node) node-path))))
      (walk :app (%view-roots tree) nil))
    (nreverse found)))
