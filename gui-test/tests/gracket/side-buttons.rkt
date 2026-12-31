#lang racket/gui
(require rackunit
         ffi/unsafe)

;; Check that the buttons at the side of a mouse aren't taken for the middle
;; button on Linux

(when (eq? (system-type) 'unix)
  (define (gtk name) (dynamic-require 'mred/private/wx/gtk/window name))
  (define (types name) (dynamic-require 'mred/private/wx/gtk/types name))
  (define f (new frame% [label "Mouse"] [width 200] [height 200]))
  (define events '())
  (define c (new (class canvas%
                   (super-new)
                   (define/override (on-event e)
                     (set! events (cons (send e get-event-type) events))))
                 [parent f]))
  (send f show #t)
  (sleep/yield 0.3)
  (define (press button)
    (set! events '())
    (for ([type '(4 7)]) ; press and release
      ((gtk 'do-button-event) (cast (send c get-client-handle) _pointer (types '_GtkWidget))
                              ((types 'make-GdkEventButton) type (cast #f _pointer _pointer) 0 0 10.0 10.0 #f 0 button #f 10.0 10.0)
                              #f #f))
    (sleep/yield 0.1)
    (filter (lambda (e) (not (memq e '(enter leave motion)))) (reverse events)))
  (check-equal? (press 1) '(left-down left-up))
  (check-equal? (press 2) '(middle-down middle-up))
  (check-equal? (press 3) '(right-down right-up))
  (check-equal? (press 8) '())
  (check-equal? (press 9) '())
  (send f show #f))
