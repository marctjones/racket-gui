#lang racket/base
(require racket/class
         "local.rkt"
         "item.rkt"
         "theme.rkt"
         "window.rkt"
         "../common/event.rkt"
         "../../syntax.rkt")

(provide (protect-out check-box%))

(define BOX 18)
(define GAP 8)

(defclass check-box% item%
  (init parent cb label x y w h style font)
  (inherit get-view get-control-font is-enabled-to-root? is-hover? is-pressed?
           set-pressed! redraw inside-control? show-focus? register-as-child command)

  (define lbl label)
  (define init-font (or font control-font))
  (define value #f)

  (define-values (lw lh) (label-size lbl init-font))
  (define pw (+ BOX GAP lw 2))
  (define ph (max (+ BOX 4) (+ lh 4)))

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

  (define/override (draw-control dc w h)
    (define en (is-enabled-to-root?))
    (define by (/ (- h BOX) 2))
    (define down (and (is-pressed?) (is-hover?)))
    (cond
      [value
       (fill-rrect dc 1 by BOX BOX 4
                   (T (cond [(not en) 'accent-dis] [down 'accent-press] [(is-hover?) 'accent-hover] [else 'accent])))
       (draw-check-mark dc 1 by BOX (T 'on-accent))]
      [else
       (fill-rrect dc 1 by BOX BOX 4 (T (cond [(not en) 'ctrl-dis] [down 'ctrl-press] [(is-hover?) 'ctrl-hover] [else 'ctrl])))
       (stroke-rrect dc 1 by BOX BOX 4 (T (if en 'ctrl-border-strong 'text-dis)))])
    (draw-label dc lbl (+ BOX GAP 1) 0 (- w BOX GAP 1) h (T (if en 'text 'text-dis)) (get-control-font)
                #:align 'left)
    (when (show-focus?) (focus-ring dc 1 by BOX BOX 4)))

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
