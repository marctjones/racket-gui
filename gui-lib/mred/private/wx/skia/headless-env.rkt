#lang racket/base
;; Require this module *before* racket/gui to run a program on the skia
;; platform's headless host (no windows on screen; see testing.rkt).
(void (putenv "PLT_GUI_BACKEND" "skia"))
(void (putenv "PLT_SKIA_HOST" "headless"))
