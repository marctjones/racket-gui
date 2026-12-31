#lang racket/base
;; `racket/gui/base` is for programs that keep their dependencies small,
;; so it must not load all of `racket`

(module test racket/base
  (parameterize ([current-namespace (make-base-empty-namespace)])
    (dynamic-require 'racket/gui/base (void))
    (when (module-declared? 'racket #f)
      (error 'base-dependencies "racket/gui/base loads racket"))))
