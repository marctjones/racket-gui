#lang racket/base
;; Selects the skia platform with the OS host (for live-cocoa-test.rkt), on
;; racket/draw's Skia backend unless PLT_DRAW_BACKEND says otherwise.
(require "test-env.rkt")
(void (putenv "PLT_GUI_BACKEND" "skia"))
