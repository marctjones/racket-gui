#lang racket/base
;; M2: shipped games from the `games` collection run unmodified on the skia
;; platform (headless) and respond to scripted clicks: mines, same,
;; lights-out, and blackjack (cards on a pasteboard% with animation).
(require "harness.rkt"
         racket/class
         racket/gui/base
         racket/unit
         racket/runtime-path
         rackunit)

(define-runtime-path doors-demo "samples/doors-demo.rkt")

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

;; ------------------------------------------------------------------ OpenGL games
;; checkers, gobblet, jewel and a games/doors scene draw with sgl on 'gl canvases
;; (wx/skia/gl.rkt); run where the skia platform has OpenGL (macOS, Linux with Mesa).
;; PLT_SKIA_GL_SHOTS=<dir> saves each game's window before and after the scripted input.
(define gl-supported? (dynamic-require 'mred/private/wx/skia/gl 'gl-supported?))
(define shots (getenv "PLT_SKIA_GL_SHOTS"))
(define (shot w name)
  (when shots (skia-save-png w (build-path shots (format "~a.png" name)))))

;; press at fraction (fx0, fy0) of the area, move to (fx1, fy1), release
(define (drag-area w a fx0 fy0 fx1 fy1)
  (define-values (cw ch) (send a get-client-size))
  (define (r v) (inexact->exact (round v)))
  (define-values (x0 y0) (client->window a (r (* fx0 cw)) (r (* fy0 ch))))
  (define-values (x1 y1) (client->window a (r (* fx1 cw)) (r (* fy1 ch))))
  (skia-drag w x0 y0 x1 y1))

;; the area shows more than a few colors (a rendered 3D scene, not a cleared canvas)
(define (colorful? w a [n 50])
  (define bm (skia-snapshot w))
  (define-values (x y) (client->window a 0 0))
  (define s (send bm get-backing-scale))
  (define pw (inexact->exact (floor (* s (send a get-width)))))
  (define ph (inexact->exact (floor (* s (send a get-height)))))
  (define b (make-bytes (* 4 pw ph)))
  (send bm get-argb-pixels (inexact->exact (floor (* s x))) (inexact->exact (floor (* s y))) pw ph b
        #:unscaled? #t)
  (define colors (for/hash ([i (in-range 0 (bytes-length b) 28)])
                   (values (subbytes b (add1 i) (+ i 4)) #t)))
  (> (hash-count colors) n))

(define (gl-canvas f)
  (car (find-areas f (lambda (a) (and (is-a? a canvas<%>) (send (send a get-dc) get-gl-context))))))

(define (settle) (sleep 0.3) (pump-events))

(when (and (gl-supported?)
           (collection-file-path "gl-board.rkt" "games" "gl-board-game" #:fail (lambda (s) #f)))
  ;; ---------------------------------------------------------------- checkers
  (let* ([es (run-game "checkers")]
         [f (frame-of es)]
         [w (find-skia-window "Checkers")]
         [board (gl-canvas f)])
    (settle)
    (shot w "checkers-1")
    (check-true (colorful? w board) "checkers draws its board with OpenGL")
    (define before (skia-snapshot w))
    ;; red's front-left piece one square forward (diagonally right)
    (drag-area w board 0.179 0.628 0.278 0.544)
    (settle)
    (shot w "checkers-2")
    (check-true (changed? w board before) "dragging a piece moves it")
    (skia-close w))

  ;; ---------------------------------------------------------------- gobblet
  ;; (gobblet runs its game in an eventspace of its own, so the board is found by
  ;; position: the top 800 x 530 of the window)
  (let* ([es (run-game "gobblet")]
         [w (find-skia-window "Gobblet" #:wait 10)])
    (settle)
    (shot w "gobblet-1")
    (define before (skia-snapshot w))
    (check-true (region-changed? before (make-bitmap 800 600) 0 0 800 530)
                "gobblet draws its board with OpenGL")
    ;; a big red piece onto the middle of the board
    (skia-drag w 180 170 440 270)
    (settle)
    (shot w "gobblet-2")
    (check-true (region-changed? before (skia-snapshot w) 0 0 800 530)
                "dragging a piece onto the board moves it")
    (skia-close w))

  ;; ---------------------------------------------------------------- jewel
  (let* ([es (run-game "jewel")]
         [f (frame-of es)]
         [w (find-skia-window "Jewel")]
         [board (gl-canvas f)])
    (settle)
    (shot w "jewel-1")
    (check-true (colorful? w board) "jewel draws with OpenGL")
    (define before (skia-snapshot w))
    (parameterize ([current-eventspace es]) (queue-callback (lambda () (send board focus))))
    (pump-events)
    (skia-key w #\space) ; the difficulty menu
    (sleep 1) (pump-events)
    (shot w "jewel-2")
    (check-true (changed? w board before) "space opens the difficulty menu")
    (skia-key w #\1) ; easy: a game starts
    (sleep 1) (pump-events)
    (shot w "jewel-3")
    ;; the jewels keep turning: GL frames keep coming while nothing is clicked
    (define started (skia-snapshot w))
    (sleep 0.5) (pump-events)
    (check-true (changed? w board started) "the jewels are animated")
    ;; swap two jewels (click one, then its right neighbour); 8 x 8 cells on the right
    (define-values (bw bh) (send board get-client-size))
    (define (cell-x i) (inexact->exact (round (+ (* bw 0.3125) (* (+ i 0.5) (/ (* bw 0.6875) 8))))))
    (define (cell-y j) (inexact->exact (round (* (+ j 0.5) (/ bh 8)))))
    (click-area w board (cell-x 3) (cell-y 4))
    (settle)
    (click-area w board (cell-x 4) (cell-y 4))
    (sleep 1) (pump-events)
    (shot w "jewel-4")
    (skia-close w))

  ;; ---------------------------------------------------------------- doors
  (let* ([es (run-program doors-demo)]
         [f (frame-of es)]
         [w (find-skia-window "Doors")]
         [board (gl-canvas f)])
    (settle)
    (shot w "doors-1")
    ;; (the walls are translucent: TinyGL has no alpha blending yet, so only the player shows)
    (unless (eq? ((dynamic-require 'mred/private/wx/skia/gl 'gl-provider)) 'tinygl)
      (check-true (colorful? w board 10) "a games/doors scene draws with OpenGL"))
    (define before (skia-snapshot w))
    ;; the player from the front-left room to the back-right one
    (drag-area w board 0.454 0.594 0.66 0.46)
    (settle)
    (shot w "doors-2")
    (check-true (changed? w board before) "dragging the player moves it to another room")
    (skia-close w)))
