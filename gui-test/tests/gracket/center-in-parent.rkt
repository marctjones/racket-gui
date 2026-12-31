#lang racket/base
(require racket/class
         racket/gui/base
         rackunit)

;; Check that a dialog is centered over its parent, on each monitor; on X11,
;; the window manager decides

(unless (eq? (system-type) 'unix)
  (for ([monitor (get-display-count)])
    (define-values (left top) (get-display-left-top-inset #:monitor monitor))
    (define f (new frame% [label "parent"] [width 400] [height 300]))
    (send f show #t)
    (send f move (- 100 left) (- 100 top))
    (sleep/yield 0.3)
    (define d (new dialog% [label "dialog"] [parent f] [width 200] [height 100]))
    (send d center 'both)
    (sleep/yield 0.3)
    (define (x-middle w) (+ (send w get-x) (/ (send w get-width) 2)))
    (define (y-middle w) (+ (send w get-y) (/ (send w get-height) 2)))
    (check-= (x-middle d) (x-middle f) 2 (format "monitor ~a" monitor))
    (check-= (y-middle d) (y-middle f) 30 (format "monitor ~a" monitor))
    (send f show #f)))
