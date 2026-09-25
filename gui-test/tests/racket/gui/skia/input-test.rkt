#lang racket/base
;; M1: mouse, keyboard, wheel, focus and resize reach canvas% as racket/gui
;; events, with window-local coordinates.
(require "harness.rkt"
         racket/class
         racket/gui/base
         (only-in racket/list take last index-of)
         (only-in mred/private/wx/skia/host hevent)
         rackunit)

(define events null)
(define (log! e) (set! events (cons e events)))
(define (last-event pred) (for/first ([e (in-list events)] #:when (pred e)) e))

(define sizes null)
(define my-canvas%
  (class canvas%
    (super-new)
    (define/override (on-event e)
      (log! (list 'mouse (send e get-event-type) (send e get-x) (send e get-y)
                  (send e get-shift-down) (send e get-left-down))))
    (define/override (on-char e)
      (log! (list 'key (send e get-key-code) (send e get-key-release-code)
                  (send e get-meta-down) (send e get-shift-down) (send e get-control-down))))
    (define/override (on-focus on?) (log! (list 'focus on?)))
    (define/override (on-size w h) (set! sizes (cons (list w h) sizes)))))

(define f (new frame% [label "Input"] [width 300] [height 240]))
(define c1 (new my-canvas% [parent f] [min-height 100]))
(define b (new button% [parent f] [label "Button"]))
(define c2 (new canvas% [parent f]))
(send f show #t)
(define w (find-skia-window "Input"))

;; mouse: position is relative to the canvas
(define-values (x0 y0) (client->window c1 0 0))
(skia-mouse w 'mouse-move (+ x0 30) (+ y0 20))
(check-equal? (last-event (lambda (e) (eq? (car e) 'mouse))) '(mouse motion 30 20 #f #f))
(check-not-false (member '(mouse enter 30 20 #f #f) events) "enter before motion")
(check-false (send c1 has-focus?))
(skia-mouse w 'mouse-down (+ x0 31) (+ y0 21) #:mods '(shift))
(check-equal? (last-event (lambda (e) (eq? (car e) 'mouse))) '(mouse left-down 31 21 #t #t))
;; pressing in a canvas gives it the keyboard focus
(check-true (send c1 has-focus?))
(check-not-false (member '(focus #t) events))
;; drags outside the canvas still go to it (capture), with outside coordinates
(define below (+ (send c1 get-height) 10))
(skia-mouse w 'mouse-move (+ x0 31) (+ y0 below))
(check-equal? (last-event (lambda (e) (eq? (car e) 'mouse))) (list 'mouse 'motion 31 below #f #t))
(skia-mouse w 'mouse-up (+ x0 31) (+ y0 below))
(check-equal? (take events 2)
              (list (list 'mouse 'leave 31 below #f #f) (list 'mouse 'left-up 31 below #f #f))
              "release, then leave, after a release outside")

;; keys go to the focused canvas
(set! events null)
(skia-key w #\a)
(check-equal? (reverse (filter (lambda (e) (eq? (car e) 'key)) events))
              '((key #\a press #f #f #f) (key release #\a #f #f #f)))
(set! events null)
(skia-key w 'left #:mods '(meta shift) #:release? #f)
(check-equal? events '((key left press #t #t #f)))

;; the wheel becomes wheel-up / wheel-down key events for the canvas under the pointer
(set! events null)
(skia-wheel w (+ x0 10) (+ y0 10) 1.0)
(check-equal? (cadr (last-event (lambda (e) (eq? (car e) 'key)))) 'wheel-up)
(skia-wheel w (+ x0 10) (+ y0 10) -2.0)
(check-equal? (cadr (last-event (lambda (e) (eq? (car e) 'key)))) 'wheel-down)

;; Tab goes to on-char unless the canvas accepts tab focus
(set! events null)
(skia-key w #\tab #:release? #f)
(check-equal? events '((key #\tab press #f #f #f)))
;; with accept-tab-focus, Tab moves the focus out of the canvas (mred's traversal)
(send c1 accept-tab-focus #t)
(set! events null)
(send c1 focus)
(pump-events)
(skia-key w #\tab)
(check-false (send c1 has-focus?))
(check-not-false (member '(focus #f) events))
(check-true (send b has-focus?) "the button is next in the tab order")

;; resizing the window resizes the canvas and calls on-size
(set! sizes null)
(skia-resize w 400 400)
(check-equal? (send f get-width) 400)
(check-equal? (send f get-height) 400)
(let-values ([(cw ch) (send c1 get-client-size)])
  (check-equal? cw 400)
  (check-true (pair? sizes) "on-size was called")
  (check-equal? (car (car sizes)) 400))

;; the frame's close box runs on-close / can-close?
(skia-close w)
(check-false (send f is-shown?))

;; ------------------------------------------------------------ motion compression
;; many moves queued while the program is busy are delivered as one (the latest); a press
;; between moves keeps its place
(let ()
  (define moves null)
  (define events null)
  (define f (new frame% [label "Motion"] [width 300] [height 200]))
  (define c (new (class canvas%
                   (define/override (on-event e)
                     (set! events (cons (send e get-event-type) events))
                     (when (eq? (send e get-event-type) 'motion)
                       (set! moves (cons (list (send e get-x) (send e get-y)) moves))))
                   (super-new))
                 [parent f]))
  (send f show #t)
  (define w (find-skia-window "Motion"))
  (pump-events)
  (set! moves null) (set! events null)
  (define (mv x y) (send w inject (hevent 'mouse-move x y #f null null #f #f #f 0 0 0 (current-milliseconds))))
  (for ([i 50]) (mv (+ 10 i) 20))                ; queued without dispatching
  (send w inject (hevent 'mouse-down 70 20 'left '(left) null #f #f #f 0 0 1 (current-milliseconds)))
  (for ([i 30]) (send w inject (hevent 'mouse-move (+ 70 i) 30 #f '(left) null #f #f #f 0 0 0 (current-milliseconds))))
  (send w inject (hevent 'mouse-up 99 30 'left null null #f #f #f 0 0 1 (current-milliseconds)))
  (pump-events)
  (define ms (reverse moves))
  (check-true (<= (length ms) 3) (format "80 queued moves were compressed (~a delivered)" (length ms)))
  (check-equal? (car ms) '(59 20) "the first run of moves ends at its last position")
  (check-equal? (last ms) '(99 30) "the drag's moves end at the last position")
  (check-equal? (filter (lambda (t) (memq t '(left-down left-up))) (reverse events)) '(left-down left-up))
  (check-true (< (index-of (reverse events) 'left-down) (index-of (reverse events) 'left-up)))
  (send f show #f))
