#lang racket

;; ════════════════════════════════════════════════════════════════
;; base-kitty/input.rkt —— 把 kitty CSI parser 接到 base 读取循环
;;
;; base 的读取、ESC 超时、CSI 成帧、鼠标/粘贴/resize、事件源注册全部
;; 复用；这里只安装一个 current-csi-event-parser。
;; ════════════════════════════════════════════════════════════════

(require "../base/io/input.rkt"
         "event.rkt"
         "key-parse.rkt")

(provide kitty-csi->event
         enable-kitty-input!
         disable-kitty-input!)

(define (kitty-csi->event seq)
  (define k (parse-kitty-csi seq))
  (and k (kitty-key->event k)))

(define (enable-kitty-input!)
  (current-csi-event-parser kitty-csi->event)
  (current-key-protocol 'kitty))

(define (disable-kitty-input!)
  (current-csi-event-parser #f)
  (current-key-protocol 'ansi))
