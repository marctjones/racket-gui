#lang racket/base
;; The configuration the tests target: the skia GUI platform on racket/draw's
;; Skia backend. PLT_DRAW_BACKEND=native (set before running) tests the skia
;; platform on racket/draw's Cairo backend instead.
;;
;; Programs under test (the framework, DrRacket, slideshow) write
;; preferences: keep them in a private home directory, not the user's.
(require racket/file)

;; no animations in tests unless a test measures them (anim-test.rkt)
(unless (getenv "PLT_SKIA_ANIMATIONS")
  (void (putenv "PLT_SKIA_ANIMATIONS" "0")))

(unless (getenv "PLT_DRAW_BACKEND")
  (void (putenv "PLT_DRAW_BACKEND" "skia")))

(unless (getenv "PLT_SKIA_TEST_KEEP_HOME")
  (void (putenv "PLTADDONDIR" (path->string (find-system-path 'addon-dir))))
  (void (putenv "PLTUSERHOME" (path->string (make-temporary-directory "skia-test-home-~a")))))
