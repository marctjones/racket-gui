#lang racket/base
(require racket/class
         racket/file
         racket/gui/base
         framework
         rackunit)

;; Check that the thread that watches open files survives a
;; file that cannot be watched; every load and save waits for it

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

(define text-with-autoload% (editor:autoload-mixin text:basic%))
(define dir (make-temporary-file "autoload~a" 'directory))

;; Whether `thunk` finishes, run in its own thread
(define (finishes? thunk)
  (and (sync/timeout 10 (thread thunk)) #t))

(define (save-new-file name)
  (define t (new text-with-autoload%))
  (send t insert name)
  (send t save-file (build-path dir name) 'text)
  ;; only a file that exists before it is saved is watched
  (send t save-file (build-path dir name) 'text)
  t)

(preferences:set 'framework:autoload #t)

;; The file is gone when the preference is turned on again
(define deleted (save-new-file "deleted"))
(delete-file (build-path dir "deleted"))
(check-true (finishes? (lambda () (preferences:set 'framework:autoload #f))))
(check-true (finishes? (lambda () (preferences:set 'framework:autoload #t))))
(check-true (finishes? (lambda () (save-new-file "other"))))

;; Files are still watched
(define watched (save-new-file "watched"))
(when (system-type 'fs-change)
  (when (vector-ref (system-type 'fs-change) 0)
    (sleep/yield 1.1)
    (display-to-file "changed outside" (build-path dir "watched") #:exists 'truncate)
    (let loop ([n 100])
      (unless (or (zero? n) (equal? (send watched get-text) "changed outside"))
        (sleep/yield 0.1)
        (loop (sub1 n))))
    (check-equal? (send watched get-text) "changed outside")))

(delete-directory/files dir)

