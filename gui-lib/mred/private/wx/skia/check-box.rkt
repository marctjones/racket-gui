#lang racket/base
(require racket/class
         "local.rkt"
         "item.rkt"
         "theme.rkt"
         "window.rkt"
         "a11y.rkt"
         "../common/event.rkt"
         "../../syntax.rkt")

(provide (protect-out check-box%))

(define (BOX) (M 'box-size))
(define (GAP) (M 'box-gap))
;; left margin of the box: room for the focus ring, which is drawn outside it
(define (X0) (if (classic-theme?) 1 (add1 (M 'focus-width))))

(defclass check-box% item%
  (init parent cb label x y w h style font)
  (inherit get-view get-control-font is-enabled-to-root? is-hover? is-pressed?
           set-pressed! redraw inside-control? show-focus? register-as-child command)

  (define lbl label)
  (define init-font (or font control-font))
  (define value #f)

  (define-values (lw lh) (label-size lbl init-font))
  (define pw (+ (X0) (BOX) (GAP) lw 1))
  (define ph (max (+ (BOX) 4) (+ lh 4)))

  (super-new [parent parent]
             [view (make-item-view x y (max w pw) (max h ph))]
             [no-show? (memq 'deleted style)]
             [callback cb]
             [font font])

  (define/public (set-value v)
    (unless (eq? value (and v #t))
      (set! value (and v #t))
      (redraw)))
  (define/public (get-value) value)

  (define/override (set-label l) (set! lbl l) (redraw))
  (define/override (get-label) lbl)

  (define/override (maybe-register-as-child parent on?)
    (register-as-child parent on?))

  (define/private (a11y-toggle)
    (set-value (not value))
    (queue-window-event this
                        (lambda ()
                          (command (new control-event%
                                        [event-type 'check-box]
                                        [time-stamp (current-milliseconds)])))))

  (define/override (get-a11y-node)
    (make-a11y-node #:role 'check-box #:view (get-view)
                    #:label (and (string? lbl) lbl)
                    #:value (and value #t)
                    #:state (append (if (is-enabled-to-root?) null '(disabled))
                                    (if (show-focus?) '(focused) null))
                    #:actions (if (is-enabled-to-root?)
                                  (list (cons 'press (lambda () (a11y-toggle))))
                                  null)))

  (define/override (draw-control dc w h)
    (define en (is-enabled-to-root?))
    (define BOX* (BOX))
    (define x0 (X0))
    (define r (M 'radius-box))
    (define by (/ (- h BOX*) 2))
    (define down (and (is-pressed?) (is-hover?)))
    (cond
      [value
       (define f (T (cond [(not en) 'accent-dis] [down 'accent-press] [(is-hover?) 'accent-hover] [else 'accent])))
       (when (and en (steampunk-theme?)) (draw-glow dc x0 by BOX* BOX* r (T 'accent)))
       (draw-ctrl-surface dc x0 by BOX* BOX* r f #f #:edge #f #:highlight? #f)
       (draw-check-mark dc x0 by BOX* (T (if en 'on-accent 'card)))]
      [else
       (draw-ctrl-surface dc x0 by BOX* BOX* r
                          (T (cond [(not en) 'ctrl-dis] [down 'ctrl-press] [(is-hover?) 'ctrl-hover] [else (if (classic-theme?) 'ctrl 'field)]))
                          (T (if en 'ctrl-border-strong 'text-dis))
                          #:edge #f #:highlight? #f)])
    (draw-label dc lbl (+ x0 BOX* (GAP)) 0 (- w x0 BOX* (GAP)) h (T (if en 'text 'text-dis)) (get-control-font)
                #:align 'left)
    (when (show-focus?) (focus-ring dc x0 by BOX* BOX* r)))

  (define/override (handle-mouse m)
    (super handle-mouse m)
    (case (send m get-event-type)
      [(left-down) (set-pressed! #t)]
      [(left-up)
       (define was? (is-pressed?))
       (set-pressed! #f)
       (when (and was? (inside-control? m))
         (set-value (not value))
         (queue-window-event this
                             (lambda ()
                               (command (new control-event%
                                             [event-type 'check-box]
                                             [time-stamp (current-milliseconds)])))))]
      [else (void)])))
