#lang racket/gui
(require rackunit)

;; Check that a new cursor of an editor is used without a mouse event

(define f (new frame% [label "Cursor"]))
(define used '())
(define c (new editor-canvas% [parent f] [min-width 200] [min-height 100]))

;; Notes the cursors that the canvas gets from the editor
(define (noting %)
  (class %
    (super-new)
    (define/override (adjust-cursor event)
      (define c (super adjust-cursor event))
      (set! used (cons c used))
      c)))

(define (wait)
  (sleep/yield 0.2))

(for ([class (list text% pasteboard%)])
  (define e (new (noting class)))
  (send c set-editor e)
  (send f reflow-container)
  (wait)
  (set! used '())
  (define watch (make-object cursor% 'watch))
  (send e set-cursor watch)
  (send e set-cursor watch)
  (wait)
  (check-equal? used (list watch) "once for several changes")
  ;; and again
  (set! used '())
  (define cross (make-object cursor% 'cross))
  (send e set-cursor cross)
  (wait)
  (check-equal? used (list cross)))

;; An editor that is taken out before the update
(let ([t (send c get-editor)])
  (send t set-cursor (make-object cursor% 'watch))
  (send c set-editor #f)
  (wait))
