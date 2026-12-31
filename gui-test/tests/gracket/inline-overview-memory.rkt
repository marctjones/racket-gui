#lang racket/base
(require racket/class
         racket/gui/base
         racket/file
         framework
         (only-in framework/private/text-inline-overview get-primary-bmp)
         rackunit)

;; Check that the bitmaps of the inline overview
;; are made only when the overview is shown

(define file (make-temporary-file))
(with-output-to-file file #:exists 'truncate
  (lambda () (for ([i 200]) (write-string "some text\n"))))

(define t (new (text:inline-overview-mixin text:basic%)))
(define (bitmaps?) (and (send t get-primary-bmp) #t))
(define (change-style)
  (define s (send (send t get-style-list) find-named-style "Standard"))
  (define d (new style-delta%))
  (send s get-delta d)
  (send d set-delta 'change-size (+ 10 (random 10)))
  (send s set-delta d)
  (sleep/yield 0.2))

(check-false (bitmaps?))
(check-true (send t load-file file 'text))
(check-false (bitmaps?))
(change-style)
(check-false (bitmaps?))

(send t set-inline-overview-enabled? #t)
(check-true (bitmaps?))
(check >= (send (send t get-primary-bmp) get-height) 200)
(change-style)
(check-true (bitmaps?))
(check-true (send t load-file file 'text))
(check-true (bitmaps?))
(send t set-inline-overview-enabled? #f)
(check-false (bitmaps?))
(delete-file file)
(exit)
