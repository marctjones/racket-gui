#lang racket/base
;; Measures the same scripted scenarios (metrics-scenarios.rkt) on the native
;; racket/gui backend (Cocoa + Cairo) and on the skia platform (macOS host +
;; racket/draw on Skia), each run in a fresh process with live windows, and
;; prints them side by side (metrics-report.rkt's --compare).
;;
;;   racket metrics-harness.rkt [--runs 3] [--backends native,skia]
;;          [--scenarios typing,scroll,animation,menu,dialog,resize] [--drracket] [--screen]
;;          [--out results.jsonl]
;;
;; Preferences go to a private PLTUSERHOME per run. Opens windows on screen.
(require racket/cmdline
         racket/file
         racket/list
         racket/runtime-path
         racket/string
         racket/system
         "metrics-report.rkt")

(define-runtime-path scenarios-module "metrics-scenarios.rkt")

(define runs 3)
(define backends '("native" "skia"))
(define scenarios '("typing" "scroll" "animation" "menu" "dialog" "resize"))
(define drracket? #f)
(define screen? #f)
(define out-file #f)
(define headed? #f)
(command-line
 #:once-each
 [("--runs") n "runs per backend (default 3)" (set! runs (string->number n))]
 [("--backends") b "comma-separated: native,skia,skia-before (skia-before: whole-window redraw and CGImage present)"
                  (set! backends (string-split b ","))]
 [("--scenarios") s "comma-separated scenario names" (set! scenarios (string-split s ","))]
 [("--drracket") "also DrRacket startup and typing (a process of its own)" (set! drracket? #t)]
 [("--screen") "also input-to-screen (needs the screen-recording permission)" (set! screen? #t)]
 [("--out") f "JSON lines output (default: a temporary file)" (set! out-file f)]
 [("--headed") "skia runs in real, activated, key windows (as the native backend always does);
                without it the skia host never takes the focus (PLT_SKIA_NO_ACTIVATE=1)"
               (set! headed? #t)])

(define out (or out-file (path->string (make-temporary-file "skia-harness-~a.jsonl"))))
(define racket (find-system-path 'exec-file))

(define (env-for backend home)
  (define e (environment-variables-copy (current-environment-variables)))
  (environment-variables-set! e #"PLTUSERHOME" (string->bytes/utf-8 (path->string home)))
  (for ([k '(#"PLT_GUI_BACKEND" #"PLT_DRAW_BACKEND" #"PLT_SKIA_HOST" #"PLT_SKIA_METRICS")])
    (environment-variables-set! e k #f))
  (when (member backend '("skia" "skia-before"))
    (environment-variables-set! e #"PLT_GUI_BACKEND" #"skia")
    (environment-variables-set! e #"PLT_DRAW_BACKEND" #"skia"))
  ;; skia-before: the skia platform as it was before incremental redraw: every change
  ;; repaints the whole window, and frames reach the screen as a new CGImage each time
  (environment-variables-set! e #"PLT_SKIA_FULL_REDRAW" (and (equal? backend "skia-before") #"1"))
  ;; the skia host never takes the focus unless --headed (the native backend always activates
  ;; itself: run it sparingly). Headed skia windows are activated and key like native ones and
  ;; get the same injected NSEvents, so the two are measured the same way.
  (environment-variables-set! e #"PLT_SKIA_NO_ACTIVATE" (and (not headed?) #"1"))
  ;; skia animations off unless measured (backend "skia-anim")
  (environment-variables-set! e #"PLT_SKIA_ANIMATIONS" (if (equal? backend "skia-anim") #"1" #"0"))
  (when (equal? backend "skia-anim")
    (environment-variables-set! e #"PLT_GUI_BACKEND" #"skia")
    (environment-variables-set! e #"PLT_DRAW_BACKEND" #"skia"))
  (environment-variables-set! e #"PLT_SKIA_PRESENT" (and (equal? backend "skia-before") #"cgimage"))
  e)

(define (run-child backend run names)
  (define home (make-temporary-directory "skia-harness-home-~a"))
  (define ok?
    (parameterize ([current-environment-variables (env-for backend home)])
      (apply system* racket (path->string scenarios-module) backend (number->string run) out names)))
  (delete-directory/files home #:must-exist? #f)
  (unless ok? (eprintf "harness: ~a run ~a ~a failed\n" backend run names)))

;; alternate backends run by run, so drifting machine load hits both alike
(for* ([run (in-range 1 (add1 runs))]
       [backend backends])
  (eprintf "harness: ~a run ~a\n" backend run)
  (run-child backend run scenarios)
  (when drracket? (run-child backend run '("drracket")))
  (when screen? (run-child backend run '("screen"))))

(printf "results: ~a\n" out)
(print-comparison (read-records out))
