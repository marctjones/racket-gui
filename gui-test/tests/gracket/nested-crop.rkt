#lang racket/base
(require racket/class
         racket/draw
         (except-in mrlib/image-core make-color make-pen)
         rackunit)

;; Check that a cropped image inside an image that is cropped
;; to the same size is drawn with both crops

(define (square n)
  (list (make-point 0 0) (make-point n 0) (make-point n n) (make-point 0 n)))
(define (solid n color) (make-polygon (square n) 'solid color))
(define crop20 (square 20))
(define (image shape) (make-image shape (make-bb 40 40 40) #f #f))

(define (pixels img normalized?)
  (define bm (make-bitmap 40 40))
  (define dc (new bitmap-dc% [bitmap bm]))
  (parameterize ([render-normalized normalized?])
    (send dc set-background "white")
    (send dc clear)
    (render-image img dc 0 0))
  (define bs (make-bytes (* 4 40 40)))
  (send bm get-argb-pixels 0 0 40 40 bs)
  bs)
(define (pixel bs x y)
  (for/list ([i (in-range 1 4)]) (bytes-ref bs (+ i (* 4 (+ x (* 40 y)))))))

(define red-crop (make-crop crop20 (solid 100 "red")))

;; Moved up and left
(define moved
  (image (make-crop crop20 (make-overlay (make-translate -5 -5 red-crop) (solid 20 "blue")))))
(for ([normalized? (in-list '(#f #t))])
  (define bs (pixels moved normalized?))
  (check-equal? (pixel bs 10 10) '(255 0 0))
  (check-equal? (pixel bs 17 17) '(0 0 255))
  (check-equal? (pixel bs 17 2) '(0 0 255)))

;; At the same place the second crop changes nothing
(define same (image (make-crop crop20 (make-crop crop20 (solid 100 "red")))))
(for ([normalized? (in-list '(#f #t))])
  (define bs (pixels same normalized?))
  (check-equal? (pixel bs 17 17) '(255 0 0))
  (check-equal? (pixel bs 25 25) '(255 255 255)))

;; Both ways of drawing agree, wherever the inner image is
(for* ([dx (in-list '(-15 -5 0 5 15))]
       [dy (in-list '(-15 0 5))])
  (define img
    (image (make-crop crop20 (make-overlay (make-translate dx dy red-crop) (solid 20 "blue")))))
  (check-true (equal? (pixels img #f) (pixels img #t)) (format "~a ~a" dx dy)))
