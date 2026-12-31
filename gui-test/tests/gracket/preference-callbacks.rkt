#lang racket/base
(require framework/preferences
         rackunit)

;; Check callbacks that add and remove callbacks while they are called

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

(define called '())
(define (note! what) (set! called (cons what called)))
(define (calls-for p v)
  (set! called '())
  (preferences:set p v)
  (sort called symbol<?))

;; removes itself
(preferences:set-default 'test:removes 0 exact-integer?)
(define remove-once
  (preferences:add-callback 'test:removes
                            (lambda (p v) (note! 'once) (remove-once))))
(void (preferences:add-callback 'test:removes (lambda (p v) (note! 'always))))
(check-equal? (calls-for 'test:removes 1) '(always once))
(check-equal? (calls-for 'test:removes 2) '(always))

;; adds another one
(preferences:set-default 'test:adds 0 exact-integer?)
(define remove-adder
  (preferences:add-callback 'test:adds
                            (lambda (p v)
                              (note! 'adder)
                              (when (= v 1)
                                (preferences:add-callback 'test:adds
                                                          (lambda (p v) (note! 'new)))))))
(check-equal? (calls-for 'test:adds 1) '(adder))
(check-equal? (calls-for 'test:adds 2) '(adder new))
(remove-adder)
(check-equal? (calls-for 'test:adds 3) '(new))

;; weak callbacks are still dropped
(preferences:set-default 'test:weak 0 exact-integer?)
(define kept (lambda (p v) (note! 'kept)))
(void (preferences:add-callback 'test:weak kept #t)
      (preferences:add-callback 'test:weak (let ([x (random)]) (lambda (p v) (note! x) (note! 'lost))) #t))
(collect-garbage)
(check-equal? (calls-for 'test:weak 1) '(kept))
(check-equal? (calls-for 'test:weak 2) '(kept))
(void (kept #f #f))
