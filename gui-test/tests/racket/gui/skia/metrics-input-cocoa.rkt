#lang racket/base
;; Input for metrics-scenarios.rkt on macOS: real NSEvents given to an NSWindow
;; (sendEvent:) or posted to the application queue. See metrics-input.rkt.
(require ffi/unsafe
         ffi/unsafe/objc
         (only-in mred/private/wx/cocoa/types _NSString))
(provide ns-window mouse-event key-event send-event! post-event! type-key! click! PAGE-DOWN)

(import-class NSApplication NSEvent)
(define-cstruct _NSPoint ([x _double] [y _double]))
(define-cstruct _NSSize ([width _double] [height _double]))
(define-cstruct _NSRect ([origin _NSPoint] [size _NSSize]))
(define app (tell NSApplication sharedApplication))

(define (ns-window title #:prefix? [prefix? #f])
  (define wins (tell app windows))
  (for/or ([i (in-range (tell #:type _long wins count))])
    (define w (tell wins objectAtIndex: #:type _long i))
    (define t (tell #:type _NSString w title))
    (and t
         (if prefix?
             (and (>= (string-length t) (string-length title)) (equal? (substring t 0 (string-length title)) title))
             (equal? t title))
         (tell #:type _BOOL w isVisible)
         w)))
(define (content-height win)
  (NSSize-height (NSRect-size (tell #:type _NSRect (tell win contentView) frame))))



(define (mouse-event win type x y)
  (tell NSEvent mouseEventWithType: #:type _long type
        location: #:type _NSPoint (make-NSPoint (exact->inexact x) (- (content-height win) y))
        modifierFlags: #:type _long 0
        timestamp: #:type _double 0.0
        windowNumber: #:type _long (tell #:type _long win windowNumber)
        context: #:type _pointer #f
        eventNumber: #:type _long 0
        clickCount: #:type _long 1
        pressure: #:type _float 1.0))
(define (key-event win chars key-code [type 10] [flags 0])
  (tell NSEvent keyEventWithType: #:type _long type
        location: #:type _NSPoint (make-NSPoint 0.0 0.0)
        modifierFlags: #:type _long flags
        timestamp: #:type _double 0.0
        windowNumber: #:type _long (tell #:type _long win windowNumber)
        context: #:type _pointer #f
        characters: #:type _NSString chars
        charactersIgnoringModifiers: #:type _NSString chars
        isARepeat: #:type _BOOL #f
        keyCode: #:type _ushort key-code))
(define (send-event! win e) (tellv win sendEvent: e))
(define (post-event! e) (tellv app postEvent: e atStart: #:type _BOOL #f))
(define (type-key! win c [code 0])
  (define str (if (char? c) (string c) c))
  (send-event! win (key-event win str code))
  (send-event! win (key-event win str code 11)))
;; A native NSButton tracks the mouse in a loop of its own that reads the application queue,
;; so the release is queued first and the press is given to the window.
(define (click! win x y [down 1] [up 2])
  (post-event! (mouse-event win up x y))
  (send-event! win (mouse-event win down x y)))
(define PAGE-DOWN (string (integer->char #xF72D)))
