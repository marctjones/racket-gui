#lang racket/gui
(require rackunit
         "test-editor-admin.rkt")

;; Check that a snip gets its new size when its style is changed, whether
;; it is given as an argument or selected

(define admin (new (class editor-admin%
                     (super-new)
                     (define dc (new bitmap-dc% [bitmap (make-bitmap 10 10)]))
                     (define/override (get-dc [x #f] [y #f])
                       (when x (set-box! x 0.0))
                       (when y (set-box! y 0.0))
                       dc)
                     (define/override (get-view x y w h [full? #f])
                       (for ([b (list x y w h)] [v '(0.0 0.0 100.0 100.0)])
                         (when b (set-box! b v)))))))

(define pb (new pasteboard%))
(send pb set-admin admin)

(define (size snip)
  (define-values (x1 y1 x2 y2) (values (box 0) (box 0) (box 0) (box 0)))
  (send pb get-snip-location snip x1 y1)
  (send pb get-snip-location snip x2 y2 #t)
  (list (- (unbox x2) (unbox x1)) (- (unbox y2) (unbox y1))))

(define a (make-object string-snip% "a"))
(define b (make-object string-snip% "a"))
(send pb insert a 0 0)
(send pb insert b 50 50)
(define before (size a))
(check-equal? (size b) before)

(define big (make-object style-delta% 'change-size 40))
(send pb change-style big a)
(send pb set-selected b)
(send pb change-style big)
(check-true (andmap > (size a) before))
(check-equal? (size a) (size b))
;; Hit testing uses the size
(check-eq? (send pb find-snip (- (first (size a)) 2) 5) a)
