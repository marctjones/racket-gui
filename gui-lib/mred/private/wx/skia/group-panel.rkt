#lang racket/base
(require racket/class
         "local.rkt"
         "view.rkt"
         "theme.rkt"
         "window.rkt"
         "panel.rkt"
         "../../syntax.rkt")

(provide (protect-out group-panel%))

(define PAD 8)

(defclass group-panel% (panel-mixin window%)
  (init parent
        x y w h
        style
        label)

  (define lbl (and label (strip-mnemonic label)))
  (define-values (lw lh ld la) (text-size (or lbl "Xy") control-font-bold))
  (define top (+ lh 6))

  (define outer
    ;; at least as large as the insets, so that mred measures them right
    (new view% [x (max 0 (or x 0))] [y (max 0 (or y 0))]
         [w (max (+ 1 (* 2 PAD)) w)] [h (max (+ 1 top (* 2 PAD)) h)]
         [draw-proc (lambda (dc w h)
                      (fill-rrect dc 0 top w (- h top) (M 'radius-card) (T 'card))
                      (stroke-rrect dc 0 top w (- h top) (M 'radius-card) (T 'card-border))
                      (when lbl
                        (draw-text-in dc lbl 2 0 (T 'text) control-font-bold)))]))
  (define content (new view%))
  (send outer add-subview content)

  (super-new [parent parent]
             [view outer]
             [no-show? (memq 'deleted style)])

  (send content set-wx this)

  (define/private (layout)
    (send content set-frame PAD (+ top PAD)
          (max 0 (- (send outer get-width) (* 2 PAD)))
          (max 0 (- (send outer get-height) top (* 2 PAD)))))
  (layout)

  (define/override (get-content-view) content)

  (define/override (set-size x y w h)
    (super set-size x y w h)
    (layout))

  (define/override (is-group?) #t)

  (define/public (set-label l)
    (set! lbl (and l (strip-mnemonic l)))
    (send outer set-needs-display)))
