#lang racket/base
(require racket/class
         racket/file
         racket/gui/base
         rackunit)

;; Check smaller things on macOS: the clipboard's old owner, sounds that
;; don't exist, and shortcuts with Page Up and Page Down

(when (eq? (system-type) 'macosx)
  (define replaced '())
  (define (make name)
    (new (class clipboard-client%
           (super-new)
           (inherit add-type)
           (add-type "TEXT")
           (define/override (get-data format) (string->bytes/utf-8 name))
           (define/override (on-replaced) (set! replaced (cons name replaced))))))
  (define one (make "one"))
  (send the-clipboard set-clipboard-client one 0)
  (send the-clipboard set-clipboard-client one 0)
  (sleep/yield 0.1)
  (check-equal? replaced '() "by itself")
  (send the-clipboard set-clipboard-client (make "two") 0)
  (sleep/yield 0.1)
  (check-equal? replaced '("one"))
  (send the-clipboard set-clipboard-string "text" 0)
  (sleep/yield 0.1)
  (check-equal? replaced '("two" "one"))

  (define missing (build-path (find-system-path 'temp-dir) "no-such-sound.wav"))
  (check-false (play-sound missing #f))
  (check-false (play-sound missing #t))
  (define not-a-sound (make-temporary-file "~a.wav"))
  (check-false (play-sound not-a-sound #f))
  (delete-file not-a-sound))

(define key-symbol-to-menu-key
  (dynamic-require 'mred/private/wx/cocoa/keycode 'key-symbol-to-menu-key))
(check-equal? (key-symbol-to-menu-key 'prior) #xF72C "Page Up")
(check-equal? (key-symbol-to-menu-key 'next) #xF72D "Page Down")
