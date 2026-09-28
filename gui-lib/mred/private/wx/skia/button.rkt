#lang racket/base
(require racket/class
         "local.rkt"
         "item.rkt"
         "theme.rkt"
         "window.rkt"
         "a11y.rkt"
         "../common/event.rkt"
         "../../syntax.rkt")

(provide (protect-out button%
                      core-button%))

(define (MIN-BUTTON-WIDTH) (M 'button-min-width))
(define (H-PAD) (M 'button-pad-x))
(define (V-PAD) (M 'button-pad-y))

(defclass core-button% item%
  (init parent cb label x y w h style font
        [button-type #f])
  (init-field [event-type 'button])
  (inherit get-view get-wx-window is-enabled-to-root? get-control-font
           is-hover? is-pressed? set-pressed! redraw inside-control? show-focus?
           register-as-child)

  (define lbl label)
  (define init-font (or font control-font))
  (define default? #f)
  (define inside-now? #f)

  (define/private (preferred-size)
    (define-values (lw lh) (label-size lbl init-font))
    (if (string? lbl)
        (values (max (MIN-BUTTON-WIDTH) (+ lw (* 2 (H-PAD))))
                (max 24 (+ lh (* 2 (V-PAD)))))
        (values (+ lw 12) (+ lh 10))))

  (define-values (pw ph) (preferred-size))

  (super-new [parent parent]
             [view (make-item-view x y (max w pw) (max h ph))]
             [no-show? (memq 'deleted style)]
             [callback cb]
             [font font])

  (define default-button? (memq 'border style))
  (define/override (show-children)
    (when default-button?
      (send (get-wx-window) add-possible-default this)))
  (define/override (hide-children)
    (super hide-children)
    (when default-button?
      (send (get-wx-window) remove-possible-default this)))

  (define/override (enable-window on?)
    (super enable-window on?)
    (when default-button?
      (send (get-wx-window) queue-default-button-check)))

  (define/public (be-default)
    ;; called by frame, only when the button is shown
    (and (is-enabled-to-root?)
         (begin (set-border #t) #t)))

  (define/public (set-border on?)
    (unless (eq? default? (and on? #t))
      (set! default? (and on? #t))
      (redraw)))

  (define/override (maybe-register-as-child parent on?)
    (register-as-child parent on?))

  (define/override (get-a11y-node)
    (make-a11y-node #:role 'button #:view (get-view)
                    #:label (and (string? lbl) lbl)
                    #:state (append (if (is-enabled-to-root?) null '(disabled))
                                    (if (show-focus?) '(focused) null))
                    #:actions (if (is-enabled-to-root?)
                                  (list (cons 'press (lambda () (clicked))))
                                  null)))

  (define/override (set-label label)
    (set! lbl label)
    (redraw))
  (define/override (get-label) lbl)

  (define/override (draw-control dc w h)
    (define en (is-enabled-to-root?))
    (define down (and (is-pressed?) inside-now?))
    (define hov (is-hover?))
    (define accent? default?)
    (define fill
      (if accent?
          (T (cond [(not en) 'accent-dis] [down 'accent-press] [hov 'accent-hover] [else 'accent]))
          (T (cond [(not en) 'ctrl-dis] [down 'ctrl-press] [hov 'ctrl-hover] [else 'ctrl]))))
    ;; redesigned tier: a default (accent) button is pill-shaped (radius = half its height)
    (define r (if (and accent? (eq? (M 'button-shape) 'pill)) (/ h 2) (M 'radius-ctrl)))
    (define raised? (and en (not down)))
    (when (and accent? en)
      (draw-accent-glow dc 0 0 w h r))
    (cond
      [accent? (draw-ctrl-surface dc 0 0 w h r fill #f
                                  #:edge (and raised? (T 'accent-edge)) #:highlight? raised?)]
      [else (draw-ctrl-surface dc 0 0 w h r fill (T 'ctrl-border)
                               #:edge (and raised? (T 'ctrl-edge)) #:highlight? raised?)])
    (draw-label dc lbl 0 0 w h
                (T (cond [(not en) 'text-dis] [accent? 'on-accent] [else 'text]))
                (get-control-font))
    (when (show-focus?) (focus-ring-inside dc w h r)))

  (define/override (handle-mouse m)
    (super handle-mouse m)
    (case (send m get-event-type)
      [(left-down) (set! inside-now? #t) (set-pressed! #t)]
      [(motion) (when (is-pressed?)
                  (define in? (inside-control? m))
                  (unless (eq? in? inside-now?)
                    (set! inside-now? in?)
                    (redraw)))]
      [(left-up)
       (define was-pressed? (is-pressed?))
       (set-pressed! #f)
       (when (and was-pressed? (inside-control? m))
         (clicked))]
      [else (void)]))

  (define/public (clicked)
    (queue-window-event this
                        (lambda ()
                          (callback this (new control-event%
                                              [event-type event-type]
                                              [time-stamp (current-milliseconds)])))))

  (define callback cb))

(define button%
  (class core-button% (super-new)))
