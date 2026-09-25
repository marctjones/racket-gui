#lang racket/base
;; Summarizes a PLT_SKIA_METRICS file (JSON lines written by
;; mred/private/wx/skia/metrics.rkt; fields in SKIA.md):
;;   racket metrics-report.rkt [--json] <file> ...
;; Prints input-to-present latency percentiles (all inputs and per kind),
;; frame-time percentiles, frames over the 8.3/16.7 ms budgets, hitches
;; (frames or input latencies over 50 and 100 ms), time to first frame and to
;; interactive, and peak resident memory. --json prints the same as one JSON object.
;;   racket metrics-report.rkt --compare <harness-results.jsonl>
;; prints the backends of a metrics-harness.rkt run side by side (medians over runs).
(require json racket/list racket/math racket/cmdline racket/string)

(provide summarize
         read-records
         compare
         print-comparison)

(define (percentile xs p)
  (cond
    [(null? xs) #f]
    [else
     (define v (list->vector (sort xs <)))
     (define n (vector-length v))
     (vector-ref v (min (sub1 n) (max 0 (exact-ceiling (- (* p n) 1)))))]))

(define (stats xs)
  (hasheq 'n (length xs)
          'p50 (percentile xs 0.50) 'p95 (percentile xs 0.95) 'p99 (percentile xs 0.99)
          'max (and (pair? xs) (apply max xs))
          'mean (and (pair? xs) (/ (apply + xs) (length xs)))))

(define (read-records file)
  (call-with-input-file file
    (lambda (in)
      (for/list ([l (in-lines in)]
                 #:when (regexp-match? #rx"^[{]" l))
        (string->jsexpr l)))))

(define (summarize records)
  (define (of ev) (filter (lambda (r) (equal? (hash-ref r 'ev #f) ev)) records))
  (define inputs (of "input"))
  (define shown (filter (lambda (r) (real? (hash-ref r 'latency_ms #f))) inputs))
  (define lat (map (lambda (r) (hash-ref r 'latency_ms)) shown))
  (define kinds (remove-duplicates (map (lambda (r) (hash-ref r 'kind)) shown)))
  (define frames (of "frame"))
  (define ft (map (lambda (r) (hash-ref r 'frame_ms)) frames))
  (define rt (map (lambda (r) (hash-ref r 'render_ms)) frames))
  (define pt (filter real? (map (lambda (r) (hash-ref r 'present_ms #f)) frames)))
  (define gaps (filter real? (map (lambda (r) (hash-ref r 'since_prev_ms #f)) frames)))
  (define mem (of "mem"))
  (define (peak key) (let ([v (filter real? (map (lambda (r) (hash-ref r key #f)) mem))])
                       (and (pair? v) (apply max v))))
  (define (first-t ev key)
    (define r (let ([l (of ev)]) (and (pair? l) (car l))))
    (and r (hash-ref r key #f)))
  (hasheq
   'inputs (length inputs)
   'inputs_without_frame (- (length inputs) (length shown))
   'latency_ms (stats lat)
   'latency_by_kind (for/hasheq ([k kinds])
                      (values (string->symbol k)
                              (stats (for/list ([r shown] #:when (equal? (hash-ref r 'kind) k))
                                       (hash-ref r 'latency_ms)))))
   'latency_over_50 (count (lambda (x) (> x 50)) lat)
   'latency_over_100 (count (lambda (x) (> x 100)) lat)
   'frames (length frames)
   'frame_ms (stats ft)
   'render_ms (stats rt)
   'present_ms (stats pt)
   ;; process CPU time (all threads) from the first to the last memory record, per frame
   'cpu_ms_per_frame (let ([cpu (filter real? (map (lambda (r) (hash-ref r 'cpu_ms #f)) mem))])
                       (and (>= (length cpu) 2) (pair? frames)
                            (/ (- (last cpu) (first cpu)) (exact->inexact (length frames)))))
   'frame_interval_ms (stats gaps)
   'frames_over_8_3 (count (lambda (x) (> x 8.3)) ft)
   'frames_over_16_7 (count (lambda (x) (> x 16.7)) ft)
   'hitches_over_50 (count (lambda (x) (> x 50)) ft)
   'hitches_over_100 (count (lambda (x) (> x 100)) ft)
   'first_frame_ms (first-t "first-frame" 't)
   'first_frame_since_process_start_ms (first-t "first-frame" 'since_process_start_ms)
   'interactive_ms (first-t "interactive" 't)
   'interactive_since_process_start_ms (first-t "interactive" 'since_process_start_ms)
   'peak_rss_kb (peak 'rss_kb)
   'peak_footprint_kb (peak 'footprint_kb)
   'peak_racket_kb (peak 'racket_kb)
   'gc_ms (peak 'gc_ms)))

(define (fmt v) (cond [(not v) "-"] [(integer? v) (number->string v)]
                      [(real? v) (real->decimal-string v 1)] [else (format "~a" v)]))
(define (print-stats label s)
  (printf "  ~a: n=~a p50=~a p95=~a p99=~a max=~a\n" label (hash-ref s 'n)
          (fmt (hash-ref s 'p50)) (fmt (hash-ref s 'p95)) (fmt (hash-ref s 'p99)) (fmt (hash-ref s 'max))))

(define (print-summary file h)
  (printf "~a\n" file)
  (printf " input -> present latency (ms), ~a inputs (~a led to no frame):\n"
          (hash-ref h 'inputs) (hash-ref h 'inputs_without_frame))
  (print-stats "all" (hash-ref h 'latency_ms))
  (for ([(k s) (in-hash (hash-ref h 'latency_by_kind))]) (print-stats k s))
  (printf "  over 50 ms: ~a, over 100 ms: ~a\n" (hash-ref h 'latency_over_50) (hash-ref h 'latency_over_100))
  (printf " frames: ~a\n" (hash-ref h 'frames))
  (print-stats "frame (render+present)" (hash-ref h 'frame_ms))
  (print-stats "render" (hash-ref h 'render_ms))
  (print-stats "present" (hash-ref h 'present_ms))
  (print-stats "interval" (hash-ref h 'frame_interval_ms))
  (printf "  over 8.3 ms: ~a, over 16.7 ms: ~a, hitches over 50 ms: ~a, over 100 ms: ~a\n"
          (hash-ref h 'frames_over_8_3) (hash-ref h 'frames_over_16_7)
          (hash-ref h 'hitches_over_50) (hash-ref h 'hitches_over_100))
  (printf " first frame: ~a ms (~a ms since process start); interactive: ~a ms (~a ms since process start)\n"
          (fmt (hash-ref h 'first_frame_ms)) (fmt (hash-ref h 'first_frame_since_process_start_ms))
          (fmt (hash-ref h 'interactive_ms)) (fmt (hash-ref h 'interactive_since_process_start_ms)))
  (printf " process CPU per frame: ~a ms\n" (fmt (hash-ref h 'cpu_ms_per_frame)))
  (printf " peak RSS: ~a KB, peak footprint: ~a KB, peak Racket memory: ~a KB, GC: ~a ms\n"
          (fmt (hash-ref h 'peak_rss_kb)) (fmt (hash-ref h 'peak_footprint_kb))
          (fmt (hash-ref h 'peak_racket_kb)) (fmt (hash-ref h 'gc_ms))))

;; ------------------------------------------------------------ harness results, side by side
;; records: {"backend","run","scenario","metric","value"}. For a metric with several samples
;; per run: p50/p95/p99/max and counts over 50 and 100 ms, each the median over the runs;
;; for a single value per run: the median over the runs.
(define (median xs) (and (pair? xs) (let ([v (sort xs <)] [n (length xs)])
                                       (if (odd? n) (list-ref v (quotient n 2))
                                           (/ (+ (list-ref v (sub1 (quotient n 2))) (list-ref v (quotient n 2))) 2)))))
(define (compare records)
  (define rs (filter (lambda (r) (hash-has-key? r 'backend)) records))
  (define keys (remove-duplicates (map (lambda (r) (cons (hash-ref r 'scenario) (hash-ref r 'metric))) rs)))
  (define backends (remove-duplicates (map (lambda (r) (hash-ref r 'backend)) rs)))
  (for/list ([k keys])
    (cons k
          (for/list ([b backends])
            (define mine (filter (lambda (r) (and (equal? (hash-ref r 'backend) b)
                                                  (equal? (cons (hash-ref r 'scenario) (hash-ref r 'metric)) k)))
                                 rs))
            (define by-run (group-by (lambda (r) (hash-ref r 'run)) mine))
            (define runs (for/list ([g by-run]) (filter real? (map (lambda (r) (hash-ref r 'value)) g))))
            (define multi? (ormap (lambda (xs) (> (length xs) 1)) runs))
            (define (med f) (median (filter real? (map f (filter pair? runs)))))
            (list b (length by-run)
                  (if multi?
                      (hasheq 'n (med length) 'p50 (med (lambda (xs) (percentile xs 0.5)))
                              'p95 (med (lambda (xs) (percentile xs 0.95))) 'p99 (med (lambda (xs) (percentile xs 0.99)))
                              'max (med (lambda (xs) (apply max xs)))
                              'over50 (med (lambda (xs) (count (lambda (x) (> x 50)) xs)))
                              'over100 (med (lambda (xs) (count (lambda (x) (> x 100)) xs))))
                      (hasheq 'value (med car))))))))

(define (print-comparison records)
  (define rows (compare records))
  (define backends (if (pair? rows) (map car (cdar rows)) null))
  (printf "~a\n" (string-join (cons "scenario/metric" (for/list ([b backends]) (format "~a: p50 / p95 / p99 / max  [>50ms >100ms] (runs)" b))) " | "))
  (for ([row rows])
    (printf "~a/~a" (caar row) (cdar row))
    (for ([cell (cdr row)])
      (define h (caddr cell))
      (if (hash-has-key? h 'value)
          (printf " | ~a: ~a (~a)" (car cell) (fmt (hash-ref h 'value)) (cadr cell))
          (printf " | ~a: ~a / ~a / ~a / ~a  [~a ~a] (~a)" (car cell)
                  (fmt (hash-ref h 'p50)) (fmt (hash-ref h 'p95)) (fmt (hash-ref h 'p99)) (fmt (hash-ref h 'max))
                  (fmt (hash-ref h 'over50)) (fmt (hash-ref h 'over100)) (cadr cell))))
    (newline)))

(module+ main
  (define json? #f)
  (define compare? #f)
  (define files
    (command-line
     #:once-each [("--json") "print JSON" (set! json? #t)]
     [("--compare") "the files are metrics-harness.rkt results: print backends side by side" (set! compare? #t)]
     #:args files files))
  (for ([f files])
    (cond
      [compare? (print-comparison (read-records f))]
      [else
       (define h (summarize (read-records f)))
       (if json?
           (begin (write-json (hash-set h 'file f)) (newline))
           (print-summary f h))])))
