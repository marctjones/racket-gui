#lang racket/base
;; The canvas dc: a backing-dc% (common/backing-dc.rkt) whose backing store is
;; an ordinary racket/draw bitmap at the window's backing scale. When the
;; backing store changes, the canvas marks its top-level surface dirty; the
;; surface composites the bitmap with the rest of the window.
;;
;; Damage: the dc keeps the area of the backing store drawn since the canvas last
;; took it (`take-damage!`), so that a change repaints only that part of the window
;; (an editor refreshing one line or its caret, not the whole canvas). Every drawing
;; operation ends with `release-cr`, and nothing is drawn outside the clipping
;; region, so the damage is the union of the clipping regions' bounds at each
;; drawing operation, or everything when an operation had no clipping region or the
;; backing bitmap was replaced.
(require racket/class
         "local.rkt"
         racket/draw
         racket/draw/unsafe/cairo
         (only-in racket/draw/private/record-dc set-recording-limit)
         (only-in racket/draw/private/local get-cr release-cr)
         "../common/backing-dc.rkt")

(provide (protect-out dc%))

(define dc%
  (class backing-dc%
    (init [(cnvs canvas)]
          transparent?)

    (define canvas cnvs)
    (define gl 'none) ; 'none (not made yet), a gl-context<%>, or #f (not available)

    (inherit end-delay set-recording-limit get-clipping-region get-backing-scale)
    (super-new [transparent? transparent?])

    ;; Always keep a bitmap (no recording): the surface composites bitmaps.
    (set-recording-limit -1)

    ;; 'gl canvases: an offscreen GL context (see gl.rkt), made on first use
    (define/override (get-gl-context)
      (and (send canvas can-gl?)
           (begin
             (when (eq? gl 'none)
               (set! gl (send canvas make-gl-context)))
             gl)))

    (define/override (make-backing-bitmap w h)
      (make-bitmap w h #t #:backing-scale (send canvas get-canvas-backing-scale)))

    (define/override (get-backing-size xb yb)
      (send canvas get-backing-size xb yb))

    (define/override (get-size)
      (let ([xb (box 0)]
            [yb (box 0)])
        (send canvas get-virtual-size xb yb)
        (values (unbox xb) (unbox yb))))

    (define/override (queue-backing-flush)
      (end-delay)
      ;; something drew into a backing store made after the last one was thrown away (see
      ;; `reset-backing-retained`): most of it is blank, so ask for a full paint
      (when stale? (send canvas queue-paint))
      (send canvas queue-backing-flush))

    ;; The backing store is thrown away when a queued paint finds the canvas not shown
    ;; (e.g. a frame's `show` runs the queued paints just before the window is shown).
    ;; A refresh that then draws only part of the canvas (a pasteboard% moving a card)
    ;; would leave the rest of the new backing store blank, and nothing would paint the
    ;; whole canvas since a backing store exists. `stale?` stays set until a paint
    ;; starts from a clean slate.
    (define stale? #f)
    (define/override (reset-backing-retained [proc void])
      (set! stale? #t)
      (super reset-backing-retained proc))
    (define/override (clean-slate)
      (set! stale? #f)
      (super clean-slate))

    (define/override (flush)
      (send canvas flush))

    (define/override (request-delay)
      (send canvas begin-backing-draw))
    (define/override (cancel-delay req)
      (send canvas end-backing-draw req))

    ;; ------------------------------------------------------------
    ;; damage

    ;; #f (nothing drawn), 'all, or (vector l t r b) in points of the backing store
    (define damage #f)
    ;; the clipping bounds of the last drawing operation, valid for that cr, region and
    ;; generation of clipping changes
    (define clip-cr #f)
    (define clip-rgn #f)
    (define clip-gen -1)
    (define clip-bounds 'all)
    (define gen 0)
    (define last-cr #f)
    (define saved-m (make-cairo_matrix_t 1.0 0.0 0.0 1.0 0.0 0.0))

    (define/override (set-clipping-region r)
      (set! gen (add1 gen))
      (super set-clipping-region r))
    (define/override (set-clipping-rect x y w h)
      (set! gen (add1 gen))
      (super set-clipping-rect x y w h))

    (define/override (get-cr)
      (define cr (super get-cr))
      (unless (eq? cr last-cr)
        ;; a new backing bitmap (first use, resize, reset-backing-retained)
        (set! last-cr cr)
        (set! damage 'all))
      cr)

    ;; called after each drawing operation (in atomic mode)
    (define/override (release-cr cr)
      (unless (eq? damage 'all)
        (add-damage! (current-clip-bounds cr)))
      (super release-cr cr))

    (define/private (add-damage! b)
      (set! damage
            (cond
              [(eq? b 'all) 'all]
              [(not b) damage]
              [(not damage) b]
              ;; the common case, an editor drawing a line's pieces under one clip: nothing new
              [(or (eq? b damage)
                   (and (<= (vector-ref damage 0) (vector-ref b 0)) (<= (vector-ref damage 1) (vector-ref b 1))
                        (>= (vector-ref damage 2) (vector-ref b 2)) (>= (vector-ref damage 3) (vector-ref b 3))))
               damage]
              [else (vector (min (vector-ref damage 0) (vector-ref b 0))
                            (min (vector-ref damage 1) (vector-ref b 1))
                            (max (vector-ref damage 2) (vector-ref b 2))
                            (max (vector-ref damage 3) (vector-ref b 3)))])))

    ;; 'all, #f (empty clip), or #(l t r b) in points: the device bounds of the clip,
    ;; recomputed only when the clipping region changed
    (define/private (current-clip-bounds cr)
      (define rgn (get-clipping-region))
      (cond
        [(not rgn) 'all]
        [(and (eq? cr clip-cr) (eq? rgn clip-rgn) (= gen clip-gen)) clip-bounds]
        [else
         ;; the clip's extents in user space, mapped to device pixels by the current matrix
         ;; (read only: changing the context's matrix would drop state cached for it), then
         ;; to points of the backing store
         (define-values (ul ut ur ub) (cairo_clip_extents cr))
         (cairo_get_matrix cr saved-m)
         (define xx (cairo_matrix_t-xx saved-m)) (define yx (cairo_matrix_t-yx saved-m))
         (define xy (cairo_matrix_t-xy saved-m)) (define yy (cairo_matrix_t-yy saved-m))
         (define x0 (cairo_matrix_t-x0 saved-m)) (define y0 (cairo_matrix_t-y0 saved-m))
         (define (dx x y) (+ (* xx x) (* xy y) x0))
         (define (dy x y) (+ (* yx x) (* yy y) y0))
         (define sc (get-backing-scale))
         (define xs (list (dx ul ut) (dx ur ut) (dx ul ub) (dx ur ub)))
         (define ys (list (dy ul ut) (dy ur ut) (dy ul ub) (dy ur ub)))
         (define l (/ (apply min xs) sc)) (define r (/ (apply max xs) sc))
         (define t (/ (apply min ys) sc)) (define b (/ (apply max ys) sc))
         (set! clip-cr cr) (set! clip-rgn rgn) (set! clip-gen gen)
         (set! clip-bounds
               (and (< ul ur) (< ut ub)
                    ;; one point of slack for rounding at non-integer backing scales
                    (vector (sub1 (->int (floor l))) (sub1 (->int (floor t)))
                            (add1 (->int (ceiling r))) (add1 (->int (ceiling b))))))
         clip-bounds]))

    ;; the area drawn since the last call: #f, 'all or #(l t r b) in points
    (define/public (take-damage!)
      (begin0 damage (set! damage #f)))))

(define (->int v) (if (exact? v) v (inexact->exact v)))
