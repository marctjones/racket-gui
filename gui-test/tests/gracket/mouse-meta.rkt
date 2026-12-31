#lang racket/base
(require ffi/unsafe
         racket/class
         racket/gui/base
         rackunit)

;; Check that Alt is Meta in mouse events, as in key events, with GTK

(when (eq? (system-type) 'unix)
  (define (gtk name) (dynamic-require 'mred/private/wx/gtk/window name))
  (define (types name) (dynamic-require 'mred/private/wx/gtk/types name))
  (define f (new frame% [label "Mouse"] [width 200] [height 200]))
  (define events '())
  (define c (new (class canvas%
                   (super-new)
                   (define/override (on-event e)
                     (when (eq? (send e get-event-type) 'left-down)
                       (set! events (list (send e get-meta-down) (send e get-alt-down))))))
                 [parent f]))
  (send f show #t)
  (sleep/yield 0.3)
  (define (press-with state)
    (set! events '())
    ((gtk 'do-button-event) (cast (send c get-client-handle) _pointer (types '_GtkWidget))
                            ((types 'make-GdkEventButton) 4 (cast #f _pointer _pointer) 0 0 10.0 10.0 #f state 1 #f 10.0 10.0)
                            #f #f)
    (sleep/yield 0.1)
    events)
  (check-equal? (press-with 0) '(#f #f))
  (check-equal? (press-with (arithmetic-shift 1 3)) '(#t #f) "GDK_MOD1_MASK, the Alt key")
  (check-equal? (press-with (arithmetic-shift 1 28)) '(#f #t) "GDK_META_MASK")
  (send f show #f))
