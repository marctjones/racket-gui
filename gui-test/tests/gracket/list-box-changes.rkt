#lang racket/base
(require ffi/unsafe
         racket/class
         racket/gui/base
         rackunit)

;; Check changes of a list box that is hidden or has a selection

(define f (new frame% [label "lists"] [width 300] [height 300]))
(send f show #t)

(define window-visible?
  (and (eq? (system-type) 'windows)
       (get-ffi-obj "IsWindowVisible" (ffi-lib "user32")
                    (_fun #:abi 'stdcall _pointer -> _bool))))

(define (make style . columns)
  (new list-box% [parent f] [label #f] [choices '("a" "b" "c")] [style style]
       [columns (if (null? columns) '("Column") columns)]))

(for ([style '((single) (multiple) (extended) (single column-headers))])
  (define lb (make style))
  (send lb set-selection 1)
  (send lb set-string 1 "changed")
  (check-equal? (send lb get-selections) '(1) (format "~s" style))
  (send lb set-string 0 "other")
  (check-equal? (send lb get-selections) '(1) (format "~s" style))
  (send lb show #f)
  (send lb set '("x" "y"))
  (check-false (send lb is-shown?))
  (when window-visible?
    (check-false (window-visible? (send lb get-handle)) (format "~s" style)))
  (send lb show #t)
  (when window-visible?
    (check-true (window-visible? (send lb get-handle)) (format "~s" style))))

(when (eq? (system-type) 'windows)
  (define lb (make '(single column-headers variable-columns) "First" "A longer label"))
  (send lb append-column "A longer label")
  (define-values (w1 min1 max1) (send lb get-column-width 1))
  (define-values (w2 min2 max2) (send lb get-column-width 2))
  (check-equal? w2 w1 "the same label"))

(send f show #f)
