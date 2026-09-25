#lang racket/base
;; Sends NSEvents to a window through AppKit (used by live-cocoa-test.rkt).
;; Events are given to the NSWindow's `sendEvent:` so that the test does not
;; depend on the application being frontmost (macOS may refuse to activate a
;; process started from a terminal).
(require racket/class ffi/unsafe ffi/unsafe/objc
         mred/private/wx/cocoa/types)
(provide post-click-and-type)

(import-class NSApplication NSEvent)

(define (post-click-and-type btn txt pump)
  (define app (tell NSApplication sharedApplication))
  (define wins (tell app windows))
  (define win (for/or ([i (in-range (tell #:type _NSUInteger wins count))])
                (define w (tell wins objectAtIndex: #:type _NSUInteger i))
                (and (equal? (tell #:type _NSString w title)
                             (send (send btn get-top-level-window) get-label))
                     w)))
  (define wnum (tell #:type _NSInteger win windowNumber))
  (define content-h (NSSize-height (NSRect-size (tell #:type _NSRect (tell win contentView) frame))))
  (define-values (sx sy) (send btn client->screen (quotient (send btn get-width) 2)
                               (quotient (send btn get-height) 2)))
  (define-values (fx fy) (send (send btn get-top-level-window) client->screen 0 0))
  (define bx (- sx fx))
  (define by (- sy fy))
  (define (post-mouse type x y)
    (tellv win sendEvent: (tell NSEvent mouseEventWithType: #:type _NSUInteger type
                                location: #:type _NSPoint (make-NSPoint x (- content-h y))
                                modifierFlags: #:type _NSUInteger 0
                                timestamp: #:type _double 0.0
                                windowNumber: #:type _NSInteger wnum
                                context: #:type _pointer #f
                                eventNumber: #:type _NSInteger 0
                                clickCount: #:type _NSInteger 1
                                pressure: #:type _float 1.0)))
  (post-mouse 1 bx by)
  (post-mouse 2 bx by)
  (pump)
  (send txt focus)
  (pump)
  (for ([c (in-string "Racket")])
    (tellv win sendEvent: (tell NSEvent keyEventWithType: #:type _NSUInteger 10
                                location: #:type _NSPoint (make-NSPoint 0 0)
                                modifierFlags: #:type _NSUInteger 0
                                timestamp: #:type _double 0.0
                                windowNumber: #:type _NSInteger wnum
                                context: #:type _pointer #f
                                characters: #:type _NSString (string c)
                                charactersIgnoringModifiers: #:type _NSString (string c)
                                isARepeat: #:type _BOOL #f
                                keyCode: #:type _ushort 0)))
  (pump))
