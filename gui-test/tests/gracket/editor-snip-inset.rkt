#lang racket/base
(require racket/class
         racket/gui/base
         rackunit)

;; Check that the insets and the margins of an editor snip are separate

(define s (new editor-snip%))
(define (insets)
  (define bs (for/list ([i 4]) (box 0)))
  (send/apply s get-inset bs)
  (map unbox bs))
(define (margins)
  (define bs (for/list ([i 4]) (box 0)))
  (send/apply s get-margin bs)
  (map unbox bs))

(check-equal? (insets) '(1 1 1 1))
(check-equal? (margins) '(5 5 5 5))
(send s set-inset 2 3 4 6)
(check-equal? (insets) '(2 3 4 6))
(check-equal? (margins) '(5 5 5 5))
(send s set-margin 7 8 9 10)
(check-equal? (insets) '(2 3 4 6))
(check-equal? (margins) '(7 8 9 10))
