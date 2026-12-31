#lang racket/gui

;; Times the operations that our patches change. Each line is a name, a
;; number and its unit, separated by tabs; "compare.rkt" reads them.
;; The argument "times" is accepted because "compare.rkt" passes it for
;; the runs with a control.

(define (report name value unit)
  (printf "~a\t~a\t~a\n" name (/ (round (* value 100.0)) 100.0) unit))

(define (milliseconds thunk)
  (collect-garbage)
  (define start (current-inexact-milliseconds))
  (thunk)
  (- (current-inexact-milliseconds) start))

(define (make-pasteboard n)
  (define pb (new pasteboard%))
  (send pb set-max-undo-history 'forever)
  (define snips (for/list ([i n]) (make-object string-snip% "x")))
  (values pb snips
          (milliseconds
           (lambda ()
             (for ([s (in-list snips)] [i (in-naturals)])
               (send pb insert s (* 10 (modulo i 100)) (* 10 (quotient i 100))))))))

(define n 5000)

(let-values ([(pb snips time) (make-pasteboard n)])
  (report "Pasteboard: insert one item" (/ (* 1000 time) n) "µs")
  (report "Pasteboard: move one item"
          (/ (* 1000 (milliseconds (lambda () (for ([s (in-list snips)]) (send pb move s 1 1))))) n) "µs")
  (report "Pasteboard: raise one item"
          (/ (* 1000 (milliseconds (lambda () (for ([s (in-list (cdr snips))]) (send pb raise s))))) (sub1 n)) "µs")
  ;; Without the patch for 341, this undoes everything
  (report "Pasteboard: first undo" (milliseconds (lambda () (send pb undo))) "ms"))

(let ()
  (define t (new text%))
  (send t set-max-undo-history 'forever)
  (for ([i 2000])
    (send t insert "abc\n" (send t last-position))
    (send t add-undo (lambda () #f)))
  (report "Text: 2000 undo steps"
          (milliseconds (lambda () (for ([i 2000]) (send t undo)))) "ms"))

(let ()
  (define t (new text%))
  (send t insert (apply string-append (for/list ([i 20000]) "The quick brown fox jumps over the dog\n")))
  (report "Text: search 780,000 characters without case"
          (milliseconds (lambda () (send t find-string "Zebra" 'forward 0 'eof #t #f))) "ms")
  (report "Text: search 780,000 characters with case"
          (milliseconds (lambda () (send t find-string "Zebra" 'forward 0 'eof #t #t))) "ms")
  (report "Text: 2000 deletions at the end"
          (milliseconds (lambda ()
                          (for ([i 2000])
                            (define end (send t last-position))
                            (send t delete (sub1 end) end)))) "ms"))

(let ()
  (define-values (pb snips time) (make-pasteboard n))
  (define o (new editor-stream-out-bytes-base%))
  (report "Pasteboard: save 5000 items"
          (milliseconds (lambda ()
                          (define out (make-object editor-stream-out% o))
                          (write-editor-global-header out)
                          (send pb write-to-file out)
                          (write-editor-global-footer out))) "ms"))

(let ()
  (define f (new frame% [label ""]))
  (define panel (new vertical-panel% [parent f] [border 5]))
  (for ([i 100]) (new horizontal-panel% [parent panel] [border 2]))
  (report "Panels: 200 layouts of 100 panels"
          (milliseconds (lambda ()
                          (for ([i 200])
                            (send panel border (modulo i 7))
                            (send f reflow-container)))) "ms"))
