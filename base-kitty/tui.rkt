#lang racket

;; ════════════════════════════════════════════════════════════════
;; base-kitty/tui.rkt —— 显式 kitty 启动路径
;;
;; 复用 base 的 raw/alt/mouse/paste/probe/features/resize/output；
;; 只多做三件事：
;;   1. 如果探测到 kitty 键盘协议，push flags 并安装 kitty CSI parser
;;   2. 退出时 pop flags
;;   3. 可选探测 kitty graphics
;;
;; strict? = #f 时，未探测到 kitty 只打印 warning 并回退 ANSI。
;; ════════════════════════════════════════════════════════════════

(require "../base/tui.rkt"
         "../base/io/input.rkt"
         "../base/io/output.rkt"
         "../base/terminal/features.rkt"
         "../base/terminal/session.rkt"
         "input.rkt"
         "keys.rkt"
         "output.rkt")

(provide with-kitty with-kitty-nobuffer with-kitty-nobuffer-echo
         tui-init-kitty tui-init-kitty-no-buffer tui-init-kitty-no-buffer-echo
         tui-exit-kitty
         enable-kitty-keyboard! disable-kitty-keyboard!
         with-synchronized-output)

;; ── 会话状态 ─────────────────────────────────────────────

(define kitty-session? #f)
(define kitty-enabled? #f)
(define saved-parser #f)
(define saved-protocol 'ansi)
(define saved-graphics? #f)
(define saved-unicode? #f)
(define saved-image-cache #f)

(define (cleanup-step name thunk)
  (with-handlers ([exn? (λ (e)
                          (eprintf "kitty-exit: ~a failed: ~a\n"
                                   name (exn-message e)))])
    (thunk)))

(define (enable-kitty-keyboard! #:flags [flags 1])
  (put-bytes (format-kitty-keyboard-enable flags))
  (flush!))

(define (disable-kitty-keyboard!)
  (put-bytes format-kitty-keyboard-disable)
  (flush!))

(define (rollback!)
  (when kitty-enabled?
    (cleanup-step "kitty-keyboard-pop" disable-kitty-keyboard!)
    (set! kitty-enabled? #f))
  (cleanup-step "kitty-graphics-delete-all"
                (λ ()
                  (unless (kitty-cache-empty?)
                    (kitty-image-delete-all #:force? #t))))
  (current-csi-event-parser saved-parser)
  (current-key-protocol saved-protocol)
  (current-kitty-graphics? saved-graphics?)
  (current-kitty-unicode-placeholders? saved-unicode?)
  (when saved-image-cache
    (current-kitty-image-cache saved-image-cache))
  ;; base tui-init 自己会回滚；这里再调用一次是幂等的。
  (cleanup-step "tui-exit" tui-exit))

;; 手动生命周期入口，与 tui-init/tui-exit 对称。
(define (init-kitty-with! base-init flags strict? probe-graphics?)
  (when kitty-session?
    (error 'tui-init-kitty "kitty session already active"))
  (set! saved-parser (current-csi-event-parser))
  (set! saved-protocol (current-key-protocol))
  (set! saved-graphics? (current-kitty-graphics?))
  (set! saved-unicode? (current-kitty-unicode-placeholders?))
  (set! saved-image-cache (current-kitty-image-cache))
  (current-kitty-image-cache (make-kitty-image-cache))
  (with-handlers ([exn? (λ (e) (rollback!) (raise e))])
    (base-init)
    (define f (current-features))
    (cond
      [(features-kitty-keys? f)
       (enable-kitty-keyboard! #:flags flags)
       (enable-kitty-input!)
       (set! kitty-enabled? #t)]
      [strict?
       (error 'tui-init-kitty
              "terminal does not support the kitty keyboard protocol")]
      [else
       (eprintf "tui-init-kitty: kitty keyboard protocol not detected; falling back to ANSI\n")])
    (when probe-graphics?
      (probe-kitty-graphics!))
    (set! kitty-session? #t)))

(define (tui-init-kitty
         #:flags [flags 1]
         #:strict? [strict? #f]
         #:probe-graphics? [probe-graphics? #f])
  (init-kitty-with! tui-init flags strict? probe-graphics?))

(define (tui-init-kitty-no-buffer
         #:flags [flags 1]
         #:strict? [strict? #f]
         #:probe-graphics? [probe-graphics? #f])
  (init-kitty-with! tui-init-no-buffer flags strict? probe-graphics?))

(define (tui-init-kitty-no-buffer-echo
         #:flags [flags 1]
         #:strict? [strict? #f]
         #:probe-graphics? [probe-graphics? #f])
  (init-kitty-with! tui-init-no-buffer-echo flags strict? probe-graphics?))

(define (tui-exit-kitty)
  (when kitty-session?
    ;; 先清 graphics，再 pop 键盘，最后关闭 alt screen。
    (cleanup-step "kitty-graphics-delete-all"
                  (λ ()
                    (unless (kitty-cache-empty?)
                      (kitty-image-delete-all #:force? #t))))
    (when kitty-enabled?
      (cleanup-step "kitty-keyboard-pop" disable-kitty-keyboard!)
      (set! kitty-enabled? #f))
    ;; pop 必须发生在 base 关闭 alt screen 之前。
    (cleanup-step "tui-exit" tui-exit)
    (current-csi-event-parser saved-parser)
    (current-key-protocol saved-protocol)
    (current-kitty-graphics? saved-graphics?)
    (current-kitty-unicode-placeholders? saved-unicode?)
    (when saved-image-cache
      (current-kitty-image-cache saved-image-cache))
    (set! kitty-session? #f)))

;; ── with-kitty ──────────────────────────────────────────
;; 与 base/call-with-tui-lifecycle 同语义：先接住 body 异常、走完清理，
;; 再在会话外重新抛出。多返回值按 values 协议透传。
(define (call-with-kitty-lifecycle init flags strict? probe-graphics? thunk)
  (call-with-source-registry
   (λ ()
     (define tagged
       (dynamic-wind
        (λ () (init #:flags flags #:strict? strict?
                    #:probe-graphics? probe-graphics?))
        (λ ()
          (with-handlers ([(λ (_) #t) (λ (e) (list #f e))])
            (call-with-values thunk (λ vals (cons #t vals)))))
        (λ () (tui-exit-kitty))))
     (if (car tagged)
         (apply values (cdr tagged))
         (raise (cadr tagged))))))

(define (with-kitty thunk
                    #:flags [flags 1]
                    #:strict? [strict? #f]
                    #:probe-graphics? [probe-graphics? #f])
  (call-with-kitty-lifecycle tui-init-kitty flags strict? probe-graphics? thunk))

(define (with-kitty-nobuffer thunk
                             #:flags [flags 1]
                             #:strict? [strict? #f]
                             #:probe-graphics? [probe-graphics? #f])
  (call-with-kitty-lifecycle tui-init-kitty-no-buffer flags strict? probe-graphics? thunk))

(define (with-kitty-nobuffer-echo thunk
                                  #:flags [flags 1]
                                  #:strict? [strict? #f]
                                  #:probe-graphics? [probe-graphics? #f])
  (call-with-kitty-lifecycle tui-init-kitty-no-buffer-echo flags strict? probe-graphics? thunk))

;; ── 同步输出（可选）──────────────────────────────────────
;; 复用 base 的 features-sync?；只在确认支持时发 2026。
;; 目前 base/tui 没有导出 sync 开关，这里直接发序列。
(define (with-synchronized-output thunk)
  (define f (current-features))
  (if (features-sync? f)
      (dynamic-wind
       (λ () (put-bytes #"\e[?2026h") (flush!))
       thunk
       (λ () (put-bytes #"\e[?2026l") (flush!)))
      (thunk)))
