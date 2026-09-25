#lang racket/base
;; Cursors are named shapes or images; the host maps a name to an OS cursor
;; and makes one from an image (or ignores both, on touch hosts).
(require racket/class
         racket/draw
         "../../syntax.rkt")

(provide (protect-out cursor-driver%))

(define cursor-driver%
  (class object%
    (define standard 'arrow)
    (define image #f) ; (vector argb-bitmap hot-x hot-y) for an image cursor
    (define/public (set-standard sym) (set! standard sym) (set! image #f))
    ;; image: the cursor's pixels; mask: its black pixels are the ones drawn
    (define/public (set-image img mask hot-spot-x hot-spot-y)
      (define w (send img get-width))
      (define h (send img get-height))
      (define px (make-bytes (* 4 w h)))
      (send img get-argb-pixels 0 0 w h px)
      (when mask
        (define m (make-bytes (* 4 w h)))
        (send mask get-argb-pixels 0 0 w h m)
        (for ([i (in-range 0 (bytes-length px) 4)])
          (define dark? (< (+ (bytes-ref m (+ i 1)) (bytes-ref m (+ i 2)) (bytes-ref m (+ i 3))) 384))
          (unless dark?
            (for ([k 4]) (bytes-set! px (+ i k) 0)))))
      (define bm (make-bitmap w h #t))
      (send bm set-argb-pixels 0 0 w h px)
      (set! standard 'arrow)
      (set! image (vector bm hot-spot-x hot-spot-y)))
    (define/public (get-standard) standard)
    (define/public (get-image) image)
    (define/public (ok?) #t)
    (define/public (get-handle) standard)
    (super-new)))
