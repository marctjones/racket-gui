#lang racket/base
(require racket/class
         racket/gui/base
         embedded-gui
         rackunit)

;; Check copies of the labels made with fixed-width-label-snip

(define label% (fixed-width-label-snip '("abc" "longer")))
(define (picture s)
  (define bm (make-bitmap 200 100))
  (define dc (new bitmap-dc% [bitmap bm]))
  (define w (box 0))
  (define h (box 0))
  (send s get-extent dc 0 0 w h #f #f #f #f)
  (send s draw dc 0 0 0 0 200 100 0 0 'no-caret)
  (define pixels (make-bytes (* 4 200 100)))
  (send bm get-argb-pixels 0 0 200 100 pixels)
  (list (unbox w) (unbox h) pixels))

(for ([l (list (new label% [label "abc"])
               (new label% [label "longer"] [with-border? #t])
               (new label% [label "abc"] [with-border? #t] [left-margin 20] [right-margin 10]
                    [top-margin 12] [bottom-margin 7]
                    [left-inset 2] [top-inset 3] [right-inset 4] [bottom-inset 5]))])
  (define c (send l copy))
  (check-true (is-a? c label%))
  (check-false (eq? c l))
  (check-eq? (send c get-style) (send l get-style))
  (check-true (equal? (picture c) (picture l))))

;; copy and paste
(define t (new text%))
(send t insert (new label% [label "abc"]))
(send t copy #f 0 0 1)
(send t paste 0 1)
(define pasted (send t find-first-snip))
(check-true (is-a? pasted label%))
(check-true (> (car (picture pasted)) 10))
(exit)
