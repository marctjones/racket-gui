#lang racket/gui
(require rackunit
         ffi/unsafe
         racket/runtime-path)

;; Check the file dialog on Windows with a very long suggested name and with
;; many chosen files. Another process answers the dialogs.

(define-runtime-path this-file "windows-file-dialog.rkt")
(define racket
  (let ([p (find-system-path 'exec-file)])
    (if (absolute-path? p) p (find-executable-path p))))

;; Runs a dialog with the title `title`, while another process fills in
;; `text` and presses the button for OK, or cancels if `text` is #f
(define (answer title text open)
  (define env (environment-variables-copy (current-environment-variables)))
  (define-values (sp o i e)
    (parameterize ([current-environment-variables env])
      (subprocess (current-output-port) #f (current-error-port)
                  racket "-l" "racket/base" "-e"
                  (format "(dynamic-require '(submod (file ~s) answer) #f) ((dynamic-require '(submod (file ~s) answer) 'answer) ~s ~s)"
                          (path->string this-file) (path->string this-file) title text))))
  (close-output-port i)
  (begin0 (open)
          (subprocess-kill sp #t)))

(module answer racket/base
  (require ffi/unsafe)
  (provide answer)
  (define (answer title text)
    (define user32 (ffi-lib "user32"))
    (define FindWindowW (get-ffi-obj "FindWindowW" user32 (_fun _string/utf-16 _string/utf-16 -> _pointer)))
    (define GetDlgItem (get-ffi-obj "GetDlgItem" user32 (_fun _pointer _int -> _pointer)))
    (define SendMessageW (get-ffi-obj "SendMessageW" user32 (_fun _pointer _uint32 _intptr _string/utf-16 -> _intptr)))
    (define PostMessageW (get-ffi-obj "PostMessageW" user32 (_fun _pointer _uint32 _intptr _intptr -> _bool)))
    (define WM_SETTEXT #xC)
    (define WM_COMMAND #x111)
    (define dialog
      (let loop ([n 300])
        (or (FindWindowW "#32770" title)
            (and (positive? n) (begin (sleep 0.1) (loop (sub1 n)))))))
    (when dialog
      (sleep 1.5)
      (when text
        ;; The name field is a combo box or a plain one
        (SendMessageW (or (GetDlgItem dialog 1148) (GetDlgItem dialog 1152)) WM_SETTEXT 0 text)
        (sleep 0.3)
        (PostMessageW dialog WM_COMMAND 1 0)
        (sleep 5))
      (let loop ([n 10])
        (define dialog (FindWindowW "#32770" title))
        (when (and dialog (positive? n))
          (PostMessageW dialog WM_COMMAND 2 0)
          (sleep 1)
          (loop (sub1 n)))))))

(when (eq? (system-type) 'windows)
  (define dir (make-temporary-directory))
  ;; In another process, since memory was overwritten
  (for ([n '(200 6000)])
    (define title (format "long name ~a" n))
    (define ok?
      (answer title #f
              (lambda ()
                (system* racket "-l" "racket/base" "-l" "racket/gui/base" "-e"
                         (format "(exit (if (put-file ~s #f #f (make-string ~a #\\a)) 1 0))" title n)))))
    (check-true ok? title))

  (define names
    (for/list ([i 150])
      (string-append (substring (number->string (+ 1000 i)) 1) (make-string 33 #\n) ".txt")))
  (for ([name names]) (call-with-output-file (build-path dir name) void))
  (for ([n '(1 2 150)])
    (define title (format "many files ~a" n))
    (define chosen (take names n))
    (define result
      (answer title
              (string-join (for/list ([name chosen]) (format "\"~a\"" name)) " ")
              (lambda () (get-file-list title #f dir))))
    ;; The directory may be spelled in another way
    (check-true (and result
                     (andmap file-exists? result)
                     (equal? (sort (for/list ([p result]) (path->string (file-name-from-path p))) string<?)
                             chosen))
                (format "~a: ~a files" title (and result (length result)))))
  (check-false (answer "cancel" #f (lambda () (get-file-list "cancel" #f dir))))
  (delete-directory/files dir))
