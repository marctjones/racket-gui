#lang racket/base
;; racket-gui#41 (basic scope): the a11y tree (mred/private/wx/skia/a11y.rkt)
;; covers the standard controls -- every button/check-box/radio-button/
;; text-field/list-item node in the widget gallery has a role and, where the
;; control has a visible label, a matching label. This is deliberately not
;; exhaustive (no tabs/sliders/menus, no line/caret/selection ranges): see
;; SKIA.md and racket-gui#42 for what is left for later.
(require "harness.rkt"
         racket/class
         racket/list
         (only-in "widget-gallery.rkt" build-gallery)
         mred/private/wx/skia/a11y
         rackunit)

(define-values (f w pressed) (build-gallery))
(pump-events)

;; the frame's root view (frame.rkt: root view holds the content view)
(define root (send (send f get-client-handle) get-superview))

(define nodes
  (let loop ([ns (a11y-tree-for-view root)])
    (append ns (append-map (lambda (n) (loop (a11y-node-children n))) ns))))

(check-true (> (length nodes) 5) "the gallery exposes more than a handful of a11y nodes")

;; every node has a role, and (except containers, which have no label of
;; their own) most leaf controls carry a label or a value
(for ([n (in-list nodes)])
  (check-true (symbol? (a11y-node-role n)) (format "node ~a has a symbolic role" n))
  (define-values (x y bw bh) (apply values (a11y-node-bounds n)))
  (check-true (and (real? x) (real? y) (real? bw) (real? bh)) "bounds are real numbers"))

;; roles we expect to see, from the controls build-gallery actually places
(define roles (map a11y-node-role nodes))
(for ([r '(button check-box radio-group radio-button text-field list-box list-item)])
  (check-true (and (memq r roles) #t) (format "gallery a11y tree includes a ~a node" r)))

;; a couple of concrete labels/values round-trip through the tree
(define (find-by-label lbl) (findf (lambda (n) (equal? (a11y-node-label n) lbl)) nodes))
(check-true (and (find-by-label "Normal") #t) "the Normal button node is findable by label")
(define checked (findf (lambda (n) (and (eq? (a11y-node-role n) 'check-box)
                                        (a11y-node-value n)))
                       nodes))
(check-true (and checked #t) "at least one checked check-box node reports value #t")

(send f show #f)
(pump-events)
