#lang racket

;; =============================================================================
;; base-kitty/build-input.rkt —— kitty 事件分发器
;;
;; 包装 base 的 build-input：
;;   · release 默认不落到 #:key（避免一次按键触发两次），可用 #:key-release
;;   · repeat 有 #:key-repeat 就单独回调，否则按 press 交给 base
;;   · 多码点 associated text 交给 #:text（flag 8|16 时才有）
;; 其余事件完全交给 base。
;; =============================================================================

(require (prefix-in base: "../base/io/build-input.rkt")
         "../base/io/event.rkt"
         "event.rkt")

(provide build-input)

;; Super/Hyper/Meta 是真正的动作修饰键；Caps/Num Lock 不应阻止文本输入。
(define (actionable-extra-mods? m)
  (or (mods-super? m) (mods-hyper? m) (mods-meta? m)))

(define (build-input
         #:key [on-key #f]
         #:text [on-text #f]
         #:paste [on-paste #f]
         #:mouse [on-mouse #f]
         #:resize [on-resize #f]
         #:null [on-null #f]
         #:any [on-any #f]
         #:tab [on-tab #f]
         #:backtab [on-backtab #f]
         #:space [on-space #f]
         #:enter [on-enter #f]
         #:backspace [on-backspace #f]
         #:escape [on-escape #f]
         #:up [on-up #f]
         #:down [on-down #f]
         #:left [on-left #f]
         #:right [on-right #f]
         #:delete [on-delete #f]
         #:insert [on-insert #f]
         #:home [on-home #f]
         #:end [on-end #f]
         #:pageup [on-pageup #f]
         #:pagedown [on-pagedown #f]
         #:key-release [on-key-release #f]
         #:key-repeat [on-key-repeat #f])

  (define base-handler
    (base:build-input
     #:key on-key #:text on-text #:paste on-paste
     #:mouse on-mouse #:resize on-resize #:null on-null #:any on-any
     #:tab on-tab #:backtab on-backtab #:space on-space #:enter on-enter
     #:backspace on-backspace #:escape on-escape
     #:up on-up #:down on-down #:left on-left #:right on-right
     #:delete on-delete #:insert on-insert #:home on-home #:end on-end
     #:pageup on-pageup #:pagedown on-pagedown))

  (λ (ev)
    (cond
      [(and (key-event? ev)
            (eq? (key-event-type ev) 'release))
       (define key (key-event-key ev))
       (define mods (key-event-mods ev))
       (if on-key-release
           (on-key-release key mods)
           (when on-any (on-any ev)))]

      ;; Super/Hyper/Meta 不能被 base 当成普通文本键或 shortcut。
      [(and (key-event? ev)
            (actionable-extra-mods? (key-event-mods ev)))
       (define key (key-event-key ev))
       (define mods (key-event-mods ev))
       (if on-key
           (on-key key mods)
           (when on-any (on-any ev)))]

      [(and (key-event? ev)
            (eq? (key-event-type ev) 'repeat))
       (define key (key-event-key ev))
       (define mods (key-event-mods ev))
       (if on-key-repeat
           (on-key-repeat key mods)
           (base-handler ev))]

      ;; 多码点 associated text 无法用 (string key) 表达。
      [(and (key-event? ev)
            (eq? (key-event-type ev) 'press)
            on-text
            (key-event-text ev)
            (> (string-length (key-event-text ev)) 1)
            (char? (key-event-key ev))
            (not (mods-ctrl? (key-event-mods ev)))
            (not (mods-alt? (key-event-mods ev)))
            (not (actionable-extra-mods? (key-event-mods ev))))
       (on-text (key-event-text ev))]

      [else (base-handler ev)])))
