#lang racket

;; ════════════════════════════════════════════════════════════════
;; 输入事件符号常量
;; EVENT- / KEY- / BUTTON- / SCROLL- 前缀避免与 ansi-var.rkt
;; 中的数值常量冲突 (如 ansi-var 的 MOUSE-RELEASE=109)
;; ════════════════════════════════════════════════════════════════

(define EVENT-NULL   'null)
(define EVENT-KEY    'key)
(define EVENT-UTF8   'utf8)
(define EVENT-SEQ    'seq)
(define EVENT-CTRL   'ctrl)
(define EVENT-ALT    'alt)
(define EVENT-MOD    'mod-seq)
(define EVENT-RESIZE 'resize)
(define EVENT-MOUSE  'mouse)
(define EVENT-PASTE  'paste)

;; 已经由协议解析器规范化好的事件（data 本身就是 event?）。
;; 用于给扩展协议（如 kitty 键盘）一个不污染 base 事件模型的出口。
(define EVENT-READY  'ready)

(define KEY-UP       'up)
(define KEY-DOWN     'down)
(define KEY-LEFT     'left)
(define KEY-RIGHT    'right)
(define KEY-DELETE   'del)
(define KEY-INSERT   'insert)
(define KEY-HOME     'home)
(define KEY-END      'end)
(define KEY-PAGEUP   'pageup)
(define KEY-PAGEDOWN 'pagedown)
(define KEY-BACKTAB  'backtab)   ; Shift+Tab (xterm: ESC [ Z)

(define EVENT-MOUSE-PRESS   'press)
(define EVENT-MOUSE-RELEASE 'release)
(define EVENT-MOUSE-MOVE    'move)
(define EVENT-MOUSE-SCROLL  'scroll)

(define BUTTON-LEFT    'left)
(define BUTTON-MIDDLE  'middle)
(define BUTTON-RIGHT   'right)
(define BUTTON-UNKNOWN 'unknown)

(define SCROLL-UP   'up)
(define SCROLL-DOWN 'down)

(provide (all-defined-out))
