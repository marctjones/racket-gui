#lang racket/base
;; Measures the same scripted scenarios (metrics-scenarios.rkt) on the native
;; racket/gui backend (Cocoa + Cairo) and on the skia platform (macOS host +
;; racket/draw on Skia), each run in a fresh process with live windows, and
;; prints them side by side (metrics-report.rkt's --compare).
;;
;;   racket metrics-harness.rkt [--runs 3] [--backends native,skia]
;;          [--scenarios typing,scroll,animation,menu,dialog,resize] [--drracket] [--screen]
;;          [--out results.jsonl] [--skia-metrics dir]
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
(define skia-metrics-dir #f)
(command-line
 #:once-each
 [("--runs") n "runs per backend (default 3)" (set! runs (string->number n))]
 [("--backends") b "comma-separated: native,skia,skia-cpu,skia-before (skia: GPU window surfaces where available; skia-cpu: CPU frames, PLT_SKIA_GPU=0; skia-before: whole-window redraw and CGImage present; skia-cpu-v07: skia-cpu without canvas damage and inline rendering)"
                  (set! backends (string-split b ","))]
 [("--scenarios") s "comma-separated scenario names" (set! scenarios (string-split s ","))]
 [("--drracket") "also DrRacket startup and typing (a process of its own)" (set! drracket? #t)]
 [("--screen") "also input-to-screen (needs the screen-recording permission)" (set! screen? #t)]
 [("--out") f "JSON lines output (default: a temporary file)" (set! out-file f)]
 [("--headed") "skia runs in real, activated, key windows (as the native backend always does);
                without it the skia host never takes the focus (PLT_SKIA_NO_ACTIVATE=1)"
               (set! headed? #t)]
 [("--skia-metrics") d "also record PLT_SKIA_METRICS for skia runs, one file per child in <d> (summarize with metrics-report.rkt)"
                     (set! skia-metrics-dir d)])

(define out (or out-file (path->string (make-temporary-file "skia-harness-~a.jsonl"))))
;; `racket` found through PATH is a relative exec-file, which system* does not search for
(define racket (let ([e (find-system-path 'exec-file)])
                 (or (and (relative-path? e) (find-executable-path e)) e)))

(define (env-for backend home [metrics-file #f])
  (define e (environment-variables-copy (current-environment-variables)))
  (environment-variables-set! e #"PLTUSERHOME" (string->bytes/utf-8 (path->string home)))
  (for ([k '(#"PLT_GUI_BACKEND" #"PLT_DRAW_BACKEND" #"PLT_SKIA_HOST" #"PLT_SKIA_METRICS" #"PLT_SKIA_GPU")])
    (environment-variables-set! e k #f))
  (when (member backend '("skia" "skia-cpu" "skia-before" "skia-cpu-v07"))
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
  (when (and metrics-file (member backend '("skia" "skia-cpu" "skia-before" "skia-cpu-v07")))
    (environment-variables-set! e #"PLT_SKIA_METRICS" (string->bytes/utf-8 metrics-file)))
  ;; skia-cpu and skia-before: CPU frames (no GPU window surfaces)
  (when (member backend '("skia-cpu" "skia-before" "skia-cpu-v07"))
    (environment-variables-set! e #"PLT_SKIA_GPU" #"0"))
  ;; skia-cpu-v07: skia-cpu with the keystroke-path changes after v0.7.0 turned off (every
  ;; canvas change repaints the whole canvas; frames rendered only by the render thread)
  (for ([k '(#"PLT_SKIA_CANVAS_DAMAGE" #"PLT_SKIA_INLINE_RENDER")])
    (environment-variables-set! e k (and (equal? backend "skia-cpu-v07") #"0")))
  e)

(define (run-child backend run names)
  (define home (make-temporary-directory "skia-harness-home-~a"))
  (define ok?
    (parameterize ([current-environment-variables
                    (env-for backend home
                             (and skia-metrics-dir
                                  (begin
                                    (make-directory* skia-metrics-dir)
                                    (path->string (build-path skia-metrics-dir
                                                              (format "~a-~a-~a.jsonl" backend run
                                                                      (string-join names "+")))))))])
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
