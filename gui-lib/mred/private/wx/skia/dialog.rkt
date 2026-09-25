#lang racket/base
(require racket/class
         "../common/dialog.rkt"
         "frame.rkt")

(provide (protect-out dialog%))

(define dialog%
  (class (dialog-mixin frame%)
    (super-new [is-dialog? #t])))
