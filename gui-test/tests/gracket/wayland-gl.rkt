#lang racket/base
(require racket/file
         racket/port
         racket/runtime-path
         racket/system
         rackunit)

;; Check that getting the OpenGL context of a visible canvas on Wayland
;; doesn't end the process. This needs the program "weston".

(define-runtime-path this-file "wayland-gl.rkt")

;; Not `module+`, since that would run this file's test in the new process
(module window racket/base
  (require racket/gui/base racket/class)
  (define f (new frame% [label "GL"] [width 300] [height 300]))
  (send f show #t)
  (define c (new canvas% [parent f] [style '(gl)]))
  (sleep/yield 0.2)
  (send (send (send c get-dc) get-gl-context) call-as-current void)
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
      (subprocess #f #f 'stdout weston "--backend=headless" "--socket=wayland-racket" "--idle-time=0"))
    (close-output-port i)
    (define copy (thread (lambda () (copy-port o (open-output-nowhere)))))
    (define socket (build-path dir "wayland-racket"))
    (let loop ([n 100])
      (unless (or (zero? n) (link-exists? socket)
                  (memf (lambda (p) (equal? (path->string p) "wayland-racket")) (directory-list dir)))
        (sleep 0.1)
        (loop (sub1 n))))
    (putenv "WAYLAND_DISPLAY" "wayland-racket")
    (putenv "GDK_BACKEND" "wayland")
    (define out (open-output-string))
    (define ok?
      (parameterize ([current-output-port out]
                     [current-error-port out])
        (system* racket "-l" "racket/base" "-e"
                 (format "(dynamic-require '(submod (file ~s) window) #f)" (path->string this-file)))))
    (define output (get-output-string out))
    (check-true (and ok? (regexp-match? #rx"done" output)) output)
    (subprocess-kill sp #t)
    (void (sync copy))))
