#lang racket/base
;; DrRacket starts on the skia platform (headless), shows its splash screen
;; and main window, and runs a program typed into the definitions window.
;; Preferences go to a private home directory (test-env.rkt).
(require "harness.rkt"
         racket/class
         racket/gui/base
         rackunit)

(define cmd (if (eq? (system-type) 'macosx) 'meta 'control))

(when (collection-file-path "main.rkt" "drracket" #:fail (lambda (s) #f))
  (define es (run-program (lambda () (dynamic-require 'drracket #f)) #:timeout 150))
  ;; wait for the main window (after the splash screen)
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
  (define ecs (find-areas f (lambda (a) (is-a? a editor-canvas%))))
  (check-true (>= (length ecs) 2) "definitions and interactions")
  (define defs (send (car ecs) get-editor))
  (define ints (send (cadr ecs) get-editor))
  ;; type a program and run it with the Run shortcut
  (click-area w (car ecs) 100 50)
  (skia-type w "#lang racket/base\n(+ 1 2)")
  (check-equal? (send defs get-text) "#lang racket/base\n(+ 1 2)")
  (skia-key w #\r #:mods (list cmd))
  (let loop ([n 0])
    (unless (or (> n 120) (regexp-match? #rx"\n3\n" (send ints get-text)))
      (sleep 0.5)
      (pump-events)
      (loop (add1 n))))
  (check-regexp-match #rx"\n3\n> $" (send ints get-text))
  ;; type into the interactions window
  (skia-type w "(* 6 7)\n")
  (let loop ([n 0])
    (unless (or (> n 60) (regexp-match? #rx"\n42\n" (send ints get-text)))
      (sleep 0.25)
      (pump-events)
      (loop (add1 n))))
  (check-regexp-match #rx"\n42\n> $" (send ints get-text))
  (skia-screenshot w "DrRacket after Run and REPL")
  ;; the menu bar is drawn in the window
  (define before (skia-snapshot w))
  (skia-click w 20 15)
  (check-true (region-changed? before (skia-snapshot w) 0 30 200 150) "the File menu opens")
  (skia-key w 'escape))
