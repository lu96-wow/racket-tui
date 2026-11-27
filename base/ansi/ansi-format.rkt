#lang racket

;; ANSI 转义序列生成器（纯函数，返回字节串，不输出）

(provide format-content
         format-cursor-move format-cursor-up format-cursor-down
         format-cursor-right format-cursor-left format-cursor-col
         format-cursor-save format-cursor-restore
         format-cursor-home format-cursor-hide format-cursor-show
         format-screen-clear format-screen-clear-below format-screen-clear-above
         format-line-clear format-line-clear-right format-line-clear-left
         format-line-clear-row
         format-scroll-region format-scroll-region-reset
         format-scroll-up format-scroll-down
         format-line-insert format-line-delete
         format-buffer-alt-enable format-buffer-alt-disable
         format-reset
         ;; 纯转义序列 (base)
         format-fg-base format-bg-base
         format-rgb-fg-base format-rgb-bg-base format-rgb-fg-bg-base
         format-256-fg-base format-256-bg-base
         ;; 转义+内容 (与 put-* 对称)
         format-fg format-bg
         format-rgb-fg format-rgb-bg format-rgb-fg-bg
         format-256-fg format-256-bg
         ;; 属性
         format-bold format-dim format-italic
         format-underline format-blink format-reverse
         ;; format-at
         format-content-at format-content-at!
         format-fg-at format-fg-at!
         format-bg-at format-bg-at!
         format-rgb-fg-at format-rgb-fg-at!
         format-rgb-bg-at format-rgb-bg-at!
         format-256-fg-at format-256-fg-at!
         format-256-bg-at format-256-bg-at!
         format-rgb-fg-bg-at format-rgb-fg-bg-at!)

;; 内容转换（辅助函数）
(define (format-content v)
  (cond [(bytes? v) v]
        [(string? v) (string->bytes/utf-8 v)]
        [(char? v) (string->bytes/utf-8 (string v))]
        [else (string->bytes/utf-8 (format "~a" v))]))

;; 数值范围校验 —— 与文档声明的 byte? / (integer-in 0 255) 保持一致
(define (check-byte who name v)
  (unless (byte? v)
    (error who "~a must be a byte (0-255), got ~a" name v)))

;; 基础 ANSI 序列（直接返回字节串）
(define format-cursor-save #"\e7")     ; DECSC - 保存光标位置
(define format-cursor-restore #"\e8")  ; DECRC - 恢复光标位置
(define format-cursor-home #"\e[H")
(define format-cursor-hide #"\e[?25l")
(define format-cursor-show #"\e[?25h")
(define format-screen-clear #"\e[2J")
(define format-screen-clear-below #"\e[0J")
(define format-screen-clear-above #"\e[1J")
(define format-line-clear #"\e[2K")
(define format-line-clear-right #"\e[0K")
(define format-line-clear-left #"\e[1K")
(define format-scroll-region-reset #"\e[r")  ; DECSTBM reset → 全屏滚动区域
(define format-buffer-alt-enable #"\e[?1049h")
(define format-buffer-alt-disable #"\e[?1049l")
(define format-reset #"\e[0m")

;; 带参数的 ANSI 序列（返回字节串）
(define (format-cursor-move row col)
  ;; 坐标为 1-based；0 与 1 等价（终端本就把 ESC[0;0H 当作左上角）
  (string->bytes/utf-8 (format "\e[~a;~aH" (max 1 row) (max 1 col))))

(define (format-cursor-up n)
  (string->bytes/utf-8 (format "\e[~aA" (max 1 n))))

(define (format-cursor-down n)
  (string->bytes/utf-8 (format "\e[~aB" (max 1 n))))

(define (format-cursor-right n)
  (string->bytes/utf-8 (format "\e[~aC" (max 1 n))))

(define (format-cursor-left n)
  (string->bytes/utf-8 (format "\e[~aD" (max 1 n))))

(define (format-cursor-col n)
  (string->bytes/utf-8 (format "\e[~aG" n)))

;; ── 滚动 ─────────────────────────────────────────────────
;; DECSTBM：top/bottom 是 1-based 闭区间。终端收到后会先把光标归位到
;; (1,1)，put-* 包装层同步 tracked cursor。非法区域退回全屏（CSI r）。
(define (format-scroll-region top bottom)
  (define t (max 1 top))
  (define b (max 1 bottom))
  (if (>= t b)
      format-scroll-region-reset
      (string->bytes/utf-8 (format "\e[~a;~ar" t b))))

;; SU / SD：n 的 0 与省略都按 1 处理
(define (format-scroll-up n)
  (string->bytes/utf-8 (format "\e[~aS" (max 1 n))))

(define (format-scroll-down n)
  (string->bytes/utf-8 (format "\e[~aT" (max 1 n))))

;; IL / DL：在光标行插入/删除 n 行
(define (format-line-insert n)
  (string->bytes/utf-8 (format "\e[~aL" (max 1 n))))

(define (format-line-delete n)
  (string->bytes/utf-8 (format "\e[~aM" (max 1 n))))

;; 擦除指定整行（1-based），DECSC/DECRC 由终端保存/恢复光标，
;; 既不移动终端光标，也不改变跟踪的光标位置。
;; ESC[2K 擦整行与列无关，无需先移到第 1 列。
(define (format-line-clear-row row)
  (bytes-append format-cursor-save
                (format-cursor-move row 1)
                format-line-clear
                format-cursor-restore))

;; 16色前景/背景 — 纯转义序列
(define (format-fg-base n)
  (unless (<= 0 n 15) (error 'format-fg-base "ANSI color must be 0-15, got ~a" n))
  (define codes #(30 31 32 33 34 35 36 37
                     90 91 92 93 94 95 96 97))
  (define code (if (= n 9) 39 (vector-ref codes n)))
  (string->bytes/utf-8 (format "\e[~am" code)))

(define (format-bg-base n)
  (unless (<= 0 n 15) (error 'format-bg-base "ANSI color must be 0-15, got ~a" n))
  (define codes #(40 41 42 43 44 45 46 47
                     100 101 102 103 104 105 106 107))
  (define code (if (= n 9) 49 (vector-ref codes n)))
  (string->bytes/utf-8 (format "\e[~am" code)))

;; RGB 颜色 — 纯转义序列
(define (format-rgb-fg-base r g b)
  (check-byte 'format-rgb-fg-base 'r r)
  (check-byte 'format-rgb-fg-base 'g g)
  (check-byte 'format-rgb-fg-base 'b b)
  (string->bytes/utf-8 (format "\e[38;2;~a;~a;~am" r g b)))

(define (format-rgb-bg-base r g b)
  (check-byte 'format-rgb-bg-base 'r r)
  (check-byte 'format-rgb-bg-base 'g g)
  (check-byte 'format-rgb-bg-base 'b b)
  (string->bytes/utf-8 (format "\e[48;2;~a;~a;~am" r g b)))

(define (format-rgb-fg-bg-base fr fg fb br bg bb)
  (check-byte 'format-rgb-fg-bg-base 'fr fr)
  (check-byte 'format-rgb-fg-bg-base 'fg fg)
  (check-byte 'format-rgb-fg-bg-base 'fb fb)
  (check-byte 'format-rgb-fg-bg-base 'br br)
  (check-byte 'format-rgb-fg-bg-base 'bg bg)
  (check-byte 'format-rgb-fg-bg-base 'bb bb)
  (string->bytes/utf-8 (format "\e[38;2;~a;~a;~a;48;2;~a;~a;~am" fr fg fb br bg bb)))

;; 256色 — 纯转义序列
(define (format-256-fg-base n)
  (check-byte 'format-256-fg-base 'n n)
  (string->bytes/utf-8 (format "\e[38;5;~am" n)))

(define (format-256-bg-base n)
  (check-byte 'format-256-bg-base 'n n)
  (string->bytes/utf-8 (format "\e[48;5;~am" n)))

;; ── 带内容拼接的 format-* (与 put-* 对称, 但不 flush) ──

(define (format-fg n v)
  (bytes-append (format-fg-base n) (format-content v) format-reset))

(define (format-bg n v)
  (bytes-append (format-bg-base n) (format-content v) format-reset))

(define (format-rgb-fg r g b v)
  (bytes-append (format-rgb-fg-base r g b) (format-content v) format-reset))

(define (format-rgb-bg r g b v)
  (bytes-append (format-rgb-bg-base r g b) (format-content v) format-reset))

(define (format-rgb-fg-bg fr fg fb br bg bb v)
  (bytes-append (format-rgb-fg-bg-base fr fg fb br bg bb) (format-content v) format-reset))

(define (format-256-fg n v)
  (bytes-append (format-256-fg-base n) (format-content v) format-reset))

(define (format-256-bg n v)
  (bytes-append (format-256-bg-base n) (format-content v) format-reset))

;; 属性
(define format-bold #"\e[1m")
(define format-dim #"\e[2m")
(define format-italic #"\e[3m")
(define format-underline #"\e[4m")
(define format-blink #"\e[5m")
(define format-reverse #"\e[7m")

;; format-at 系列 - 组合光标移动和格式化（返回字节串，管理光标状态）
(require "../terminal/cursor-state.rkt")

;; 辅助函数：带颜色的 format-at 通用实现
;; 使用 DECSC/DECRC 由终端保存/恢复光标，不依赖内置追踪状态
(define (format-color-at row col color-bytes v)
  (bytes-append format-cursor-save
                (format-cursor-move row col)
                color-bytes
                (format-content v)
                format-reset
                format-cursor-restore))

(define (format-color-at! row col color-bytes v)
  (set-cursor! row col)                              ; 更新到目标位置
  (bytes-append (format-cursor-move row col)
                color-bytes
                (format-content v)
                format-reset))

;; content（无颜色，不需 reset）
;; 同样使用 DECSC/DECRC 保存/恢复光标，不依赖内置追踪状态
(define (format-content-at row col v)
  (bytes-append format-cursor-save
                (format-cursor-move row col)
                (format-content v)
                format-cursor-restore))

(define (format-content-at! row col v)
  (set-cursor! row col)
  (bytes-append (format-cursor-move row col)
                (format-content v)))

;; 16色
(define (format-fg-at row col n v)
  (format-color-at row col (format-fg-base n) v))
(define (format-fg-at! row col n v)
  (format-color-at! row col (format-fg-base n) v))

(define (format-bg-at row col n v)
  (format-color-at row col (format-bg-base n) v))
(define (format-bg-at! row col n v)
  (format-color-at! row col (format-bg-base n) v))

;; RGB
(define (format-rgb-fg-at row col r g b v)
  (format-color-at row col (format-rgb-fg-base r g b) v))
(define (format-rgb-fg-at! row col r g b v)
  (format-color-at! row col (format-rgb-fg-base r g b) v))

(define (format-rgb-bg-at row col r g b v)
  (format-color-at row col (format-rgb-bg-base r g b) v))
(define (format-rgb-bg-at! row col r g b v)
  (format-color-at! row col (format-rgb-bg-base r g b) v))

;; 256色
(define (format-256-fg-at row col n v)
  (format-color-at row col (format-256-fg-base n) v))
(define (format-256-fg-at! row col n v)
  (format-color-at! row col (format-256-fg-base n) v))

(define (format-256-bg-at row col n v)
  (format-color-at row col (format-256-bg-base n) v))
(define (format-256-bg-at! row col n v)
  (format-color-at! row col (format-256-bg-base n) v))

;; RGB前景+背景
(define (format-rgb-fg-bg-at row col fr fg fb br bg bb v)
  (format-color-at row col (format-rgb-fg-bg-base fr fg fb br bg bb) v))
(define (format-rgb-fg-bg-at! row col fr fg fb br bg bb v)
  (format-color-at! row col (format-rgb-fg-bg-base fr fg fb br bg bb) v))
