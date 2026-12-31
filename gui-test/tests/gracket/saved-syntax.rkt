#lang racket/base
(require racket/class
         racket/gui/base
         mrlib/syntax-browser
         rackunit)

;; Check that a syntax browser snip keeps all kinds
;; of literals when it is saved and loaded again

(define (save-and-load stx)
  (define t (new text%))
  (send t insert (render-syntax/snip stx))
  (define out (open-output-bytes))
  (send t save-port out 'standard)
  (define t2 (new text%))
  (send t2 insert-port (open-input-bytes (get-output-bytes out)))
  (send (send t2 find-first-snip) get-syntax))

(define-syntax-rule (check-kept datum)
  (check-equal? (syntax->datum (save-and-load (datum->syntax #f datum))) datum))

;; Worked before
(check-kept '(define (f x) "a" #\b 1.5 #t . rest))

(check-kept '#:key)
(check-kept #"bytes\377")
(check-kept '#(1 #(2 x) ()))
(check-kept '#&(boxed #&x))
(check-kept #rx"a+")
(check-kept #px"\\d")
(check-kept #rx#"a\377")
(check-kept #px#"\\d")
(check-kept (hash "a" '(1 #:k) "b" 2))
(check-kept (hasheq 'a '#(1)))
(check-kept (hasheqv 1 'a))
(check-kept (hashalw 1 'a))
(check-kept '#s(point 1 #:y))
(check-kept '#s((sub 1 point 2) 1 2 (3)))
(check-kept '(f #:key 1 #"b" #(1 2) #rx"a"))

;; The parts are syntax objects with positions
(define stx
  (parameterize ([read-accept-compiled #f])
    (define in (open-input-string "(f #(ab #:k))"))
    (port-count-lines! in)
    (read-syntax 'source in)))
(define vec (cadr (syntax-e (save-and-load stx))))
(check-true (vector? (syntax-e vec)))
(define k (vector-ref (syntax-e vec) 1))
(check-true (syntax? k))
(check-equal? (list (syntax-e k) (syntax-position k) (syntax-column k) (syntax-span k))
              '(#:k 9 8 3))
