#lang racket/base
;; tab-panel%: a row of Fluent-style tabs (text with an accent underline on the
;; selected one) above a content view that holds the panel's children.
(require racket/class
         (only-in racket/draw make-pen make-brush make-color)
         (only-in racket/list take drop)
         "local.rkt"
         "view.rkt"
         "theme.rkt"
         "window.rkt"
         "panel.rkt"
         "../common/event.rkt"
         "../common/procs.rkt"
         "../../lock.rkt"
         "../../syntax.rkt")

(provide (protect-out tab-panel%))

(define TAB-H 32)
(define TAB-PAD 12)
(define CLOSE-W 16)

(define (remove-nth l i) (append (take l i) (drop l (add1 i))))

(defclass tab-panel% (panel-mixin window%)
  (init parent
        x y w h
        style
        labels)
  (inherit get-view register-as-child is-window-enabled? is-enabled-to-root?
           block-mouse-events refresh has-keyboard-focus? set-focus)

  (define has-border? (and (memq 'border style) #t))
  (define has-close? (and (memq 'can-close style) #t))
  (define is-drag-enabled? (and (memq 'can-reorder style) #t))

  (define items (map label->plain-label labels))
  (define selection (if (null? items) -1 0))
  (define hot #f)
  (define callbacks-ok? #t)

  ;; the tab row is part of the outer view; its input goes to this panel
  (define outer
    (new view% [x (max 0 (or x 0))] [y (max 0 (or y 0))] [w (max 3 w)] [h (max (+ TAB-H 3) h)]
         [draw-proc (lambda (dc w h) (draw-tabs dc w h))]))
  (define content (new view%))
  (send outer add-subview content)

  (super-new [parent parent]
             [view outer]
             [no-show? (memq 'deleted style)])

  (send content set-wx this)

  (define/private (layout)
    (define w (send outer get-width))
    (define h (send outer get-height))
    (if has-border?
        (send content set-frame 1 (+ TAB-H 1) (max 0 (- w 2)) (max 0 (- h TAB-H 2)))
        (send content set-frame 0 TAB-H w (max 0 (- h TAB-H)))))
  (layout)

  (define/override (get-content-view) content)

  (define/override (set-size x y w h)
    (super set-size x y w h)
    (layout))

  ;; tab rectangles: (list x width) per item
  (define/private (tab-spans)
    (let loop ([l items] [x 0] [acc null])
      (if (null? l)
          (reverse acc)
          (let-values ([(tw th td ta) (text-size (car l) control-font)])
            (define w (+ tw (* 2 TAB-PAD) (if has-close? (+ CLOSE-W 4) 0)))
            (loop (cdr l) (+ x w) (cons (list x w) acc))))))

  (define/private (draw-tabs dc w h)
    (define en (is-enabled-to-root?))
    (when has-border?
      (define r (if (classic-theme?) 0 (M 'radius-item)))
      (fill-rrect dc 0 (- TAB-H 1) w (- h TAB-H -1) r (T 'card))
      (stroke-rrect dc 0 (- TAB-H 1) w (- h TAB-H -1) r (T 'card-border)))
    (draw-line dc 0 (- TAB-H 0.5) w (- TAB-H 0.5) (T 'card-border))
    (for ([s (in-list items)]
          [span (in-list (tab-spans))]
          [i (in-naturals)])
      (define tx (car span))
      (define tw (cadr span))
      (define sel? (= i selection))
      (when (and (eqv? i hot) (not sel?))
        (fill-rrect dc (+ tx 2) 3 (- tw 4) (- TAB-H 6) (M 'radius-item) (T 'sub-hover)))
      (define-values (sw sh sd sa) (text-size s (if sel? control-font-bold control-font)))
      (draw-text-in dc s (+ tx TAB-PAD) (/ (- TAB-H sh) 2)
                    (T (cond [(not en) 'text-dis] [sel? 'text] [else 'text2]))
                    (if sel? control-font-bold control-font))
      (when has-close?
        (define cx (+ tx tw (- TAB-PAD) (- (/ CLOSE-W 2))))
        (define cy (/ TAB-H 2))
        (send dc set-pen (make-pen #:color (T 'text2) #:width 1.2))
        (send dc draw-line (- cx 3.5) (- cy 3.5) (+ cx 3.5) (+ cy 3.5))
        (send dc draw-line (+ cx 3.5) (- cy 3.5) (- cx 3.5) (+ cy 3.5)))
      (when sel?
        (fill-rrect dc (+ tx TAB-PAD) (- TAB-H 3) (- tw (* 2 TAB-PAD) (if has-close? (+ CLOSE-W 4) 0)) 3 1.5
                    (T (if en 'accent 'accent-dis))))
      (when (and sel? (has-keyboard-focus?))
        (focus-ring dc (+ tx 2) 3 (- tw 4) (- TAB-H 6) (M 'radius-item)))))

  (define/public (set-label i str)
    (when (< -1 i (length items))
      (set! items (append (take items i) (list (label->plain-label str)) (drop items (add1 i))))
      (send outer set-needs-display)))

  (define/public (callbacks-enabled?) callbacks-ok?)

  (define/public (set-selection i)
    (set! selection i)
    (send outer set-needs-display))
  (define/public (get-selection) selection)

  (public [append* append])
  (define (append* lbl)
    (set! items (append items (list (label->plain-label lbl))))
    (when (= selection -1) (set! selection 0))
    (send outer set-needs-display))

  (define/public (delete i)
    (when (< -1 i (length items))
      (set! items (remove-nth items i))
      (cond
        [(null? items) (set! selection -1)]
        [(> selection i) (set! selection (sub1 selection))]
        [(>= selection (length items)) (set! selection (sub1 (length items)))])
      (send outer set-needs-display)))

  (define/public (set choices)
    (set! items (map label->plain-label choices))
    (set! selection (if (null? items) -1 (max 0 (min selection (sub1 (length items))))))
    (send outer set-needs-display))

  (define callback void)
  (define/public (set-callback cb) (set! callback cb))
  (define/public (do-callback)
    (callback this (new control-event%
                        [event-type 'tab-panel]
                        [time-stamp (current-milliseconds)])))

  (define/override (enable-window on?)
    (super enable-window on?)
    (let ([on? (and on? (is-window-enabled?))])
      (block-mouse-events (not on?))
      (send outer set-needs-display)))

  (define/override (can-accept-focus?) #t)

  (define/public (number) (length items))
  (define/public (button-focus n)
    (if (= n -1)
        selection
        (select-tab n)))

  (define/private (select-tab i)
    (when (and (< -1 i (length items)) (not (= i selection)))
      (set-selection i)
      (queue-window-event this (lambda () (do-callback)))))

  (define/override (maybe-register-as-child parent on?)
    (register-as-child parent on?))

  (define/public (drag-enabled?) is-drag-enabled?)
  (define/public (check-reorder) (void))
  (define/public (on-choice-reorder new-positions)
    (void))
  (define/public (on-choice-close pos)
    (void))

  (define/private (tab-at m)
    (and (< (send m get-y) 0)   ; above the content view
         (for/first ([span (in-list (tab-spans))]
                     [i (in-naturals)]
                     #:when (<= (car span) (send m get-x) (+ (car span) (cadr span))))
           i)))
  (define/private (on-close-box? m i)
    (and has-close?
         (let ([span (list-ref (tab-spans) i)])
           (>= (send m get-x) (+ (car span) (cadr span) (- TAB-PAD) (- CLOSE-W))))))

  ;; mouse positions are relative to the content view (the client area)
  (define/override (handle-mouse m)
    (case (send m get-event-type)
      [(enter motion)
       (define i (tab-at m))
       (unless (eqv? i hot) (set! hot i) (send outer set-needs-display))]
      [(leave) (set! hot #f) (send outer set-needs-display)]
      [(left-down)
       (define i (tab-at m))
       (when i
         (if (on-close-box? m i)
             (queue-window-event this (lambda () (on-choice-close i)))
             (select-tab i)))]
      [else (void)]))

  (define/override (handle-key k)
    (case (send k get-key-code)
      [(left) (select-tab (sub1 selection)) #t]
      [(right) (select-tab (add1 selection)) #t]
      [else #f])))
