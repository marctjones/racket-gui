#lang racket/base
(require racket/class
         (only-in racket/list take drop)
         "local.rkt"
         "item.rkt"
         "theme.rkt"
         "window.rkt"
         "popup.rkt"
         "a11y.rkt"
         "../common/event.rkt"
         "../../syntax.rkt")

(provide (protect-out choice%))

(define (vector-add v x) (list->vector (append (vector->list v) (list x))))
(define (vector-remove v i)
  (define l (vector->list v))
  (list->vector (append (take l i) (drop l (add1 i)))))

(defclass choice% item%
  (init parent cb label
        x y w h
        choices style font)
  (inherit get-view get-control-font is-enabled-to-root? is-hover? is-pressed?
           set-pressed! redraw show-focus? register-as-child get-surface)

  (define items (list->vector choices))
  (define selection (if (null? choices) -1 0))
  (define init-font (or font control-font))

  (define/private (natural-width)
    (+ 44 (for/fold ([m 40]) ([s (in-vector items)])
            (define-values (tw th td ta) (text-size s init-font))
            (max m tw))))
  (define-values (tw th td ta) (text-size "Xy" init-font))

  (super-new [parent parent]
             [view (make-item-view x y (max w (natural-width)) (max h (+ th 14)))]
             [callback cb]
             [font font]
             [no-show? (memq 'deleted style)])

  (define callback cb)
  (define/public (clicked)
    (callback this (new control-event%
                        [event-type 'choice]
                        [time-stamp (current-milliseconds)])))

  (define/public (set-selection i)
    (set! selection i)
    (redraw))
  (define/public (get-selection) selection)
  (define/public (number) (vector-length items))
  (define/public (clear)
    (set! items (vector))
    (set! selection -1)
    (redraw))
  (define/public (append lbl)
    (set! items (vector-add items lbl))
    (when (= selection -1) (set! selection 0))
    (redraw))
  (define/public (delete i)
    (when (< -1 i (vector-length items))
      (set! items (vector-remove items i))
      (cond
        [(zero? (vector-length items)) (set! selection -1)]
        [(> selection i) (set! selection (sub1 selection))]
        [(>= selection (vector-length items)) (set! selection (sub1 (vector-length items)))])
      (redraw)))

  (define/override (maybe-register-as-child parent on?)
    (register-as-child parent on?))

  (define/private (a11y-move-to i)
    (when (and (< -1 i (vector-length items)) (not (= i selection)))
      (set-selection i)
      (queue-window-event this (lambda () (clicked)))))

  (define/override (get-a11y-node)
    (define en (is-enabled-to-root?))
    ;; note: `append` is shadowed inside this class by the choice-item
    ;; `append` method above, so build the state list without it
    (make-a11y-node
     #:role 'combo-box #:view (get-view)
     #:value (and (< -1 selection (vector-length items)) (vector-ref items selection))
     #:state (filter values (list (and (not en) 'disabled) (and (show-focus?) 'focused)))
     #:actions (if en
                   (list (cons 'press (lambda () (popup-list)))
                         (cons 'increment (lambda () (a11y-move-to (add1 selection))))
                         (cons 'decrement (lambda () (a11y-move-to (sub1 selection)))))
                   null)))

  (define/override (draw-control dc w h)
    (define en (is-enabled-to-root?))
    (define r (M 'radius-ctrl))
    (define raised? (and en (not (is-pressed?))))
    (draw-ctrl-surface dc 0 0 w h r
                       (T (cond [(not en) 'ctrl-dis] [(is-pressed?) 'ctrl-press]
                                [(is-hover?) 'ctrl-hover] [else 'ctrl]))
                       (T 'ctrl-border)
                       #:edge (and raised? (T 'ctrl-edge)) #:highlight? raised?)
    (when (< -1 selection (vector-length items))
      (define s (vector-ref items selection))
      (define-values (tw th td ta) (text-size s (get-control-font)))
      (call-with-clip dc 0 0 (- w 28) h
                      (lambda ()
                        (draw-text-in dc s 10 (/ (- h th) 2) (T (if en 'text 'text-dis)) (get-control-font)))))
    (draw-chevron dc (- w 16) (/ h 2) 9 (T (if en 'text2 'text-dis)))
    (when (show-focus?) (focus-ring-inside dc w h r)))

  (define/public (popup-list)
    (define s (get-surface))
    (when (and s (positive? (vector-length items)))
      (define v (get-view))
      (define-values (ox oy) (send v to-root 0 0))
      (set-pressed! #t)
      (show-list-popup s (vector->list items)
                       ox (- oy (* 4 1) (* ITEM-H (max 0 selection)))
                       (send v get-width)
                       (lambda (i)
                         (set-pressed! #f)
                         (when (and i (not (= i selection)))
                           (set-selection i)
                           (queue-window-event this (lambda () (clicked)))))
                       #:selected (and (>= selection 0) selection)
                       #:font (get-control-font))))

  (define/override (handle-mouse m)
    (super handle-mouse m)
    (when (eq? (send m get-event-type) 'left-down)
      (popup-list)))

  (define/override (handle-key k)
    (define n (vector-length items))
    (define (move-to i)
      (when (and (< -1 i n) (not (= i selection)))
        (set-selection i)
        (queue-window-event this (lambda () (clicked)))))
    (case (send k get-key-code)
      [(up) (move-to (sub1 selection)) #t]
      [(down) (move-to (add1 selection)) #t]
      [(#\space #\return) (popup-list) #t]
      [else #f])))
