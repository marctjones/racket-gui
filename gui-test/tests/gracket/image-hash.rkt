#lang racket/base
(require racket/class
         mrlib/image-core
         (except-in racket/gui/base make-color make-pen)
         rackunit)

;; Check the hash codes of images: equal images have equal
;; codes, and images of different sizes mostly different ones

(define (square n color)
  (make-image (make-polygon (list (make-point 0 0) (make-point n 0)
                                  (make-point n n) (make-point 0 n))
                            'solid color)
              (make-bb n n n)
              #f #f))

(define sizes 200)
(define codes
  (for/hash ([i (in-range 1 (+ sizes 1))])
    (values (equal-hash-code (square i "red")) #t)))
(check > (hash-count codes) (* 9/10 sizes))

;; `equal?` rounds the size
(for ([a (in-list '(10 10.0 10 201/20 9.75))]
      [b (in-list '(10 10 10.3 10 10.25))])
  (define i (square a "red"))
  (define j (square b "red"))
  (when (equal? i j)
    (check-equal? (equal-hash-code i) (equal-hash-code j) (format "~a ~a" a b))))
(check-true (equal? (square 10 "red") (square 10.0 "red")))

;; two different shapes that draw the same
(define two
  (make-image (make-overlay (image-shape (square 20 "red"))
                            (image-shape (square 20 "red")))
              (make-bb 20 20 20) #f #f))
(check-true (equal? two (square 20 "red")))
(check-equal? (hash-ref (hash two 'found) (square 20 "red") #f) 'found)
(check-equal? (hash-ref (hash two 'found) (square 20 "blue") #f) #f)

;; as keys
(define h (for/hash ([i (in-range 1 50)]) (values (square i "red") i)))
(check-equal? (for/list ([i (in-range 1 52)]) (hash-ref h (square i "red") #f))
              (append (for/list ([i (in-range 1 50)]) i) '(#f #f)))
(check-equal? (hash-count (hash-set h (square 7 "red") 'new)) 49)
(check-equal? (hash-count (hash-set h (square 7 "blue") 'new)) 50)
