#lang racket/base
(require racket/class
         racket/gui/base
         racket/math
         mrlib/graph
         rackunit)

;; Check that the cached drawing of a graph's edges follows
;; the graph, and that after-interactive-move is called

(define called '())
(define pb
  (new (class (graph-pasteboard-mixin pasteboard%)
         (define/augment (on-interactive-move e) (set! called (cons 'on called)))
         (define/augment (after-interactive-move e) (set! called (cons 'after called)))
         (super-new))
       [cache-arrow-drawing? #t]))
(define f (new frame% [label "graph"] [width 300] [height 300]))
(define c (new editor-canvas% [parent f] [editor pb]))
(send f show #t)
(define node% (graph-snip-mixin string-snip%))
(define a (make-object node% "aaaa"))
(define b (make-object node% "bbbb"))
(send pb insert a 10 10)
(send pb insert b 150 150)
(sleep/yield 0.3)

(define (edges)
  (define bm (make-bitmap 300 300))
  (define dc (new bitmap-dc% [bitmap bm]))
  (send dc set-background "white")
  (send dc clear)
  (send pb draw-edges dc 0 0 300 300 0 0)
  (define bs (make-bytes (* 4 300 300)))
  (send dc get-argb-pixels 0 0 300 300 bs)
  bs)

;; checks that `change` changes the drawing in
;; the same way with and without the cache
(define (check-change name change)
  (define before (edges))
  (change)
  (define after (edges))
  (send pb invalidate-bitmap-cache) ; also empties the cache
  (sleep/yield 0.1)
  (check-false (equal? before after) name)
  (check-true (equal? after (edges)) name))

(define none (edges))
(check-change "add" (lambda () (add-links a b)))
(check-change "label" (lambda () (set-link-label a b "label")))
(check-change "label font" (lambda () (send pb set-edge-label-font (make-object font% 25 'default))))
(check-change "arrow heads" (lambda () (send pb set-draw-arrow-heads? #f)))
(check-change "arrow heads again" (lambda () (send pb set-draw-arrow-heads? #t)))
(check-change "arrow head size" (lambda () (send pb set-arrowhead-params (* 1/3 pi) 40 30)))
(check-change "remove" (lambda () (remove-links a b)))
(check-true (equal? none (edges)))

(define event (new mouse-event% [event-type 'left-up]))
(send pb on-interactive-move event)
(check-equal? called '(on))
(send pb after-interactive-move event)
(check-equal? called '(after on))
(send f show #f)
(exit)
