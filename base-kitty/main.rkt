#lang racket

;; ════════════════════════════════════════════════════════════════
;; base-kitty/main.rkt —— tui/kitty 门户
;;
;; 复用 base 的全部 API，只覆盖 build-input，并追加 kitty 扩展：
;;   · kitty-mods / kitty-key-event
;;   · parse-kitty-csi / kitty-key
;;   · with-kitty / tui-init-kitty / tui-exit-kitty
;;   · kitty graphics 输出
;; ════════════════════════════════════════════════════════════════

(require "../base/main.rkt"
         (rename-in "build-input.rkt" [build-input kitty-build-input])
         "event.rkt"
         "key-parse.rkt"
         "tui.rkt"
         "graphics.rkt"
         "output.rkt"
         "keys.rkt")

(provide (except-out (all-from-out "../base/main.rkt") build-input)
         (rename-out [kitty-build-input build-input])
         (all-from-out "event.rkt")
         (all-from-out "key-parse.rkt")
         (all-from-out "tui.rkt")
         (all-from-out "graphics.rkt")
         (all-from-out "output.rkt")
         (all-from-out "keys.rkt"))
