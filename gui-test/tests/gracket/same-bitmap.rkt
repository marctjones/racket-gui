#lang racket/base
(require racket/class
         racket/draw
         racket/snip
         (except-in mrlib/image-core make-color make-pen)
         rackunit)

;; Check that definitely-same-image? tells bitmaps apart

(define (bitmap color)
  (define bm (make-bitmap 10 10))
  (define dc (new bitmap-dc% [bitmap bm]))
  (send dc set-background color)
  (send dc clear)
  bm)

(define red (bitmap "red"))
(define green (bitmap "green"))
(check-true (definitely-same-image? red red))
(check-false (definitely-same-image? red green))
(check-false (definitely-same-image? green red))

(define red-snip (make-object image-snip% red))
(check-true (definitely-same-image? red-snip red))
(check-true (definitely-same-image? red red-snip))
(check-true (definitely-same-image? red-snip (make-object image-snip% red)))
(check-false (definitely-same-image? red-snip green))
(check-false (definitely-same-image? green red-snip))
(check-false (definitely-same-image? red-snip (make-object image-snip% green)))
