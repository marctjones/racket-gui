#lang racket/base
;; Responsiveness and memory instrumentation for the skia platform.
;;
;; Enabled with PLT_SKIA_METRICS=<file> (read once, when racket/gui loads); off
;; by default, when every entry point is a test of one boolean. Writes JSON
;; lines (one object per line) to <file>; the fields are documented in SKIA.md
;; and summarized by gui-test/tests/racket/gui/skia/metrics-report.rkt.
;;
;; What is measured, all in milliseconds on one monotonic clock (`t`, since
;; this module was instantiated; "start" gives the offset to process start
;; where the OS tells us):
;;  * every input event: when it reached the platform (the host handed it to a
;;    window) and when the first frame presented after its dispatch finished
;;    returned from the host's present (for iOS's GPU path: the drawable was
;;    presented; for macOS: the CGImage was set as layer contents);
;;  * every frame: render time, present time, time since the previous frame of
;;    that window, and whether it missed the 16.7 ms and 8.3 ms budgets;
;;  * every second: resident memory (task_info on macOS/iOS, /proc/self/statm
;;    on Linux), physical footprint (macOS/iOS), Racket's memory use and GC time;
;;  * first frame and the first idle moment after it ("interactive").
(require ffi/unsafe
         racket/list)

(provide metrics-on?
         metrics-now
         metrics-input!
         metrics-input-dispatched!
         metrics-frame!
         metrics-note!
         metrics-flush!
         ;; process helpers, also used by backend-independent harnesses
         process-rss-kb
         process-footprint-kb
         since-process-start)

(define metrics-file (let ([v (getenv "PLT_SKIA_METRICS")])
                       (and v (not (equal? v "")) v)))
(define metrics-on? (and metrics-file #t))

(define (now) (current-inexact-monotonic-milliseconds))
(define t0 (now))
(define (t) (- (now) t0))
;; the current time, or #f when metrics are off (safe in atomic mode)
(define (metrics-now) (and metrics-on? (now)))
(define (r3 x) (/ (round (* 1000.0 x)) 1000.0))

(define out
  (and metrics-on?
       (with-handlers ([exn:fail? (lambda (e)
                                    (log-error "PLT_SKIA_METRICS: cannot open ~a: ~a" metrics-file (exn-message e))
                                    #f)])
         (open-output-file metrics-file #:exists 'append))))
(define lock (make-semaphore 1))

;; a JSON object from an association list: keys are symbols, values numbers, strings, booleans or #f (null)
(define (emit! . kvs)
  (when out
    (define s
      (let ([o (open-output-string)])
        (write-string "{" o)
        (let loop ([kvs kvs] [first? #t])
          (unless (null? kvs)
            (unless first? (write-string "," o))
            (write-json-string (symbol->string (car kvs)) o)
            (write-string ":" o)
            (write-json-value (cadr kvs) o)
            (loop (cddr kvs) #f)))
        (write-string "}\n" o)
        (get-output-string o)))
    (call-with-semaphore lock (lambda () (write-string s out)))))

(define (write-json-value v o)
  (cond
    [(eq? v #t) (write-string "true" o)]
    [(not v) (write-string "null" o)]
    [(and (real? v) (exact? v)) (write-string (number->string v) o)]
    [(real? v) (if (or (nan? v) (infinite? v))
                   (write-string "null" o)
                   (write-string (number->string (r3 v)) o))]
    [(string? v) (write-json-string v o)]
    [(symbol? v) (write-json-string (symbol->string v) o)]
    [else (write-json-string (format "~a" v) o)]))
(define (nan? v) (and (flonum? v) (not (= v v))))
(define (infinite? v) (and (flonum? v) (or (= v +inf.0) (= v -inf.0))))
(define (write-json-string s o)
  (write-string "\"" o)
  (for ([c (in-string s)])
    (case c
      [(#\") (write-string "\\\"" o)]
      [(#\\) (write-string "\\\\" o)]
      [(#\newline) (write-string "\\n" o)]
      [(#\return) (write-string "\\r" o)]
      [(#\tab) (write-string "\\t" o)]
      [else (if (< (char->integer c) 32)
                (write-string (format "\\u~a" (pad4 (number->string (char->integer c) 16))) o)
                (write-char c o))]))
  (write-string "\"" o))
(define (pad4 s) (string-append (make-string (- 4 (string-length s)) #\0) s))

(define (metrics-flush!)
  (when out (call-with-semaphore lock (lambda () (flush-output out)))))

;; ------------------------------------------------------------ process memory and start time

(define (try-ffi name type)
  (with-handlers ([exn:fail? (lambda (e) #f)])
    (get-ffi-obj name #f type (lambda () #f))))

(define apple? (eq? (system-type 'os) 'macosx)) ; macOS and iOS
(define linux? (eq? (system-type 'os*) 'linux))

;; resident size (bytes) via task_info(mach_task_self(), MACH_TASK_BASIC_INFO)
(define task-info-rss
  (and apple?
       (let ([task-self (try-ffi "mach_task_self_" _uint32)]
             [task-info (try-ffi "task_info" (_fun _uint32 _int _pointer (_ptr io _uint32) -> _int))])
         (and task-self task-info
              (let ([buf (malloc 64 'raw)])
                (lambda ()
                  ;; struct mach_task_basic_info: virtual_size, resident_size, resident_size_max (uint64), ...
                  (and (zero? (task-info task-self 20 buf 12))
                       (ptr-ref buf _uint64 1))))))))

;; physical footprint and process start (mach absolute time) via proc_pid_rusage(RUSAGE_INFO_V0)
(define-values (rusage-footprint process-start-ms)
  (if apple?
      (let ([rusage (try-ffi "proc_pid_rusage" (_fun _int _int _pointer -> _int))]
            [abs-time (try-ffi "mach_absolute_time" (_fun -> _uint64))]
            [timebase (try-ffi "mach_timebase_info" (_fun _pointer -> _int))]
            [getpid (try-ffi "getpid" (_fun -> _int))])
        (if (and rusage abs-time timebase getpid)
            (let ([buf (malloc 256 'raw)]
                  [tb (malloc 8 'raw)])
              (timebase tb)
              (define numer (ptr-ref tb _uint32 0))
              (define denom (ptr-ref tb _uint32 1))
              (define (ok?) (zero? (rusage (getpid) 0 buf)))
              ;; rusage_info_v0: uuid[16], then uint64 user, system, pkg_idle_wkups, interrupt_wkups,
              ;; pageins, wired_size, resident_size, phys_footprint, proc_start_abstime, ...
              (values (lambda () (and (ok?) (ptr-ref (ptr-add buf 16) _uint64 7)))
                      (lambda ()
                        (and (ok?)
                             (let ([start (ptr-ref (ptr-add buf 16) _uint64 8)]
                                   [now (abs-time)])
                               (/ (* (- now start) numer) denom 1e6))))))
            (values #f #f)))
      (values #f #f)))

(define (linux-rss)
  (with-handlers ([exn:fail? (lambda (e) #f)])
    (define l (call-with-input-file "/proc/self/statm" read-line))
    (* 4096 (string->number (cadr (regexp-split #rx" " l))))))

(define (rss-bytes)
  (cond [task-info-rss (task-info-rss)]
        [linux? (linux-rss)]
        [else #f]))

;; ms since the process started, if known (iOS host: since main())
(define (since-process-start)
  (define app-elapsed (try-ffi "app_elapsed_ms" (_fun -> _double)))
  (cond [app-elapsed (app-elapsed)]
        [process-start-ms (process-start-ms)]
        [linux? (with-handlers ([exn:fail? (lambda (e) #f)])
                  ;; field 22 of /proc/self/stat: start time in clock ticks since boot
                  (define stat (call-with-input-file "/proc/self/stat" read-line))
                  (define fields (regexp-split #rx" " (cadr (regexp-match #rx"\\) (.*)$" stat))))
                  (define start-ticks (string->number (list-ref fields 19)))
                  (define uptime (string->number (car (regexp-split #rx" " (call-with-input-file "/proc/uptime" read-line)))))
                  (- (* 1000.0 uptime) (* 10.0 start-ticks)))]
        [else #f]))

(define (process-rss-kb) (let ([r (rss-bytes)]) (and r (quotient r 1024))))
(define (process-footprint-kb) (let ([f (and rusage-footprint (rusage-footprint))]) (and f (quotient f 1024))))

(define (emit-mem!)
  (emit! 'ev "mem" 't (t)
         'rss_kb (let ([r (rss-bytes)]) (and r (quotient r 1024)))
         'footprint_kb (let ([f (and rusage-footprint (rusage-footprint))]) (and f (quotient f 1024)))
         'racket_kb (quotient (current-memory-use) 1024)
         'gc_ms (current-gc-milliseconds)
         'cpu_ms (current-process-milliseconds)))

;; ------------------------------------------------------------ input and frames

(define next-id 0)
(define pending null)       ; (vector id kind arrived-t dispatched-t) newest first
(define first-frame? #t)
(define last-frame-t (make-weak-hasheq)) ; surface -> t of its previous present (weak: closed windows go away)
(define input-kinds '(mouse-down mouse-up mouse-move wheel key-down key-up text))

;; An input event reached the platform at `arrived` (a metrics-now value, taken where the
;; host handed the event over); called before it is dispatched. Returns an id for
;; metrics-input-dispatched!
(define (metrics-input! kind arrived)
  (and metrics-on? arrived (memq kind input-kinds)
       (call-with-semaphore
        lock
        (lambda ()
          (set! next-id (add1 next-id))
          (set! pending (cons (vector next-id kind (- arrived t0) #f) pending))
          next-id))))

;; Its dispatch (the program's handlers) finished
(define (metrics-input-dispatched! id)
  (when (and metrics-on? id)
    (define now-t (t))
    (call-with-semaphore
     lock
     (lambda ()
       (for ([p (in-list pending)] #:when (eqv? (vector-ref p 0) id))
         (vector-set! p 3 now-t))))))

;; A frame of window `win` (any eq?-comparable key) was rendered and presented:
;; render-start, render-end and present-end are values of (current-inexact-monotonic-milliseconds)
(define (metrics-frame! win title render-start render-end present-end w h [area 1.0] [rects 1])
  (when metrics-on?
    (define rs (- render-start t0))
    (define pe (- present-end t0))
    (define prev (hash-ref last-frame-t win #f))
    (hash-set! last-frame-t win pe)
    (define total (- present-end render-start))
    (emit! 'ev "frame" 't rs 'win (eq-hash-code win) 'title title 'w w 'h h
           'render_ms (- render-end render-start) 'present_ms (- present-end render-end)
           'frame_ms total 'area area 'rects rects
           'since_prev_ms (and prev (- pe prev))
           'late_16 (> total 16.7) 'late_8 (> total 8.3))
    (when first-frame?
      (set! first-frame? #f)
      (emit! 'ev "first-frame" 't pe 'since_process_start_ms (since-process-start))
      (thread (lambda ()
                (sync (system-idle-evt))
                (emit! 'ev "interactive" 't (t) 'since_process_start_ms (since-process-start)))))
    ;; inputs whose dispatch finished before this frame started rendering are shown by it
    (define shown
      (call-with-semaphore
       lock
       (lambda ()
         (define-values (done rest)
           (partition (lambda (p) (and (vector-ref p 3) (<= (vector-ref p 3) rs))) pending))
         ;; inputs that never lead to a frame: give up after 2 s
         (define-values (stale keep)
           (partition (lambda (p) (> (- rs (vector-ref p 2)) 2000.0)) rest))
         (set! pending keep)
         (append (map (lambda (p) (cons p pe)) done)
                 (map (lambda (p) (cons p #f)) stale)))))
    (for ([s (in-list (reverse shown))])
      (define p (car s))
      (emit! 'ev "input" 'id (vector-ref p 0) 'kind (vector-ref p 1)
             't (vector-ref p 2) 'dispatch_ms (- (vector-ref p 3) (vector-ref p 2))
             'present_t (cdr s)
             'latency_ms (and (cdr s) (- (cdr s) (vector-ref p 2)))))))

;; free-form annotations (e.g. an app runner's "launching X")
(define (metrics-note! what . kvs)
  (when metrics-on?
    (apply emit! 'ev "note" 't (t) 'what what kvs)))

;; ------------------------------------------------------------ start

(when out
  (emit! 'ev "start" 't 0 'pid (let ([f (try-ffi "getpid" (_fun -> _int))]) (and f (f)))
         'os (system-type 'os*) 'arch (system-type 'arch) 'vm (system-type 'vm)
         'since_process_start_ms (since-process-start)
         'wall_ms (current-inexact-milliseconds)
         'host (or (getenv "PLT_SKIA_HOST") "default")
         'draw_backend (or (getenv "PLT_DRAW_BACKEND") "default"))
  (emit-mem!)
  (void
   (thread (lambda ()
            (let loop ()
              (sleep 1)
              (emit-mem!)
              (metrics-flush!)
              (loop)))))
  (void (plumber-add-flush! (current-plumber) (lambda (h) (emit-mem!) (metrics-flush!)))))
