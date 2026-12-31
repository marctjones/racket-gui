#lang racket/base
(require racket/class
         racket/file
         framework
         rackunit)

;; Check that a class made from editor:autoload-mixin
;; gets the methods for a save when it is saved

(define called '())
(define (note! name . args) (set! called (append called (list (cons name args)))))

(define recording%
  (class (editor:autoload-mixin text:basic%)
    (define/augment (on-save-file path format) (note! 'on-save path format))
    (define/augment (after-save-file success?) (note! 'after-save success?))
    (define/augment (on-load-file path format) (note! 'on-load path format))
    (define/augment (after-load-file success?) (note! 'after-load success?))
    (super-new)))

(define file (make-temporary-file))
(define t (new recording%))
(send t insert "x")

(send t save-file file 'text)
(check-equal? called `((on-save ,file text) (after-save #t)))

(set! called '())
(send t load-file file 'text)
(check-equal? called `((on-load ,file text) (after-load #t)))

(delete-file file)
