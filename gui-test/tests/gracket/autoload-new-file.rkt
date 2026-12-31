#lang racket/base
(require racket/class
         racket/gui/base
         racket/file
         framework
         rackunit)

;; Check that an editor notices changes to a file
;; that was created by the editor's own first save

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))
(preferences:set 'framework:autoload #t)

(define dir (make-temporary-file "autoload~a" 'directory))
(define file (build-path dir "new.txt"))

(define (wait-for ok?)
  (for/or ([i 80])
    (or (ok?) (begin (sleep/yield 0.05) #f))))

(define f (new frame% [label "autoload"]))
(define t (new (editor:autoload-mixin text:basic%)))
(define c (new editor-canvas% [parent f] [editor t]))
(send t insert "from the editor")
(check-true (send t save-file file 'text))
(sleep/yield 0.3)

;; the time of the file has a resolution of one second
(sleep/yield 1.1)
(display-to-file "from outside" file #:exists 'truncate)
(check-true (wait-for (lambda () (equal? (send t get-text) "from outside"))))

;; and still after another save
(send t insert "again " 0)
(check-true (send t save-file))
(sleep/yield 1.1)
(display-to-file "outside, twice" file #:exists 'truncate)
(check-true (wait-for (lambda () (equal? (send t get-text) "outside, twice"))))

(delete-directory/files dir)
(exit)
