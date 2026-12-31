#lang racket/base
(require racket/class
         racket/gui/base
         racket/string
         rackunit)

;; Check that the height of a label grows with its number of lines, not with
;; the square

(define f (new frame% [label "labels"]))

(define (height class% lines)
  (define label (string-join (for/list ([i lines]) "Line") "\n"))
  (define w (new class% [parent f] [label label]))
  (define-values (width height) (send w get-graphical-min-size))
  height)

(for ([class% (list message% button%)])
  (define one (height class% 1))
  (define two (height class% 2))
  (define five (height class% 5))
  (check-true (> five two))
  (check-true (<= two (* 2.5 one)) (format "~a: ~a and ~a" class% one two))
  (check-true (<= five (* 5.5 one)) (format "~a: ~a and ~a" class% one five)))
