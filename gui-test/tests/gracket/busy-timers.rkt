#lang racket/base
;; Timers that are always ready must not keep refresh and input events waiting. Uses the event queue
;; directly, so it needs no display.
(require mred/private/wx/common/queue
         rackunit)

(define (make-log) (define l '()) (case-lambda [() (reverse l)] [(v) (set! l (cons v l))]))

;; Runs `n` events in a new eventspace; `setup` gets a procedure that adds events, and a log
(define (run-events n setup)
  (define es (make-eventspace))
  (define log (make-log))
  (define finished (make-semaphore))
  (define left n)
  (define (event name [then void])
    (lambda ()
      (when (positive? left)
        (set! left (sub1 left))
        (log name)
        (then)
        (when (zero? left) (semaphore-post finished)))))
  (define (add-timer! name #:again? [again? #f])
    (define (add!) (parameterize ([current-eventspace es])
                     (add-timer-callback (make-timer-callback (current-inexact-milliseconds)
                                                              (event name (lambda () (when again? (add!)))))
                                         es)))
    (add!))
  ;; the first event adds the others, so that they are all there when it ends
  (queue-event es (lambda () (setup es event add-timer!)) 'hi)
  (check-not-false (sync/timeout 20 finished) "events are handled")
  (log))

(define (index-of l v) (let loop ([l l] [i 0]) (cond [(null? l) #f] [(equal? v (car l)) i] [else (loop (cdr l) (add1 i))])))

(test-case "two timers that are always ready"
  (define l (run-events 40 (lambda (es event add-timer!)
                             (add-timer! 'timer-a #:again? #t)
                             (add-timer! 'timer-b #:again? #t)
                             (for ([i 5]) (queue-event es (event (list 'input i)) 'med))
                             (queue-refresh-event es (event 'refresh)))))
  (for ([i 5]) (check-true (< (or (index-of l (list 'input i)) 1000) 20) (format "input ~a in ~s" i l)))
  (check-true (< (or (index-of l 'refresh) 1000) 5) (format "refresh in ~s" l)))

(test-case "a timer that asks for a refresh each time doesn't block input"
  (define l (run-events 40 (lambda (es event add-timer!)
                             (define (again)
                               (queue-refresh-event es (event 'refresh))
                               (add-timer-callback (make-timer-callback (current-inexact-milliseconds)
                                                                        (event 'timer again))
                                                   es))
                             (again)
                             (for ([i 3]) (queue-event es (event (list 'input i)) 'med)))))
  (for ([i 3]) (check-true (< (or (index-of l (list 'input i)) 1000) 20) (format "input ~a in ~s" i l))))

(test-case "slow input doesn't block timers"
  (define l (run-events 10 (lambda (es event add-timer!)
                             (define (busy)
                               (define end (+ 15 (current-inexact-milliseconds)))
                               (let loop () (when (< (current-inexact-milliseconds) end) (loop))))
                             (add-timer! 'timer #:again? #t)
                             (for ([i 8]) (queue-event es (event 'input busy) 'med)))))
  (check-equal? l '(timer input timer input timer input timer input timer input)))

(test-case "a timer still goes before waiting input"
  (check-equal? (run-events 3 (lambda (es event add-timer!)
                                (queue-event es (event 'input) 'med)
                                (queue-refresh-event es (event 'refresh))
                                (add-timer! 'timer)))
                '(timer refresh input)))
