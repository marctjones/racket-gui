#lang racket/gui
(require rackunit
         ffi/unsafe)

;; Check that a click in a radio box on Linux causes one call of the callback

(define (gtk name type)
  (get-ffi-obj name (ffi-lib "libgtk-3" '("0")) type))

(when (eq? (system-type) 'unix)
  (define f (new frame% [label "Radio"]))
  (define calls '())
  (define rb (new radio-box% [parent f] [label #f] [choices '("a" "b" "c")]
                  [callback (lambda (r e) (set! calls (cons (send r get-selection) calls)))]))
  (send f show #t)
  (sleep/yield 0.2)
  (define buttons
    (let descend ([parent (send rb get-client-handle)])
      (define children
        (let loop ([l ((gtk "gtk_container_get_children" (_fun _pointer -> _pointer)) parent)])
          (if l
              (cons (ptr-ref l _pointer) (loop (ptr-ref l _pointer 1)))
              '())))
      (if (= 1 (length children)) (descend (car children)) children)))
  (check-equal? (length buttons) 3)
  (define (click i)
    (set! calls '())
    ;; what GTK does for a mouse click
    ((gtk "gtk_button_clicked" (_fun _pointer -> _void)) (list-ref buttons i))
    (sleep/yield 0.1)
    (reverse calls))
  (check-equal? (click 1) '(1))
  (check-equal? (click 2) '(2))
  (check-equal? (click 2) '(2) "already selected")
  (check-equal? (click 0) '(0))
  (set! calls '())
  (send rb set-selection 1)
  (sleep/yield 0.1)
  (check-equal? calls '())
  (send rb set-selection #f)
  (check-equal? (click 1) '(1))
  (send f show #f))
