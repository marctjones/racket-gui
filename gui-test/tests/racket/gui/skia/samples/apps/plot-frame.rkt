#lang racket/gui
;; the plot library's snip in a frame
(require plot)
(define fr (plot-frame (list (axes) (function sin (- pi) pi #:label "sin x") (function cos (- pi) pi #:color 3 #:label "cos x")) #:title "plot"))
(send fr show #t)
