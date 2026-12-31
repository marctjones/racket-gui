#lang racket/base
(require racket/class
         racket/file
         racket/gui/base
         framework
         rackunit)

;; Check that autosaving goes on when its table of contents is damaged
;; or can't be used

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

(define dir (make-temporary-file "autosave~a" 'directory))
(define toc (build-path dir "toc.rktd"))
(autosave:current-toc-path toc)

(define file (build-path dir "a.rkt"))
(for ([content (in-list '("" "((#f #\"/a" "17" "(1 2)" "(#\"a\" . #\"b\")" ")"))])
  (display-to-file content toc #:exists 'truncate)
  (define name (path-utils:generate-autosave-name file))
  (check-pred path? name content)
  ;; the file is repaired
  (check-equal? (file->value toc)
                (list (list (path->bytes file) (path->bytes name)))
                content))

;; A table that is fine is kept
(define name (path-utils:generate-autosave-name file))
(check-equal? (length (file->value toc)) 2)

;; The timer starts again after an error
(preferences:set 'framework:autosaving-on? #t)
(preferences:set 'framework:autosave-delay 1)
(define tries 0)
(define failing%
  (class (editor:backup-autosave-mixin text:basic%)
    (define/override (do-autosave)
      (set! tries (add1 tries))
      (error "autosave failed, on purpose"))
    (super-new)))
(define failing (new failing%)) ; registers itself
(let loop ([n 50])
  (unless (or (zero? n) (>= tries 2))
    (sleep/yield 0.1)
    (loop (sub1 n))))
(check >= tries 2)
(check-pred object? failing)

;; The timer goes on, so don't wait for it
(delete-directory/files dir)
(exit)
