#lang racket/base
(require racket/class
         racket/file
         framework
         rackunit)

;; Check removing a keybindings file, and
;; replacing the chained keymaps of a keymap

(define file (make-temporary-file "keys~a.rkt"))
(with-output-to-file file #:exists 'truncate
  (lambda ()
    (write `(module ,(let-values ([(base name dir?) (split-path file)])
                       (string->symbol (path->string (path-replace-extension name #""))))
              framework/keybinding-lang
              (keybinding "c:a" (lambda (ed evt) (send ed insert "XX")))))))

(define (count) (length (send (keymap:get-user) get-chained-keymaps)))
(define before (count))
(keymap:add-user-keybindings-file file)
(check-equal? (count) (+ before 1))
(keymap:remove-user-keybindings-file file)
(check-equal? (count) before)
(keymap:add-user-keybindings-file file)
(check-equal? (count) (+ before 1))
(keymap:remove-user-keybindings-file file)
(keymap:remove-user-keybindings-file file) ; no longer there
(check-equal? (count) before)
(delete-file file)

(define a (new keymap:aug-keymap%))
(define b (new keymap:aug-keymap%))
(define c (new keymap:aug-keymap%))
(keymap:set-chained-keymaps a (list b))
(check-equal? (send a get-chained-keymaps) (list b))
(keymap:set-chained-keymaps a (list c))
(check-equal? (send a get-chained-keymaps) (list c))
(keymap:set-chained-keymaps a '())
(check-equal? (send a get-chained-keymaps) '())
