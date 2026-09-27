#lang racket/base
;; A host-agnostic accessibility tree for the skia platform (racket-gui#41).
;;
;; The tree mirrors the view tree (view.rkt): each view may be owned by a wx
;; object (window%, item.rkt subclasses, etc) that answers `get-a11y-node`
;; with an `a11y-node` describing itself, or `#f` if it is not itself a
;; semantic element (a plain layout view, e.g. group-panel's inner content
;; view). A `#f` node's subviews are still walked and spliced into the parent
;; node's children, so the accessibility tree can be shallower than the view
;; tree.
;;
;; A node's children usually just are its view's subviews (walked the same
;; way), but a widget that draws several logical items in one view -- a
;; radio-box's buttons, a list-box's rows, a tab-panel's tabs -- has no
;; subview per item. Such a widget supplies its own `children-thunk`
;; returning synthetic a11y-node values (view = #f, bounds computed from the
;; widget's own layout) instead of relying on the view walk.
;;
;; Nothing here is computed until something walks the tree -- a bridge (like
;; host-cocoa.rkt's NSAccessibility glue) or a test -- so a run with no
;; assistive client attached pays nothing beyond the `get-a11y-node` methods
;; existing (#41 "no measurable keystroke cost when no assistive client is
;; attached"). A future host (iOS/UIAccessibility, GTK/AT-SPI, Windows/UIA --
;; racket-gui#42) plugs in by walking the same tree and calling `a11y-notify`
;; the same way; nothing here is macOS-specific.
(require racket/class
         "view.rkt")

(provide (struct-out a11y-node)
         a11y-node-bounds
         make-a11y-node
         a11y-node-children
         a11y-tree-for-view
         a11y-perform
         current-a11y-notify-proc
         a11y-notify)

;; role: a symbol, one of
;;   'window 'group 'static-text 'button 'check-box 'radio-button 'radio-group
;;   'combo-box 'list-box 'list-item 'tab-group 'tab 'slider 'scroll-bar
;;   'progress-indicator 'text-field
;; label: string or #f -- the accessible name
;; value: string, real, boolean, or #f -- current content/value, if any
;; state: list of symbols, any of 'disabled 'focused 'selected 'expanded 'busy
;; actions: assoc list (symbol . (-> void)), e.g. '((press . thunk))
;;   recognized action symbols: 'press 'increment 'decrement 'confirm
;; bounds-thunk: (-> (values real real real real)) -- x y w h in the
;;   coordinate space of the root (top) view, i.e. window client points
;; children-thunk: (-> (listof a11y-node)) or #f -- #f means "walk view's
;;   subviews" (the usual case; see `a11y-node-children`)
;; view: the view% this node is anchored to (identity), or #f for a
;;   synthetic node (radio-box items, list rows, tabs) that has none
(struct a11y-node (role label value state actions bounds-thunk children-thunk view)
  #:transparent)

;; convenience constructor with keyword defaults, for widgets
(define (make-a11y-node #:role role
                        #:view view
                        #:label [label #f]
                        #:value [value #f]
                        #:state [state null]
                        #:actions [actions null]
                        #:bounds [bounds-thunk (lambda () (view-bounds-in-root view))]
                        #:children [children-thunk #f])
  (a11y-node role label value state actions bounds-thunk children-thunk view))

(define (view-bounds-in-root v)
  (define-values (ax ay) (send v to-root 0 0))
  (values ax ay (send v get-width) (send v get-height)))

(define (a11y-node-bounds n)
  (call-with-values (a11y-node-bounds-thunk n) list))

;; run a node's named action, if it has one
(define (a11y-perform n action-name)
  (define a (assq action-name (a11y-node-actions n)))
  (when a ((cdr a))))

;; the children of a node: its own children-thunk if it has one, else the
;; (hoisted) nodes of its view's subviews
(define (a11y-node-children n)
  (cond
    [(a11y-node-children-thunk n) ((a11y-node-children-thunk n))]
    [(a11y-node-view n) (a11y-children (a11y-node-view n))]
    [else null]))

;; ------------------------------------------------------------
;; tree construction: walk the view tree, hoisting the children of views
;; whose wx object has no node of its own.

(define (view-a11y-node v)
  (define wx (and (not (send v is-hidden?)) (send v get-wx)))
  ;; not every view's owner is a window% (e.g. scrollbar.rkt's scroller% is a
  ;; plain object%): treat one with no get-a11y-node as "no node"
  (and wx (object-method-arity-includes? wx 'get-a11y-node 0) (send wx get-a11y-node)))

;; -> list of a11y-node, for the subviews of `v` (hoisting through any
;; subview whose wx object has no node)
(define (a11y-children v)
  (for*/list ([sv (in-list (send v get-subviews))]
              #:unless (send sv is-hidden?)
              [n (in-list (a11y-nodes-for sv))])
    n))

;; -> list of a11y-node for `v` itself: either a singleton list (v has a
;; node) or the hoisted list of its subviews' nodes
(define (a11y-nodes-for v)
  (define n (view-a11y-node v))
  (if n (list n) (a11y-children v)))

;; the tree rooted at a top-level view (a frame's root view, typically):
;; the top view itself is usually a plain layout view, so this returns its
;; (possibly hoisted) children directly, i.e. the top-level semantic nodes.
(define (a11y-tree-for-view v)
  (a11y-nodes-for v))

;; ------------------------------------------------------------
;; change notifications: a host bridge installs a proc here to learn when a
;; node changed (value/focus/layout), so it can tell the assistive client
;; without that client polling. No-op until a bridge installs one.

(define current-a11y-notify-proc (make-parameter #f))

;; kind: 'value-changed 'focus-changed 'layout-changed 'selected-changed
(define (a11y-notify view kind)
  (define p (current-a11y-notify-proc))
  (when p (p view kind)))
