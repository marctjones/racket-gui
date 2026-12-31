#lang racket/base
(require racket/class
         racket/gui/base
         rackunit)

;; Check that an upward slider's value is the one that was set

(define f (new frame% [label "slider"]))

(for* ([style '((vertical) (vertical upward) (vertical upward plain) (horizontal))]
       [range '((0 10) (5 10) (-10 10))])
  (define-values (lo hi) (apply values range))
  (for ([initial (list lo (add1 lo) hi)])
    (define s (new slider% [parent f] [label #f] [style style]
                   [min-value lo] [max-value hi] [init-value initial]))
    (check-equal? (send s get-value) initial (format "~s from ~a to ~a" style lo hi))
    (for ([v (in-range lo (add1 hi))])
      (send s set-value v)
      (check-equal? (send s get-value) v (format "~s from ~a to ~a" style lo hi)))))
