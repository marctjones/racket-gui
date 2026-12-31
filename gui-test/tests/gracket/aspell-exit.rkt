#lang racket/base
(require racket/file
         rackunit)

;; Check that spell checking doesn't hang when the spell checker ends or is
;; slow, with stand-ins for the program "aspell"

(define (with-stand-in name script proc)
  (define dir (make-temporary-directory))
  (define file (build-path dir name))
  (call-with-output-file file
    (lambda (o)
      ;; The library closes the output of a first process early, which a
      ;; shell reports as an error where SIGPIPE is ignored
      (write-string (string-append "#!/bin/sh\nexec 2>/dev/null\n" script) o)))
  (file-or-directory-permissions file #o755)
  (define path (getenv "PATH"))
  (putenv "PATH" (string-append (path->string dir) ":" path))
  ;; A new instance of the library for each
  (parameterize ([current-namespace (make-base-namespace)])
    (proc (dynamic-require 'framework/private/aspell 'query-aspell)
          (dynamic-require 'framework/private/aspell 'aspell-problematic?)))
  (putenv "PATH" path)
  (delete-directory/files dir))

;; The result of the thunk, or 'hangs or the message of an exception
(define (result thunk)
  (define ch (make-channel))
  (thread (lambda ()
            (define r (with-handlers ([exn:fail? exn-message]) (thunk)))
            (channel-put ch r)))
  (or (sync/timeout 5 ch) 'hangs))

(define banner "echo '@(#) International Ispell Version 3.1.20 (but really Aspell 0.60.8)'\n")
;; Reads the switch to terse mode if there's any input
(define answer-one "read x || exit 0\nread line || exit 0\necho '& wrng 1 1: wrong'\necho\n")
(define wrong '((0 4 ("wrong"))))

(unless (eq? (system-type) 'windows)
  (with-stand-in
   "aspell" (string-append banner answer-one "exit 0\n")
   (lambda (query problematic?)
     (check-false (problematic?))
     (check-equal? (result (lambda () (query "wrng"))) wrong)
     (sleep 0.5)
     (check-equal? (result (lambda () (query "wrng"))) '() "after the program ended")
     (check-equal? (result (lambda () (query "wrng"))) wrong "restarted")))

  (with-stand-in
   "aspell" "exit 0\n"
   (lambda (query problematic?)
     (for ([i 3])
       (check-equal? (result (lambda () (query "wrng"))) '() "ends at once"))))

  (with-stand-in
   "aspell" "read x\nexit 0\n"
   (lambda (query problematic?)
     (for ([i 3])
       (check-equal? (result (lambda () (query "wrng"))) '() "no output at all"))))

  (with-stand-in
   "aspell" (string-append "sleep 0.3\n" banner answer-one "read line\n")
   (lambda (query problematic?)
     (check-false (problematic?))
     (check-equal? (result (lambda () (query "wrng"))) wrong "slow start")))

  ;; ispell has no list of dictionaries; other programs aren't found first,
  ;; unless there's a real aspell
  (unless (find-executable-path "aspell")
    (with-stand-in
     "ispell" (string-append "echo '@(#) International Ispell Version 3.1.20'\n"
                             "while read line; do echo; done\n")
     (lambda (query problematic?)
       (check-equal? (result (lambda () (query "right" "english"))) '())))))
