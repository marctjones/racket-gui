#lang racket/base
;; Shared helpers for the skia platform tests. Require this module FIRST:
;; it selects the skia platform, its headless host and (unless
;; PLT_DRAW_BACKEND is set) racket/draw's Skia backend before racket/gui and
;; racket/draw load.
(require "test-env.rkt"
         mred/private/wx/skia/headless-env)
(require racket/class
         racket/gui/base
         rackunit
         mred/private/wx/skia/testing)
(provide (all-from-out mred/private/wx/skia/testing)
         draw-backend-name
         client->window
         find-area
         find-areas
         click-area
         run-program
         top-level-frames
         labelled
         check-color
         color-near?
         region-changed?)

;; a window's client point of `area` (relative to its top-left) in window coords
;; 'skia or 'native: the racket/draw backend these tests run on
(define (draw-backend-name)
  ((dynamic-require 'racket/draw/unsafe/skia-config 'draw-backend)))

;; Instantiates the module at `path` (or calls a thunk) in a fresh eventspace,
;; so that its callbacks, including modal dialogs and programs that run their
;; own event loop (e.g. a game unit that yields until its frame closes), run in
;; that eventspace's thread while the test keeps driving the windows. Returns
;; the eventspace once the program finished loading or shows a window.
(define (run-program path-or-thunk #:timeout [timeout 60])
  ;; a program that calls `exit` (some games do when their frame closes)
  ;; must not end the test run
  (define es (parameterize ([exit-handler (lambda (v) (void))])
               (make-eventspace)))
  (define done (make-semaphore))
  (define before (skia-windows))
  (parameterize ([current-eventspace es])
    (queue-callback (lambda ()
                      (parameterize ([current-command-line-arguments (vector)])
                        (if (procedure? path-or-thunk)
                            (path-or-thunk)
                            (dynamic-require path-or-thunk #f)))
                      (semaphore-post done))))
  (define deadline (+ (current-inexact-milliseconds) (* 1000 timeout)))
  (let loop ()
    (unless (or (sync/timeout 0.05 done)
                (for/or ([w (in-list (skia-windows))]) (not (memq w before)))
                ((current-inexact-milliseconds) . > . deadline))
      (loop)))
  (pump-events)
  es)

(define (top-level-frames es)
  (parameterize ([current-eventspace es]) (get-top-level-windows)))

;; all areas below `root` (depth first) that satisfy `pred`
(define (find-areas root pred)
  (let loop ([a root])
    (append (if (pred a) (list a) null)
            (if (is-a? a area-container<%>)
                (apply append (map loop (send a get-children)))
                null))))
(define (find-area root pred)
  (define l (find-areas root pred))
  (and (pair? l) (car l)))

;; a predicate: an instance of `cls` whose label is `label`
(define ((labelled cls label) a)
  (and (is-a? a cls)
       (let ([l (send a get-label)]) (and (string? l) (equal? l label)))))

;; click the point (dx, dy) of an area, by default its center
(define (click-area w area [dx #f] [dy #f])
  (define-values (x y) (client->window area
                                       (or dx (quotient (send area get-width) 2))
                                       (or dy (quotient (send area get-height) 2))))
  (skia-click w x y))

;; a point in `area`'s client coordinates -> coordinates in its host window
;; (whose origin is the top-left of the frame, above an in-window menu bar)
(define (client->window area x y)
  (define-values (sx sy) (send area client->screen x y))
  (define tl (send area get-top-level-window))
  (values (- sx (send tl get-x)) (- sy (send tl get-y))))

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
