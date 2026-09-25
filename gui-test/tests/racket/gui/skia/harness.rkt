#lang racket/base
;; Shared helpers for the skia platform tests. Require this module FIRST:
;; it selects the skia platform and its headless host before racket/gui loads.
(require mred/private/wx/skia/headless-env)
(require racket/class
         racket/gui/base
         rackunit
         mred/private/wx/skia/testing)
(provide (all-from-out mred/private/wx/skia/testing)
         client->window
         check-color
         color-near?
         region-changed?)

;; a window's client point of `area` (relative to its top-left) in window coords
;; a point in `area`'s client coordinates -> its window's client coordinates
(define (client->window area x y)
  (define-values (sx sy) (send area client->screen x y))
  (define-values (fx fy) (send (send area get-top-level-window) client->screen 0 0))
  (values (- sx fx) (- sy fy)))

(define (color-near? c r g b [tol 24])
  (and c
       (<= (abs (- (car c) r)) tol)
       (<= (abs (- (cadr c) g)) tol)
       (<= (abs (- (caddr c) b)) tol)))

(define-syntax-rule (check-color w x y r g b)
  (let ([c (skia-pixel w x y)])
    (check-true (color-near? c r g b) (format "pixel at ~a,~a is ~a, expected ~a" x y c (list r g b)))))

;; did any pixel in the rectangle change between two snapshots?
(define (region-changed? bm1 bm2 x y w h)
  (define s (send bm1 get-backing-scale))
  (define (px bm)
    (define b (make-bytes (* 4 (inexact->exact (ceiling (* s w))) (inexact->exact (ceiling (* s h))))))
    (send bm get-argb-pixels (inexact->exact (floor (* s x))) (inexact->exact (floor (* s y)))
          (inexact->exact (ceiling (* s w))) (inexact->exact (ceiling (* s h))) b #:unscaled? #t)
    b)
  (not (equal? (px bm1) (px bm2))))
