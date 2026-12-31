#lang racket/base
(require racket/class
         racket/gui/base
         framework/splash
         rackunit)

;; Check that an exception in the splash screen's paint
;; procedure reaches the caller of start-splash

;; Returns the message of the exception, 'returned, or 'hangs
(define (try-splash paint)
  (define result #f)
  (define t
    (thread
     (lambda ()
       (set! result
             (with-handlers ([exn:fail? exn-message])
               (start-splash (vector paint 100 100) "title" 10)
               'returned)))))
  (if (sync/timeout 10 t) result 'hangs))

(check-equal? (try-splash (lambda (dc) (error "failed, on purpose")))
              "failed, on purpose")

;; It still works
(define painted? #f)
(check-equal? (try-splash (lambda (dc) (set! painted? #t))) 'returned)
(check-true painted?)
(check-equal? (get-splash-width) 100)
(close-splash)
(shutdown-splash)
