#lang racket/base
;; M2: shipped games from the `games` collection run unmodified on the skia
;; platform (headless) and respond to scripted clicks: mines, same,
;; lights-out, and blackjack (cards on a pasteboard% with animation).
(require "harness.rkt"
         racket/class
         racket/gui/base
         racket/unit
         rackunit)

(define (run-game name)
  (define game@ (dynamic-require `(lib ,(format "games/~a/~a.rkt" name name)) 'game@))
  (run-program (lambda () (invoke-unit game@))))

(define (frame-of es) (car (top-level-frames es)))
(define (canvases f) (find-areas f (lambda (a) (is-a? a canvas<%>))))

(define (changed? w a before)
  (define-values (x y) (client->window a 0 0))
  (region-changed? before (skia-snapshot w) x y (send a get-width) (send a get-height)))

(when (collection-file-path "mines.rkt" "games" "mines" #:fail (lambda (s) #f))
  ;; ---------------------------------------------------------------- mines
  (let* ([es (run-game "mines")]
         [f (frame-of es)]
         [w (find-skia-window "Minesweeper")]
         [board (car (canvases f))]
         [before (skia-snapshot w)])
    (check-true (and w #t) "mines shows its window")
    (click-area w board 40 40)
    (check-true (changed? w board before) "a click reveals a tile")
    (define reset (find-area f (labelled button% "Reset")))
    (click-area w reset)
    (check-false (changed? w board before) "Reset restores the board")
    (skia-close w))

  ;; ---------------------------------------------------------------- same
  (let* ([es (run-game "same")]
         [f (frame-of es)]
         [w (find-skia-window "Same")]
         [board (car (canvases f))]
         [before (skia-snapshot w)])
    ;; click around until a group of at least two balls disappears
    (for/or ([i (in-range 40)])
      (click-area w board (+ 15 (* 13 (modulo i 20))) (+ 15 (* 37 (quotient i 20))))
      (changed? w board before))
    (check-true (changed? w board before) "clicking removes a group of balls")
    (skia-close w))

  ;; ---------------------------------------------------------------- lights-out
  (let* ([es (run-game "lights-out")]
         [f (frame-of es)]
         [w (find-skia-window "Lights Out")]
         [board (car (canvases f))]
         [before (skia-snapshot w)])
    (click-area w board 10 10)
    (check-true (changed? w board before) "a click toggles lights")
    (skia-close w))

  ;; ---------------------------------------------------------------- blackjack
  (let* ([es (run-game "blackjack")]
         [f (frame-of es)]
         [w (find-skia-window "Blackjack")]
         [table (car (canvases f))])
    ;; wait for the deal animation (drawn while the game's thread sleeps)
    (sleep 3)
    (pump-events)
    (define before (skia-snapshot w))
    ;; the Stand button is a region drawn on the table, below the player's cards
    (define-values (tw th) (send table get-client-size))
    (click-area w table (+ (quotient tw 2) 40) (- th 22))
    (sleep 3)
    (pump-events)
    (check-true (changed? w table before) "Stand lets the dealer play")
    (skia-close w)))
