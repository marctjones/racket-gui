#lang racket/base
(require racket/class
         racket/gui/base
         rackunit)

;; Check that renaming a menu in the menu bar changes that menu, on macOS

(module mac racket/base
  (require ffi/unsafe
           ffi/unsafe/objc)
  (provide menu-titles)
  (import-class NSApplication)
  (define (menu-titles)
    (define mb (tell (tell NSApplication sharedApplication) mainMenu))
    (for/list ([i (in-range 1 (tell #:type _long mb numberOfItems))])
      (tell #:type _NSString (tell (tell mb itemAtIndex: #:type _long i) submenu) title)))
  (define _NSString (make-ctype _id #f
                                (lambda (v) (cast (tell #:type _pointer v UTF8String) _pointer _string/utf-8)))))

(when (eq? (system-type) 'macosx)
  (define menu-titles (dynamic-require `(submod ,(variable-reference->module-source (#%variable-reference)) mac) 'menu-titles))
  (define f (new frame% [label "menus"] [width 200] [height 200]))
  (define mb (new menu-bar% [parent f]))
  (define menus (for/list ([l '("One" "Two" "Three")]) (new menu% [parent mb] [label l])))
  (send f show #t)
  (sleep/yield 1)
  (check-equal? (menu-titles) '("One" "Two" "Three"))
  (send (cadr menus) set-label "New")
  (check-equal? (menu-titles) '("One" "New" "Three"))
  (send f show #f))
