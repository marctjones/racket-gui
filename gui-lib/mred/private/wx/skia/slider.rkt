#lang racket/base
(require racket/class
         (only-in racket/draw make-pen make-brush make-color)
         "local.rkt"
         "item.rkt"
         "theme.rkt"
         "window.rkt"
         "../common/event.rkt"
         "../../syntax.rkt")

(provide (protect-out slider%))

(define (THUMB) (M 'slider-thumb))
(define (TRACK) (M 'slider-track))
;; room at each end of the track for the thumb's focus ring
(define (PADX) (if (classic-theme?) 0 (M 'focus-width)))

(defclass slider% item%
  (init parent cb
        label
        val lo hi
        x y w
        style
        font)
  (inherit get-view get-control-font is-enabled-to-root? redraw show-focus?
           register-as-child is-hover?)

  (define vert? (and (or (memq 'vertical style) (memq 'upward style)) #t))
  (define up? (and (memq 'upward style) #t))
  (define plain? (and (memq 'plain style) #t))
  (define slider-lo lo)
  (define slider-hi hi)
  (define value val)
  (define init-font (or font control-font))
  (define dragging? #f)

  ;; room for the value text
  (define-values (msg-w msg-h)
    (if plain?
        (values 0 0)
        (let-values ([(w1 h1 d1 a1) (text-size (number->string lo) init-font)]
                     [(w2 h2 d2 a2) (text-size (number->string hi) init-font)])
          (values (+ 8 (max w1 w2)) (max h1 h2)))))

  (define-values (pw ph)
    (if vert?
        (values (max (+ (THUMB) (* 2 (PADX))) msg-w) (+ 100 (if plain? 0 (+ 4 msg-h))))
        (values (+ 100 msg-w (* 2 (PADX))) (max (+ (THUMB) 4) msg-h))))

  (super-new [parent parent]
             [view (make-item-view x y (max (or w 0) pw) ph)]
             [callback cb]
             [font font]
             [no-show? (memq 'deleted style)])

  (define callback cb)
  (define/public (changed)
    (callback this (new control-event%
                        [event-type 'slider]
                        [time-stamp (current-milliseconds)])))

  (define/public (set-value v)
    (set! value (max slider-lo (min slider-hi v)))
    (redraw))
  (define/public (get-value) value)

  (define/override (maybe-register-as-child parent on?)
    (register-as-child parent on?))

  ;; track geometry along the main axis: start, length
  (define/private (track-span w h)
    (if vert?
        (values (+ (PADX) (/ (THUMB) 2)) (max 1 (- h (THUMB) (* 2 (PADX)) (if plain? 0 (+ 4 msg-h)))))
        (values (+ (PADX) (/ (THUMB) 2)) (max 1 (- w (THUMB) (* 2 (PADX)) msg-w)))))

  (define/private (fraction v)
    (if (= slider-hi slider-lo)
        0
        (/ (- v slider-lo) (- slider-hi slider-lo))))

  ;; position of the thumb center along the axis
  (define/private (thumb-pos w h)
    (define-values (s l) (track-span w h))
    (define f (fraction value))
    (+ s (* l (if (and vert? (not up?)) f (if vert? (- 1 f) f)))))

  (define/override (draw-control dc w h)
    (define en (is-enabled-to-root?))
    (define-values (s l) (track-span w h))
    (define p (thumb-pos w h))
    (define acc (T (if en 'accent 'accent-dis)))
    (define rail (T (if (classic-theme?) (if en 'ctrl-border-strong 'ctrl-border) 'track)))
    (cond
      [vert?
       (define cx (/ (max (+ (THUMB) (* 2 (PADX))) msg-w) 2))
       (fill-rrect dc (- cx (/ (TRACK) 2)) s (TRACK) l 2 rail)
       (if up?
           (fill-rrect dc (- cx (/ (TRACK) 2)) p (TRACK) (- (+ s l) p) 2 acc)
           (fill-rrect dc (- cx (/ (TRACK) 2)) s (TRACK) (- p s) 2 acc))
       (draw-thumb dc cx p en)
       (unless plain?
         (draw-text-centered dc (number->string value) 0 (+ s l (/ (THUMB) 2) 4) w msg-h
                             (T (if en 'text 'text-dis)) (get-control-font)))]
      [else
       (define cy (/ h 2))
       (fill-rrect dc s (- cy (/ (TRACK) 2)) l (TRACK) 2 rail)
       (fill-rrect dc s (- cy (/ (TRACK) 2)) (- p s) (TRACK) 2 acc)
       (draw-thumb dc p cy en)
       (unless plain?
         (define-values (tw th td ta) (text-size (number->string value) (get-control-font)))
         (draw-text-in dc (number->string value) (- w tw) (/ (- h th) 2)
                       (T (if en 'text 'text-dis)) (get-control-font)))]))

  (define/private (draw-thumb dc cx cy en)
    (define r (/ (THUMB) 2))
    (when en (draw-shadow dc (- cx r) (- cy r) (THUMB) (THUMB) r (M 'elev-ctrl) 0.9))
    (send dc set-pen (make-pen #:color (T (if (classic-theme?) 'ctrl-border 'ctrl-border-strong)) #:width 1))
    (send dc set-brush (make-brush #:color (T (if en 'ctrl 'ctrl-dis))))
    (send dc draw-ellipse (+ (- cx r) 0.5) (+ (- cy r) 0.5) (- (THUMB) 1) (- (THUMB) 1))
    (define ir (if (or dragging? (is-hover?)) 6 5))
    (send dc set-pen (make-pen #:style 'transparent))
    (send dc set-brush (make-brush #:color (T (if en 'accent 'accent-dis))))
    (send dc draw-ellipse (- cx ir) (- cy ir) (* 2 ir) (* 2 ir))
    (when (show-focus?) (focus-ring dc (- cx r) (- cy r) (THUMB) (THUMB) r)))

  (define/private (value-at m)
    (define v (get-view))
    (define w (send v get-width))
    (define h (send v get-height))
    (define-values (s l) (track-span w h))
    (define p (if vert? (send m get-y) (send m get-x)))
    (define f (max 0 (min 1 (/ (- p s) l))))
    (define f* (if vert? (if up? (- 1 f) f) f))
    (inexact->exact (round (+ slider-lo (* f* (- slider-hi slider-lo))))))

  (define/private (move-to v)
    (define v* (max slider-lo (min slider-hi v)))
    (unless (= v* value)
      (set-value v*)
      (queue-window-event this (lambda () (changed)))))

  (define/override (handle-mouse m)
    (super handle-mouse m)
    (case (send m get-event-type)
      [(left-down) (set! dragging? #t) (move-to (value-at m)) (redraw)]
      [(motion) (when dragging? (move-to (value-at m)))]
      [(left-up) (set! dragging? #f) (redraw)]
      [else (void)]))

  (define/override (handle-key k)
    (define step (if vert? (if up? 1 -1) 1))
    (case (send k get-key-code)
      [(left down) (move-to (- value (if (and vert? (eq? (send k get-key-code) 'down)) (- step) 1))) #t]
      [(right up) (move-to (+ value (if (and vert? (eq? (send k get-key-code) 'up)) (- step) 1))) #t]
      [(home) (move-to slider-lo) #t]
      [(end) (move-to slider-hi) #t]
      [else #f])))
