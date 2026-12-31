#lang racket/gui
(require rackunit)

;; Check the color dialog that Racket draws itself (on systems that use it)
;; while the field for alpha has no valid number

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

(define own-dialog?
  (not (eq? 'dialog ((dynamic-require 'mred/private/wx/platform 'color-from-user-platform-mode)))))

(when own-dialog?
  (define enabled '())
  (define-values (result errors)
    (with-dialog "Choose Color"
      (lambda () (get-color-from-user #f #f (make-object color% 10 20 30 0.5) '(alpha)))
      (lambda (d)
        (define field (by-label d "Alpha:"))
        (define red (by-label d "Red:"))
        (for ([str '("" "x" "7" "1+2i" "+nan.0")])
          (type-in field str)
          (set! enabled (cons (send (by-label d "OK") is-enabled?) enabled))
          (send red set-value 99)
          (send red command (new control-event% [event-type 'slider])))
        (sleep/yield 0.3)
        (type-in field "0.25")
        (press (by-label d "OK")))))
  (check-equal? errors '())
  (check-equal? enabled '(#f #f #f #f #f))
  (check-true (is-a? result color%))
  (check-equal? (list (send result red) (send result alpha)) '(99 0.25)))
