#lang racket/base
(require racket/class
         racket/gui/base
         framework/test
         rackunit)

;; Check parts of framework/test: shift with capital letters, windows with
;; bitmap buttons, and selecting items by number and by regexp

(define f (new frame% [label "test"]))
(define keys '())
(define canvas
  (new (class canvas%
         (define/override (on-char e)
           (unless (eq? (send e get-key-code) 'release)
             (set! keys (cons (cons (send e get-key-code) (send e get-shift-down)) keys))))
         (super-new))
       [parent f]))
(define pushed 0)
(void (new button% [parent f] [label (make-object bitmap% 10 10)] [callback void]))
(define ok (new button% [parent f] [label "OK"]
                [callback (lambda (b e) (set! pushed (add1 pushed)))]))
(define choice (new choice% [parent f] [label "choice"] [choices '("a" "b" "ab")]))
(define list-box (new list-box% [parent f] [label "list"] [choices '("a" "b" "ab")]))
(send f show #t)
(test:use-focus-table #t)
(define focus-table (dynamic-require 'framework/private/focus-table 'frame:set-focus-table))
(focus-table (current-eventspace) (list f))
(sleep/yield 0.3)

;; runs `thunk` in another thread, as the functions of framework/test expect;
;; returns 'done or the message of the exception
(define (run thunk)
  (define result 'timeout)
  (define t (thread (lambda ()
                      (set! result (with-handlers ([exn:fail? exn-message])
                                     (thunk)
                                     'done)))))
  (for ([i 300] #:when (thread-running? t)) (sleep/yield 0.01))
  (kill-thread t)
  result)

(send canvas focus)
(sleep/yield 0.2)
(define (shift-for key . more)
  (set! keys '())
  (check-equal? (run (lambda () (apply test:keystroke key more))) 'done)
  (define found (assv key keys))
  (if found (cdr found) 'no-key))
(check-true (shift-for #\A))
(check-true (shift-for #\?))
(check-false (shift-for #\a))
(check-false (shift-for #\1))
(check-false (shift-for #\A '(noshift)))
(check-true (shift-for #\a '(shift)))

(check-equal? (run (lambda () (test:button-push "OK"))) 'done)
(check-equal? (run (lambda () (test:button-push #rx"^O"))) 'done)
(check-equal? (run (lambda () (test:button-push ok))) 'done)
(check-equal? pushed 3)
(check-not-equal? (run (lambda () (test:button-push "Not there"))) 'done)

(define (selected-after set control item)
  (check-equal? (run (lambda () (set control item))) 'done)
  (send control get-selection))
(for ([set (list test:set-choice! test:set-list-box!)]
      [control (list choice list-box)])
  (check-equal? (selected-after set control 1) 1)
  (check-equal? (selected-after set control 0) 0)
  (check-equal? (selected-after set control "ab") 2)
  (check-equal? (selected-after set control #rx"b") 1)
  (check-equal? (selected-after set control #rx"^ab$") 2)
  (check-not-equal? (run (lambda () (set control #rx"z"))) 'done)
  (check-not-equal? (run (lambda () (set control -1))) 'done))
(send f show #f)
(exit)
