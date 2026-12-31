#lang racket/gui
(require rackunit)

;; Check that the callback of a list box isn't called for changes that the
;; program makes, and that changes of the columns keep the selection

(define f (new frame% [label "List"] [width 300] [height 200]))
(define calls '())
(define (make style)
  (new list-box% [parent f] [label #f] [choices '("a" "b" "c")]
       [style style] [columns '("One" "Two")]
       [callback (lambda (l e) (set! calls (cons (send e get-event-type) calls)))]))
(send f show #t)

(define (check-calls what lb act)
  (sleep/yield 0.1)
  (set! calls '())
  (act)
  (sleep/yield 0.1)
  (when (eq? (system-type) 'unix) ; issue 313 is about macOS
    (check-equal? calls '() what)))

(for ([style '((single) (multiple))])
  (define lb (make (list* 'column-headers 'variable-columns style)))
  (send lb set-selection 1)
  (check-calls "append-column" lb (lambda () (send lb append-column "Three")))
  (when (eq? (system-type) 'unix)
    (check-equal? (send lb get-selections) '(1) "append-column"))
  (check-calls "delete-column" lb (lambda () (send lb delete-column 1)))
  (when (eq? (system-type) 'unix)
    (check-equal? (send lb get-selections) '(1) "delete-column"))
  (check-equal? (send lb get-string 1) "b")
  (check-calls "delete" lb (lambda () (send lb delete 1)))
  (check-equal? (send lb get-number) 2)
  (send lb set-selection 0)
  (check-calls "clear" lb (lambda () (send lb clear) (send lb append "x")))
  (send lb set-selection 0)
  (check-calls "set" lb (lambda () (send lb set '("p" "q") '("r" "s"))))
  (check-calls "select" lb (lambda () (send lb select 1 #t)))
  (send f delete-child lb))
(send f show #f)
