#lang racket/base
(require ffi/unsafe
         racket/class
         racket/gui/base
         rackunit)

;; Check the direction of small steps of the mouse wheel on Windows

(define send-message
  (and (eq? (system-type) 'windows)
       (get-ffi-obj "SendMessageW" (ffi-lib "user32")
                    (_fun #:abi 'stdcall _pointer _uint _intptr _intptr -> _intptr))))

(define WM_MOUSEWHEEL #x020A)
(define WM_MOUSEHWHEEL #x020E)

(when send-message
  (define events '())
  (define f (new frame% [label "wheel"] [width 200] [height 200]))
  (define c (new (class canvas%
                   (super-new)
                   (define/override (on-char e)
                     (set! events (cons (list (send e get-key-code) (send e get-wheel-steps))
                                        events))))
                 [parent f]))
  (send c wheel-event-mode 'fraction)
  (send f show #t)
  (define (turn msg amount)
    (set! events '())
    (with-handlers ([exn:fail? (lambda (x) (set! events (exn-message x)))])
      (send-message (send c get-client-handle) msg (arithmetic-shift amount 16) 0)
      (let loop () (when (yield) (loop))))
    events)
  (for ([msg (list WM_MOUSEWHEEL WM_MOUSEHWHEEL)]
        [down '(wheel-down wheel-left)]
        [up '(wheel-up wheel-right)])
    (check-equal? (turn msg 30) `((,up 0.25)))
    (check-equal? (turn msg -30) `((,down 0.25)))
    (check-equal? (turn msg 180) `((,up 1.5)))
    (check-equal? (turn msg -180) `((,down 1.5))))
  (send f show #f))
