#lang racket/gui
(require rackunit)

;; Check the count, the selection and the callback when items of a choice are
;; deleted

(define calls 0)
(define f (new frame% [label "Choice"]))
(define ch (new choice% [parent f] [label #f] [choices '("a" "b" "c" "d")]
                [callback (lambda (c e) (set! calls (add1 calls)))]))
(define (items) (for/list ([i (send ch get-number)]) (send ch get-string i)))
(send f show #t)
(sleep/yield 0.2)

(send ch set-selection 2)
(send ch delete 0)
(check-equal? (items) '("b" "c" "d"))
(check-equal? (send ch get-selection) 1 "the same item is selected")

(when (eq? (system-type) 'unix) ; differs between the systems
  (send ch delete 1)
  (check-equal? (items) '("b" "d"))
  (check-equal? (send ch get-selection) 1 "the next item is selected")
  (send ch delete 1)
  (check-equal? (send ch get-selection) 0 "the last item is selected")
  (send ch delete 0)
  (check-equal? (send ch get-number) 0)
  (check-false (send ch get-selection))
  (send ch append "x")
  (check-equal? (items) '("x"))
  (check-equal? (send ch get-selection) 0)
  (sleep/yield 0.2)
  (check-equal? calls 0 "callback"))
(send f show #f)
