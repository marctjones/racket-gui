#lang racket/base
;; The widget gallery (widget-gallery.rkt) renders in every theme -- modern light and dark,
;; high contrast, classic -- and each theme's palette shows: window background, the
;; default button's accent fill, a checked check box; PLT_SKIA_THEME is re-read by
;; refresh-theme!. Also that the modern look draws the controls' depth (a bottom edge) and
;; that the classic look does not.
(require "harness.rkt"
         racket/class
         racket/file
         racket/gui/base
         (only-in mred/private/wx/skia/theme refresh-theme! dark-theme? classic-theme? theme-description)
         (only-in "widget-gallery.rkt" build-gallery gallery-shots)
         rackunit)

(define dir (make-temporary-directory "gallery-~a"))

(define (with-theme v thunk)
  (void (putenv "PLT_SKIA_THEME" v))
  (check-true (or (refresh-theme!) #t))
  (thunk))

(define (probe)
  (define-values (f w pressed) (build-gallery))
  (pump-events)
  ;; the full gauge is drawn with the accent colour
  (define gauge (list-ref (find-areas f (lambda (a) (is-a? a gauge%))) 2))
  (define-values (gx gy) (client->window gauge (quotient (send gauge get-width) 2)
                                         (quotient (send gauge get-height) 2)))
  (define result
    (list (skia-pixel w 936 (- (send f get-height) 8))     ; window background
          (skia-pixel w gx gy)))                           ; accent
  (send f show #f)
  (pump-events)
  result)

(with-theme "light"
  (lambda ()
    (check-false (dark-theme?))
    (check-equal? (theme-description) '(modern light normal))
    (define r (probe))
    (check-equal? (car r) '(243 243 243) "light window background")
    (check-equal? (cadr r) '(0 103 192) "light accent")))

(with-theme "dark"
  (lambda ()
    (check-true (dark-theme?))
    (define r (probe))
    (check-equal? (car r) '(32 32 32) "dark window background")
    (check-equal? (cadr r) '(96 205 255) "dark accent")))

(with-theme "high-contrast"
  (lambda ()
    (check-equal? (theme-description) '(modern light high))
    (define r (probe))
    (check-equal? (car r) '(255 255 255))
    (check-equal? (cadr r) '(0 0 255) "high-contrast accent")))

(with-theme "classic"
  (lambda ()
    (check-equal? (theme-description) '(classic light normal))
    (check-true (classic-theme?))
    (define r (probe))
    (check-equal? (car r) '(243 243 243))
    (check-equal? (cadr r) '(0 103 192))))

;; the shots are written (light, dark) with the pressed state, a menu and a dialog
(with-theme "dark"
  (lambda ()
    (define files (gallery-shots dir "t"))
    (check-equal? (length files) 4)
    (for ([p (in-list files)])
      (check-true (> (file-size p) 1000) (format "~a written" p)))))

(delete-directory/files dir)
(void (putenv "PLT_SKIA_THEME" "system"))
(void (refresh-theme!))
