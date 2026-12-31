#lang racket/base
(require ffi/unsafe
         racket/class
         racket/gui/base
         rackunit)

;; Check the Alt and Caps Lock keys in mouse events on Windows

(define send-message
  (and (eq? (system-type) 'windows)
       (get-ffi-obj "SendMessageW" (ffi-lib "user32")
                    (_fun #:abi 'stdcall _pointer _uint _intptr _intptr -> _intptr))))

(define set-keyboard-state
  (and send-message
       (get-ffi-obj "SetKeyboardState" (ffi-lib "user32")
                    (_fun #:abi 'stdcall _bytes -> _bool))))
(define WM_MOUSEMOVE #x0200)
(define WM_KEYDOWN #x0100)
(define VK_MENU #x12)
(define VK_CAPITAL #x14)

(when send-message
  (define events '())
  (define (record e)
    (set! events (cons (list (send e get-meta-down) (send e get-alt-down) (send e get-caps-down))
                       events)))
  (define f (new frame% [label "modifiers"] [width 200] [height 200]))
  (define c (new (class canvas%
                   (super-new)
                   (define/override (on-event e)
                     (when (eq? (send e get-event-type) 'motion) (record e)))
                   (define/override (on-char e)
                     (record e)))
                 [parent f]))
  (send f show #t)
  (sleep/yield 0.3)
  (define (send-with keys msg wparam)
    (define state (make-bytes 256 0))
    (for ([k (in-list keys)])
      (bytes-set! state (car k) (cdr k)))
    (let loop () (when (yield) (loop)))
    (set! events '())
    ;; The state belongs to the thread, so nothing may run in between
    (set-keyboard-state state)
    (send-message (send c get-client-handle) msg wparam (bitwise-ior 20 (arithmetic-shift 20 16)))
    (set-keyboard-state (make-bytes 256 0))
    (let loop () (when (yield) (loop)))
    (and (pair? events) (car events)))
  (check-equal? (send-with '() WM_MOUSEMOVE 0) '(#f #f #f))
  (check-equal? (send-with `((,VK_MENU . 128)) WM_MOUSEMOVE 0) '(#t #f #f))
  ;; 1 is on, 128 is down
  (check-equal? (send-with `((,VK_CAPITAL . 1)) WM_MOUSEMOVE 0) '(#f #f #t))
  (check-equal? (send-with `((,VK_CAPITAL . 128)) WM_MOUSEMOVE 0) '(#f #f #f))
  (check-equal? (send-with `((,VK_CAPITAL . 1)) WM_KEYDOWN #x70) '(#f #f #t) "F1")
  (send f show #f))
