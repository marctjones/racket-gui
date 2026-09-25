#lang racket/base
;; Drives the macOS host through AppKit itself: real NSEvents are posted to a
;; visible window. Opens a window on screen, so it runs only when
;; PLT_SKIA_LIVE=1 (and only on macOS); otherwise it does nothing.
(require "live-env.rkt")
(require racket/class
         racket/gui/base
         racket/runtime-path
         rackunit)

(define-runtime-path post-module "live-cocoa-post.rkt")

(when (and (getenv "PLT_SKIA_LIVE") (eq? (system-type) 'macosx))
  (define f (new frame% [label "Live Cocoa"] [width 300] [height 200]))
  (define msg (new message% [parent f] [label "not clicked"] [auto-resize #t]))
  (define btn (new button% [parent f] [label "Press"]
                   [callback (lambda (b e) (send msg set-label "clicked!"))]))
  (define txt (new text-field% [parent f] [label "Name:"]))
  (send f show #t)
  (define (pump) (let loop ([idle 0])
                   (cond [(yield) (loop 0)]
                         [(< idle 25) (sleep 0.02) (loop (add1 idle))]
                         [else (void)])))
  (pump)
  ((dynamic-require post-module 'post-click-and-type) btn txt pump)
  (check-equal? (send msg get-label) "clicked!")
  (check-equal? (send txt get-value) "Racket")
  (send f show #f))
