#lang racket/gui
(require rackunit
         ffi/unsafe)

;; Check that data on the Windows clipboard whose size is wrong, or that is
;; in an unusual form, doesn't cause a read outside of the data or leave
;; the clipboard open

(define CF_DIB 8)
(define CF_UNICODETEXT 13)
(define CF_DIBV5 17)

(define (user32 name type) (get-ffi-obj name (ffi-lib "user32") type))
(define (kernel32 name type) (get-ffi-obj name (ffi-lib "kernel32") type))

(define (open-clipboard) ((user32 "OpenClipboard" (_fun _pointer -> _bool)) #f))
(define (close-clipboard) ((user32 "CloseClipboard" (_fun -> _bool))))

;; Puts data there as another program would
(define (put-data format data)
  (define handle ((kernel32 "GlobalAlloc" (_fun _uint32 _size -> _pointer)) #x42 (bytes-length data)))
  (memcpy ((kernel32 "GlobalLock" (_fun _pointer -> _pointer)) handle) data (bytes-length data))
  ((kernel32 "GlobalUnlock" (_fun _pointer -> _bool)) handle)
  (check-true (open-clipboard))
  ((user32 "EmptyClipboard" (_fun -> _bool)))
  ((user32 "SetClipboardData" (_fun _uint32 _pointer -> _pointer)) format handle)
  (close-clipboard))

(define (check-free what)
  (check-true (and (open-clipboard) (close-clipboard)) what))

(define (int n [size 4]) (integer->integer-bytes n size #t))
(define (dib w h bits pixels #:header [header 40] #:compression [compression 0] #:colors [colors 0])
  (bytes-append (int header) (int w) (int h) (int 1 2) (int bits 2) (int compression)
                (int 0) (int 0) (int 0) (int colors) (int 0)
                (make-bytes (max 0 (- header 40)) 0)
                pixels))

(define (paste) (send the-clipboard get-clipboard-bitmap 0))
(define (row bm y)
  (define bstr (make-bytes 4))
  (send bm get-argb-pixels 0 y 1 1 bstr)
  (cdr (bytes->list bstr)))

(when (eq? (system-type) 'windows)
  (define red (bytes 0 0 255 255))   ; blue, green, red, alpha
  (define blue (bytes 255 0 0 255))
  (define (lines . colors) (apply bytes-append (for*/list ([c colors] [i 20]) c)))
  (define two-colors (apply lines (append (for/list ([i 10]) red) (for/list ([i 10]) blue))))

  (for ([format (list CF_DIB CF_DIBV5)] [header '(40 124)])
    ;; Good images, from the bottom up and from the top down
    (put-data format (dib 20 20 32 two-colors #:header header))
    (let ([bm (paste)])
      (check-equal? (list (send bm get-width) (send bm get-height)) '(20 20))
      (check-equal? (row bm 0) '(0 0 255))
      (check-equal? (row bm 19) '(255 0 0)))
    (check-free "after a good image")
    (put-data format (dib 20 -20 32 two-colors #:header header))
    (let ([bm (paste)])
      (check-equal? (list (send bm get-width) (send bm get-height)) '(20 20))
      (check-equal? (row bm 0) '(255 0 0))
      (check-equal? (row bm 19) '(0 0 255)))
    (check-free "after a top-down image")
    ;; Bad ones
    (for ([data (list (dib 6000 6000 32 (make-bytes 64 1) #:header header)
                      (dib 20 21 32 two-colors #:header header)
                      (dib -20 20 32 two-colors #:header header)
                      (dib 0 0 32 two-colors #:header header)
                      (dib 20 20 32 two-colors #:header header #:colors #x7FFFFFF)
                      (dib 20 20 32 two-colors #:header header #:compression 5)
                      (bytes 40 0 0 0))])
      (put-data format data)
      (define result (with-handlers ([exn:fail? exn-message]) (paste)))
      ;; Windows itself may offer another form of the image, so there can be a bitmap
      (check-true (or (not result) (is-a? result bitmap%)) (~a result))
      (check-free "after a bad image")))

  ;; Color masks in a large header, and also after it
  (for ([masks (list #"" (make-bytes 12 255))])
    (put-data CF_DIBV5 (dib 20 20 32 (bytes-append masks two-colors) #:header 124 #:compression 3))
    (let ([bm (paste)])
      (check-equal? (row bm 0) '(0 0 255))
      (check-equal? (row bm 19) '(255 0 0)))
    (check-free "after an image with masks"))

  ;; Text without an end mark; the block may be a little larger than asked for
  (define text (make-string 1000 #\x))
  (put-data CF_UNICODETEXT (apply bytes-append (for/list ([c text]) (int (char->integer c) 2))))
  ;; Windows may put an end mark in place of the last character
  (check-true (string-prefix? (send the-clipboard get-clipboard-string 0) (substring text 1)))
  (check-free "after text")

  ;; Clients that have nothing to give
  (define (client type data)
    (new (class clipboard-client%
           (super-new)
           (inherit add-type)
           (add-type type)
           (define/override (get-data t) data))))
  (for* ([type '("TEXT" "RacketTestData")] [data (list #f #"" "")])
    (send the-clipboard set-clipboard-client (client type data) 0)
    (check-equal? (send the-clipboard get-clipboard-string 0) "")
    (check-free "after a client"))
  (send the-clipboard set-clipboard-string "back to normal" 0)
  (check-equal? (send the-clipboard get-clipboard-string 0) "back to normal"))
