#lang racket/base
(require racket/class
         racket/gui/base
         framework
         rackunit)

;; Check keyboard commands that called functions that don't exist

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

(define map-keymap (new keymap:aug-keymap%))
(keymap:setup-global map-keymap)
(define search-keymap (new keymap:aug-keymap%))
(keymap:setup-search search-keymap)

;; the key for making an ASCII art box higher
(define t (new text:keymap%))
(define f (new frame% [label "keys"]))
(define c (new editor-canvas% [parent f] [editor t]))
(send t insert "╔═╗\n║x║\n╚═╝\n")
(send t set-position 5)
(check-not-exn
 (lambda ()
   (for ([k (in-list '((#\x #t) (#\r #f) (#\v #f)))])
     (send map-keymap handle-key-event t
           (new key-event% [key-code (car k)] [control-down (cadr k)])))))
(check-equal? (send t get-text) "╔═╗\n║x║\n║ ║\n╚═╝\n")

;; replacing from the keyboard
(define called '())
(define sf
  (new (class frame:searchable%
         (define/override (search-replace) (set! called (cons 'replace called)))
         (super-new))
       [width 300] [height 300]))
(define st (send sf get-editor))
(define event (new key-event%))
(check-true (send search-keymap call-function "replace & search forward" st event #t))
(check-equal? called '(replace))

;; quitting from the keyboard
(define qf
  (new (class frame:text%
         (define/override (file-menu:quit-callback item evt) (set! called (cons 'quit called)))
         (super-new))))
(check-not-exn
 (lambda ()
   (check-true (send map-keymap call-function "exit" (send qf get-editor) event #t))))
(check-equal? called '(quit replace))
;; an editor that isn't in such a frame
(check-not-exn (lambda () (send map-keymap call-function "exit" t event #t)))
(check-not-exn (lambda () (send map-keymap call-function "exit" (new text%) event #t)))
(exit)
