#lang racket

;; ════════════════════════════════════════════════════════════════
;; base-kitty/keys.rkt —— kitty 键盘协议的控制序列（纯字节）
;;
;;   CSI > flags u    push 当前 flags 并设置新 flags
;;   CSI < u          pop 一层
;;   CSI ? u          查询当前 flags（回复 CSI ? flags u）
;; ════════════════════════════════════════════════════════════════

(provide format-kitty-keyboard-enable
         format-kitty-keyboard-disable
         format-kitty-keyboard-query
         kitty-keyboard-flags-max)

;; kitty progressive enhancement flags 目前只用低 5 位。
(define kitty-keyboard-flags-max 31)

(define (format-kitty-keyboard-enable flags)
  (unless (and (exact-integer? flags)
               (<= 0 flags kitty-keyboard-flags-max))
    (error 'format-kitty-keyboard-enable
           "flags must be an integer in 0..~a, got ~a"
           kitty-keyboard-flags-max flags))
  (string->bytes/utf-8 (format "\e[>~au" flags)))

(define format-kitty-keyboard-disable #"\e[<u")
(define format-kitty-keyboard-query   #"\e[?u")
