#lang racket/base
;; Short, optional animations (menu fade in/out, dialog appear/disappear).
;;
;; On by default unless the system's Reduce Motion setting is on (read-only: the host's
;; `reduce-motion?`; a host without a display, such as the headless one, says yes);
;; PLT_SKIA_ANIMATIONS=0/1 overrides (the tests set 0 unless they measure animations).
;; An animation runs in a Racket thread of its own and only changes what is drawn: input is
;; never held back while it runs (a menu that fades out has already given up the input; a
;; dialog that fades in takes its input at once).
(require racket/class
         "the-host.rkt"
         "theme.rkt")

(provide (protect-out animations-on?
                      animate!
                      MENU-IN-MS MENU-OUT-MS DIALOG-IN-MS DIALOG-OUT-MS))

;; durations are motion tokens (tokens.rkt); Reduce Motion turns animations off (below)
(define MENU-IN-MS (M 'motion-menu-in))
(define MENU-OUT-MS (M 'motion-menu-out))
(define DIALOG-IN-MS (M 'motion-dialog-in))
(define DIALOG-OUT-MS (M 'motion-dialog-out))

(define on?
  (let ([v (getenv "PLT_SKIA_ANIMATIONS")])
    (cond
      [(equal? v "0") #f]
      [(equal? v "1") #t]
      [else (not (and (object-method-arity-includes? the-host 'reduce-motion? 0)
                      (send the-host reduce-motion?)))])))
(define (animations-on?) on?)

;; Runs (step t) with t going from 0.0 to 1.0 (eased) over `ms`, about 60 times a second,
;; then (done). `key` identifies what is animated: a new animation of the same key stops
;; the previous one (without calling its `done`). Returns immediately.
(define running (make-weak-hasheq))
(define (animate! key ms step [done void])
  (define old (hash-ref running key #f))
  (when old (kill-thread old))
  (define start (current-inexact-milliseconds))
  (define th
    (thread
     (lambda ()
       (let loop ()
         (define t (min 1.0 (/ (- (current-inexact-milliseconds) start) ms)))
         (step (ease t))
         (cond
           [(< t 1.0) (sleep 1/60) (loop)]
           [else
            (hash-remove! running key)
            (done)])))))
  (hash-set! running key th)
  th)

;; ease-out cubic
(define (ease t) (- 1.0 (expt (- 1.0 t) 3)))
