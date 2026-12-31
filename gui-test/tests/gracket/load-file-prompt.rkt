#lang racket/base
(require racket/class
         racket/file
         framework
         rackunit)

;; Check that load-file/gui-error asks for a file only once,
;; and loads the one that it gets

(define asked 0)
(define answer #f)
(define asking%
  (class text:basic%
    (define/override (get-file directory)
      (set! asked (add1 asked))
      answer)
    (super-new)))

(define file (make-temporary-file))
(display-to-file "content" file #:exists 'truncate)

(define (load . args)
  (define t (new asking%))
  (set! asked 0)
  (define result (send/apply t load-file/gui-error args))
  (list asked result (send t get-text)))

(check-equal? (load) '(1 #f ""))
(check-equal? (load "") '(1 #f ""))
(set! answer file)
(check-equal? (load) '(1 #t "content"))
(check-equal? (load "") '(1 #t "content"))
(check-equal? (load file) '(0 #t "content"))

;; An editor that has a file loads it again
(define t (new asking%))
(send t load-file file 'text)
(display-to-file "new content" file #:exists 'truncate)
(set! asked 0)
(check-true (send t load-file/gui-error))
(check-equal? asked 0)
(check-equal? (send t get-text) "new content")

(delete-file file)
