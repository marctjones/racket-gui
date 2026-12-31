#lang racket/base
(require racket/class
         racket/file
         racket/gui/base
         framework
         string-constants
         rackunit)

;; Check the name that the old file gets when an autosave is recovered

(define (find-button w label)
  (for/or ([c (in-list (send w get-children))])
    (cond
      [(and (is-a? c button%) (equal? (send c get-label) label)) c]
      [(is-a? c area-container<%>) (find-button c label)]
      [else #f])))

(define (press label)
  (define b (find-button (car (get-top-level-windows)) label))
  (send b command (new control-event% [event-type 'button])))

;; Recovers `name` in a new directory that also has the files `others`,
;; and returns the files and their content
(define (recover name [others '()])
  (define dir (make-temporary-file "recover~a" 'directory))
  (define file (build-path dir name))
  (define autosave (build-path dir "saved-by-autosave"))
  (display-to-file "old" file)
  (display-to-file "new" autosave)
  (for ([o (in-list others)]) (display-to-file "other" (build-path dir o)))
  (define toc (build-path dir "toc"))
  (write-to-file (list (list (path->bytes file) (path->bytes autosave))) toc)
  (autosave:current-toc-path toc)
  (new timer% [interval 500] [just-once? #t]
       [notify-callback (lambda () (press (string-constant autosave-recover)))])
  (new timer% [interval 1500] [just-once? #t]
       [notify-callback (lambda () (press (string-constant autosave-done)))])
  (autosave:restore-autosave-files/gui)
  (delete-file toc)
  (begin0
    (for/hash ([f (in-list (directory-list dir))])
      (values (path->string f) (file->string (build-path dir f))))
    (delete-directory/files dir)))

(check-equal? (recover "foo.rkt") (hash "foo.rkt" "new" "foo-autorec.rkt" "old"))
(check-equal? (recover "a.b.txt") (hash "a.b.txt" "new" "a.b-autorec.txt" "old"))
(check-equal? (recover "Makefile") (hash "Makefile" "new" "Makefile-autorec" "old"))
(check-equal? (recover "foo.rkt" '("foo-autorec.rkt"))
              (hash "foo.rkt" "new" "foo-autorec.rkt" "other" "foo-autorec1.rkt" "old"))

;; The old file is kept when many files have such a name
(define many
  (cons "foo-autorec.rkt" (for/list ([i (in-range 1 100)]) (format "foo-autorec~a.rkt" i))))
(check-equal? (hash-ref (recover "foo.rkt" many) "foo-autorec100.rkt" #f) "old")
