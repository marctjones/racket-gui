#lang racket/base
;; WebGPU canvases ('webgpu style, get-webgpu-context; wx/skia/webgpu.rkt and the racket-webgpu package). Skipped when
;; the `webgpu` collection (racket-webgpu/webgpu-lib, run with -S) or a GPU adapter is not available.
;; The real checks are in webgpu-test-body.rkt, which requires webgpu directly.
(require "harness.rkt" racket/class racket/gui/base rackunit)
(cond
  [(not (with-handlers ([void (lambda (e) #f)]) (dynamic-require 'webgpu/canvas #f) #t))
   (printf "webgpu-test: the webgpu collection is not available (run with -S racket-webgpu/webgpu-lib); skipped\n")]
  [else (dynamic-require (build-path (let-values ([(d n dir?) (split-path (variable-reference->module-source (#%variable-reference)))]) d)
                                     "webgpu-test-body.rkt") #f)])
