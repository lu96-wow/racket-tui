#lang racket

;; kitty 后端入口：与 (require tui) 同 API，并额外提供：
;;
;;   with-kitty / tui-init-kitty / tui-exit-kitty
;;   kitty-mods / kitty-key-event
;;   kitty graphics 输出
;;
;;   (require tui)        ; 默认 ANSI 启动
;;   (require tui/kitty)  ; 显式 kitty 启动

(require "base-kitty/main.rkt")
(provide (all-from-out "base-kitty/main.rkt"))
