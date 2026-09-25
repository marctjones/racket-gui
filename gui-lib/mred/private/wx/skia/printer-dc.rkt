#lang racket/base
;; There is no print system behind the skia platform yet. A printer-dc%
;; records its pages (like gtk/printer-dc.rkt) and, at `end-doc`, replays them
;; into a PDF file in the temporary directory, whose path is logged on the
;; 'racket/gui topic. `can-show-print-setup?` is #f. See SKIA.md.
(require racket/class
         (only-in racket/draw pdf-dc% bitmap%)
         (only-in racket/draw/private/dc dc-mixin)
         (only-in racket/draw/private/bitmap-dc bitmap-dc-backend%)
         (only-in racket/draw/private/record-dc record-dc-mixin get-recorded-command reset-recording)
         (only-in racket/file make-temporary-file))

(provide (protect-out printer-dc%))

(define PAGE-W 612.0) ; US letter, points, minus 36pt margins
(define PAGE-H 792.0)
(define MARGIN 36.0)

(define printer-dc%
  (class (record-dc-mixin (dc-mixin bitmap-dc-backend%))
    (init [parent #f])

    (super-make-object (make-object bitmap% 1 1))

    (inherit get-recorded-command
             reset-recording)

    (define pages null)
    (define/override (end-page)
      (set! pages (cons (get-recorded-command) pages))
      (reset-recording))

    (define/override (get-size)
      (values (- PAGE-W (* 2 MARGIN)) (- PAGE-H (* 2 MARGIN))))

    (define/override (end-doc)
      (define path (make-temporary-file "racket-print-~a.pdf"))
      (define pdf (new pdf-dc% [interactive #f] [output path]
                       [width PAGE-W] [height PAGE-H]))
      (send pdf start-doc "printing")
      (for ([p (in-list (reverse pages))])
        (send pdf start-page)
        (send pdf set-origin MARGIN MARGIN)
        (p pdf)
        (send pdf end-page))
      (send pdf end-doc)
      (log-message (current-logger) 'info 'racket/gui
                   (format "printer-dc%: document written to ~a" path)
                   #f)
      (void))))
