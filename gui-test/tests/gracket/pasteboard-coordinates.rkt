#lang racket/gui
(require rackunit
         "test-editor-admin.rkt")

;; Check the coordinates that a pasteboard gives to the snip that owns the
;; caret, for key and mouse events, and to blink the caret

(define calls '())
(define (note! what . args)
  (set! calls (cons (cons what args) calls)))

(define snip%/log
  (class snip%
    (super-new)
    (inherit set-flags get-flags set-snipclass)
    (set-flags (cons 'handles-events (get-flags)))
    (set-snipclass (new snip-class%))
    (define/override (get-extent dc x y [w #f] [h #f] [d #f] [s #f] [l #f] [r #f])
      (for ([b (list w h)]) (when b (set-box! b 20.0)))
      (for ([b (list d s l r)]) (when b (set-box! b 0.0))))
    (define/override (own-caret on?) (void))
    (define/override (blink-caret dc x y) (note! 'blink x y))
    (define/override (on-char dc x y editorx editory e) (note! 'char x y editorx editory))
    (define/override (on-event dc x y editorx editory e) (note! 'event x y editorx editory))))

(define pb (new pasteboard%))
(define s (new snip%/log))
(send pb set-admin (new test-editor-admin%)) ; offset of 1 in each direction
(send pb insert s 30 70)
(send pb set-caret-owner s)

(send pb blink-caret)
(check-equal? calls '((blink 29.0 69.0)))

(set! calls '())
(send pb on-char (new key-event% [key-code #\a] [x 3] [y 4]))
(check-equal? calls '((char 29.0 69.0 30 70)))

(set! calls '())
(send pb on-event (new mouse-event% [event-type 'left-down] [x 35] [y 75]))
(check-equal? calls '((event 29.0 69.0 30 70)))
