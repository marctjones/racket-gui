#lang racket/base
;; The configuration the tests target: the skia GUI platform on racket/draw's
;; Skia backend. PLT_DRAW_BACKEND=native (set before running) tests the skia
;; platform on racket/draw's Cairo backend instead.
(unless (getenv "PLT_DRAW_BACKEND")
  (void (putenv "PLT_DRAW_BACKEND" "skia")))
