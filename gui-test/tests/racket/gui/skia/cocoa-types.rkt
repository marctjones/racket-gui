#lang racket/base
;; The mred/private/wx/cocoa/types names that the macOS-only tests use, loaded only on
;; macOS (that module loads Cocoa), so that those tests do nothing elsewhere instead of
;; failing to load.
(define-syntax-rule (lazy name ...)
  (begin
    (provide name ...)
    (define name (and (eq? (system-type) 'macosx)
                      (dynamic-require 'mred/private/wx/cocoa/types 'name)))
    ...))
(lazy _NSString _NSPoint make-NSPoint _NSSize make-NSSize _NSUInteger _NSRange make-NSRange
      _NSRect NSRect-origin NSRect-size NSPoint-x NSSize-width)
