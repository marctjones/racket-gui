#lang racket/gui
(require rackunit)

;; Check that a program can read back what it put into the X selection

(define (check-clipboard cb)
  (send cb set-clipboard-string "hi" 0)
  (sleep/yield 0.3)
  (check-equal? (send cb get-clipboard-string 0) "hi")

  (define asked '())
  (define client
    (new (class clipboard-client%
           (super-new)
           (inherit add-type)
           (add-type "TEXT")
           (add-type "RacketTest")
           (define/override (get-data type)
             (set! asked (cons type asked))
             (if (equal? type "TEXT") #"text" #"other")))))
  (send cb set-clipboard-client client 0)
  (sleep/yield 0.3)
  (check-equal? (send cb get-clipboard-string 0) "text")
  (check-equal? (send cb get-clipboard-data "RacketTest" 0) #"other")
  (check-equal? (remove* '("TEXT" "RacketTest") asked) '() "asked for a type that the client doesn't have"))

(check-clipboard the-clipboard)
(check-clipboard the-x-selection-clipboard)
