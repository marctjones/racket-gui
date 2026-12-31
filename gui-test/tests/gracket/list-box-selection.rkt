#lang racket/base
(require racket/class
         racket/gui/base
         rackunit)

;; Check that the selection stays with its items when others are deleted, and
;; that the program's own changes don't run the callback

(define f (new frame% [label "lists"] [width 300] [height 300]))
(send f show #t)

(define calls 0)
(define (make style)
  (new list-box% [parent f] [label #f] [choices '("a" "b" "c" "d")] [style style]
       [callback (lambda (lb e) (set! calls (add1 calls)))]))
(define (selected lb)
  (for/list ([i (send lb get-selections)]) (send lb get-string i)))
(define (settle) (sleep/yield 0.1))

(for ([style '((single) (multiple) (extended))])
  (define name (format "~s" style))
  (define lb (make style))
  (send lb set-selection 2)
  (send lb delete 0)
  (check-equal? (selected lb) '("c") name)
  (send lb delete 2)
  (check-equal? (selected lb) '("c") name)
  (settle)
  (check-equal? calls 0 name)
  (unless (eq? (system-type) 'unix) ; issue 285
    (send lb delete 1)
    (check-equal? (selected lb) '() name)
    (send lb set '("x" "y" "z"))
    (check-equal? (selected lb) '() name)
    (send lb set-selection 2)
    (send lb set '("x" "y" "z"))
    (check-equal? (selected lb) '() name)
    (send lb set-selection 2)
    (send lb delete 2)
    (check-equal? (selected lb) '() name)
    (send lb set-selection 1)
    (send lb clear)
    (settle)
    (check-equal? calls 0 name)))

(define lb (make '(multiple)))
(for ([i '(0 2 3)]) (send lb select i #t))
(send lb delete 1)
(check-equal? (selected lb) '("a" "c" "d"))
(send f show #f)
