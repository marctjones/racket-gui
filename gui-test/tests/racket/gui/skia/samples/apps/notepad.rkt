#lang racket/gui
;; the racket/gui guide's editor example: a frame with a menu bar, a text% in an editor-canvas%
(define f (new frame% [label "Simple Edit"] [width 300] [height 200]))
(define c (new editor-canvas% [parent f]))
(define t (new text%))
(send c set-editor t)
(define mb (new menu-bar% [parent f]))
(define m-edit (new menu% [label "&Edit"] [parent mb]))
(define m-font (new menu% [label "&Font"] [parent mb]))
(append-editor-operation-menu-items m-edit #f)
(append-editor-font-menu-items m-font)
(send t set-max-undo-history 100)
(send t insert "Hello, Skia!\nA second line of text in a real text%.")
(send f show #t)
