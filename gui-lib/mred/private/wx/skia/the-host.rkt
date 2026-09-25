#lang racket/base
;; Picks the host implementation (see host.rkt) once per process.
(require racket/class
         racket/runtime-path
         (for-syntax racket/base))

(provide (protect-out the-host
                      host-kind))

(define-runtime-module-path-index headless-lib "host-headless.rkt")
(define-runtime-module-path-index cocoa-lib "host-cocoa.rkt")
(define-runtime-module-path-index ios-lib "host-ios.rkt")

(define host-kind
  (let ([env (getenv "PLT_SKIA_HOST")])
    (cond
      [(and env (member env '("headless" "cocoa" "ios"))) (string->symbol env)]
      [(eq? (system-type 'os*) 'ios) 'ios]
      [(eq? (system-type) 'macosx) 'cocoa]
      [else 'headless])))

(define the-host
  (new (dynamic-require (case host-kind
                          [(cocoa) cocoa-lib]
                          [(ios) ios-lib]
                          [else headless-lib])
                        'host%)))
