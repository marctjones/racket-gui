#lang racket/gui
(require rackunit)

;; Check that a wrapped editor counts no blank line at the end that isn't in
;; the text, by comparing with an editor that got the same text at once

(define f (new frame% [label "Last line"]))
(define c (new editor-canvas% [parent f]))
(define fresh-c (new editor-canvas% [parent f]))

(define (show canvas text%)
  (define t (new text%))
  (send canvas set-editor t)
  t)
(define (height t)
  (define h (box 0))
  (send t get-extent #f h)
  (unbox h))
(define (paragraphs str) (for/sum ([ch str]) (if (char=? ch #\newline) 1 0)))

(let ([t (show c text%)])
  (send t set-max-width 30)
  (send t insert "hello\t\t ")
  (send t last-line)
  (send t set-max-width 31)
  (send t last-line)
  (send t delete 7 8)
  (define fresh (show fresh-c text%))
  (send fresh set-max-width 31)
  (send fresh insert "hello\t\t")
  (check-equal? (send t last-paragraph) 0)
  (check-equal? (height t) (height fresh))
  (send t insert "Q" 7)
  (check-equal? (send t last-paragraph) 0)
  (send t insert "\n" 8)
  (check-equal? (send t last-paragraph) 1))

;; Random changes
(define strs '#("a" " " "hello" "\t" "\n" "wide words here" "\t\t " "x\ny"))
(for ([seed 40])
  (random-seed seed)
  (define t (show c text%))
  (for ([i 60])
    (define len (send t last-position))
    (case (random 5)
      [(0 1) (send t insert (vector-ref strs (random (vector-length strs))) (random (add1 len)))]
      [(2) (send t insert (vector-ref strs (random (vector-length strs))) len)]
      [(3) (define start (random (add1 len)))
           (send t delete start (+ start (random (add1 (min 5 (- len start))))))]
      [else (send t set-max-width (+ 20 (random 60)))])
    (send t last-line)
    (define str (send t get-text))
    (unless (= (send t last-paragraph) (paragraphs str))
      (fail (format "seed ~a, step ~a: ~a paragraphs in ~s" seed i (send t last-paragraph) str)))))
