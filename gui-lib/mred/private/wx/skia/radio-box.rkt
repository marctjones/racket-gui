#lang racket/base
(require racket/class
         (only-in racket/draw make-pen make-brush make-color)
         "local.rkt"
         "item.rkt"
         "theme.rkt"
         "window.rkt"
         "a11y.rkt"
         "../common/event.rkt"
         "../../syntax.rkt")

(provide (protect-out radio-box%))

(define (DOT) (M 'box-size))
(define (GAP) (M 'box-gap))
(define (SPACING) (M 'row-gap))
;; left margin of the button: room for the focus ring, which is drawn outside it
(define (X0) (if (classic-theme?) 1 (add1 (M 'focus-width))))

(defclass radio-box% item%
  (init parent cb label
        x y w h
        labels
        val
        style
        font)
  (inherit get-view get-control-font is-enabled-to-root? redraw set-focus
           has-keyboard-focus? register-as-child)

  (define horiz? (and (memq 'horizontal style) #t))
  (define lbls (list->vector labels))
  (define count (vector-length lbls))
  (define init-font (or font control-font))
  (define selection (if (zero? count) -1 0))
  (define focus-button (if (zero? count) -1 0))
  (define enabled (make-vector count #t))
  (define hot #f)
  (define pressed #f)

  ;; item rectangles, in view coordinates
  (define rects
    (let loop ([i 0] [pos 0] [acc null])
      (if (= i count)
          (list->vector (reverse acc))
          (let-values ([(lw lh) (label-size (vector-ref lbls i) init-font)])
            (define iw (+ (X0) (DOT) (GAP) lw 1))
            (define ih (max (+ (DOT) 4) (+ lh 4)))
            (loop (add1 i)
                  (+ pos (if horiz? (+ iw (* 2 (SPACING))) (+ ih (SPACING))))
                  (cons (if horiz? (list pos 0 iw ih) (list 0 pos iw ih)) acc))))))
  (define-values (pw ph)
    (for/fold ([w 0] [h 0]) ([r (in-vector rects)])
      (values (max w (+ (car r) (caddr r))) (max h (+ (cadr r) (cadddr r))))))

  (super-new [parent parent]
             [view (make-item-view x y (max w pw 1) (max h ph 1))]
             [callback cb]
             [font font]
             [no-show? (memq 'deleted style)])

  (define callback cb)
  (define/public (clicked)
    (callback this (new control-event%
                        [event-type 'radio-box]
                        [time-stamp (current-milliseconds)])))

  (define/public (button-focus i)
    (if (= i -1)
        (if (has-keyboard-focus?) focus-button (max 0 selection))
        (let ([which selection])
          (set-focus)
          (set! focus-button i)
          (set-selection i)
          (unless (equal? which selection)
            (queue-window-event this (lambda () (clicked)))))))

  (define/public (enable-button i on?)
    (when (< -1 i count)
      (vector-set! enabled i (and on? #t))
      (redraw)))

  (define/public (set-selection i)
    (set! selection i)
    (when (>= i 0) (set! focus-button i))
    (redraw))
  (define/public (get-selection) selection)
  (define/public (number) count)

  (define/override (maybe-register-as-child parent on?)
    (register-as-child parent on?))

  (define/override (draw-control dc w h)
    (define en (is-enabled-to-root?))
    (for ([r (in-vector rects)]
          [l (in-vector lbls)]
          [i (in-naturals)])
      (define ie (and en (vector-ref enabled i)))
      (define-values (rx ry rw rh) (apply values r))
      (define DOT* (DOT))
      (define x0 (+ rx (X0)))
      (define dy (+ ry (/ (- rh DOT*) 2)))
      (define sel? (= i selection))
      (define hov? (eqv? hot i))
      (define pen-color
        (T (cond [(not ie) 'text-dis] [sel? (if (classic-theme?) 'accent 'accent-edge)] [else 'ctrl-border-strong])))
      (when (and sel? ie (steampunk-theme?)) (draw-glow dc (+ x0 0.5) (+ dy 0.5) (- DOT* 1) (- DOT* 1) (/ DOT* 2) (T 'accent)))
      (send dc set-pen (make-pen #:color pen-color #:width 1))
      (send dc set-brush (make-brush #:color (T (cond [(not ie) 'ctrl-dis] [sel? 'accent]
                                                      [(eqv? pressed i) 'ctrl-press]
                                                      [hov? 'ctrl-hover]
                                                      [else (if (classic-theme?) 'ctrl 'field)]))))
      (send dc draw-ellipse (+ x0 0.5) (+ dy 0.5) (- DOT* 1) (- DOT* 1))
      (when sel?
        (define r (if (or hov? (eqv? pressed i)) 4.5 4))
        (send dc set-pen (make-pen #:style 'transparent))
        (send dc set-brush (make-brush #:color (T (if ie 'on-accent 'text-dis))))
        (send dc draw-ellipse (+ x0 (/ DOT* 2) (- r)) (+ dy (/ DOT* 2) (- r)) (* 2 r) (* 2 r)))
      (draw-label dc l (+ x0 DOT* (GAP)) ry (- rw (X0) DOT* (GAP)) rh (T (if ie 'text 'text-dis))
                  (get-control-font) #:align 'left)
      (when (and (has-keyboard-focus?) (= i focus-button))
        (focus-ring dc x0 dy DOT* DOT* (/ DOT* 2)))))

  (define/override (get-a11y-node)
    (define v (get-view))
    (define-values (vx vy) (send v to-root 0 0))
    (make-a11y-node
     #:role 'radio-group #:view v #:label #f
     #:children
     (lambda ()
       (for/list ([r (in-vector rects)]
                  [l (in-vector lbls)]
                  [i (in-naturals)])
         (define-values (rx ry rw rh) (apply values r))
         (define en (and (is-enabled-to-root?) (vector-ref enabled i)))
         (make-a11y-node
          #:role 'radio-button #:view #f #:label l #:value (= i selection)
          #:state (append (if en null '(disabled))
                          (if (and (has-keyboard-focus?) (= i focus-button)) '(focused) null))
          #:bounds (lambda () (values (+ vx rx) (+ vy ry) rw rh))
          #:actions (if en (list (cons 'press (lambda () (button-focus i)))) null))))))

  (define/private (index-at m)
    (define x (send m get-x))
    (define y (send m get-y))
    (for/first ([r (in-vector rects)]
                [i (in-naturals)]
                #:when (and (<= (car r) x (+ (car r) (caddr r)))
                            (<= (cadr r) y (+ (cadr r) (cadddr r)))))
      i))

  (define/override (handle-mouse m)
    (case (send m get-event-type)
      [(enter motion)
       (define i (index-at m))
       (unless (eqv? i hot) (set! hot i) (redraw))]
      [(leave) (set! hot #f) (redraw)]
      [(left-down)
       (define i (index-at m))
       (when (and i (vector-ref enabled i))
         (set! pressed i)
         (redraw))]
      [(left-up)
       (define i (index-at m))
       (define p pressed)
       (set! pressed #f)
       (redraw)
       (when (and i (eqv? i p))
         (define old selection)
         (set-selection i)
         (unless (= old i)
           (queue-window-event this (lambda () (clicked)))))]
      [else (void)])))
