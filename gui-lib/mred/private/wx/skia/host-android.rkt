#lang racket/base
;; Android host, over the C functions exported by the NativeActivity shim
;; (racket-mobile/android/host/racket_host.c). The shim implements the same
;; boundary as the iOS shim (RacketHost.m), so this host is the iOS one
;; (host-ios.rkt: one screen, frames composited into it, touch = left button,
;; soft keyboard for editable text, the event queue woken through a pipe) with
;; the Android specifics below:
;;   app_present          BGRA frame -> the ANativeWindow's RGBA buffer (CPU path; the
;;                        GPU path, app_gpu_*, is not implemented yet: app_gpu_available = 0)
;;   app_dark_mode        the system's night mode (Configuration.uiMode)
;;   app_reduce_motion    the animator duration scale is 0 (Settings.Global)
;;   app_gpu_paused       1 while the activity is paused: nothing is rendered then
;; Selected by the-host.rkt when ANDROID_ROOT is set (every Android process has it)
;; or PLT_SKIA_HOST=android.
(require ffi/unsafe
         racket/class
         (prefix-in ios: "host-ios.rkt"))

(provide host%)

(define (ffi name type fail)
  (get-ffi-obj name #f type (lambda () fail)))

(define app-dark-mode (ffi "app_dark_mode" (_fun -> _int) (lambda () 0)))
(define app-reduce-motion (ffi "app_reduce_motion" (_fun -> _int) (lambda () 0)))
(define app-paused (ffi "app_gpu_paused" (_fun -> _int) (lambda () 0)))

(define host%
  (class ios:host%
    (super-new)
    (define/override (dark-mode?) (= 1 (app-dark-mode)))
    (define/override (reduce-motion?) (= 1 (app-reduce-motion)))
    ;; while the activity is paused (in the background) windows are not rendered at all: what
    ;; changes stays dirty and is drawn on resume (the shim shows the last frame meanwhile)
    (define/override (can-render?) (and (super can-render?) (zero? (app-paused))))))
