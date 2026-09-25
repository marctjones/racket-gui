#lang racket/base
;; Require this module *before* racket/gui to run a program on the skia
;; platform's headless host (no windows on screen; see testing.rkt).
(void (putenv "PLT_GUI_BACKEND" "skia"))
(void (putenv "PLT_SKIA_HOST" "headless"))
;; PLT_SKIA_TEST_HOST=gtk runs the same (host-agnostic) tests on the GTK host instead
(let ([h (getenv "PLT_SKIA_TEST_HOST")])
  (when (member h '("gtk"))
    (void (putenv "PLT_SKIA_HOST" h))))
