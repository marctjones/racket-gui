#lang racket/base
(require racket/class
         racket/gui/base
         rackunit)

;; Check that the X selection is the clipboard, except on X11

(check-equal? (eq? the-clipboard the-x-selection-clipboard)
              (not (eq? (system-type) 'unix)))
(unless (eq? (system-type) 'unix)
  (define c (new (class clipboard-client%
                   (super-new)
                   (inherit add-type)
                   (add-type "TEXT")
                   (define/override (get-data format) #"text"))))
  (send the-clipboard set-clipboard-client c 0)
  (check-true (send the-x-selection-clipboard same-clipboard-client? c)))
