#lang racket/gui
(require rackunit)

;; Check that the PostScript dialog keeps the settings that it doesn't show
;; and refuses numbers that a setup can't have

;; Runs `open`, which shows a dialog, and `act` with the dialog
(define (with-dialog title open act)
  (define errors '())
  (define t
    (new timer% [interval 200]
         [notify-callback
          (lambda ()
            (define d (for/first ([w (get-top-level-windows)] #:when (equal? title (send w get-label))) w))
            (when d
              (send t stop)
              (act d)))]))
  (define result
    (with-handlers ([exn:fail? values])
      (parameterize ([uncaught-exception-handler
                      (let ([old (uncaught-exception-handler)])
                        (lambda (e)
                          (set! errors (cons e errors))
                          ((error-escape-handler))))])
        (open))))
  (send t stop)
  (values result (reverse errors)))
(define (find-all area pred)
  (append (if (pred area) (list area) '())
          (if (is-a? area area-container<%>)
              (append-map (lambda (a) (find-all a pred)) (send area get-children))
              '())))
(define (by-label area label)
  (first (find-all area (lambda (a) (and (is-a? a window<%>) (equal? label (send a get-label)))))))
(define (press button)
  (send button command (new control-event% [event-type 'button])))
(define (type-in field str)
  (send field set-value str)
  (send field command (new control-event% [event-type 'text-field])))

(define pss (new ps-setup%))
(send pss set-editor-margin 3 4)
(send pss set-file "/tmp/out.ps")
(send pss set-paper-name "Legal 8 1/2 x 14 in")
(send pss set-scaling 0.5 0.25)

(define-values (result errors)
  (with-dialog "PostScript Setup"
    (lambda () (get-ps-setup-from-user #f #f pss))
    (lambda (d) (press (by-label d "OK")))))
(check-equal? errors '())
(check-true (is-a? result ps-setup%))
(let ([x (box 0)] [y (box 0)])
  (send result get-editor-margin x y)
  (check-equal? (list (unbox x) (unbox y)) '(3 4))
  (send result get-scaling x y)
  (check-equal? (list (unbox x) (unbox y)) '(0.5 0.25)))
(check-equal? (let ([f (send result get-file)]) (and f (path->string (build-path f)))) "/tmp/out.ps")
(check-equal? (send result get-paper-name) "Legal 8 1/2 x 14 in")

(let ()
  (define enabled '())
  (define-values (result errors)
    (with-dialog "PostScript Setup"
      (lambda () (get-ps-setup-from-user #f #f pss))
      (lambda (d)
        (define field (by-label d "Horizontal Scale:"))
        (for ([str '("-5" "+nan.0" "+inf.0" "1+2i" "x" "" "0.75")])
          (type-in field str)
          (set! enabled (cons (send (by-label d "OK") is-enabled?) enabled)))
        (press (by-label d "OK")))))
  (check-equal? (reverse enabled) '(#f #f #f #f #f #f #t))
  (check-true (is-a? result ps-setup%)))
