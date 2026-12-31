#lang racket/gui
(require rackunit
         mred/private/path-dialog)

;; Check that the common file dialog returns a file only when the user
;; confirmed it

(define dir (make-temporary-file "put-file-~a" 'directory))
(define file (build-path dir "existing.txt"))
(call-with-output-file file void)

(define (find-button w label)
  (for/or ([child (send w get-children)])
    (cond
      [(and (is-a? child button%) (equal? (send child get-plain-label) label)) child]
      [(is-a? child area-container<%>) (find-button child label)]
      [else #f])))

(define (press label [w (get-top-level-focus-or-first)])
  (define button (find-button w label))
  (unless button (error 'press "no button ~s in ~s" label (send w get-label)))
  (send button command (new control-event% [event-type 'button])))

;; The most recently opened window is first
(define (get-top-level-focus-or-first)
  (or (for/first ([w (get-top-level-windows)] #:unless (is-a? w path-dialog%)) w)
      (first (get-top-level-windows))))
(define (path-window)
  (for/first ([w (get-top-level-windows)] #:when (is-a? w path-dialog%)) w))

;; Runs the dialog, and each step when the one before is done; a step
;; that opens a message box finishes when the box closes, so each step is
;; in its own event
(define (run-dialog open . steps)
  (for ([step steps] [i (in-naturals 1)])
    (new timer% [interval (* i 300)] [just-once? #t] [notify-callback step]))
  (open))

(define (ask) (put-file #f #f dir "existing.txt" #f '(common)))
(define (ok) (press "OK" (path-window)))
(define (answer label) (lambda () (press label)))
(define (cancel) (press "Cancel" (path-window)))
;; What the close button and the Escape key do
(define (close) (send (path-window) show #f))

(check-equal? (run-dialog ask ok (answer "Yes")) file)
(check-equal? (run-dialog ask ok (answer "No") cancel) #f)
(check-equal? (run-dialog ask ok (answer "No") close) #f)
(check-equal? (run-dialog ask ok (answer "No") ok (answer "Yes")) file)

;; A guard that rejects the path
(define (ask/guard guard)
  (lambda ()
    (send (new path-dialog% [put? #t] [directory dir] [filename "new.txt"] [guard guard]) run)))
(check-equal? (run-dialog (ask/guard (lambda (p) (void) (raise (void)))) ok close) #f)
(check-equal? (run-dialog (ask/guard (lambda (p) (error "rejected"))) ok (answer "OK") close) #f)
(check-equal? (run-dialog (ask/guard (lambda (p) (list p))) ok) (list (build-path dir "new.txt")))

(delete-directory/files dir)
