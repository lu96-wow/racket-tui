#lang racket

;; 滚动/拖动演示。
;;
;; 全屏填满字符；中间有一个矩形框。
;;   · 方向键：框内字符向该方向滚动（Up 让字符向上跑）
;;   · 鼠标左键拖动矩形框：移动窗口
;;   · 滚轮在框内：上下滚动
;;   · q / Esc：退出
;;
;; 运行: racket demo/scroll.rkt

(require "../main.rkt")

;; ── 字符画布 ─────────────────────────────────────────────

(define alphabet
  "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz!@#$%^&*()_+=[]{};:',.<>/?-")

(define (canvas-char x y)
  ;; 不追求随机，只要每个坐标的字符稳定且看起来有纹理。
  (string-ref alphabet
              (modulo (+ (* x 17) (* y 31) (quotient (* x y) 3))
                      (string-length alphabet))))

;; ── 状态 ─────────────────────────────────────────────────

(define-values (r0 c0) (get-window-size))
;; script / 某些 pty 会报 0x0，此时退回到默认尺寸。
(define rows (if (and r0 (positive? r0)) r0 24))
(define cols (if (and c0 (positive? c0)) c0 80))

;; 框（1-based，闭区间）
(define box-w (min 32 (max 12 (- cols 8))))
(define box-h (min 12 (max 6 (- rows 6))))
(define box-x (max 1 (quotient (- cols box-w) 2)))
(define box-y (max 1 (quotient (- rows box-h) 2)))

;; 框内视口偏移：按 Up 时 oy 增加，即字符整体向上移动
(define view-x 0)
(define view-y 0)

;; 拖动状态
(define dragging? #f)
(define drag-x 0)
(define drag-y 0)

(define running? #t)

(define (clamp v lo hi) (max lo (min hi v)))

(define (fit-box!)
  ;; 底部留一行状态栏；框至少保留 3x3，避免终端变小时越界。
  (set! box-w (clamp box-w 3 (max 3 (sub1 cols))))
  (set! box-h (clamp box-h 3 (max 3 (- rows 2))))
  (set! box-x (clamp box-x 1 (max 1 (- cols box-w -1))))
  (set! box-y (clamp box-y 1 (max 1 (- rows box-h)))))

(define (box-inside? x y)
  (and (>= x box-x) (<= x (+ box-x (sub1 box-w)))
       (>= y box-y) (<= y (+ box-y (sub1 box-h)))))

(define (box-interior? x y)
  (and (> x box-x) (< x (+ box-x (sub1 box-w)))
       (> y box-y) (< y (+ box-y (sub1 box-h)))))

(define title " drag ")

(define (title-start)
  (+ box-x (quotient (- box-w (string-length title)) 2)))

(define (top-border-char x)
  (cond
    [(or (= x box-x) (= x (+ box-x (sub1 box-w)))) #\+]
    [(and (>= box-w (+ 2 (string-length title)))
          (>= x (title-start))
          (< x (+ (title-start) (string-length title))))
     (string-ref title (- x (title-start)))]
    [else #\-]))

(define (frame-char x y)
  (cond
    ;; 上边框
    [(= y box-y) (top-border-char x)]
    ;; 下边框
    [(= y (+ box-y (sub1 box-h)))
     (if (or (= x box-x) (= x (+ box-x (sub1 box-w)))) #\+ #\-)]
    ;; 左右边框
    [(or (= x box-x) (= x (+ box-x (sub1 box-w)))) #\|]
    ;; 框内：按 view-x/view-y 偏移取画布字符
    [(box-interior? x y)
     (canvas-char (+ view-x (- x box-x 1))
                  (+ view-y (- y box-y 1)))]
    ;; 框外：静态背景
    [else (canvas-char x y)]))

(define (row-string y)
  (if (= y rows)
      (status-string)
      (list->string
       (for/list ([x (in-range 1 (add1 cols))])
         (frame-char x y)))))

(define (status-string)
  (define s (format "box ~a,~a  view ~a,~a  arrows: scroll  drag: move  wheel: scroll  q: quit"
                    box-x box-y view-x view-y))
  (cond
    [(>= (string-length s) cols) (substring s 0 cols)]
    [else (string-append s (make-string (- cols (string-length s)) #\space))]))

(define (draw!)
  (define frame
    (apply bytes-append
           (for/list ([y (in-range 1 (add1 rows))])
             (bytes-append
              (format-cursor-move y 1)
              (string->bytes/utf-8 (row-string y))))))
  (put-bytes frame)
  (flush!))

(define (scroll! dx dy)
  (set! view-x (+ view-x dx))
  (set! view-y (+ view-y dy))
  (draw!))

(define (move-box! dx dy)
  (set! box-x (clamp (+ box-x dx) 1 (max 1 (- cols box-w -1))))
  (set! box-y (clamp (+ box-y dy) 1 (max 1 (- rows box-h))))
  (draw!))

;; ── 事件处理 ─────────────────────────────────────────────

(define handler
  (build-input
   #:up    (λ () (scroll! 0 1))
   #:down  (λ () (scroll! 0 -1))
   #:left  (λ () (scroll! 1 0))
   #:right (λ () (scroll! -1 0))
   #:key   (λ (key mods)
             (case key
               [(#\q) (set! running? #f)]
               [(escape) (set! running? #f)]
               [else (void)]))
   #:mouse (λ (action button x y mods)
             (cond
               ;; 左键按下在框内 → 开始拖动
               [(and (eq? action 'press) (eq? button 'left) (box-inside? x y))
                (set! dragging? #t)
                (set! drag-x x)
                (set! drag-y y)]
               ;; 按住移动 → 框跟随
               [(and (eq? action 'move) dragging?)
                (define dx (- x drag-x))
                (define dy (- y drag-y))
                (set! drag-x x)
                (set! drag-y y)
                (move-box! dx dy)]
               [(eq? action 'release)
                (set! dragging? #f)]
               ;; 滚轮：只在框内响应
               [(and (eq? action 'scroll) (box-inside? x y))
                (if (eq? button 'up)
                    (scroll! 0 1)
                    (scroll! 0 -1))]
               [else (void)]))
   #:resize (λ (r c)
              (set! rows r)
              (set! cols c)
              (fit-box!)
              (draw!))))

;; ── 主循环 ───────────────────────────────────────────────

(with-tui
 (λ ()
   (fit-box!)
   (cursor-hide)
   (draw!)
   (loop-input/stop (not running?) handler)))
