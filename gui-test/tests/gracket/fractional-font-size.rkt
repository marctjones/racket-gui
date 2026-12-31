#lang racket/base
(require racket/file
         racket/port
         racket/system
         rackunit)

;; Check that a system font with a fractional size is used on Linux

(define racket
  (let ([p (find-system-path 'exec-file)])
    (if (absolute-path? p) p (find-executable-path p))))

(define (system-font setting)
  (define dir (make-temporary-directory))
  (make-directory (build-path dir "gtk-3.0"))
  (display-to-file (format "[Settings]\ngtk-font-name=~a\n" setting)
                   (build-path dir "gtk-3.0" "settings.ini"))
  (begin0
    (parameterize ([current-environment-variables
                    (environment-variables-copy (current-environment-variables))]
                   [current-error-port (open-output-nowhere)])
      (putenv "XDG_CONFIG_HOME" (path->string dir))
      (with-input-from-string
       (with-output-to-string
         (lambda ()
           (system* racket "-l" "racket/base" "-l" "racket/class" "-l" "racket/gui/base" "-e"
                    "(write (list (send normal-control-font get-face) (send normal-control-font get-size)))")))
       read))
    (delete-directory/files dir)))

(when (eq? (system-type) 'unix)
  (check-equal? (car (system-font "DejaVu Serif 12")) "DejaVu Serif")
  (define fractional (system-font "DejaVu Serif 10.5"))
  (check-equal? (car fractional) "DejaVu Serif")
  (check-= (cadr fractional) 10.5 0.0001))
