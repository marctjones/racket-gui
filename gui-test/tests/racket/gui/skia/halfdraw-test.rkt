#lang racket/base
;; No half-drawn frames: changes made by one callback are presented together when it
;; returns, both for view-tree changes (show/hide, relayout) and for drawing directly on a
;; canvas's dc outside on-paint; a callback that pauses (sleeps, to animate) still gets
;; frames in between, and so does one that computes for longer than 100 ms.
(require "harness.rkt"
         racket/class
         racket/gui/base
         rackunit)

(define f (new frame% [label "Half"] [width 400] [height 300]))
(define p (new vertical-panel% [parent f]))
(define a (new button% [parent p] [label "A"]))
(define b (new button% [parent p] [label "B"]))
(define c (new canvas% [parent f] [min-height 120]))
(send f show #t)
(define w (find-skia-window "Half"))
(pump-events)

(define (spin ms) ; compute without pausing
  (define end (+ (current-inexact-milliseconds) ms))
  (let loop () (when (< (current-inexact-milliseconds) end) (loop))))

;; run thunk as a callback in the frame's eventspace and wait for it
(define (in-callback thunk)
  (define done (make-semaphore))
  (queue-callback (lambda () (thunk) (semaphore-post done)))
  (let loop () (unless (semaphore-try-wait? done) (yield) (loop)))
  (pump-events))

;; 1. view-tree changes separated by computation: no frame until the callback ends
(define frames-during #f)
(in-callback
 (lambda ()
   (define n0 (skia-frame-count w))
   (send p delete-child a)
   (spin 40)
   (send a show #f)
   (send p add-child a)
   (spin 40)
   (set! frames-during (- (skia-frame-count w) n0))))
(check-equal? frames-during 0 "no frame is presented in the middle of a callback")
(check-true (skia-full-render-matches? w) "and the frame after it is complete")

;; 2. drawing directly on a canvas outside on-paint: both rectangles appear together
(define-values (cx cy) (client->window c 0 0))
(define half-seen? #f)
(in-callback
 (lambda ()
   (define n0 (skia-frame-count w))
   (define dc (send c get-dc))
   (send dc set-brush "red" 'solid)
   (send dc draw-rectangle 10 10 40 40)
   (spin 40)
   (send dc set-brush "blue" 'solid)
   (send dc draw-rectangle 60 10 40 40)
   (spin 20)
   (set! half-seen? (not (= n0 (skia-frame-count w))))))
(check-false half-seen? "no frame showed the red rectangle without the blue one")
(check-color w (+ cx 30) (+ cy 30) 255 0 0)
(check-color w (+ cx 80) (+ cy 30) 0 0 255)

;; 3. a callback that animates by sleeping between steps shows its steps
(define shown 0)
(in-callback
 (lambda ()
   (define n0 (skia-frame-count w))
   (define dc (send c get-dc))
   (for ([i 4])
     (send dc set-brush (if (even? i) "green" "orange") 'solid)
     (send dc draw-rectangle 10 60 40 40)
     (sleep 0.05))
   (set! shown (- (skia-frame-count w) n0))))
(check-true (>= shown 3) (format "an animation that sleeps is seen step by step (~a frames)" shown))

;; 4. a long computation still gets a frame after 100 ms
(define long-frames 0)
(in-callback
 (lambda ()
   (define n0 (skia-frame-count w))
   (send a set-label "A2")
   (spin 250)
   (set! long-frames (- (skia-frame-count w) n0))))
(check-true (>= long-frames 1) "a callback running for 250 ms does not freeze the window")

(send f show #f)
