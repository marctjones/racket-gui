#lang racket/base
(require racket/cmdline
         racket/file
         racket/list
         racket/path
         racket/port
         racket/string
         racket/system
         racket/runtime-path
         compiler/find-exe)

;; Runs the tests that our patches add, some older GUI tests, and
;; "measure.rkt", on the code without our patches and with them, and
;; prints both results as tables.
;;
;;   racket our-patches/compare.rkt [--rounds <n>] [--control-rounds <n>] [<patched commit>]
;;
;; The default is origin/all-patches. The unpatched code is where that
;; left origin/upstream-master. Needs the packages gui-lib,
;; rackunit-lib, and compiler-lib, and a display: on Linux, run it with
;; xvfb-run. Exits with an error if a test of ours fails with the
;; patches.

(define old-tests '("wxme" "undo" "pasteboard"))
;; A test that takes longer has failed
(define test-seconds 180)

(define rounds 3)
(define control-rounds 12)
(define patched-commit
  (command-line
   #:once-each
   [("--rounds") n "How often to measure; the median counts (default: 3)" (set! rounds (string->number n))]
   [("--control-rounds") n "How often to measure short times with a control (default: 12)" (set! control-rounds (string->number n))]
   #:args ([patched "origin/all-patches"])
   patched))

(define-runtime-path here ".")
(define git (or (find-executable-path (if (eq? (system-type) 'windows) "git.exe" "git"))
                (error "git not found")))

(define (git-output . args)
  (parameterize ([current-directory here])
    (define o (open-output-string))
    (unless (parameterize ([current-output-port o]) (apply system* git args))
      (error 'compare "git failed: ~a" args))
    (string-trim (get-output-string o))))

;; Runs racket with the gui-lib of `tree` in front of the installed
;; one, and returns whether it succeeded and its output
(define (run tree #:seconds [seconds 1200] . args)
  (define env (environment-variables-copy (current-environment-variables)))
  (define separator (if (eq? (system-type) 'windows) ";" ":"))
  (environment-variables-set! env #"PLTCOLLECTS"
                              (bytes-append (path->bytes (build-path tree "gui-lib"))
                                            (string->bytes/utf-8 separator)))
  (define log-file (make-temporary-file "run-~a.txt" #:base-dir tmp))
  (define out (open-output-file log-file #:exists 'truncate))
  (define-values (sp o i e)
    (parameterize ([current-environment-variables env])
      (apply subprocess out #f 'stdout (find-exe) args)))
  (close-output-port i)
  (define finished? (sync/timeout seconds sp))
  (unless finished?
    (subprocess-kill sp #t)
    (sync sp)
    (fprintf out "\nstopped after ~a seconds\n" seconds))
  (close-output-port out)
  (values (and finished? (zero? (subprocess-status sp)))
          (file->string log-file)))

(define (run-test tree tests name)
  (define-values (ok? out) (run tree #:seconds test-seconds "-l" "racket/base" "-e"
                                     (format "(let* ([f (string->path ~s)]) (dynamic-require f #f) (for ([s (quote (main test))]) (define t (list (quote submod) f s)) (when (module-declared? t #t) (dynamic-require t #f))))"
                                             (path->string (build-path tests (string-append name ".rkt"))))))
  (define passed? (and ok? (not (regexp-match? #rx"FAILURE|ERROR" out))))
  (values passed? out))

(define (measure tree . args)
  (define-values (ok? out) (apply run tree (build-path here "measure.rkt") args))
  (unless ok? (error 'compare "measure.rkt failed:\n~a" out))
  (for*/list ([line (in-lines (open-input-string out))]
              [parts (in-value (string-split line "\t"))]
              #:when (= 3 (length parts)))
    (list (first parts) (string->number (second parts)) (third parts))))

;; The tests that the patches add
(define (added-tests patched)
  (define files
    (git-output "diff" "--name-only" "--diff-filter=A"
                (string-append "origin/upstream-master..." patched)
                "--" ":/gui-test/tests/gracket/*.rkt"))
  (for/list ([file (in-list (string-split files "\n"))])
    (path->string (path-replace-extension (file-name-from-path file) #""))))

(define (median l) (list-ref (sort l <) (quotient (sub1 (length l)) 2)))

(define (last-lines str n)
  (define lines (string-split (string-trim str) "\n"))
  (string-join (take-right lines (min n (length lines))) "\n"))

(define tmp (make-temporary-directory))
(define unpatched (build-path tmp "unpatched"))
(define patched (build-path tmp "patched"))

(define all-ok?
  (dynamic-wind
   (lambda ()
     (define base (git-output "merge-base" "origin/upstream-master" patched-commit))
     (git-output "worktree" "add" "-q" "--detach" (path->string unpatched) base)
     (git-output "worktree" "add" "-q" "--detach" (path->string patched) patched-commit))
   (lambda ()
     (for ([tree (list unpatched patched)])
       (define lib (build-path tree "gui-lib"))
       (define-values (ok? out)
         (run tree "-l-" "raco" "make"
              (build-path lib "racket" "gui.rkt")
              (build-path lib "mred" "private" "path-dialog.rkt")
              (build-path lib "framework" "main.rkt")))
       (unless ok? (error 'compare "compiling failed:\n~a" out)))

     (printf "Racket ~a, ~a, ~a\n\n" (version) (system-type 'machine) (system-library-subpath #f))
     (printf "| Test | Unpatched | Patched |\n|---|---|---|\n")
     (define tests (build-path patched "gui-test" "tests" "gracket"))
     (define new-tests (added-tests patched-commit))
     (define details '())
     (define results
       (for/list ([name (in-list (append new-tests old-tests))]
                  #:when (file-exists? (build-path tests (string-append name ".rkt"))))
         (define-values (before-ok? before) (run-test unpatched tests name))
         (define-values (after-ok? after) (run-test patched tests name))
         (define (show ok?) (if ok? "passes" "FAILS"))
         (printf "| ~a | ~a | ~a |\n" name (show before-ok?) (show after-ok?))
         (unless before-ok? (set! details (cons (list name "unpatched" (last-lines before 12)) details)))
         (unless after-ok? (set! details (cons (list name "patched" (last-lines after 30)) details)))
         (or after-ok? (not (member name new-tests)))))
     (for ([d (in-list (reverse details))])
       (printf "\n~a, ~a:\n```\n~a\n```\n" (first d) (second d) (third d)))
     (flush-output)

     ;; Taking turns evens out what else the machine does
     (define-values (befores afters)
       (for/lists (b a) ([i (in-range rounds)])
         ;; Change who goes first
         (if (even? i)
             (let* ([b (measure unpatched)] [a (measure patched)]) (values b a))
             (let* ([a (measure patched)] [b (measure unpatched)]) (values b a)))))
     (unless (null? befores)
       (printf "\n| Measurement | Unpatched | Patched |\n|---|---|---|\n")
       (for ([row (in-list (car befores))])
         (define (value runs)
           (format "~a ~a" (median (for/list ([r (in-list runs)]) (cadr (assoc (car row) r)))) (third row)))
         (printf "| ~a | ~a | ~a |\n" (car row) (value befores) (value afters))))
     (flush-output)

     ;; Differences in short times are small, so measure the
     ;; unpatched code twice: how much those two differ is noise
     (define runs (make-hash))
     (for ([i (in-range control-rounds)])
       (define order (list (cons 'unpatched unpatched) (cons 'patched patched) (cons 'control unpatched)))
       (define-values (head tail) (split-at order (modulo i 3)))
       (for ([who (in-list (append tail head))])
         (hash-update! runs (car who) (lambda (l) (cons (measure (cdr who) "times") l)) '())))
     (unless (zero? control-rounds)
       (printf "\nMedian of ~a runs (fastest to slowest):\n\n" control-rounds)
       (printf "| Measurement | Unpatched | Patched | Unpatched again |\n|---|---|---|---|\n")
       (for ([row (in-list (car (hash-ref runs 'unpatched)))])
         (define (cell who)
           (define values (for/list ([r (in-list (hash-ref runs who))]) (cadr (assoc (car row) r))))
           (format "~a ~a (~a to ~a)" (median values) (third row) (apply min values) (apply max values)))
         (printf "| ~a | ~a | ~a | ~a |\n" (car row) (cell 'unpatched) (cell 'patched) (cell 'control))))
     (andmap values results))
   (lambda ()
     (for ([tree (list unpatched patched)])
       (when (directory-exists? tree)
         (git-output "worktree" "remove" "--force" (path->string tree))))
     (delete-directory/files tmp #:must-exist? #f))))

(exit (if all-ok? 0 1))
