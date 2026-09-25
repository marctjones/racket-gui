#lang racket/base
;; Selects the skia platform with the OS host (for live-cocoa-test.rkt), on
;; racket/draw's Skia backend unless PLT_DRAW_BACKEND says otherwise.
(require "test-env.rkt")
(void (putenv "PLT_GUI_BACKEND" "skia"))
;; never take the focus from the user: no activation, windows are not made key
(void (putenv "PLT_SKIA_NO_ACTIVATE" "1"))
