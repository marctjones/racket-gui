#lang racket/base
(require racket/class
         framework
         rackunit)

;; Check where a highlighted range is after a deletion

;; Marks characters 10 to 20 of 40, deletes `start` to `end`,
;; and returns the range
(define (range-after start end)
  (define t (new text:basic%))
  (send t insert (make-string 40 #\x))
  (send t highlight-range 10 20 "yellow" #:adjust-on-insert/delete? #t)
  (send t delete start end)
  (define r (car (send t get-highlighted-ranges)))
  (list (text:range-start r) (text:range-end r)))

(check-equal? (range-after 0 5) '(5 15))
(check-equal? (range-after 5 10) '(5 15))
(check-equal? (range-after 5 15) '(5 10))
(check-equal? (range-after 5 20) '(5 5))
(check-equal? (range-after 5 35) '(5 5))
(check-equal? (range-after 10 15) '(10 15))
(check-equal? (range-after 10 20) '(10 10))
(check-equal? (range-after 12 15) '(10 17))
(check-equal? (range-after 15 20) '(10 15))
(check-equal? (range-after 15 25) '(10 15))
(check-equal? (range-after 20 25) '(10 20))
(check-equal? (range-after 25 30) '(10 20))

;; The range stays on the same characters: compare with
;; counting the characters that are left, for every deletion
(for* ([start (in-range 0 40)]
       [end (in-range (add1 start) 41)])
  (define (kept from to)
    (for/sum ([p (in-range from to)]) (if (<= start p (sub1 end)) 0 1)))
  (define new-start (kept 0 10))
  (check-equal? (range-after start end)
                (list new-start (+ new-start (kept 10 20)))
                (format "delete ~a to ~a" start end)))
