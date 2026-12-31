#lang racket/base
;; Measures the change for issue 395 of marctjones/racket: time to load racket/gui/base, and memory after it
(define s (current-inexact-milliseconds)) (define g (current-gc-milliseconds))
(dynamic-require 'racket/gui/base #f)
(define e (- (current-inexact-milliseconds) s))
(collect-garbage) (collect-garbage)
(printf "~a ms, ~a KB\n" (round e) (quotient (current-memory-use) 1024))
