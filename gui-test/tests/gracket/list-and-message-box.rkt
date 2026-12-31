#lang racket/gui
(require rackunit)

;; Check small faults in list-box%, choice%, radio-box% and message-box

(define f (new frame% [label "Controls"]))

(for ([l (list (new list-box% [label #f] [parent f] [choices '("one")])
               (new choice% [label #f] [parent f] [choices '("one")]))])
  (define str (string-copy "two"))
  (send l append str)
  (string-set! str 0 #\T)
  (check-equal? (send l get-string 1) "two")
  (check-equal? (send l find-string "two") 1))

(let ([r (new radio-box% [label #f] [parent f] [choices '("&one" "two")])])
  (check-equal? (send r get-item-plain-label 0) "one"))
(let ([r (new radio-box% [label #f] [parent f] [choices (list (make-bitmap 10 10))])])
  (check-exn #rx"get-item-plain-label.*not a string" (lambda () (send r get-item-plain-label 0))))

(for ([box (list (lambda (m) (message-box "Title" m))
                 (lambda (m) (message-box/custom "Title" m "OK" #f #f))
                 (lambda (m) (message+check-box "Title" m "Check")))])
  (check-exn #rx"message.*box.*expected: string[?]" (lambda () (box #f))))

;; An error while the dialog is made reaches a caller in another thread
(define (in-other-thread thunk)
  (define result 'none)
  (define t (thread (lambda () (set! result (with-handlers ([void values]) (thunk))))))
  (for ([i 100] #:unless (thread-dead? t))
    (sleep/yield 0.05))
  (check-true (thread-dead? t) "the caller is still waiting")
  (kill-thread t)
  result)
(define (show mixin)
  (message-box/custom "Title" "Message" "OK" #f #f #:dialog-mixin mixin))
(check-exn #rx"failed on purpose"
           (lambda ()
             (define r (in-other-thread (lambda () (show (lambda (%) (error "failed on purpose"))))))
             (when (exn? r) (raise r))))
;; and an answer still does
(check-equal? (in-other-thread
               (lambda ()
                 (show (lambda (%) (class % (super-new) (define/override (show on?) (void)))))))
              #f)
