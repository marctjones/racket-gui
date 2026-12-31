#lang racket/base
(require racket/class
         racket/gui/base
         rackunit)

;; Check that centering in one direction keeps the other position; on X11,
;; the window manager decides

(unless (eq? (system-type) 'unix)
  (define f (new frame% [label "center"] [width 200] [height 150]))
  (send f show #t)
  (send f move 40 170)
  (sleep/yield 0.3)
  (define-values (x y) (values (send f get-x) (send f get-y)))
  (send f center 'horizontal)
  (sleep/yield 0.3)
  (check-equal? (send f get-y) y)
  (check-not-equal? (send f get-x) x)
  (define centered-x (send f get-x))
  (send f center 'vertical)
  (sleep/yield 0.3)
  (check-equal? (send f get-x) centered-x)
  (check-not-equal? (send f get-y) y)
  (send f show #f))
