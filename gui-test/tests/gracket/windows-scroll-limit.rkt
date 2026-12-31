#lang racket/base
(require ffi/unsafe
         racket/class
         racket/gui/base
         rackunit)

;; Check that scroll events on Windows stay inside the range

(define send-message
  (and (eq? (system-type) 'windows)
       (get-ffi-obj "SendMessageW" (ffi-lib "user32")
                    (_fun #:abi 'stdcall _pointer _uint _intptr _intptr -> _intptr))))

(define WM_VSCROLL #x0115)
(define SB_LINEDOWN 1)
(define SB_PAGEDOWN 3)
(define SB_BOTTOM 7)

(when send-message
  (define positions '())
  (define f (new frame% [label "scroll"] [width 200] [height 200]))
  (define c (new (class canvas%
                   (super-new)
                   (define/override (on-scroll e)
                     (set! positions (cons (send e get-position) positions))))
                 [parent f] [style '(vscroll)]))
  (send c init-manual-scrollbars #f 10 1 5 0 0)
  (send f show #t)
  (define (scroll-from pos part)
    (send c set-scroll-pos 'vertical pos)
    (set! positions '())
    (send-message (send c get-client-handle) WM_VSCROLL part 0)
    (let loop () (when (yield) (loop)))
    positions)
  (check-equal? (scroll-from 2 SB_PAGEDOWN) '(7))
  (check-equal? (scroll-from 8 SB_PAGEDOWN) '(10))
  (check-equal? (scroll-from 9 SB_LINEDOWN) '(10))
  (check-equal? (scroll-from 10 SB_LINEDOWN) '() "nothing moves at the end")
  (check-equal? (scroll-from 0 SB_BOTTOM) '(10))
  (send f show #f))
