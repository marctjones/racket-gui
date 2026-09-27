#lang racket/base
;; OpenGL for the skia platform: offscreen GL contexts whose frames `swap-buffers` copies
;; into a racket/draw bitmap, which the canvas shows in the window's Skia frame (canvas.rkt
;; draws it like its backing store).
;;
;; A window here is one Skia frame composed by Racket, so there is no native per-canvas
;; surface for a GL context to draw into. Instead each 'gl canvas (and each
;; `make-gl-bitmap` bitmap) owns an offscreen context from a *provider*, chosen by
;; PLT_GL_PROVIDER (`system`, `tinygl`, or `gles`; default `system` on macOS and Linux,
;; `tinygl` on iOS and Android):
;;
;; system: the OS's OpenGL, drawing into a framebuffer object (FBO)
;;   macOS  CGL (OpenGL.framework: deprecated, still present), legacy 2.1 or 3.2 core profile
;;   Linux  EGL on Mesa's surfaceless platform (llvmpipe or a GPU driver), desktop OpenGL
;;          API (compatibility profile, or 3.2 core); libGL (glvnd) dispatches sgl's calls to
;;          the EGL context that is current
;;   iOS, Android: none (only OpenGL ES, which sgl's fixed-function GL 1.x calls do not
;;          target)
;; The FBO has an RGBA8 color renderbuffer (multisampled when the gl-config asks for it)
;; and a depth/stencil renderbuffer; it is bound whenever the context is made current and
;; follows the canvas size. `swap-buffers` resolves it (blit) into a single-sample RGB8
;; renderbuffer (so the frame is opaque, as a native GL view is), reads it with
;; glReadPixels as BGRA (the byte order of racket/draw's ARGB32 pixels, Cairo's and
;; Skia's) straight into the bitmap's pixels, and flips the rows.
;;
;; tinygl: TinyGL (marctjones/tinygl-racket), a software GL 1.x renderer, as the libGL that
;;   sgl loads (it must be: sgl binds GL by library name, so TinyGL's libGL has to be the
;;   one sgl finds: in a library search directory on Linux and Android, through the ffi-lib
;;   redirect on macOS and iOS). Its contexts draw into a memory Z-buffer; `swap-buffers`
;;   copies it into the bitmap (tglr_read, alpha forced to opaque). It renders at 1 pixel
;;   per point and Skia upscales (PLT_GL_SOFTWARE_HIRES=1: at the backing scale, when the
;;   gl-config asks for hires mode). No stencil buffer yet.
;;
;; gles: opt-in, Android only (racket-mobile #39, racket-gui #27 A6). gl4es
;;   (github.com/ptitSeb/gl4es) is the libGL that sgl loads instead of TinyGL, translating
;;   sgl's desktop GL 1.x/2.x calls to OpenGL ES 2, which is what the device or emulator's
;;   real GPU driver exposes. Contexts and the FBO are EGL + the `system` provider's FBO
;;   code (this file resolves its GL entry points from gl4es's library, not
;;   eglGetProcAddress, so they land in gl4es's state tracking); `swap-buffers` is the same
;;   blit + glReadPixels path as `system`. TinyGL stays the default (safer, no dependency on
;;   host GPU passthrough); `gles` is a faster opt-in path gated on gl4es and a working
;;   GLES2 driver both being present (`gl-unavailable-reason` says which is missing).
;;
;; Without a provider, `get-gl-context` returns #f and the reason is logged
;; (`gl-unavailable-reason`).
;;
;; Contexts are made current on the calling OS thread, which all Racket threads of a place
;; share; `call-as-current` restores the previously current context afterwards (sgl's
;; dummy context on macOS, another canvas's context when nested). As on the native
;; platforms, gl-context%'s lock serializes one context between Racket threads.
(require racket/class
         ffi/unsafe
         ffi/unsafe/atomic
         racket/draw
         racket/draw/private/gl-context
         racket/draw/private/local
         (only-in racket/draw/private/bitmap [bitmap% raw-bitmap%] surface-flush)
         racket/draw/unsafe/cairo)

(provide (protect-out gl-supported?
                      gl-unavailable-reason
                      gl-provider
                      gl-software?
                      make-offscreen-gl
                      make-skia-gl-context
                      read-gl-into-bitmap!
                      make-skia-gl-bitmap
                      log-gl-unavailable))

;; ------------------------------------------------------------------------
;; platform

(define platform
  (cond
    [(eq? (system-type 'os*) 'ios) 'ios]
    [(getenv "ANDROID_ROOT") 'android]
    [(eq? (system-type) 'macosx) 'cgl]
    [(eq? (system-type) 'unix) 'egl]
    [else 'none]))

(define provider
  (let ([env (getenv "PLT_GL_PROVIDER")])
    (cond
      [(member env '("system" "tinygl" "gles")) (string->symbol env)]
      [(memq platform '(ios android)) 'tinygl]
      [else 'system])))

(define (gl-provider) provider)
;; a software provider renders at 1x unless PLT_GL_SOFTWARE_HIRES=1
(define (gl-software?)
  (and (eq? provider 'tinygl)
       (not (equal? (getenv "PLT_GL_SOFTWARE_HIRES") "1"))))

;; gles: opt-in hardware-accelerated path on Android (racket-mobile #39, racket-gui #27 A6),
;; using gl4es (github.com/ptitSeb/gl4es) as the libGL that sgl loads, translating sgl's
;; desktop-GL 1.x calls to the device/emulator's real GLES2 driver through EGL. TinyGL
;; (software, works everywhere) stays the Android/iOS default; gles is only meaningful on
;; Android, where gl4es and a real GLES2 driver can be present.
(define gles-on-android? (and (eq? platform 'android) (eq? provider 'gles)))

(define unavailable-reason
  (cond
    [(eq? provider 'gles)
     (and (not (eq? platform 'android))
          "PLT_GL_PROVIDER=gles needs Android (EGL against the device's real GLES2 driver, via gl4es)")]
    [(eq? provider 'system)
     (case platform
       [(ios) "iOS has no desktop OpenGL (only OpenGL ES); PLT_GL_PROVIDER=tinygl uses TinyGL"]
       [(android) "Android has no desktop OpenGL (only OpenGL ES); PLT_GL_PROVIDER=tinygl uses TinyGL"]
       [(none) "no OpenGL binding for this OS"]
       [else #f])]
    [else #f]))

(define (fail! why)
  (unless unavailable-reason (set! unavailable-reason why))
  #f)

(define (gl-unavailable-reason) unavailable-reason)

(define logged? #f)
(define (log-gl-unavailable what)
  (unless logged?
    (set! logged? #t)
    (log-message (current-logger) 'error 'racket/gui
                 (format "skia: ~a: OpenGL is not available: ~a" what (or unavailable-reason "unknown"))
                 #f)))

;; ------------------------------------------------------------------------
;; CGL (macOS)

(define cgl-lib
  (and (eq? platform 'cgl)
       (with-handlers ([exn:fail? (lambda (e) (fail! (format "cannot load OpenGL.framework: ~a" (exn-message e))))])
         (ffi-lib "/System/Library/Frameworks/OpenGL.framework/OpenGL"))))

(define (cgl-fun name type)
  (get-ffi-obj name cgl-lib type (lambda () #f)))

(define-values (CGLChoosePixelFormat CGLCreateContext CGLGetCurrentContext CGLSetCurrentContext)
  (if cgl-lib
      (values
       (cgl-fun "CGLChoosePixelFormat" (_fun (_list i _int) (fmt : (_ptr o _pointer)) (n : (_ptr o _int))
                                             -> (r : _int) -> (and (zero? r) fmt)))
       (cgl-fun "CGLCreateContext" (_fun _pointer _pointer (ctx : (_ptr o _pointer))
                                         -> (r : _int) -> (and (zero? r) ctx)))
       (cgl-fun "CGLGetCurrentContext" (_fun -> _pointer))
       (cgl-fun "CGLSetCurrentContext" (_fun _pointer -> _int)))
      (values #f #f #f #f)))

(define kCGLPFAColorSize 8)
(define kCGLPFAAlphaSize 11)
(define kCGLPFAAllowOfflineRenderers 96)
(define kCGLPFAOpenGLProfile 99)
(define kCGLOGLPVersion_Legacy #x1000)
(define kCGLOGLPVersion_3_2_Core #x3200)

(define (cgl-create conf share)
  (define (try offline?)
    (define fmt (CGLChoosePixelFormat
                 (append (list kCGLPFAOpenGLProfile
                               (if (send conf get-legacy?) kCGLOGLPVersion_Legacy kCGLOGLPVersion_3_2_Core)
                               kCGLPFAColorSize 24
                               kCGLPFAAlphaSize 8)
                         (if offline? (list kCGLPFAAllowOfflineRenderers) null)
                         (list 0))))
    (and fmt (CGLCreateContext fmt share)))
  (or (try #t) (try #f)
      (fail! "CGLChoosePixelFormat/CGLCreateContext failed")))

;; ------------------------------------------------------------------------
;; EGL (Linux)

;; EGL serves two masters here: platform 'egl (Linux, desktop OpenGL, Mesa surfaceless) and
;; gles-on-android? (Android, OpenGL ES 2 against the device's real driver, via gl4es).
(define egl-lib
  (and (or (eq? platform 'egl) gles-on-android?)
       (with-handlers ([exn:fail? (lambda (e) (fail! (format "cannot load libEGL: ~a" (exn-message e))))])
         (ffi-lib "libEGL" '("1" "")))))

(define (egl-fun name type)
  (and egl-lib (get-ffi-obj name egl-lib type (lambda () #f))))

(define EGL_NONE #x3038)
(define EGL_ALPHA_SIZE #x3021)
(define EGL_BLUE_SIZE #x3022)
(define EGL_GREEN_SIZE #x3023)
(define EGL_RED_SIZE #x3024)
(define EGL_SURFACE_TYPE #x3033)
(define EGL_PBUFFER_BIT #x0001)
(define EGL_RENDERABLE_TYPE #x3040)
(define EGL_OPENGL_BIT #x0008)
(define EGL_OPENGL_API #x30A2)
(define EGL_OPENGL_ES_API #x30A0)
(define EGL_OPENGL_ES2_BIT #x0004)
(define EGL_CONTEXT_CLIENT_VERSION #x3098) ; same numeric slot as EGL_CONTEXT_MAJOR_VERSION
(define EGL_WIDTH #x3057)
(define EGL_HEIGHT #x3056)
(define EGL_EXTENSIONS #x3055)
(define EGL_DRAW #x3059)
(define EGL_READ #x305A)
(define EGL_PLATFORM_SURFACELESS_MESA #x31DD)
(define EGL_CONTEXT_MAJOR_VERSION #x3098)
(define EGL_CONTEXT_MINOR_VERSION #x30FB)
(define EGL_CONTEXT_OPENGL_PROFILE_MASK #x30FD)
(define EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT 1)

(define eglGetProcAddress (egl-fun "eglGetProcAddress" (_fun _string -> _fpointer)))
(define eglQueryString (egl-fun "eglQueryString" (_fun _pointer _int -> _string)))
(define eglGetDisplay (egl-fun "eglGetDisplay" (_fun _pointer -> _pointer)))
(define eglInitialize (egl-fun "eglInitialize" (_fun _pointer _pointer _pointer -> _bool)))
(define eglBindAPI (egl-fun "eglBindAPI" (_fun _int -> _bool)))
(define eglChooseConfig (egl-fun "eglChooseConfig" (_fun _pointer (_list i _int) (cfg : (_ptr o _pointer)) _int
                                                          (n : (_ptr o _int))
                                                          -> (r : _bool) -> (and r (positive? n) cfg))))
(define eglCreateContext (egl-fun "eglCreateContext" (_fun _pointer _pointer _pointer (_list i _int) -> _pointer)))
(define eglCreatePbufferSurface (egl-fun "eglCreatePbufferSurface" (_fun _pointer _pointer (_list i _int) -> _pointer)))
(define eglMakeCurrent (egl-fun "eglMakeCurrent" (_fun _pointer _pointer _pointer _pointer -> _bool)))
(define eglGetCurrentContext (egl-fun "eglGetCurrentContext" (_fun -> _pointer)))
(define eglGetCurrentDisplay (egl-fun "eglGetCurrentDisplay" (_fun -> _pointer)))
(define eglGetCurrentSurface (egl-fun "eglGetCurrentSurface" (_fun _int -> _pointer)))
(define eglGetError (egl-fun "eglGetError" (_fun -> _int)))

(define egl-display #f) ; #f = not tried, 'failed, or the display
(define egl-surface #f) ; a 1x1 pbuffer when surfaceless contexts are not supported

(define (egl-get-display)
  (when (not egl-display)
    (set! egl-display
          (or (and egl-lib eglGetProcAddress
                   (cond
                     [gles-on-android?
                      ;; the device/emulator's default display, no Mesa surfaceless extension
                      (let ([dpy (eglGetDisplay #f)])
                        (and dpy
                             (eglInitialize dpy #f #f)
                             (eglBindAPI EGL_OPENGL_ES_API)
                             dpy))]
                     [else
                      (let* ([client-exts (or (eglQueryString #f EGL_EXTENSIONS) "")]
                             [gpd (and (regexp-match? #rx"EGL_MESA_platform_surfaceless" client-exts)
                                       (let ([p (eglGetProcAddress "eglGetPlatformDisplayEXT")])
                                         (and p (function-ptr p (_fun _int _pointer _pointer -> _pointer)))))]
                             [dpy (or (and gpd (gpd EGL_PLATFORM_SURFACELESS_MESA #f #f))
                                      (eglGetDisplay #f))])
                        (and dpy
                             (eglInitialize dpy #f #f)
                             (eglBindAPI EGL_OPENGL_API)
                             dpy))]))
              (begin (fail! (format "no EGL display with ~a (eglGetError ~x)"
                                    (if gles-on-android? "OpenGL ES 2" "desktop OpenGL")
                                    (if eglGetError (eglGetError) 0)))
                     'failed))))
  (and (not (eq? egl-display 'failed)) egl-display))

(define (egl-create conf share)
  (define dpy (egl-get-display))
  (and dpy
       (let* ([cfg (eglChooseConfig dpy (list EGL_RENDERABLE_TYPE
                                              (if gles-on-android? EGL_OPENGL_ES2_BIT EGL_OPENGL_BIT)
                                              EGL_SURFACE_TYPE EGL_PBUFFER_BIT
                                              EGL_RED_SIZE 8 EGL_GREEN_SIZE 8 EGL_BLUE_SIZE 8
                                              EGL_NONE)
                                    1)]
              [ctx (and cfg
                        (eglBindAPI (if gles-on-android? EGL_OPENGL_ES_API EGL_OPENGL_API))
                        (eglCreateContext dpy cfg share
                                          (cond
                                            [gles-on-android? (list EGL_CONTEXT_CLIENT_VERSION 2 EGL_NONE)]
                                            [(send conf get-legacy?) (list EGL_NONE)]
                                            [else (list EGL_CONTEXT_MAJOR_VERSION 3
                                                        EGL_CONTEXT_MINOR_VERSION 2
                                                        EGL_CONTEXT_OPENGL_PROFILE_MASK
                                                        EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT
                                                        EGL_NONE)])))])
         (cond
           [(not ctx) (fail! (format "eglCreateContext failed (eglGetError ~x)" (eglGetError)))]
           [else
            ;; surfaceless contexts (EGL_KHR_surfaceless_context) need no surface; otherwise
            ;; make one 1x1 pbuffer for all contexts (drawing always goes to an FBO)
            (unless (or egl-surface
                        (regexp-match? #rx"EGL_KHR_surfaceless_context"
                                       (or (eglQueryString dpy EGL_EXTENSIONS) "")))
              (set! egl-surface (eglCreatePbufferSurface dpy cfg (list EGL_WIDTH 1 EGL_HEIGHT 1 EGL_NONE))))
            ctx]))))

;; ------------------------------------------------------------------------
;; making contexts current

;; the current context, in a form `set-current!` restores
(define (uses-egl?) (or (eq? platform 'egl) gles-on-android?))

(define (get-current)
  (cond
    [(eq? platform 'cgl) (CGLGetCurrentContext)]
    [(uses-egl?) (and eglGetCurrentContext
                       (let ([c (eglGetCurrentContext)])
                         (and c (vector (eglGetCurrentDisplay) (eglGetCurrentSurface EGL_DRAW)
                                        (eglGetCurrentSurface EGL_READ) c))))]
    [else #f]))

(define (make-current! ctx)
  (cond
    [(eq? platform 'cgl) (zero? (CGLSetCurrentContext ctx))]
    [(uses-egl?) (eglMakeCurrent egl-display egl-surface egl-surface ctx)]
    [else #f]))

(define (restore-current! prev)
  (cond
    [(eq? platform 'cgl) (void (CGLSetCurrentContext prev))]
    [(uses-egl?) (if prev
               (void (eglMakeCurrent (vector-ref prev 0) (vector-ref prev 1) (vector-ref prev 2) (vector-ref prev 3)))
               (void (eglMakeCurrent egl-display #f #f #f)))]
    [else (void)]))

;; ------------------------------------------------------------------------
;; GL entry points (FBOs are core in GL 3.0 and ARB_framebuffer_object, which macOS's
;; legacy 2.1 profile and Mesa's compatibility profile have)

(define (gl-proc name)
  (cond
    [(eq? platform 'cgl) (get-ffi-obj name cgl-lib _fpointer (lambda () #f))]
    ;; gles: resolve from gl4es's own library (the libGL that sgl loads, redirected to
    ;; gl4es's libGL.so -- see sgl-gl-lib below), not eglGetProcAddress. eglGetProcAddress
    ;; returns the underlying GLES2 driver's entry points directly, bypassing gl4es's state
    ;; tracking (its FBO/texture/matrix emulation), which would desync gl4es from what sgl
    ;; and this file's FBO code actually do.
    [gles-on-android? (with-handlers ([exn:fail? (lambda (e) #f)])
                        (get-ffi-obj name (sgl-gl-lib) _fpointer (lambda () #f)))]
    [(eq? platform 'egl) (eglGetProcAddress name)]
    [else #f]))

(define gl-procs (make-hasheq))
(define-syntax-rule (define-gl name type)
  (define (name . args)
    (apply (or (hash-ref gl-procs 'name #f)
               (let ([p (gl-proc (symbol->string 'name))])
                 (unless p (error 'name "OpenGL entry point not found"))
                 (define f (function-ptr p type))
                 (hash-set! gl-procs 'name f)
                 f))
           args)))

(define-gl glGetError (_fun -> _int))
(define-gl glGetIntegerv (_fun _int (v : (_ptr o _int)) -> _void -> v))
(define-gl glIsEnabled (_fun _int -> _bool))
(define-gl glEnable (_fun _int -> _void))
(define-gl glDisable (_fun _int -> _void))
(define-gl glPixelStorei (_fun _int _int -> _void))
(define-gl glReadPixels (_fun _int _int _int _int _int _int _pointer -> _void))
(define-gl glFlush (_fun -> _void))
(define-gl glGenFramebuffers (_fun (_int = 1) (v : (_ptr o _uint)) -> _void -> v))
(define-gl glBindFramebuffer (_fun _int _uint -> _void))
(define-gl glDeleteFramebuffers (_fun (_int = 1) (_ptr i _uint) -> _void))
(define-gl glGenRenderbuffers (_fun (_int = 1) (v : (_ptr o _uint)) -> _void -> v))
(define-gl glBindRenderbuffer (_fun _int _uint -> _void))
(define-gl glDeleteRenderbuffers (_fun (_int = 1) (_ptr i _uint) -> _void))
(define-gl glRenderbufferStorage (_fun _int _int _int _int -> _void))
(define-gl glRenderbufferStorageMultisample (_fun _int _int _int _int _int -> _void))
(define-gl glFramebufferRenderbuffer (_fun _int _int _int _uint -> _void))
(define-gl glCheckFramebufferStatus (_fun _int -> _int))
(define-gl glBlitFramebuffer (_fun _int _int _int _int _int _int _int _int _int _int -> _void))

(define GL_FRAMEBUFFER #x8D40)
(define GL_READ_FRAMEBUFFER #x8CA8)
(define GL_DRAW_FRAMEBUFFER #x8CA9)
(define GL_RENDERBUFFER #x8D41)
(define GL_RGBA8 #x8058)
(define GL_RGB8 #x8051)
(define GL_DEPTH24_STENCIL8 #x88F0)
(define GL_DEPTH_COMPONENT24 #x81A6)
(define GL_COLOR_ATTACHMENT0 #x8CE0)
(define GL_DEPTH_ATTACHMENT #x8D00)
(define GL_STENCIL_ATTACHMENT #x8D20)
(define GL_FRAMEBUFFER_COMPLETE #x8CD5)
(define GL_COLOR_BUFFER_BIT #x4000)
(define GL_NEAREST #x2600)
(define GL_BGRA #x80E1)
(define GL_UNSIGNED_INT_8_8_8_8_REV #x8367)
(define GL_PACK_ALIGNMENT #x0D05)
(define GL_PACK_ROW_LENGTH #x0D02)
(define GL_SCISSOR_TEST #x0C11)
(define GL_MAX_SAMPLES #x8D57)
(define GL_READ_FRAMEBUFFER_BINDING #x8CAA)
(define GL_DRAW_FRAMEBUFFER_BINDING #x8CA6)
(define GL_PIXEL_PACK_BUFFER #x88EB)
(define GL_PIXEL_PACK_BUFFER_BINDING #x88ED)

;; ------------------------------------------------------------------------
;; offscreen contexts

;; whether a context can be made (for system: the library loads and a probe context with
;; a framebuffer works, e.g. not in an ssh session without a renderer); cached
(define (gl-supported?)
  (case provider
    [(tinygl) (and (tinygl-lib) #t)]
    [else
     (when (eq? system-probe 'unknown)
       (set! system-probe (and (system-lib-ok?) (make-fbo-offscreen #f) #t)))
     system-probe]))

(define system-probe 'unknown)

(define (system-lib-ok?)
  (cond
    [(eq? platform 'cgl) (and cgl-lib #t)]
    [(uses-egl?) (and (egl-get-display) (sgl-gl-lib-ok?) #t)]
    [else #f]))

;; for gles: the libGL sgl loads must actually be gl4es (not TinyGL, the Android default),
;; i.e. PLT_FFI_LIB_REDIRECT (or an APK with only gl4es's libGL.so) must be in effect
(define (sgl-gl-lib-ok?)
  (or (not gles-on-android?)
      (with-handlers ([exn:fail? (lambda (e) (fail! (format "cannot load the libGL that sgl uses: ~a" (exn-message e))))])
        (and (sgl-gl-lib) #t))))

;; conf : gl-config% or #f -> an offscreen context (offscreen-gl% or tinygl-gl%), or #f
;; (the reason is in `gl-unavailable-reason`)
(define (make-offscreen-gl conf)
  (case provider
    [(tinygl) (make-tinygl-offscreen)]
    [else (make-fbo-offscreen conf)]))

(define (make-fbo-offscreen conf)
  (define c (or conf (new gl-config%)))
  (define share (let ([s (send c get-share-context)])
                  (and s (s . is-a? . skia-gl-context%) (send s get-handle))))
  (define ctx (and (system-lib-ok?)
                   (case platform
                     [(cgl) (cgl-create c share)]
                     [(egl) (egl-create c share)]
                     [else #f])))
  (and ctx
       (let ([o (new offscreen-gl% [ctx ctx] [conf c])])
         ;; a first 1x1 framebuffer checks that FBOs work
         (with-handlers ([exn:fail? (lambda (e) (fail! (exn-message e)))])
           (send o call-as-current void 1 1))
         (if (send o ok?)
             o
             (fail! "cannot make a complete OpenGL framebuffer object")))))

(define offscreen-gl%
  (class object%
    (init-field ctx conf)
    (super-new)

    (define depth? (positive? (send conf get-depth-size)))
    (define stencil? (positive? (send conf get-stencil-size)))
    (define want-samples (send conf get-multisample-size))
    (define samples 0)

    (define fbo 0) (define color-rb 0) (define ds-rb 0)   ; drawing
    (define rfbo 0) (define resolve-rb 0)                   ; resolved, read back
    (define width 0) (define height 0)
    (define ok #f)

    (define/public (get-handle) ctx)
    (define/public (ok?) ok)
    (define/public (get-size) (values width height))
    (define/public (get-samples) samples)

    ;; (re)allocate the renderbuffers for a w x h pixel canvas; in the current context
    (define/private (allocate! w h)
      (set! width w) (set! height h)
      (define (storage rb fmt)
        (glBindRenderbuffer GL_RENDERBUFFER rb)
        (if (positive? samples)
            (glRenderbufferStorageMultisample GL_RENDERBUFFER samples fmt w h)
            (glRenderbufferStorage GL_RENDERBUFFER fmt w h)))
      (when (zero? fbo)
        (set! fbo (glGenFramebuffers))
        (set! color-rb (glGenRenderbuffers))
        (when (or depth? stencil?) (set! ds-rb (glGenRenderbuffers)))
        (set! rfbo (glGenFramebuffers))
        (set! resolve-rb (glGenRenderbuffers))
        (set! samples (if (positive? want-samples)
                          (min want-samples (max 0 (glGetIntegerv GL_MAX_SAMPLES)))
                          0)))
      (let retry ()
        (glBindFramebuffer GL_FRAMEBUFFER fbo)
        (storage color-rb GL_RGBA8)
        (glFramebufferRenderbuffer GL_FRAMEBUFFER GL_COLOR_ATTACHMENT0 GL_RENDERBUFFER color-rb)
        (unless (zero? ds-rb)
          (storage ds-rb (if stencil? GL_DEPTH24_STENCIL8 GL_DEPTH_COMPONENT24))
          (glFramebufferRenderbuffer GL_FRAMEBUFFER GL_DEPTH_ATTACHMENT GL_RENDERBUFFER ds-rb)
          (glFramebufferRenderbuffer GL_FRAMEBUFFER GL_STENCIL_ATTACHMENT GL_RENDERBUFFER
                                     (if stencil? ds-rb 0)))
        (define complete? (= GL_FRAMEBUFFER_COMPLETE (glCheckFramebufferStatus GL_FRAMEBUFFER)))
        (cond
          [(and (not complete?) (positive? samples))
           ;; no multisampling then
           (set! samples 0)
           (retry)]
          [else (set! ok complete?)]))
      (glBindFramebuffer GL_FRAMEBUFFER rfbo)
      (glBindRenderbuffer GL_RENDERBUFFER resolve-rb)
      (glRenderbufferStorage GL_RENDERBUFFER GL_RGB8 w h)
      (glFramebufferRenderbuffer GL_FRAMEBUFFER GL_COLOR_ATTACHMENT0 GL_RENDERBUFFER resolve-rb)
      (unless (= GL_FRAMEBUFFER_COMPLETE (glCheckFramebufferStatus GL_FRAMEBUFFER))
        (set! ok #f))
      (glBindRenderbuffer GL_RENDERBUFFER 0)
      (glBindFramebuffer GL_FRAMEBUFFER fbo))

    ;; Runs `thunk` with the context current and its FBO (w x h pixels) bound.
    (define/public (call-as-current thunk w0 h0)
      (define w (max 1 w0))
      (define h (max 1 h0))
      (define prev (get-current))
      (dynamic-wind
       (lambda ()
         (unless (make-current! ctx)
           (error 'call-as-current "cannot make the OpenGL context current"))
         (if (and (= w width) (= h height))
             (glBindFramebuffer GL_FRAMEBUFFER fbo)
             (allocate! w h)))
       thunk
       (lambda ()
         (restore-current! prev))))

    ;; Reads the drawing FBO into `ptr` (BGRA, `stride` bytes per row, top row first),
    ;; at most w x h pixels; in the current context.
    (define/public (read-pixels! ptr stride w h)
      (define rw (min w width))
      (define rh (min h height))
      (define scissor? (glIsEnabled GL_SCISSOR_TEST))
      (define pack-align (glGetIntegerv GL_PACK_ALIGNMENT))
      (define pack-len (glGetIntegerv GL_PACK_ROW_LENGTH))
      (define pack-buf (glGetIntegerv GL_PIXEL_PACK_BUFFER_BINDING))
      (define read-fb (glGetIntegerv GL_READ_FRAMEBUFFER_BINDING))
      (define draw-fb (glGetIntegerv GL_DRAW_FRAMEBUFFER_BINDING))
      (when scissor? (glDisable GL_SCISSOR_TEST))
      (glBindFramebuffer GL_READ_FRAMEBUFFER fbo)
      (glBindFramebuffer GL_DRAW_FRAMEBUFFER rfbo)
      (glBlitFramebuffer 0 0 width height 0 0 width height GL_COLOR_BUFFER_BIT GL_NEAREST)
      (glBindFramebuffer GL_READ_FRAMEBUFFER rfbo)
      (unless (zero? pack-buf) (glBindBuffer GL_PIXEL_PACK_BUFFER 0))
      (glPixelStorei GL_PACK_ALIGNMENT 4)
      (glPixelStorei GL_PACK_ROW_LENGTH (quotient stride 4))
      ;; GL's rows go bottom-up: read the top `rh` rows of the FBO
      (glReadPixels 0 (- height rh) rw rh GL_BGRA GL_UNSIGNED_INT_8_8_8_8_REV ptr)
      (glPixelStorei GL_PACK_ALIGNMENT pack-align)
      (glPixelStorei GL_PACK_ROW_LENGTH pack-len)
      (unless (zero? pack-buf) (glBindBuffer GL_PIXEL_PACK_BUFFER pack-buf))
      (glBindFramebuffer GL_READ_FRAMEBUFFER read-fb)
      (glBindFramebuffer GL_DRAW_FRAMEBUFFER draw-fb)
      (when scissor? (glEnable GL_SCISSOR_TEST))
      (flip-rows! ptr stride rh)
      (values rw rh))))

(define-gl glBindBuffer (_fun _int _uint -> _void))

(define (flip-rows! ptr stride h)
  (define tmp (malloc stride 'atomic-interior))
  (for ([i (in-range (quotient h 2))])
    (define a (ptr-add ptr (* i stride)))
    (define b (ptr-add ptr (* (- h i 1) stride)))
    (memcpy tmp a stride)
    (memcpy a b stride)
    (memcpy b tmp stride)))

;; ------------------------------------------------------------------------
;; TinyGL provider

;; the library sgl loads (sgl/gl.rkt's names), which must be TinyGL's
(define (sgl-gl-lib)
  (case (system-type)
    [(windows) (ffi-lib "opengl32")]
    [(macosx) (ffi-lib "/System/Library/Frameworks/OpenGL.framework/Versions/A/Libraries/libGL")]
    [else (ffi-lib "libGL" '("1" ""))]))

(define tinygl 'unknown) ; 'unknown, #f, or a vector of the tglr_ functions
(define (tinygl-lib)
  (when (eq? tinygl 'unknown)
    (set! tinygl
          (with-handlers ([exn:fail? (lambda (e)
                                       (fail! (format "cannot load the libGL that sgl uses: ~a"
                                                      (exn-message e))))])
            (define lib (sgl-gl-lib))
            (define (f name type) (get-ffi-obj name lib type (lambda () #f)))
            (define create (f "tglr_create" (_fun _int _int -> _pointer)))
            (if create
                (vector create
                        (f "tglr_destroy" (_fun _pointer -> _void))
                        (f "tglr_make_current" (_fun _pointer -> _void))
                        (f "tglr_get_current" (_fun -> _pointer))
                        (f "tglr_resize" (_fun _pointer _int _int -> _void))
                        (f "tglr_read" (_fun _pointer _pointer _int _int _int -> _void)))
                (fail! (string-append
                        "PLT_GL_PROVIDER=tinygl, but the libGL that sgl loads is not TinyGL"
                        " (tinygl-racket): put TinyGL's libGL in a library search directory"
                        " (Linux, Android) or redirect sgl's library (macOS, iOS)"))))))
  tinygl)

(define (tglr i) (vector-ref (tinygl-lib) i))

(define (make-tinygl-offscreen)
  (and (tinygl-lib)
       (let ([ctx ((tglr 0) 1 1)])
         (if ctx
             (new tinygl-gl% [ctx ctx])
             (fail! "tglr_create failed")))))

(define tinygl-gl%
  (class object%
    (init-field ctx)
    (super-new)
    (define width 1)
    (define height 1)

    (define/public (get-handle) ctx)
    (define/public (ok?) #t)
    (define/public (get-size) (values width height))
    (define/public (get-samples) 0)

    (define/public (call-as-current thunk w0 h0)
      (define w (max 1 w0))
      (define h (max 1 h0))
      (define prev ((tglr 3)))
      (dynamic-wind
       (lambda ()
         ((tglr 2) ctx)
         (unless (and (= w width) (= h height))
           ((tglr 4) ctx w h)
           (set! width w)
           (set! height h)))
       thunk
       (lambda () ((tglr 2) prev))))

    ;; top row first, already
    (define/public (read-pixels! ptr stride w h)
      ((tglr 5) ctx ptr stride w h)
      (values (min w width) (min h height)))))

;; ------------------------------------------------------------------------
;; gl-context<%> for a canvas or a bitmap

;; Reads the FBO of `off` into the pixels of `bm` (a bitmap made by `make-bitmap` whose pixel
;; size is the FBO's); in the context of `off`.
(define (read-gl-into-bitmap! off bm)
  (define s (send bm get-cairo-surface))
  (call-as-atomic
   (lambda ()
     (send off read-pixels!
           (cairo_image_surface_get_data* s)
           (cairo_image_surface_get_stride s)
           (cairo_image_surface_get_width s)
           (cairo_image_surface_get_height s))
     (cairo_surface_mark_dirty s))))

;; a gl-context<%> for a canvas
(define (make-skia-gl-context off get-size present)
  (new skia-gl-context% [offscreen off] [get-size get-size] [present present]))

;; get-size : -> (values w h), the drawing size in pixels
;; present : (offscreen-gl%) -> void, called in the current context to show a frame
;; on-current : -> void, called whenever the context is made current
(define skia-gl-context%
  (class gl-context%
    (init-field offscreen get-size present [on-current void])
    (super-new)

    (define/override (get-handle) (send offscreen get-handle))

    (define/override (do-call-as-current t)
      (define-values (w h) (get-size))
      (on-current)
      (send offscreen call-as-current t w h))

    (define/override (do-swap-buffers)
      (define-values (w h) (get-size))
      (send offscreen call-as-current
            (lambda () (present offscreen))
            w h))))

;; ------------------------------------------------------------------------
;; make-gl-bitmap: the bitmap's pixels are read back from the FBO when racket/draw next
;; uses them (drawing the bitmap, get-argb-pixels, save-file) after GL drew into it

(define (make-skia-gl-bitmap w h conf)
  (define off (make-offscreen-gl conf))
  (unless off
    (raise (exn:fail:unsupported
            (format "make-gl-bitmap: OpenGL is not available: ~a" (or unavailable-reason "unknown"))
            (current-continuation-marks))))
  (make-object gl-bitmap% off w h))

(define gl-bitmap%
  (class raw-bitmap%
    (init-field off)
    (init w h)
    (define width w)
    (define height h)
    (super-make-object w h #f #t)

    (define touched? #f)
    (define ctx (new skia-gl-context%
                     [offscreen off]
                     [get-size (lambda () (values width height))]
                     [present void]
                     [on-current (lambda () (set! touched? #t))]))

    (define/override (get-bitmap-gl-context) ctx)

    (define/override (get-cairo-surface)
      (surface-flush)
      (super get-cairo-surface))

    (define/override (surface-flush)
      (when touched?
        (set! touched? #f)
        (define s (super get-cairo-surface))
        (send off call-as-current
              (lambda ()
                (send off read-pixels!
                      (cairo_image_surface_get_data* s)
                      (cairo_image_surface_get_stride s)
                      (cairo_image_surface_get_width s)
                      (cairo_image_surface_get_height s)))
              width height)
        (cairo_surface_mark_dirty s))
      (super surface-flush))))
