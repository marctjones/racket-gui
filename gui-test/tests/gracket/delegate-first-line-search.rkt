#lang racket/base
(require racket/class
         racket/gui/base
         framework
         rackunit)

;; Check details of the overview, the first line, ASCII art and searching

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

(define (delta color)
  (define d (new style-delta%))
  (send d set-delta-foreground color)
  d)
(define (reds t)
  (for/list ([i (send t last-position)])
    (send (send (send (send t find-snip (+ i 1) 'before) get-style) get-foreground) red)))

;; ---- overview
(let ([t (new (text:delegate-mixin text:basic%))])
  (send t insert "hello world\tabc")
  (send t set-delegate (new text:basic%))
  (define d (send t get-delegate))
  (check-true (send d is-locked?))

  ;; the snips can be copied
  (let loop ([s (send d find-first-snip)])
    (when s
      (define c (send s copy))
      (check-pred object? c)
      (when (object? c)
        (check-eq? (send c get-style) (send s get-style))
        (check-equal? (send c get-text 0 100) (send s get-text 0 100)))
      (loop (send s next))))
  (define copy (with-handlers ([exn:fail? (lambda (x) #f)]) (send d copy-self)))
  (check-equal? (and copy (send copy get-text)) "hello world\tabc")

  ;; styles are the same as in the text, and the overview is still locked
  (send t change-style (delta "red") 0 5)
  (check-true (send d is-locked?))
  (check-equal? (reds d) (reds t))
  (send t change-style (make-object style-delta% 'change-bold) 2 12)
  (check-equal? (reds d) (reds t))
  (check-equal? (send d get-text) (send t get-text))
  (check-true (send d is-locked?)))

;; ---- first line
(let ()
  (define scrolls '())
  (define f (new frame% [label "first line"] [width 300] [height 200]))
  (define t (new (class (text:first-line-mixin text:basic%)
                   (define/override (is-special-first-line? l) #t)
                   (super-new))))
  (define c (new editor-canvas% [parent f] [editor t]))
  (send t insert (apply string-append (for/list ([i 100]) "line\n")))
  (send t highlight-first-line #t)
  (send f show #t)
  (sleep/yield 0.2)
  (define (scrolled)
    (define y (box 0))
    (send (send t get-admin) get-view #f y #f #f)
    (unbox y))
  ;; scroll without drawing, so nothing else looks at the position
  (define (click)
    (send t on-event (new mouse-event% [event-type 'left-down] [x 5] [y 2]))
    (send t on-event (new mouse-event% [event-type 'left-up] [x 5] [y 2])))
  (send t scroll-to-position 300)
  (check > (scrolled) 0)
  (click)
  (check-equal? (scrolled) 0)
  (check-not-exn (lambda ()
                   (send (new (text:first-line-mixin text:basic%)) on-event
                         (new mouse-event% [event-type 'left-up] [x 5] [y 2]))))
  (send f show #f))

;; ---- ASCII art: Return
(define (text-after-return enlarge? str pos)
  (define t (new (text:ascii-art-enlarge-boxes-mixin text:keymap%)))
  (define f (new frame% [label "ASCII art"] [width 200] [height 200]))
  (void (new editor-canvas% [parent f] [editor t]))
  (send f show #t)
  (sleep/yield 0.2)
  (send t set-ascii-art-enlarge enlarge?)
  (send t insert str)
  (send t set-position pos)
  (send t on-char (new key-event% [key-code #\return]))
  (send f show #f)
  (list (send t get-text) (send t get-start-position)))
(check-equal? (text-after-return #f "abc" 3) '("abc\n" 4))
(check-equal? (text-after-return #t "abc" 3) '("abc\n" 4))
(check-equal? (text-after-return #t "abc\ndef" 1) '("a\nbc\ndef" 2))
(check-equal? (car (text-after-return #t "╔═╗\n║x║\n╚═╝\n" 5)) "╔═╗\n║x║\n║ ║\n╚═╝\n")

;; ---- searching backwards from an embedded editor
(let ()
  (define f (new frame:searchable% [width 500] [height 400]))
  (send f show #t)
  (define t (send f get-editor))
  (send f set-text-to-search t)
  (define in (new (text:searching-embedded-mixin text:basic%)))
  (send in insert "zz")
  (send t insert "aa")
  (send t insert (new editor-snip% [editor in]))
  (send t insert "bb needle bb needle cc")
  (send f unhide-search #t)
  (sleep/yield 0.2)
  (define (editors w)
    (cond
      [(is-a? w editor-canvas%) (list (send w get-editor))]
      [(is-a? w area-container<%>) (apply append (map editors (send w get-children)))]
      [else '()]))
  (define find-edit (for/first ([e (in-list (editors f))] #:unless (eq? e t)) e))
  (send find-edit erase)
  (send find-edit insert "needle")
  (sleep/yield 0.4)
  (send t set-position 0)
  (send t set-caret-owner (send t find-snip 3 'before))
  (send in set-position 0)
  (send f search 'backward)
  (check-equal? (send t get-start-position) (+ 3 13))
  (check-equal? (send t get-end-position) (+ 3 13 6))
  (send f show #f))
(exit)
