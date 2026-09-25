#lang racket/base
;; Cursors are named shapes; the host maps a name to an OS cursor (or ignores
;; it, on touch hosts). Image cursors fall back to the arrow.
(require racket/class
         "../../syntax.rkt")

(provide (protect-out cursor-driver%))

(define cursor-driver%
  (class object%
    (define standard 'arrow)
    (define/public (set-standard sym) (set! standard sym))
    (define/public (set-image image mask hot-spot-x hot-spot-y)
      (set! standard 'arrow))
    (define/public (get-standard) standard)
    (define/public (ok?) #t)
    (define/public (get-handle) standard)
    (super-new)))
