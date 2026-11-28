(in-package #:ui-protocol)

;;; Accessibility lint (brief: "Accessibility fields"). STUBBED.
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

(%defstub a11y-violations (tree))
