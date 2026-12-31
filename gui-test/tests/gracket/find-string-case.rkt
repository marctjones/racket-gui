#lang racket/gui
(require rackunit)

;; Check searching without regard to case, and from or to positions past the end

(define (make str)
  (define t (new text%))
  (send t insert str)
  t)

(define (find str in [direction 'forward])
  (define t (make in))
  (send t find-string str direction (if (eq? direction 'forward) 0 (send t last-position)) 'eof #t #f))

(for ([direction '(forward backward)])
  (define end? (eq? direction 'backward))
  (define (start-of n len) (if end? (+ n len) n))
  ;; Greek, where the lower case of a letter depends on its place in the word
  (define word "\u039F\u0394\u039F\u03A3")
  (define lower "\u03BF\u03B4\u03BF\u03C2")
  (for* ([a (list word lower)] [b (list word lower)])
    (check-equal? (find a (string-append "x " b " y") direction) (start-of 2 4) (format "~s in ~s" a b)))
  (check-equal? (find "HeLLo" "say hEllO" direction) (start-of 4 5))
  (check-equal? (find "stra\u00DFe" "STRA\u00DFE" direction) (start-of 0 6))
  (check-false (find "x" "hello" direction)))

;; With case
(check-false (send (make "Hello") find-string "hello" 'forward 0))

(let ([t (make "abcabc")])
  (check-equal? (send t find-string-all "abc" 'forward 0 100) '(0 3))
  (check-equal? (send t find-string-all "abc" 'forward 100 200) '())
  (check-equal? (send t find-string-all "abc" 'backward 100 0) '(6 3))
  (check-equal? (send t find-string "abc" 'backward 100) 6)
  (check-equal? (send t find-string "abc" 'forward 0 100) 0))
