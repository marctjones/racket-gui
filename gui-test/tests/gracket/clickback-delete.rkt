#lang racket/gui
(require rackunit
         "test-editor-admin.rkt")

;; Check what a clickback covers after a deletion. Each case is the
;; clickback's text in "0123456789" after a deletion of [start, end)

(define (clicks from to start end)
  (define t (new text%))
  (send t set-admin (new test-editor-admin%))
  (send t insert "0123456789")
  (define hits '())
  (send t set-clickback from to (lambda (t s e) (set! hits (cons (cons s e) hits))))
  (send t delete start end)
  (for/list ([i (send t last-position)]
             #:when (begin
                      (set! hits '())
                      (send t call-clickback i (add1 i))
                      (pair? hits)))
    (send t get-character i)))

(check-equal? (clicks 2 5 4 8) '(#\2 #\3) "over its end")
(check-equal? (clicks 2 5 3 5) '(#\2) "up to its end")
(check-equal? (clicks 2 5 3 4) '(#\2 #\4) "inside")
(check-equal? (clicks 2 5 0 3) '(#\3 #\4) "over its start")
(check-equal? (clicks 2 5 0 1) '(#\2 #\3 #\4) "before it")
(check-equal? (clicks 2 5 5 8) '(#\2 #\3 #\4) "after it")
(check-equal? (clicks 2 5 2 4) '(#\4) "at its start")
(check-equal? (clicks 2 5 1 8) '() "all of it")
