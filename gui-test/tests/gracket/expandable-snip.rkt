#lang racket/base
(require racket/class
         racket/gui/base
         mrlib/expandable-snip
         mrlib/arrow-toggle-snip
         rackunit)

;; Check that an expandable snip and its arrow agree,
;; and copying and drawing the arrow

(define calls '())
(define s (new expandable-snip% [callback (lambda (open?) (set! calls (cons open? calls)))]))
(define arrow (send (send s get-editor) find-first-snip))
(define (states) (list (send s get-open-state) (send arrow get-toggle-state)))

(check-equal? (states) '(#f #f))
(send s set-open-state #t)
(check-equal? (states) '(#t #t))
(send s set-open-state #f)
(check-equal? (states) '(#f #f))
(send s set-open-state 'yes)
(check-equal? (states) '(#t #t))
;; only the user's clicks call the callback
(check-equal? calls '())

(define dc (new bitmap-dc% [bitmap (make-bitmap 40 40)]))
(define (click)
  (for ([type (in-list '(left-down left-up))])
    (send arrow on-event dc 0 0 0 0
          (new mouse-event% [event-type type] [x 5] [y 8] [left-down (eq? type 'left-down)]))))
(click)
(check-equal? (states) '(#f #f))
(check-equal? calls '(#f))
(click)
(check-equal? (states) '(#t #t))
(check-equal? calls '(#t #f))

(for ([open? (in-list '(#t #f))])
  (define a (new arrow-toggle-snip% [open? open?]))
  (check-equal? (send (send a copy) get-toggle-state) open?)
  (for ([smoothing (in-list '(unsmoothed smoothed aligned))])
    (send dc set-smoothing smoothing)
    (send a draw dc 0 0 0 0 40 40 0 0 'no-caret)
    (check-equal? (send dc get-smoothing) smoothing)))
