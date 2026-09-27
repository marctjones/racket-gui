#lang racket/base
;; racket-skia#17: racket-studio-tools' themed Run/Stop toolbar buttons (drracket-tools/
;; racket-studio-tools/toolbar.rkt) actually run and stop real programs when clicked --
;; not just the keyboard shortcut (drracket-test.rkt already covers that path), and look
;; right in both themes. Requires the racket-studio-tools package to be linked (it is,
;; via racket-dev/share/links.rktd, same as drracket-test.rkt's DrRacket run).
(require "harness.rkt"
         racket/class
         racket/gui/base
         racket/path
         mrlib/switchable-button
         rackunit)

;; PLT_STUDIO_WIDGET_SHOTS=<dir>: where to save the before/after PNGs this test produces
;; (racket-skia/gui/widget-shots, by the caller's convention -- this test doesn't guess at
;; a path across repo checkouts, it's told one).
(define shots-dir (getenv "PLT_STUDIO_WIDGET_SHOTS"))

(define (studio-button-labelled label #:shown? [shown? #t])
  (lambda (a)
    (and (is-a? a switchable-button%)
         (let ([l (send a get-button-label)])
           (and (string? l) (equal? l label)))
         (eq? (send a is-shown?) shown?))))

;; best-effort dark-mode read for the screenshot filename (mirrors theme-bridge.rkt's own
;; PLT_SKIA_THEME check -- this test doesn't depend on racket-studio-tools' internals, just
;; the same env var)
(define (studio-dark-theme?)
  (equal? (getenv "PLT_SKIA_THEME") "dark"))

(when (collection-file-path "main.rkt" "drracket" #:fail (lambda (s) #f))
  (define es (run-program (lambda () (dynamic-require 'drracket #f)) #:timeout 150))
  (let loop ([n 0])
    (unless (or (> n 150)
                (for/or ([w (skia-windows)]) (regexp-match? #rx"DrRacket$" (skia-window-title w))))
      (sleep 1)
      (loop (add1 n))))
  (define w (find-skia-window #rx"- DrRacket$"))
  (check-true (and w #t) "DrRacket's main window is shown")
  (define f (for/first ([t (top-level-frames es)]
                        #:when (and (send t is-shown?)
                                    (regexp-match? #rx"^Untitled" (send t get-label))))
              t))

  ;; the studio Run/Stop buttons are on the frame -- confirm they replaced (skia) or joined
  ;; (native) the classic ones, per the toolbar.rkt backend rule.
  (define skia? (with-handlers ([exn:fail? (lambda (e) #f)])
                  (eq? ((dynamic-require 'racket/draw/unsafe/skia-config 'draw-backend)) 'skia)))
  (define shown-run-btns (find-areas f (studio-button-labelled "Run" #:shown? #t)))
  (define run-btn (and (pair? shown-run-btns) (car shown-run-btns)))
  (check-true (and run-btn #t) "a shown button labelled Run exists")
  (if skia?
      (check-equal? (length shown-run-btns) 1
                    "only the studio Run button is shown on the skia backend (classic hidden)")
      (check-equal? (length shown-run-btns) 2
                    "on native, DrRacket's own Run button stays shown alongside the studio one"))

  (define ecs (find-areas f (lambda (a) (is-a? a editor-canvas%))))
  (check-true (>= (length ecs) 2) "definitions and interactions")
  (define defs (send (car ecs) get-editor))
  (define ints (send (cadr ecs) get-editor))

  ;; drive Run by clicking the studio button (not the keyboard shortcut)
  (click-area w (car ecs) 100 50)
  (skia-type w "#lang racket/base\n(+ 1 2)")
  (check-equal? (send defs get-text) "#lang racket/base\n(+ 1 2)")
  (click-area w run-btn)
  (let loop ([n 0])
    (unless (or (> n 120) (regexp-match? #rx"\n3\n" (send ints get-text)))
      (sleep 0.5)
      (pump-events)
      (loop (add1 n))))
  (check-regexp-match #rx"\n3\n> $" (send ints get-text) "clicking the studio Run button ran the program")
  (skia-screenshot w "DrRacket studio toolbar after Run")

  ;; drive Break/Stop on an infinite loop by clicking the studio Stop button
  (define stop-btn (find-area f (studio-button-labelled "Stop" #:shown? #t)))
  (check-true (and stop-btn #t) "a shown button labelled Stop exists")
  (skia-type w "(let loop () (loop))\n")
  (let loop ([n 0])
    (unless (or (> n 40) (send stop-btn is-enabled?))
      (sleep 0.25) (pump-events) (loop (add1 n))))
  (click-area w stop-btn)
  (let loop ([n 0])
    (unless (or (> n 60) (regexp-match? #rx"break" (send ints get-text)))
      (sleep 0.5)
      (pump-events)
      (loop (add1 n))))
  (check-regexp-match #px"(?i:break|> $)" (send ints get-text)
                       "clicking the studio Stop button interrupted the running loop")

  ;; confirm the REPL is still usable after a Break
  (skia-type w "(* 6 7)\n")
  (let loop ([n 0])
    (unless (or (> n 60) (regexp-match? #rx"\n42\n" (send ints get-text)))
      (sleep 0.25) (pump-events) (loop (add1 n))))
  (check-regexp-match #rx"\n42\n> $" (send ints get-text) "the REPL still works after Stop")

  (when (and shots-dir (directory-exists? shots-dir))
    (skia-save-png w (build-path shots-dir
                                 (format "drracket-studio-toolbar-~a.png"
                                         (if (studio-dark-theme?) "dark" "light")))))
  (skia-screenshot w "DrRacket studio toolbar final"))
