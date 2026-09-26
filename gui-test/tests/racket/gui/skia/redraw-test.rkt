#lang racket/base
;; Incremental redraw: a change repaints only the area of the views it
;; touched, and the frame built that way has exactly the pixels of a full
;; redraw, after every kind of change (labels, show/hide, layout moves, canvas
;; drawing, typing, scrolling, popups).
(require "harness.rkt"
         racket/class
         racket/gui/base
         rackunit)

(define f (new frame% [label "Redraw"] [width 520] [height 420]))
(define top (new horizontal-panel% [parent f]))
(define left (new vertical-panel% [parent top] [stretchable-width #f]))
(define msg (new message% [parent left] [label "message"]))
(define btn (new button% [parent left] [label "Button"]))
(define cb (new check-box% [parent left] [label "Check"]))
(define extra (new button% [parent left] [label "Extra"]))
(define lb (new list-box% [parent left] [label #f] [min-height 120]
                [choices (for/list ([i 60]) (format "row ~a" i))]))
(define frame-no 0)
(define cnv (new canvas% [parent top]
                 [paint-callback (lambda (c dc)
                                   (set! frame-no (add1 frame-no))
                                   (send dc set-brush (if (odd? frame-no) "steelblue" "orange") 'solid)
                                   (send dc draw-rectangle 10 10 80 50))]))
(define ec (new editor-canvas% [parent f] [min-height 100]))
(define t (new text%))
(send ec set-editor t)
(send f show #t)

(define w (find-skia-window "Redraw"))
(pump-events)

(define (area-rect a)
  (define-values (x y) (client->window a 0 0))
  (vector x y (+ x (send a get-width)) (+ y (send a get-height))))
(define (inside? r outer [slack 2])
  (and (>= (vector-ref r 0) (- (vector-ref outer 0) slack))
       (>= (vector-ref r 1) (- (vector-ref outer 1) slack))
       (<= (vector-ref r 2) (+ (vector-ref outer 2) slack))
       (<= (vector-ref r 3) (+ (vector-ref outer 3) slack))))
(define (region-within? areas)
  (define reg (skia-last-render-region w))
  (and (list? reg)
       (for/and ([r reg]) (for/or ([a areas]) (inside? r (area-rect a))))))
(define-values (ww wh) (skia-window-size w))
(define (partial?) (let ([r (skia-last-render-region w)])
                     (and (list? r)
                          (< (for/sum ([x r]) (* (- (vector-ref x 2) (vector-ref x 0)) (- (vector-ref x 3) (vector-ref x 1))))
                             (* 0.5 ww wh)))))

;; a label change (same size: no relayout) repaints the message only
(send msg set-label "massage")
(pump-events)
(check-true (region-within? (list msg left)) (format "label change: ~s" (skia-last-render-region w)))
(check-true (skia-full-render-matches? w) "label change: same pixels as a full redraw")

;; clicking the check box repaints the check box
(define-values (cx cy) (client->window cb 8 (quotient (send cb get-height) 2)))
(skia-click w cx cy)
(check-true (send cb get-value))
(check-true (partial?) (format "check box click is partial: ~s" (skia-last-render-region w)))
(check-true (skia-full-render-matches? w) "check box: same pixels")

;; a canvas refresh repaints the canvas's area only
(send cnv refresh)
(pump-events)
(check-true (region-within? (list cnv)) (format "canvas refresh: ~s" (skia-last-render-region w)))
(check-color w (+ (vector-ref (area-rect cnv) 0) 30) (+ (vector-ref (area-rect cnv) 1) 30)
             (if (odd? frame-no) 70 255) (if (odd? frame-no) 130 165) (if (odd? frame-no) 180 0))
(check-true (skia-full-render-matches? w) "canvas: same pixels")

;; typing into the editor repaints (part of) the editor canvas
(define-values (ex ey) (client->window ec 20 20))
(skia-click w ex ey)
(skia-type w "incremental")
(check-equal? (send t get-text) "incremental")
(check-true (region-within? (list ec)) (format "typing: ~s" (skia-last-render-region w)))
(check-true (skia-full-render-matches? w) "typing: same pixels")

;; ... and only the part the editor redrew (the line, the caret), not the whole canvas
(define (region-area) (let ([r (skia-last-render-region w)])
                        (if (list? r)
                            (for/sum ([x r]) (* (- (vector-ref x 2) (vector-ref x 0)) (- (vector-ref x 3) (vector-ref x 1))))
                            (* ww wh))))
(define (area-of a) (* (send a get-width) (send a get-height)))
(skia-type w "x")
(check-true (< (region-area) (* 0.5 (area-of ec))) (format "typing a key: ~s" (skia-last-render-region w)))
(check-true (skia-full-render-matches? w) "typing a key: same pixels")
(skia-key w 'left)
(check-true (< (region-area) (* 0.5 (area-of ec))) (format "caret move: ~s" (skia-last-render-region w)))
(check-true (skia-full-render-matches? w) "caret move: same pixels")
(skia-key w #\return)
(skia-type w "second line")
(check-true (skia-full-render-matches? w) "new line: same pixels")

;; drawing into a canvas outside on-paint: only the clipped area is repainted, also with a
;; scaled and translated dc; without a clipping region, the whole canvas
(define (direct-draw thunk)
  (thunk (send cnv get-dc))
  (send cnv flush)
  (pump-events))
(direct-draw (lambda (dc)
               (send dc set-clipping-rect 20 20 30 10)
               (send dc set-brush "red" 'solid)
               (send dc draw-rectangle 0 0 200 200)
               (send dc set-clipping-region #f)))
;; (the editor's caret may blink in between on a host whose window has the focus)
(check-true (region-within? (list cnv ec)) (format "clipped draw: ~s" (skia-last-render-region w)))
(check-true (< (region-area) (* 0.2 (area-of cnv))) (format "clipped draw is small: ~s" (skia-last-render-region w)))
(check-true (skia-full-render-matches? w) "clipped draw: same pixels")
(let-values ([(x y) (client->window cnv 30 25)])
  (check-color w x y 255 0 0))
(direct-draw (lambda (dc)
               (send dc set-origin 5 7)
               (send dc set-scale 2 2)
               (send dc set-clipping-rect 20 20 10 10)
               (send dc set-brush (make-color 0 200 0) 'solid)
               (send dc draw-rectangle 0 0 200 200)
               (send dc set-clipping-region #f)
               (send dc set-scale 1 1)
               (send dc set-origin 0 0)))
(check-true (skia-full-render-matches? w) "scaled clipped draw: same pixels")
(let-values ([(x y) (client->window cnv 55 57)])
  (check-color w x y 0 200 0))
(direct-draw (lambda (dc)
               (send dc set-brush "blue" 'solid)
               (send dc draw-rectangle 60 40 20 20)))
(check-true (region-within? (list cnv ec)) (format "unclipped draw: ~s" (skia-last-render-region w)))
(check-true (skia-full-render-matches? w) "unclipped draw: same pixels")
(send cnv refresh)
(pump-events)

;; hiding a control moves the ones below it (a relayout): still the same pixels as a full redraw
(send left delete-child extra)
(pump-events)
(check-true (skia-full-render-matches? w) "delete-child: same pixels")
(send left add-child extra)
(pump-events)
(check-true (skia-full-render-matches? w) "add-child: same pixels")

;; scrolling the list box
(define-values (lx ly) (client->window lb 30 30))
(skia-wheel w lx ly -3)
(check-true (region-within? (list lb)) (format "list scroll: ~s" (skia-last-render-region w)))
(check-true (skia-full-render-matches? w) "list scroll: same pixels")

;; a popup menu over the canvas, and closing it
(define m (new popup-menu%))
(for ([i 5]) (new menu-item% [parent m] [label (format "Item ~a" i)] [callback void]))
(send cnv popup-menu m 20 20)
(pump-events)
(check-true (skia-full-render-matches? w) "popup open: same pixels")
(skia-key w 'escape)
(check-true (skia-full-render-matches? w) "popup closed: same pixels")

;; resizing the window (it is repainted whole, then its editor refreshes)
(skia-resize w 600 460)
(check-equal? (let-values ([(fw fh) (skia-window-size w)]) (list fw fh)) '(600 460))
(check-true (skia-full-render-matches? w))

(send f show #f)

;; a resize paints a canvas once (at its new size), not also at its old size
(let ()
  (define n 0)
  (define f2 (new frame% [label "Paints"] [width 300] [height 200]))
  (new canvas% [parent f2] [paint-callback (lambda (c dc) (set! n (add1 n)))])
  (send f2 show #t)
  (define w2 (find-skia-window "Paints"))
  (pump-events)
  (set! n 0)
  (for ([i 6]) (send f2 resize (+ 320 (* 10 i)) (+ 220 (* 5 i))) (pump-events))
  (check-equal? n 6 "one paint per resize")
  (set! n 0)
  (for ([i 6]) (skia-resize w2 (+ 400 (* 10 i)) (+ 300 (* 5 i))))
  (check-true (<= n 6) (format "one paint per host resize (~a for 6)" n))
  (send f2 show #f))

;; a minimized window is not rendered (nothing of it is on screen), and it is repainted when
;; it is restored (headless: Wayland compositors do not tell a client it was minimized)
(when (eq? (skia-host-kind) 'headless)
  (define f3 (new frame% [label "Minimized"] [width 240] [height 120]))
  (define m3 (new message% [parent f3] [label "one"]))
  (send f3 show #t)
  (define w3 (find-skia-window "Minimized"))
  (pump-events)
  (send f3 iconize #t)
  (pump-events)
  (define n (skia-frame-count w3))
  (send m3 set-label "two")
  (pump-events)
  (check-equal? (skia-frame-count w3) n "no frame while minimized")
  (send f3 iconize #f)
  (pump-events)
  (check-true (> (skia-frame-count w3) n) "a frame when restored")
  (check-true (skia-full-render-matches? w3) "restored: same pixels")
  (send f3 show #f))

;; A canvas whose backing store was thrown away (a queued paint found it not shown yet: a
;; frame's `show` runs the queued paints just before the window is shown) is painted whole
;; again when something draws only part of it. A pasteboard% moving a card right after the
;; frame is shown left the rest of the canvas unpainted (the games/blackjack table: a
;; white staircase on the old background).
(let ()
  (define f4 (new frame% [label "Pasteboard"] [width 300] [height 240]))
  (define pb (new pasteboard%))
  (define ec4 (new editor-canvas% [parent f4] [editor pb] [style '(no-hscroll no-vscroll)]))
  (define sn (make-object image-snip% (make-bitmap 40 60)))
  (send pb insert sn 10 10)
  (send f4 show #t)
  ;; moved at once, as a game does after showing its window
  (for ([i 5])
    (send pb move-to sn (+ 10 (* 20 i)) (+ 10 (* 15 i))))
  (define w4 (find-skia-window "Pasteboard"))
  (pump-events)
  (define-values (fw fh) (send ec4 get-client-size))
  (for ([p (list (list (- fw 20) (- fh 20)) (list (quotient fw 2) (quotient fh 2)) (list (- fw 20) 20))])
    (define-values (x y) (client->window ec4 (car p) (cadr p)))
    (check-true (color-near? (skia-pixel w4 x y) 255 255 255 2)
                (format "canvas pixel at ~a,~a is white: ~a" x y (skia-pixel w4 x y))))
  (check-true (skia-full-render-matches? w4) "pasteboard: same pixels")
  (send f4 show #f))
