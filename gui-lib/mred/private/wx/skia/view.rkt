#lang racket/base
;; A retained tree of rectangles that plays the role NSView / GtkWidget play
;; for the native platforms: every wx window owns one or more views, a view
;; knows its frame relative to its superview, whether it is hidden, how to
;; draw itself through a dc<%>, and which wx object receives input that hits
;; it. Views never talk to the OS; the per-top-level `surface%` (surface.rkt)
;; renders a tree into one bitmap and hands that to the host.
(require racket/class)

(provide (protect-out view%
                      view-abs-origin
                      view-find-at
                      view-top))

(define view%
  (class object%
    (init-field [wxb #f]            ; weak box of the wx object that owns input, or #f
                [draw-proc #f]      ; (dc w h) -> void, in view coordinates
                [x 0] [y 0] [w 0] [h 0])
    (field [superview #f]
           [subviews null]          ; back-to-front
           [hidden? #f]
           [surface #f]             ; set only on a root view
           [clips? #t]
           [alpha 1.0]              ; opacity of this view and its subviews (animations)
           [hit? #t]                ; can be the target of pointer input
           [sx 0] [sy 0])           ; scroll offset of the subviews (canvas-panel%)
    (super-new)

    ;; geometry is kept in exact integers (points)
    (set! x (->pos x)) (set! y (->pos y)) (set! w (->size w)) (set! h (->size h))

    (define/public (get-wx) (and wxb (weak-box-value wxb)))
    (define/public (set-wx wx) (set! wxb (and wx (make-weak-box wx))))
    (define/public (set-draw-proc p) (set! draw-proc p))
    (define/public (set-hit? on?) (set! hit? on?))
    (define/public (get-hit?) hit?)
    (define/public (set-clips? on?) (set! clips? on?))

    (define/public (get-superview) superview)
    (define/public (set-superview! v) (set! superview v))
    (define/public (get-subviews) subviews)

    ;; adding or removing a subview repaints only the area it covers
    (define/public (add-subview v)
      (when (send v get-superview)
        (send v remove-from-superview))
      (set! subviews (append subviews (list v)))
      (send v set-superview! this)
      (send v set-needs-display))
    (define/public (add-subview-at-back v)
      (when (send v get-superview)
        (send v remove-from-superview))
      (set! subviews (cons v subviews))
      (send v set-superview! this)
      (send v set-needs-display))
    (define/public (remove-subview v)
      (send v set-needs-display)
      (set! subviews (remq v subviews))
      (send v set-superview! #f))
    (define/public (remove-from-superview)
      (when superview
        (send superview remove-subview this)))

    (define/public (get-x) x)
    (define/public (get-y) y)
    (define/public (get-width) w)
    (define/public (get-height) h)
    (define/public (set-frame nx0 ny0 nw0 nh0)
      (define nx (->pos nx0))
      (define ny (->pos ny0))
      (define nw (->size nw0))
      (define nh (->size nh0))
      (unless (and (= x nx) (= y ny) (= w nw) (= h nh))
        (set-needs-display)
        (set! x nx) (set! y ny) (set! w (max 0 nw)) (set! h (max 0 nh))
        (set-needs-display)))

    (define/public (set-alpha a)
      (unless (= a alpha)
        (set! alpha a)
        (invalidate-own-area)))
    (define/public (get-alpha) alpha)

    (define/public (set-hidden on?)
      (unless (eq? hidden? (and on? #t))
        (set! hidden? (and on? #t))
        (invalidate-own-area)))
    (define/public (is-hidden?) hidden?)
    ;; shown in a root that has a surface
    (define/public (is-visible?)
      (and (not hidden?)
           (if superview
               (send superview is-visible?)
               (and surface #t))))

    (define/public (get-surface)
      (if superview
          (send superview get-surface)
          surface))
    (define/public (set-surface! s) (set! surface s))

    ;; Marks this view's area (or the part x, y, w, h of it, in view coordinates) for
    ;; repainting; the surface repaints only invalidated areas (incremental redraw).
    (define/public (set-needs-display [rx 0] [ry 0] [rw w] [rh h])
      (unless hidden? (invalidate-own-area rx ry rw rh)))
    (define/private (invalidate-own-area [rx 0] [ry 0] [rw w] [rh h])
      (define s (get-surface))
      (when s
        (define-values (ax ay) (to-root 0 0))
        (define l (+ ax (max 0 rx)))
        (define t (+ ay (max 0 ry)))
        (define r (+ ax (min w (+ rx rw))))
        (define b (+ ay (min h (+ ry rh))))
        (when (and (< l r) (< t b))
          (send s invalidate-rect l t r b))))

    (define/public (set-scroll-offset nx ny)
      (unless (and (= nx sx) (= ny sy))
        (set! sx nx) (set! sy ny)
        (set-needs-display)))
    (define/public (get-scroll-x) sx)
    (define/public (get-scroll-y) sy)

    ;; point in this view's coordinates -> root coordinates
    (define/public (to-root px py)
      (if superview
          (send superview subview-to-root (+ px x) (+ py y))
          (values (+ px x) (+ py y))))
    ;; point in the (scrolled) coordinate space of this view's subviews
    (define/public (subview-to-root px py)
      (to-root (- px sx) (- py sy)))
    (define/public (from-root px py)
      (define-values (ax ay) (to-root 0 0))
      (values (- px ax) (- py ay)))

    (define/public (draw dc)
      (when draw-proc (draw-proc dc w h)))))

(define (->pos v) (if (exact-integer? v) v (inexact->exact (round v))))
(define (->size v) (max 0 (if (exact-integer? v) v (inexact->exact (ceiling v)))))

(define (view-abs-origin v)
  (send v to-root 0 0))

(define (view-top v)
  (let loop ([v v])
    (define s (send v get-superview))
    (if s (loop s) v)))

;; Find the front-most visible view that accepts hits at root point (px, py),
;; searching from `v` (whose origin is at root offset ox, oy).
(define (view-find-at v px py [ox 0] [oy 0] [pred (lambda (v) (send v get-hit?))])
  (let loop ([v v] [ox ox] [oy oy])
    (and (not (get-field hidden? v))
         (let* ([vx (+ ox (get-field x v))]
                [vy (+ oy (get-field y v))])
           (and (<= vx px) (< px (+ vx (get-field w v)))
                (<= vy py) (< py (+ vy (get-field h v)))
                (or (for/or ([c (in-list (reverse (get-field subviews v)))])
                      (loop c (- vx (get-field sx v)) (- vy (get-field sy v))))
                    (and (pred v) v)))))))
