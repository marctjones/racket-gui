#lang racket/base
;; The macOS host turns a frame bitmap into a CGImage in two ways (the Cairo /
;; Skia image surface's memory, or get-argb-pixels); both must give the same
;; pixels. macOS only; no window is shown.
(require racket/class
         racket/draw
         rackunit)

(when (eq? (system-type) 'macosx)
  (define bitmap->cgimage (dynamic-require 'mred/private/wx/skia/host-cocoa 'bitmap->cgimage))
  (define cgimage-argb-at (dynamic-require 'mred/private/wx/skia/host-cocoa 'cgimage-argb-at))
  (for ([scale '(1.0 2.0)])
    (define bm (make-bitmap 40 30 #f #:backing-scale scale))
    (define dc (send bm make-dc))
    (send dc set-background (make-color 10 20 30))
    (send dc clear)
    (send dc set-pen (make-pen #:style 'transparent))
    (send dc set-brush (make-brush #:color (make-color 200 100 50)))
    (send dc draw-rectangle 5 5 10 10)
    (send dc set-brush (make-brush #:color (make-color 0 255 0 0.5)))
    (send dc draw-rectangle 20 5 10 10)
    (define direct (bitmap->cgimage bm #:force-argb? #f))
    (define copied (bitmap->cgimage bm #:force-argb? #t))
    (define (px img x y) (cgimage-argb-at img (inexact->exact (* scale x)) (inexact->exact (* scale y))))
    (check-equal? (px direct 1 1) '(255 10 20 30) (format "background, scale ~a" scale))
    (check-equal? (px direct 8 8) '(255 200 100 50) (format "rectangle, scale ~a" scale))
    (for ([p '((1 1) (8 8) (25 8) (35 25))])
      (check-equal? (px direct (car p) (cadr p)) (px copied (car p) (cadr p))
                    (format "both paths agree at ~a, scale ~a" p scale)))))
