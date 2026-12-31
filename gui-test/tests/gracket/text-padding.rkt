#lang racket/gui
(require rackunit)

;; Check that text wraps in the width that is left between the left and right padding

(define f (new frame% [label "Padding"]))
(define t (new text%))
(define c (new editor-canvas% [parent f] [editor t] [min-width 500] [min-height 400]))
(send f reflow-container)

;; Not a width that a line fills exactly, because whether such a line is
;; broken depends on how the text was wrapped before
(define inner 155)
(define outer (+ inner 150))

(send t insert (string-join (for/list ([i 100]) "word") " "))

(define (lines width l top r b)
  (send t set-max-width width)
  (send t set-padding l top r b)
  (send t last-line)
  (add1 (send t last-line)))

(define narrow (lines inner 0 0 0 0))
(define wide (lines outer 0 0 0 0))
(check-true (< wide narrow))

(check-equal? (lines outer 150 0 0 0) narrow "left")
(check-equal? (lines outer 0 0 150 0) narrow "right")
(check-equal? (lines outer 75 0 75 0) narrow "left and right")
(check-equal? (lines outer 0 150 0 0) wide "top")
(check-equal? (lines outer 0 0 0 150) wide "bottom")
;; Padding set before the width
(send t set-max-width 'none)
(send t set-padding 150 20 0 0)
(send t set-max-width outer)
(check-equal? (add1 (send t last-line)) narrow "left, then the width")

;; No line reaches into the padding
(send t set-padding 50 20 60 0)
(for ([line (add1 (send t last-line))])
  (define x (box 0))
  (send t position-location (send t line-end-position line) x #f #t #t)
  (check-true (<= (unbox x) (- outer 60))))
