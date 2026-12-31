#lang racket/base
(require ffi/unsafe
         racket/class
         racket/gui/base
         rackunit)

;; Check the position when the thumb of a scrollbar is released on Windows,
;; where the message has only 16 bits of it

(define send-message
  (and (eq? (system-type) 'windows)
       (get-ffi-obj "SendMessageW" (ffi-lib "user32")
                    (_fun #:abi 'stdcall _pointer _uint _intptr _intptr -> _intptr))))

(define WM_VSCROLL #x0115)
(define SB_THUMBPOSITION 4)

(when send-message
  (define positions '())
  (define f (new frame% [label "scroll"] [width 200] [height 200]))
  (define c (new (class canvas%
                   (super-new)
                   (define/override (on-scroll e)
                     (set! positions (cons (send e get-position) positions))))
                 [parent f] [style '(vscroll)]))
  (send c init-manual-scrollbars #f 100000 1 10 0 0)
  (send f show #t)
  (for ([pos '(100 32767 32768 40000 70000 100000)])
    (set! positions '())
    (send c set-scroll-pos 'vertical pos)
    ;; When nobody drags, the 32-bit position that the control
    ;; reports is the current one
    (send-message (send c get-client-handle) WM_VSCROLL
                  (bitwise-ior SB_THUMBPOSITION (arithmetic-shift (bitwise-and pos #xFFFF) 16))
                  0)
    (let loop () (when (yield) (loop)))
    (check-equal? positions (list pos))
    (check-equal? (send c get-scroll-pos 'vertical) pos))
  ;; A position from another program
  (set! positions '())
  (send-message (send c get-client-handle) WM_VSCROLL
                (bitwise-ior SB_THUMBPOSITION (arithmetic-shift 40001 16)) 0)
  (let loop () (when (yield) (loop)))
  (check-equal? positions '(40001))
  (send f show #f))
