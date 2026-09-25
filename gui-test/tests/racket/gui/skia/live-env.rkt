#lang racket/base
;; Selects the skia platform with the OS host (for live-cocoa-test.rkt).
(void (putenv "PLT_GUI_BACKEND" "skia"))
