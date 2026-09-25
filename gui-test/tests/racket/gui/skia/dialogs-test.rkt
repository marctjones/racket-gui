#lang racket/base
;; M2: racket/gui's standard dialogs on the skia platform (all drawn in
;; dialog% windows): message boxes, get-text-from-user, the color and font
;; dialogs, and the file dialog (path-dialog%, used as the platform's
;; file selector).
(require "harness.rkt"
         racket/class
         racket/gui/base
         racket/file
         racket/path
         rackunit)

(define result 'none)
(define (open-dialog thunk title)
  (set! result 'none)
  (run-program (lambda () (set! result (thunk))))
  (define w (find-skia-window title))
  (check-true (and w #t) (format "the ~s dialog is shown" title))
  w)
(define (wait-result)
  (let loop ([n 0])
    (when (and (eq? result 'none) (< n 200))
      (pump-events)
      (sleep 0.02)
      (loop (add1 n))))
  result)
(define (dialog-of es-title)
  (for*/first ([w (in-list (skia-windows))]
               #:when (equal? (skia-window-title w) es-title))
    w))

;; message-box with Yes / No
(let ([w (open-dialog (lambda () (message-box "Question" "Proceed?" #f '(yes-no))) "Question")])
  (skia-key w #\n)                       ; a key that is not a shortcut does nothing
  (check-eq? result 'none)
  ;; tab to "No" and press space (Yes is the default button)
  (skia-key w #\tab)
  (skia-key w #\space)
  (check-eq? (wait-result) 'no "Tab moved to No; Space pressed it"))

;; get-text-from-user: type and press Return
(let ([w (open-dialog (lambda () (get-text-from-user "Name" "Your name:" #f "")) "Name")])
  (skia-type w "Grace Hopper")
  (skia-key w #\return)
  (check-equal? (wait-result) "Grace Hopper"))

;; ... and Escape cancels
(let ([w (open-dialog (lambda () (get-text-from-user "Name" "Your name:" #f "x")) "Name")])
  (skia-key w 'escape)
  (check-equal? (wait-result) #f))

;; get-color-from-user (racket/gui's own dialog): OK returns the color
(let ([w (open-dialog (lambda () (get-color-from-user "Pick a color" #f (make-color 10 20 30)))
                      "Choose Color")])
  (skia-key w #\return)
  (define c (wait-result))
  (check-true (is-a? c color%))
  (check-equal? (list (send c red) (send c green) (send c blue)) '(10 20 30)))

;; get-font-from-user (racket/gui's own dialog): pick a face in the list, then OK
(let ([w (open-dialog (lambda () (get-font-from-user "Pick a font" #f normal-control-font)) "Choose Font")])
  (skia-click w 60 30)                   ; the second face in the list of faces
  (skia-key w #\return)
  (define f (wait-result))
  (check-true (is-a? f font%))
  (check-true (string? (send f get-face))))

;; get-file: the platform file selector is racket/gui's path-dialog%
(let* ([dir (make-temporary-directory)]
       [file (build-path dir "notes.txt")])
  (call-with-output-file file (lambda (o) (display "hi" o)))
  (define w (open-dialog (lambda () (get-file "Open a file" #f dir)) "Open File"))
  (skia-type w "notes.txt")
  (skia-key w #\return)
  (define r (wait-result))
  (check-true (path? r))
  (check-equal? (and (path? r) (file-name-from-path r)) (string->path "notes.txt"))
  (delete-directory/files dir))
