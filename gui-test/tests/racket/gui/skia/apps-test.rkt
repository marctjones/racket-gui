#lang racket/base
;; M2: small programs from racket-skia/gui/samples (copied under samples/,
;; with `(require racket/gui)`), plus 2htdp/universe, slideshow, plot and pict
;; programs, run on the headless skia host and driven by scripted input.
(require "harness.rkt"
         racket/class
         racket/gui/base
         racket/runtime-path
         rackunit)

(define-runtime-path samples "samples")
(define (sample . p) (apply build-path samples p))
(define (frame-of es) (car (top-level-frames es)))
(define (changed? w a before)
  (define-values (x y) (client->window a 0 0))
  (region-changed? before (skia-snapshot w) x y (send a get-width) (send a get-height)))
(define cmd (if (eq? (system-type) 'macosx) 'meta 'control))

;; ------------------------------------------------------------ hello (the guide's first example)
(let* ([es (run-program (sample "hello.rkt"))]
       [f (frame-of es)]
       [w (find-skia-window "Example")]
       [msg (find-area f (labelled message% "No events so far..."))])
  (click-area w (find-area f (labelled button% "Click Me")))
  (check-equal? (send msg get-label) "Button click")
  (click-area w (find-area f (labelled button% "Right")))
  (check-equal? (send msg get-label) "Right click")
  (click-area w (find-area f (labelled button% "Left")))
  (check-equal? (send msg get-label) "Left click")
  (skia-close w))

;; ------------------------------------------------------------ canvas sample
(let* ([es (run-program (sample "canvas.rkt"))]
       [f (frame-of es)]
       [w (find-skia-window "Canvas example")]
       [cs (find-areas f (lambda (a) (is-a? a canvas%)))]
       [c2 (cadr cs)]
       [c3 (caddr cs)]
       [info (find-area f (lambda (a) (is-a? a message%)))])
  (define-values (x2 y2) (client->window c2 0 0))
  (check-color w (+ x2 50) (+ y2 40) 70 130 180)      ; steelblue rectangle
  (check-color w (+ x2 150) (+ y2 20) 255 99 71)      ; tomato ellipse
  (check-color w (+ x2 400) (+ y2 150) 255 255 224)   ; lightyellow background
  (define-values (x3 y3) (client->window c3 0 0))
  (skia-mouse w 'mouse-move (+ x3 12) (+ y3 7))
  (check-equal? (send info get-label) "motion at 12,7")
  (skia-click w (+ x3 12) (+ y3 7))
  (skia-key w #\q #:release? #f)
  (check-equal? (send info get-label) "key q")
  (skia-close w))

;; ------------------------------------------------------------ notepad: text% in an editor-canvas%
(let* ([es (run-program (sample "apps" "notepad.rkt"))]
       [f (frame-of es)]
       [w (find-skia-window "Simple Edit")]
       [ec (find-area f (lambda (a) (is-a? a editor-canvas%)))]
       [t (send ec get-editor)])
  (click-area w ec 200 60)
  (skia-key w 'end #:mods (list cmd))
  (skia-type w "\nTyped on Skia")
  (check-equal? (send t get-text) "Hello, Skia!\nA second line of text in a real text%.\nTyped on Skia")
  ;; undo through the Edit menu's shortcut
  (skia-key w #\z #:mods (list cmd))
  (check-false (regexp-match? #rx"Typed on Skia$" (send t get-text)) "undo removed the typing")
  ;; select all through the Edit menu, opened with the mouse
  (define before (skia-snapshot w))
  (skia-click w 20 15)
  (check-true (region-changed? before (skia-snapshot w) 0 30 200 100) "the Edit menu opened")
  (skia-key w 'escape)
  (skia-key w #\a #:mods (list cmd))
  (check-equal? (send t get-start-position) 0)
  (check-equal? (send t get-end-position) (send t last-position))
  (skia-close w))

;; ------------------------------------------------------------ pict on a canvas
(let* ([es (run-program (sample "apps" "pict-canvas.rkt"))]
       [f (frame-of es)]
       [w (find-skia-window "pict")]
       [c (find-area f (lambda (a) (is-a? a canvas%)))])
  (define-values (x y) (client->window c 0 0))
  ;; the orange ellipse is centered at the top of the pict
  (define hits
    (for*/sum ([dx (in-range 0 300 6)] [dy (in-range 0 80 4)])
      (if (color-near? (skia-pixel w (+ x dx) (+ y dy)) 255 165 0 10) 1 0)))
  (check-true (> hits 20) "the orange ellipse is drawn")
  (skia-close w))

;; ------------------------------------------------------------ 2htdp/universe big-bang
;; (big-bang runs the world in an eventspace of its own; find the circle by its pixels)
(define (red-width w)
  (define-values (ww wh) (skia-window-size w))
  (define row (quotient wh 2))
  (for/sum ([x (in-range 0 ww 2)])
    (if (color-near? (skia-pixel w x row) 255 0 0 30) 2 0)))
(let* ([es (run-program (sample "apps" "bigbang-counter.rkt"))]
       [w (find-skia-window "World")])
  (check-true (and w #t) "big-bang shows its world")
  (define r0 (red-width w))
  (check-true (<= 16 r0 40) (format "a small red circle at first (~a)" r0))
  (sleep 1)
  (pump-events)
  (define r1 (red-width w))
  (check-true (> r1 (+ r0 10)) (format "the circle grew with the ticks (~a -> ~a)" r0 r1))
  (skia-key w #\r)                                         ; "r" resets the world
  (check-true (< (red-width w) r1) "r resets the world"))

;; ------------------------------------------------------------ slideshow
(let* ([es (run-program (sample "apps" "slides.rkt"))]
       [w (find-skia-window "Slideshow")])
  (check-true (and w #t))
  (define before (skia-snapshot w))
  (define-values (sw sh) (skia-window-size w))
  (skia-key w 'right)
  (sleep 0.5)
  (pump-events)
  (define after (skia-snapshot w))
  (check-true (region-changed? before after 0 0 sw sh) "the right arrow shows the next slide")
  (check-color w (quotient sw 2) (quotient sh 2) 70 130 180) ; slide 2: a steelblue rectangle
  (skia-key w #\q #:mods (list cmd)))

;; ------------------------------------------------------------ plot-frame
(let* ([es (run-program (sample "apps" "plot-frame.rkt"))]
       [w (find-skia-window #rx"^Plot")]
       [f (car (top-level-frames es))]
       [c (find-area f (lambda (a) (is-a? a editor-canvas%)))])
  (check-true (and w c #t) "plot-frame shows the plot")
  (define before (skia-snapshot w))
  ;; the curves are drawn: dark red and dark blue pixels in the plot area
  (define-values (x y) (client->window c 0 0))
  (define colors
    (for*/list ([dx (in-range 40 400 3)] [dy (in-range 20 380 3)])
      (skia-pixel w (+ x dx) (+ y dy))))
  (check-true (ormap (lambda (p) (and (> (car p) 100) (< (cadr p) 60) (< (caddr p) 60))) colors) "red curve")
  (check-true (ormap (lambda (p) (and (< (car p) 60) (< (cadr p) 60) (> (caddr p) 100))) colors) "blue curve")
  ;; dragging selects an area to zoom into
  (skia-mouse w 'mouse-move (+ x 150) (+ y 150))
  (skia-mouse w 'mouse-down (+ x 150) (+ y 150))
  (skia-mouse w 'mouse-move (+ x 250) (+ y 250))
  (skia-mouse w 'mouse-up (+ x 250) (+ y 250))
  (sleep 0.3)
  (pump-events)
  (check-true (changed? w c before) "a drag zooms the plot")
  (skia-close w))
