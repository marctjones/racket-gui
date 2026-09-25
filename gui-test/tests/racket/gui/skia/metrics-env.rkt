#lang racket/base
;; For metrics-test.rkt: turns on PLT_SKIA_METRICS (into a fresh temporary file)
;; before racket/gui is instantiated.
(require racket/file)
(provide metrics-file)
(define metrics-file (make-temporary-file "skia-metrics-~a.jsonl"))
(void (putenv "PLT_SKIA_METRICS" (path->string metrics-file)))
