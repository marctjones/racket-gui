#lang racket/base
;; PLT_SKIA_METRICS: input-to-present latency, frames, memory, first frame and
;; interactive records, and the summarizer (metrics-report.rkt).
(require "metrics-env.rkt"
         "harness.rkt"
         racket/class
         racket/gui/base
         racket/runtime-path
         json
         rackunit
         "metrics-report.rkt"
         (only-in mred/private/wx/skia/metrics metrics-flush!))

(define-runtime-path hello "hello.rkt")
(define btn (dynamic-require hello 'btn))
(define msg (dynamic-require hello 'msg))
(define w (find-skia-window "Hello Skia"))
(define-values (bx by) (client->window btn (quotient (send btn get-width) 2)
                                       (quotient (send btn get-height) 2)))
(for ([i 5]) (skia-click w bx by))
(check-equal? (send msg get-label) "Clicked 5 times")
(skia-type w "abc")
(sleep 1.2) ; one periodic memory record
(pump-events)
(metrics-flush!)

(define records
  (call-with-input-file metrics-file
    (lambda (in) (for/list ([l (in-lines in)]) (string->jsexpr l)))))
(define (of ev) (filter (lambda (r) (equal? (hash-ref r 'ev) ev)) records))
(check-equal? (length (of "start")) 1)
(check-true (pair? (of "first-frame")) "first frame recorded")
(check-true (pair? (of "frame")) "frames recorded")
(check-true (for/and ([f (of "frame")]) (and (real? (hash-ref f 'render_ms)) (real? (hash-ref f 'frame_ms))))
            "frames have render and total times")
(define clicks (filter (lambda (r) (member (hash-ref r 'kind) '("mouse-down" "mouse-up"))) (of "input")))
(check-true (>= (length clicks) 10) (format "every click recorded (~a)" (length clicks)))
(check-true (for/or ([r clicks]) (real? (hash-ref r 'latency_ms #f))) "clicks that changed the window have a latency")
(check-true (for/and ([r (of "input")] #:when (real? (hash-ref r 'latency_ms #f)))
              (<= 0 (hash-ref r 'dispatch_ms) (hash-ref r 'latency_ms)))
            "dispatch happens before the frame that shows it")
(define mem (of "mem"))
(check-true (>= (length mem) 2) "periodic memory records")
(check-true (for/and ([m mem]) (> (hash-ref m 'racket_kb) 0)))
(when (eq? (system-type 'os) 'macosx)
  (check-true (for/and ([m mem]) (and (real? (hash-ref m 'rss_kb)) (> (hash-ref m 'rss_kb) 10000)))
              "resident size from task_info")
  (check-true (real? (hash-ref (car (of "first-frame")) 'since_process_start_ms)) "process start time"))
(define s (summarize records))
(check-true (real? (hash-ref (hash-ref s 'latency_ms) 'p50)))
(check-true (> (hash-ref s 'frames) 0))
(check-true (real? (hash-ref s 'peak_racket_kb)))
(send (dynamic-require hello (quote f)) show #f)
