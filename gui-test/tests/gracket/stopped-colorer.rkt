#lang racket/base
(require racket/class
         racket/gui/base
         syntax-color/racket-lexer
         framework
         rackunit)

;; Check that settings for colors and spelling don't
;; disturb an editor whose colorer isn't running

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

(define (color-at t pos)
  (define c (send (send (send t find-snip pos 'after) get-style) get-foreground))
  (list (send c red) (send c green) (send c blue)))
(define (pump) (for ([i 10]) (sleep/yield 0.01)))

(define red (send (new style-delta%) set-delta-foreground "red"))

;; Never started
(define plain (new color:text%))
(send plain insert "hello")
(send plain change-style red 0 5)
(check-equal? (color-at plain 0) '(255 0 0))
(preferences:set 'framework:coloring-active #f)
(pump)
(check-equal? (color-at plain 0) '(255 0 0))
(check-not-exn (lambda () (preferences:set 'framework:coloring-active #t)))
(pump)
(check-equal? (color-at plain 0) '(255 0 0))
(check-true (send plain is-stopped?))

(for ([v (in-list '(#t #f))])
  (check-not-exn (lambda () (send plain set-spell-check-strings v)))
  (check-equal? (send plain get-spell-check-strings) v)
  (check-not-exn (lambda () (send plain set-spell-check-text v)))
  (check-equal? (send plain get-spell-check-text) v))
(check-not-exn (lambda () (send plain set-spell-current-dict "no-such-dictionary")))
(check-equal? (send plain get-spell-current-dict) "no-such-dictionary")
(check-true (send plain is-stopped?))

;; Started: a style for everything, so that the colors tell if it ran
(define (start t)
  (send t start-colorer (lambda (type) "blue style") racket-lexer '((|(| |)|))))
(define (make-colored)
  (define t (new color:text%))
  (define blue (send (send t get-style-list) new-named-style "blue style"
                     (send (send t get-style-list) find-named-style "Standard")))
  (send blue set-delta (send (new style-delta%) set-delta-foreground "blue"))
  (send t insert "(hello)")
  t)
(define colored (make-colored))
(start colored)
(send colored freeze-colorer)
(send colored thaw-colorer)
(check-equal? (color-at colored 1) '(0 0 255))
(preferences:set 'framework:coloring-active #f)
(pump)
(check-not-equal? (color-at colored 1) '(0 0 255))
(preferences:set 'framework:coloring-active #t)
(send colored freeze-colorer)
(send colored thaw-colorer)
(check-equal? (color-at colored 1) '(0 0 255))

;; Started after the preference changed
(define later (make-colored))
(preferences:set 'framework:coloring-active #f)
(preferences:set 'framework:coloring-active #t)
(start later)
(send later freeze-colorer)
(send later thaw-colorer)
(check-equal? (color-at later 1) '(0 0 255))
