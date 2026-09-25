#lang racket/base
;; Base class for self-drawn controls: a single view whose drawing is the
;; control's `draw` method, hover/pressed bookkeeping, and the callback.
(require racket/class
         "local.rkt"
         "view.rkt"
         "theme.rkt"
         "window.rkt"
         "../common/event.rkt"
         "../../syntax.rkt")

(provide (protect-out item%
                      make-item-view))

(define (make-item-view x y w h)
  (new view% [x (max 0 (or x 0))] [y (max 0 (or y 0))] [w (max 0 w)] [h (max 0 h)]))

(defclass item% window%
  (inherit get-view
           is-window-enabled?
           is-enabled-to-root?
           has-keyboard-focus?)

  (init-field callback)
  (init [font #f])

  (define the-font (or font control-font))
  (define/public (get-control-font) the-font)
  (define/public (set-control-font f) (set! the-font (or f control-font)))

  (super-new)

  (send (get-view) set-draw-proc (lambda (dc w h) (draw-control dc w h)))

  ;; subclasses draw here, in view coordinates
  (define/public (draw-control dc w h) (void))

  (define hover? #f)
  (define pressed? #f)
  (define/public (is-hover?) hover?)
  (define/public (is-pressed?) pressed?)
  (define/public (set-hover! on?)
    (unless (eq? on? hover?) (set! hover? on?) (redraw)))
  (define/public (set-pressed! on?)
    (unless (eq? on? pressed?) (set! pressed? on?) (redraw)))

  (define/public (redraw) (send (get-view) set-needs-display))

  ;; tracks enter/leave for hover highlighting; subclasses extend
  (define/override (handle-mouse m)
    (case (send m get-event-type)
      [(enter) (set-hover! #t)]
      [(leave) (set-hover! #f)]
      [else (void)]))

  (define/public (inside-control? m)
    (define v (get-view))
    (and (<= 0 (send m get-x) (sub1 (send v get-width)))
         (<= 0 (send m get-y) (sub1 (send v get-height)))))

  (define/override (can-accept-focus?) #t)

  (define/public (show-focus?) (has-keyboard-focus?))

  (define/public (command e)
    (callback this e))

  (define/public (set-label l) (void))
  (define/public (get-label) #f)

  (define/public (init-font cocoa font) (void)))
