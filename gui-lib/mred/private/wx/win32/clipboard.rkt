#lang racket/base
(require racket/class
         ffi/unsafe
         ffi/unsafe/alloc
         racket/draw/unsafe/bstr
         "../common/queue.rkt"
         "../../lock.rkt"
         "types.rkt"
         "utils.rkt"
         "const.rkt"
         "../../syntax.rkt"
         "wndclass.rkt"
         "hbitmap.rkt"
         "../common/local.rkt")

(provide 
 (protect-out clipboard-driver%
              has-x-selection?))

(define (has-x-selection?) #f)

;; Dummy window to own the clipboard:
(define clipboard-owner-hwnd 
  (CreateWindowExW 0 "PLTFrame" ""
                   WS_POPUP
                   0 0 10 10
                   #f
                   #f
                   hInstance
                   #f))

(define CF_UNICODETEXT      13)
(define CF_BITMAP           2)
(define CF_DIB              8)
(define CF_DIBV5            17)

(define DIB_RGB_COLORS      0)
(define SRCCOPY             #x00CC0020)
(define BI_RGB              0)
(define BI_BITFIELDS        3)

(define-cstruct _BITMAPINFOHEADER
  ([biSize _DWORD]
   [biWidth _LONG]
   [biHeight _LONG]
   [biPlanes _WORD]
   [biBitCount _WORD]
   [biCompression _DWORD]
   [biSizeImage _DWORD]
   [biXPelsPerMeter _LONG]
   [biYPelsPerMeter _LONG]
   [biClrUsed _DWORD]
   [biClrImportant _DWORD]))

(define-cstruct _BITMAPCOREHEADER
  ([bcSize _DWORD]
   [bcWidth _LONG]
   [bcHeight _LONG]
   [bcPlanes _WORD]
   [bcBitCount _WORD]))

(define-user32 GetClipboardOwner (_wfun -> _HWND))
(define-user32 OpenClipboard (_wfun _HWND -> _BOOL))
(define-user32 CloseClipboard (_wfun -> _BOOL))
(define-user32 EmptyClipboard (_wfun -> (r : _BOOL) -> (unless r (failed 'EmptyClipboard))))

(define-user32 RegisterClipboardFormatW (_wfun _string/utf-16 -> (r : _UINT)
                                               -> (if (zero? r)
                                                      (failed 'RegisterClipboardFormatW)
                                                      r)))

(define-kernel32 GlobalFree (_wfun _HANDLE -> (r : _HANDLE)
                                   -> (when r (failed 'GlobalFree)))
  #:wrap (deallocator))
(define-kernel32 GlobalAlloc (_wfun _UINT _SIZE_T -> (r : _HANDLE)
                                    -> (or r (failed 'GlobalAlloc)))
  #:wrap (allocator GlobalFree))

(define-kernel32 GlobalLock (_wfun _HANDLE -> (r : _pointer)
                                   -> (or r (failed 'GlobalLock))))
(define-kernel32 GlobalUnlock (_wfun _HANDLE -> _BOOL))
(define-kernel32 GlobalSize (_wfun _HANDLE -> (r : _SIZE_T)
                                   -> (if (zero? r)
                                          (failed 'GlobalSize)
                                          r)))

(define-user32 SetClipboardData (_wfun _UINT _HANDLE -> (r : _HANDLE)
                                       -> (unless r (failed 'SetClipboardData)))
  ;; SetClipboardData accepts responsibility for the handle:
  #:wrap (deallocator cadr))

(define-user32 GetClipboardData (_wfun _UINT -> _HANDLE))

(define-gdi32 StretchDIBits(_wfun _HDC _int _int _int _int _int _int _int _int
                                  _pointer _BITMAPINFOHEADER-pointer _UINT _DWORD
                                  -> _int))

(define GHND #x0042)

(defclass clipboard-driver% object%
  (init x-selection?) ; always #f

  (define client #f)
  (define counter -1)

  (define/public (clear-client)
    ;; called in event-pump thread
    (set! client #f))

  (define/public (get-client) 
    (and client
         (if (ptr-equal? clipboard-owner-hwnd
                         (GetClipboardOwner))
             client
             (let ([c client])
               (set! client #f)
               (drop-client c)
               #f))))

  (define/private (drop-client c)
    (queue-event (send c get-client-eventspace)
                 (lambda ()
                   (send c on-replaced))))

  (define/public (set-client c types)
    (let* ([type-ids (for/list ([t (in-list types)])
                       (if (string=? t "TEXT")
                           CF_UNICODETEXT
                           (RegisterClipboardFormatW t)))]
           [all-data (for/list ([t (in-list types)]
                                [t-id (in-list type-ids)])
                       (let ([d (let ([d (send c get-data t)])
                                  (if (string? d)
                                      (string->bytes/utf-8 d)
                                      d))])
                         (cond
                          [(equal? t-id CF_UNICODETEXT)
                           ;; convert UTF-8 to UTF-16:
			   (and d
				(let ()
				  (define cvt (bytes-open-converter "platform-UTF-8-permissive"
								    "platform-UTF-16"))
				  (define-values (bstr used status)
				    (bytes-convert cvt d))
				  (bytes-close-converter cvt)
				  ;; add explcit nul terminator
				  (bytes-append bstr #"\0\0")))]
                          [else
                           ;; no conversion:
                           d])))]
           [all-handles (for/list ([d (in-list all-data)])
			  (and d
			       (let ([h (GlobalAlloc GHND (max 1 (bytes-length d)))])
				 (let ([p (GlobalLock h)])
				   (memcpy p d (bytes-length d)))
				 (GlobalUnlock h)
				 h)))])
      (if (null? types)
          (drop-client c)
          (atomically
           (if (OpenClipboard clipboard-owner-hwnd)
               (begin
                 (EmptyClipboard)
                 (for ([t (in-list type-ids)]
                       [h (in-list all-handles)])
		   (when h
		     (SetClipboardData t h)))
                 (if (CloseClipboard)
                     (set! client c)
                     (drop-client c)))
               (drop-client c))))))

  (define/public (get-data format [as-text? #f])
    (let ([t (if (string=? format "TEXT")
                 CF_UNICODETEXT
                 (RegisterClipboardFormatW format))])
      (atomically
       (and (OpenClipboard clipboard-owner-hwnd)
            (with-close-clipboard
              (lambda ()
                (let ([d (GetClipboardData t)])
                  (and d
                       (let ([hsize (GlobalSize d)]
                             [p (GlobalLock d)])
                         (begin0
                          (if as-text?
                              (utf-16-data->string p hsize)
                              (scheme_make_sized_byte_string p hsize 1))
                          (GlobalUnlock d)))))))))))

  (define/public (get-text-data)
    (or (get-data "TEXT" #t) ""))

  (define/public (get-bitmap-data)
    (atomically
     (and (OpenClipboard clipboard-owner-hwnd)
          (with-close-clipboard get-bitmap-from-clipboard))))

  (define/public (set-bitmap-data bm timestamp)
    (define h (bitmap->hbitmap bm))
    (set-cpointer-tag! h '(HBITMAP HANDLE))
    (atomically
     (when (OpenClipboard clipboard-owner-hwnd)
       (EmptyClipboard)
       (SetClipboardData CF_BITMAP h)
       (CloseClipboard)
       (void))))

  (super-new))


;; While the clipboard is open, no other program can use it, so close it
;; even after an error
(define (with-close-clipboard thunk)
  (dynamic-wind void thunk (lambda () (CloseClipboard) (void))))

;; Another program may have left out the nul terminator
(define (utf-16-data->string p size)
  (define copy (malloc (+ size 4) 'atomic-interior))
  (memset copy 0 (+ size 4))
  (memcpy copy p size)
  (cast copy _pointer _string/utf-16))

;; Checks that an image from another program is as large as its header says.
;; The result is the offset of the pixels in the data, or #f.
(define (check-dib bmi size)
  (define header-size (ctype-sizeof _BITMAPINFOHEADER))
  (and (size . >= . header-size)
       (let* ([w (BITMAPINFOHEADER-biWidth bmi)]
              [h (abs (BITMAPINFOHEADER-biHeight bmi))]
              [compression (BITMAPINFOHEADER-biCompression bmi)]
              [offset (+ (BITMAPINFOHEADER-biSize bmi)
                         (PaletteSize bmi))]
              [pixels-size (if (or (= compression BI_RGB)
                                   (= compression BI_BITFIELDS))
                               ;; each line takes a multiple of 4 bytes
                               (* h 4 (quotient (+ 31 (* w (BITMAPINFOHEADER-biBitCount bmi))) 32))
                               (BITMAPINFOHEADER-biSizeImage bmi))])
         (and ((BITMAPINFOHEADER-biSize bmi) . >= . header-size)
              (positive? w)
              (positive? h)
              (positive? pixels-size)
              ;; The three color masks follow the header, but a header
              ;; that is large enough has them inside, and then only some
              ;; programs repeat them after it
              (for/or ([masks-size (cond
                                     [(not (= compression BI_BITFIELDS)) '(0)]
                                     [((BITMAPINFOHEADER-biSize bmi) . >= . (+ header-size 12)) '(12 0)]
                                     [else '(12)])])
                (and ((+ offset masks-size pixels-size) . <= . size)
                     (+ offset masks-size)))))))

;; Calls `proc` with the header of an image, the offset of its pixels, its
;; width, its height, and whether its first line is at the top; the result
;; is #f if there's no such image or if its size is wrong
(define (call-with-dib format proc)
  (define bits (GetClipboardData format))
  (and bits
       (let* ([size (GlobalSize bits)]
              [bmi (cast (GlobalLock bits) _pointer _BITMAPINFOHEADER-pointer)])
         (dynamic-wind
          void
          (lambda ()
            (let ([offset (check-dib bmi size)])
              (and offset
                   (proc bmi
                         offset
                         (BITMAPINFOHEADER-biWidth bmi)
                         (abs (BITMAPINFOHEADER-biHeight bmi))
                         (negative? (BITMAPINFOHEADER-biHeight bmi))))))
          (lambda () (GlobalUnlock bits) (void))))))

(define (get-bitmap-from-clipboard)
  ;; atomic mode
  (cond
   [(call-with-dib
     CF_DIBV5
     (lambda (bmi offset w h top-down?)
       (and (= (BITMAPINFOHEADER-biBitCount bmi) 32)
            (or (= (BITMAPINFOHEADER-biCompression bmi) BI_RGB)
                (= (BITMAPINFOHEADER-biCompression bmi) BI_BITFIELDS))
            (let ([dib (make-bytes (* 4 w h))])
              (memcpy dib (ptr-add bmi offset) (* 4 w h))
              (dib-argb->bitmap dib w h #:top-down? top-down?)))))
    => values]
   ;; I think we should be able to use CF_BITMAP always, but
   ;; it doesn't work right under Windows XP with a particular 
   ;; image created by copying in Firefox. So, we do things the
   ;; hard way.
   [(call-with-dib
     CF_DIB
     (lambda (bmi offset w h top-down?)
       (let* ([screen-hdc (GetDC #f)]
              [hdc (CreateCompatibleDC screen-hdc)]
              [hbitmap (if (= (BITMAPINFOHEADER-biBitCount bmi) 1)
                           (CreateBitmap w h 1 1 #f)
                           (CreateCompatibleBitmap screen-hdc w h))]
              [old-hbitmap (SelectObject hdc hbitmap)])
         (ReleaseDC #f screen-hdc)
         (StretchDIBits hdc 0 0 w h
                        0 0 w h
                        (ptr-add bmi offset)
                        bmi DIB_RGB_COLORS SRCCOPY)
         (SelectObject hdc old-hbitmap)
         (DeleteDC hdc)
         (begin0
          (hbitmap->bitmap hbitmap)
          (DeleteObject hbitmap)))))
    => values]
   [(GetClipboardData CF_BITMAP)
    => (lambda (hbitmap)
         (hbitmap->bitmap hbitmap))]
   [else #f]))

;; Copied from MS example:

(define (DibNumColors bmc? bmi)
  ;; /*  With the BITMAPINFO format headers, the size of the palette
  ;;  *  is in biClrUsed, whereas in the BITMAPCORE - style headers, it
  ;;  *  is dependent on the bits per pixel ( = 2 raised to the power of
  ;;  *  bits/pixel).
  ;;  */
  (if (and (not bmc?)
           (not (zero? (BITMAPINFOHEADER-biClrUsed bmi))))
      (BITMAPINFOHEADER-biClrUsed bmi)
      (let ([bits (BITMAPINFOHEADER-biBitCount bmi)])
        (case bits
          [(1) 2]
          [(4) 16]
          [(8) 256]
          [else
           ;; A 24 bitcount DIB has no color table
           0]))))

(define (PaletteSize bmi)
  (let* ([bmc? (= (BITMAPINFOHEADER-biSize bmi)
                  (ctype-sizeof _BITMAPCOREHEADER))]
         [num-colors (DibNumColors bmc? bmi)])
    (if bmc?
        (* num-colors 3)
        (* num-colors 4))))
