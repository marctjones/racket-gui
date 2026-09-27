#lang racket/base
(require racket/class
         "local.rkt"
         "item.rkt"
         "theme.rkt"
         "../../syntax.rkt")

(provide (protect-out gauge%))

(defclass gauge% item%
  (init parent
        label
        rng
        x y w h
        style
        font)
  (inherit get-view redraw)

  (define vert? (and (memq 'vertical style) #t))
  (define range rng)
  (define value 0)

  (super-new [parent parent]
             [view (make-item-view x y (if vert? 12 100) (if vert? 100 12))]
             [callback void]
             [font font]
             [no-show? (memq 'deleted style)])

  (define/override (enable on?) (void))
  (define/override (is-window-enabled?) #t)
  (define/override (is-enabled-to-root?) #t)
  (define/override (can-accept-focus?) #f)

  (define/public (get-range) range)
  (define/public (set-range rng)
    (set! range rng)
    (set! value (min value rng))
    (redraw))
  (define/public (set-value v)
    (set! value (min v range))
    (redraw))
  (define/public (get-value) (min value range))

  (define/override (draw-control dc w h)
    (define f (if (zero? range) 0 (/ value range)))
    (cond
      [vert?
       (define bw (M 'gauge-height))
       (define x (/ (- w bw) 2))
       (fill-rrect dc x 0 bw h (/ bw 2) (T 'track))
       (when (positive? f)
         (fill-rrect dc x (* h (- 1 f)) bw (* h f) (/ bw 2) (T 'accent)))]
      [else
       (define bh (M 'gauge-height))
       (define y (/ (- h bh) 2))
       (fill-rrect dc 0 y w bh (/ bh 2) (T 'track))
       ;; the fill is never narrower than its height, so that it stays a pill
       (when (positive? f)
         (fill-rrect dc 0 y (max (min w bh) (* w f)) bh (/ bh 2) (T 'accent)))])))
