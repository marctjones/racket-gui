#lang racket/base
;; In-window overlays: popups float above a top-level window's views and take
;; all of its input while open (menus, choice lists, combo lists). Each popup
;; is a view added on top of the surface's root view and an input handler
;; pushed on the surface's popup stack (surface.rkt).
(require racket/class
         racket/draw
         "local.rkt"
         "view.rkt"
         "theme.rkt"
         "host.rkt"
         "anim.rkt")

(provide (protect-out popup%
                      list-popup%
                      show-list-popup
                      ITEM-H))

(define ITEM-H 28)
(define PAD 4)
;; room around a popup for its shadow (0 in the classic look)
(define (shadow-margin) (inexact->exact (round (M 'elev-menu))))

(define popup%
  (class object%
    (init-field surface)
    (field [view (new view% [draw-proc (lambda (dc w h) (paint dc w h))])])
    (super-new)
    (send view set-clips? #t)

    (define open? #f)
    (define/public (is-open?) open?)

    (define/public (open x y w h)
      ;; keep the popup inside the window
      (define root (get-field root surface))
      (define rw (send root get-width))
      (define rh (send root get-height))
      (define nx (max 0 (min x (- rw w))))
      (define ny (if (> (+ y h) rh)
                     (max 0 (- rh h))
                     y))
      (define sh (shadow-margin))
      (send view set-frame (- nx sh) (- ny sh) (+ (min w rw) (* 2 sh)) (+ (min h rh) (* 2 sh)))
      (send root add-subview view)
      (set! open? #t)
      (send surface push-popup this)
      ;; fade in (the popup takes the input at once)
      (cond
        [(animations-on?)
         (send view set-alpha 0.0)
         (animate! view MENU-IN-MS (lambda (t) (send view set-alpha t)))]
        [else (send view set-alpha 1.0)]))

    (define/public (close)
      (when open?
        (set! open? #f)
        (send surface pop-popup this)   ; the input goes back to the window now
        (cond
          [(animations-on?)
           ;; fade out, then leave the view tree (unless opened again meanwhile)
           (define a0 (send view get-alpha))
           (animate! view MENU-OUT-MS
                     (lambda (t) (send view set-alpha (* a0 (- 1.0 t))))
                     (lambda () (unless open? (send view remove-from-superview))))]
          [else (send view remove-from-superview)])
        (on-close)))

    (define/public (on-close) (void))

    ;; the popup's own rectangle is inset by the shadow margin in its view
    (define/public (inner-width) (- (send view get-width) (* 2 (shadow-margin))))
    (define/public (inner-height) (- (send view get-height) (* 2 (shadow-margin))))
    (define/public (inner-to-root)
      (send view to-root (shadow-margin) (shadow-margin)))

    (define/private (paint dc w h)
      (define sh (shadow-margin))
      (cond
        [(zero? sh) (draw dc w h)]
        [else
         (define iw (- w (* 2 sh)))
         (define ih (- h (* 2 sh)))
         (draw-shadow dc sh sh iw ih (M 'radius-menu) sh 1.0)
         (define old (send dc get-transformation))
         (send dc translate sh sh)
         (draw dc iw ih)
         (send dc set-transformation old)]))

    (define/public (draw dc w h)
      (define r (M 'radius-menu))
      (fill-rrect dc 0 0 w h r (T 'menu))
      (stroke-rrect dc 0 0 w h r (T 'menu-border)))

    ;; e is an hevent in root coordinates
    (define/public (handle-mouse e)
      (define-values (lx0 ly0) (send view from-root (hevent-x e) (hevent-y e)))
      (define lx (- lx0 (shadow-margin)))
      (define ly (- ly0 (shadow-margin)))
      (define inside? (and (<= 0 lx) (< lx (inner-width))
                           (<= 0 ly) (< ly (inner-height))))
      (if inside?
          (mouse-inside (hevent-kind e) lx ly e)
          (mouse-outside (hevent-kind e) e)))
    (define/public (mouse-inside kind x y e) (void))
    (define/public (mouse-outside kind e)
      (when (eq? kind 'mouse-down)
        (close)))
    ;; k is a key-event%
    (define/public (handle-key k)
      (when (eq? (send k get-key-code) 'escape)
        (close)))))

;; A vertical list of strings; `on-select` receives the index or #f.
(define list-popup%
  (class popup%
    (init-field items on-select [selected #f] [font control-font])
    (inherit-field view)
    (inherit close inner-height)
    (define hot (or selected 0))
    (define top 0)          ; first visible item
    (define chosen #f)
    (define armed? #f)      ; a release selects only after a press or a move inside
    (super-new)

    (define/private (visible-count)
      (max 1 (quotient (- (inner-height) (* 2 PAD)) ITEM-H)))

    (define/override (draw dc w h)
      (super draw dc w h)
      (for ([s (in-list items)]
            [i (in-naturals)]
            #:when (<= top i (+ top (visible-count) -1)))
        (define y (+ PAD (* (- i top) ITEM-H)))
        (when (= i hot)
          (fill-rrect dc 4 y (- w 8) ITEM-H (M 'radius-item) (T 'sub-hover)))
        (when (and selected (= i selected))
          (fill-rrect dc 4 (+ y 8) 3 (- ITEM-H 16) 1.5 (T 'accent)))
        (draw-text-in dc s 14 (+ y (/ (- ITEM-H (let-values ([(tw th td ta) (text-size s font)]) th)) 2))
                      (T 'text) font)))

    (define/private (index-at y)
      (define i (+ top (quotient (- y PAD) ITEM-H)))
      (and (<= 0 i (sub1 (length items))) (>= y PAD) i))

    (define/override (mouse-inside kind x y e)
      (case kind
        [(mouse-move mouse-down)
         (when (eq? kind 'mouse-down) (set! armed? #t))
         (define i (index-at y))
         (when (and i (not (= i hot)))
           (set! armed? #t)
           (set! hot i)
           (send view set-needs-display))]
        [(mouse-up)
         (define i (index-at y))
         (when (and i armed?) (choose i))]
        [(wheel)
         (scroll-by (if (positive? (hevent-dy e)) -1 1))]
        [else (void)]))

    (define/private (scroll-by d)
      (define n (length items))
      (set! top (max 0 (min (- n (visible-count)) (+ top d))))
      (send view set-needs-display))

    (define/private (choose i)
      (set! chosen i)
      (close))

    (define/override (on-close)
      (on-select chosen))

    (define/override (handle-key k)
      (define n (length items))
      (case (send k get-key-code)
        [(escape) (close)]
        [(up) (set! hot (max 0 (sub1 hot))) (ensure-visible)]
        [(down) (set! hot (min (sub1 n) (add1 hot))) (ensure-visible)]
        [(#\return #\space #\u3) (choose hot)]
        [else (void)]))

    (define/private (ensure-visible)
      (cond
        [(< hot top) (set! top hot)]
        [(>= hot (+ top (visible-count))) (set! top (add1 (- hot (visible-count))))])
      (send view set-needs-display))))

;; x, y: root coordinates of the popup's top-left; w: minimum width
(define (show-list-popup surface items x y w on-select
                         #:selected [selected #f]
                         #:font [font control-font])
  (define text-w (for/fold ([m 0]) ([s (in-list items)])
                   (define-values (tw th td ta) (text-size s font))
                   (max m tw)))
  (define pw (max w (+ text-w 40)))
  (define ph (+ (* 2 PAD) (* ITEM-H (length items))))
  (define p (new list-popup% [surface surface] [items items] [on-select on-select]
                 [selected selected] [font font]))
  (send p open x y pw ph)
  p)
