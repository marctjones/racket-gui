#lang racket/gui
(require rackunit
         "test-editor-admin.rkt")

;; Check details of editors that were found by reading the code

(define-syntax-rule (check-no-error body ...)
  (check-not-exn (lambda () body ... (void))))

;; Notes what a pasteboard asks of its display
(define calls '())
(define admin%
  (class test-editor-admin%
    (super-new)
    (define/override (get-max-view x y w h [full? #f])
      (for ([b (list x y w h)] [v '(0.0 0.0 1000.0 2000.0)])
        (when b (set-box! b v))))
    (define/override (needs-update x y w h)
      (set! calls (cons (list 'update x y w h) calls)))
    (define/override (scroll-to x y w h refresh? bias)
      (set! calls (cons (list 'scroll x y w h bias) calls))
      #t)))

;; A refresh to the end of the display
(let ([pb (new pasteboard%)])
  (send pb set-admin (new admin%))
  (send pb insert (make-object string-snip% "a") 5 5)
  (set! calls '())
  (check-no-error (send pb invalidate-bitmap-cache 1.0 2.0 'display-end 'display-end))
  (check-equal? calls '((update 1.0 2.0 1000.0 1999.0))))

;; The bias of a scroll that waits for the end of an edit sequence
(let ([pb (new pasteboard%)])
  (define s (make-object string-snip% "a"))
  (send pb set-admin (new admin%))
  (send pb insert s 5 5)
  (for ([bias '(start end none)])
    (set! calls '())
    (send pb begin-edit-sequence)
    (send pb scroll-to s 0 0 10 10 #t bias)
    (send pb end-edit-sequence)
    (check-equal? (map last (filter (lambda (c) (eq? 'scroll (first c))) calls)) (list bias))))

;; Pages after the first don't draw into the margins
(let ([pb (new pasteboard%)])
  (define areas '())
  (define snip%/log
    (class string-snip%
      (super-make-object "a")
      (define/override (draw dc x y left top right bottom dx dy caret)
        (set! areas (cons (list left top right bottom) areas)))))
  (send pb set-admin (new test-editor-admin%))
  (send pb insert (new snip%/log) 0 0)
  (send pb insert (new snip%/log) 0 900)
  (define dc (new bitmap-dc% [bitmap (make-bitmap 400 500)]))
  (define-values (hm vm) (values (box 0) (box 0)))
  (send (current-ps-setup) get-editor-margin hm vm)
  (define height (- 500 (* 2 (unbox vm))))
  (define width (- 400 (* 2 (unbox hm))))
  (send pb print-to-dc dc 2)
  (check-true (pair? areas))
  (for ([a areas])
    (check-true (<= (- (fourth a) (second a)) height))
    (check-true (<= (- (third a) (first a)) width))))
