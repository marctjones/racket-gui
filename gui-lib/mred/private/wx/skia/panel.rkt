#lang racket/base
(require racket/class
         "local.rkt"
         "view.rkt"
         "theme.rkt"
         "window.rkt"
         "../../syntax.rkt")

(provide (protect-out panel%
                      panel-mixin))

(define (panel-mixin %)
  (class %
    (inherit register-as-child on-new-child
             is-window-enabled?)

    (define lbl-pos 'horizontal)
    (define children null)

    (super-new)

    (define/public (get-label-position) lbl-pos)
    (define/public (set-label-position pos) (set! lbl-pos pos))

    (define/public (adopt-child p)
      ;; in atomic mode
      (send p set-parent this))

    (define/override (fix-dc)
      (super fix-dc)
      (for ([child (in-list children)])
        (send child fix-dc)))

    (define/override (hide-children)
      (super hide-children)
      (for ([child (in-list children)])
        (send child hide-children)))

    (define/override (show-children)
      (for ([child (in-list children)])
        (send child show-children)))

    (define/override (fixup-locations-children)
      (for ([child (in-list children)])
        (send child fixup-locations-children)))

    (define/override (paint-children)
      (for ([child (in-list children)])
        (send child paint-children)))

    (define/override (children-accept-drag on?)
      (for ([child (in-list children)])
        (send child child-accept-drag on?)))

    (define/override (enable-window on?)
      (super enable-window on?)
      (let ([on? (and on? (is-window-enabled?))])
        (for ([child (in-list children)])
          (send child enable-window on?))))

    (define/override (set-size x y w h)
      (super set-size x y w h)
      (fix-dc))

    (define/override (maybe-register-as-child parent on?)
      (register-as-child parent on?))

    (define/override (register-child child on?)
      (let ([now-on? (and (memq child children) #t)])
        (unless (eq? on? now-on?)
          (set! children
                (if on?
                    (cons child children)
                    (remq child children)))
          (on-new-child child on?))))

    (define/public (get-children) children)

    (define/override (show on?)
      (super show on?)
      (fix-dc))

    (define/override (refresh-all-children)
      (for ([child (in-list children)])
        (send child refresh)))

    (define/public (set-item-cursor x y) (void))))

(defclass panel% (panel-mixin window%)
  (init parent
        x y w h
        style
        label)

  (define has-border? (and (memq 'border style) #t))

  (define outer
    (new view% [x (or x 0)] [y (or y 0)] [w (max 1 w)] [h (max 1 h)]
         [draw-proc (and has-border?
                         (lambda (dc w h)
                           (stroke-rrect dc 0 0 w h 0 (T 'ctrl-border))))]))
  (define content
    (if has-border?
        (new view% [x 1] [y 1] [w (max 1 (- w 2))] [h (max 1 (- h 2))])
        outer))
  (when has-border?
    (send outer add-subview content))

  (super-new [parent parent]
             [view outer]
             [no-show? (memq 'deleted style)])

  (send content set-wx this)

  (define/override (get-content-view) content)

  (define/override (set-size x y w h)
    (super set-size x y w h)
    (when has-border?
      (send content set-frame 1 1 (max 1 (- w 2)) (max 1 (- h 2))))))
