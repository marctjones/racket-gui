#lang racket/base
(require racket/file
         racket/port
         racket/runtime-path
         racket/system
         rackunit)

;; Check that Wayland is recognized when its display has another name than
;; "wayland-0". This needs the program "weston".

(define-runtime-path this-file "wayland-name.rkt")

;; Not `module+`, since that would run this file's test in the new process
(module window racket/base
  (require racket/gui/base racket/class)
  (define f (new frame% [label "Name"] [width 300] [height 300]))
  (send f show #t)
  (define c (new canvas% [parent f] [paint-callback (lambda (c dc) (send dc draw-line 0 0 10 10))]))
  (sleep/yield 0.2)
  (sleep/yield 1)
  (display "done")
  (flush-output)
  (exit 0))

(define weston (and (eq? (system-type) 'unix) (find-executable-path "weston")))

(when weston
  (define dir (make-temporary-directory))
  (file-or-directory-permissions dir #o700)
  (define racket
    (let ([p (find-system-path 'exec-file)])
      (if (absolute-path? p) p (find-executable-path p))))
  (parameterize ([current-environment-variables
                  (environment-variables-copy (current-environment-variables))])
    (putenv "XDG_RUNTIME_DIR" (path->string dir))
    (define-values (sp o i e)
      (subprocess #f #f 'stdout weston "--backend=headless" "--socket=racket-display" "--idle-time=0"))
    (close-output-port i)
    (define copy (thread (lambda () (copy-port o (open-output-nowhere)))))
    (define socket (build-path dir "racket-display"))
    (let loop ([n 100])
      (unless (or (zero? n) (link-exists? socket)
                  (memf (lambda (p) (equal? (path->string p) "racket-display")) (directory-list dir)))
        (sleep 0.1)
        (loop (sub1 n))))
    (putenv "WAYLAND_DISPLAY" "racket-display")
    (putenv "GDK_BACKEND" "wayland")
    (define out (open-output-string))
    (define ok?
      (parameterize ([current-output-port out]
                     [current-error-port out])
        (system* racket "-l" "racket/base" "-e"
                 (format "(dynamic-require '(submod (file ~s) window) #f)" (path->string this-file)))))
    (define output (get-output-string out))
    (check-true (and ok? (regexp-match? #rx"done" output)
                     (not (regexp-match? #rx"not non-null" output))) output)
    (subprocess-kill sp #t)
    (void (sync copy))))
