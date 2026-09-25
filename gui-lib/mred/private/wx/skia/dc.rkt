#lang racket/base
;; The canvas dc: a backing-dc% (common/backing-dc.rkt) whose backing store is
;; an ordinary racket/draw bitmap at the window's backing scale. When the
;; backing store changes, the canvas marks its top-level surface dirty; the
;; surface composites the bitmap with the rest of the window.
(require racket/class
         "local.rkt"
         racket/draw
         (only-in racket/draw/private/record-dc set-recording-limit)
         "../common/backing-dc.rkt")

(provide (protect-out dc%))

(define dc%
  (class backing-dc%
    (init [(cnvs canvas)]
          transparent?)

    (define canvas cnvs)

    (inherit end-delay set-recording-limit)
    (super-new [transparent? transparent?])

    ;; Always keep a bitmap (no recording): the surface composites bitmaps.
    (set-recording-limit -1)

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
      (send canvas queue-backing-flush))

    (define/override (flush)
      (send canvas flush))

    (define/override (request-delay)
      (send canvas request-canvas-flush-delay))
    (define/override (cancel-delay req)
      (send canvas cancel-canvas-flush-delay req))))
