#lang racket

;; ════════════════════════════════════════════════════════════════
;; base-kitty/output.rkt —— kitty graphics 输出、图片缓存、placement
;;
;; 复用 base/io/output.rkt 的 put-bytes/flush!/cursor-move；不修改
;; ANSI 输出层。默认不输出 APC，只有探测到 kitty graphics 或显式
;; #:force? 时才发。
;;
;; 缓存语义：
;;   · 同一 image id + 相同数据只传输一次（a=t），之后用 a=p 复用；
;;   · 同 id 数据变化会重新传输，并清掉该 id 的 placement 缓存
;;     （终端在重新传输时会丢弃旧 placement）；
;;   · placement 用 (image-id . placement-id) 唯一标识。
;; ════════════════════════════════════════════════════════════════

(require "../base/io/output.rkt"
         "../base/terminal/features.rkt"
         "../base/terminal/session.rkt"
         "../terminal-support/main.rkt"
         "graphics.rkt")

(provide current-kitty-graphics?
         kitty-graphics-supported?
         current-kitty-unicode-placeholders?
         kitty-unicode-placeholders-supported?
         probe-kitty-graphics!

         (struct-out kitty-placement)
         (struct-out kitty-image-cache)
         current-kitty-image-cache
         make-kitty-image-cache
         kitty-cache-clear!
         kitty-cache-empty?
         kitty-cache-image
         kitty-cache-placement
         kitty-cache-placements

         put-kitty-graphics-command
         kitty-place-image
         kitty-place-image-at
         put-kitty-image
         put-kitty-image-at
         kitty-place-unicode-image
         put-kitty-unicode-placeholder-at
         kitty-placement-delete
         kitty-image-delete
         kitty-image-delete-all)

(define current-kitty-graphics? (make-parameter #f))
(define current-kitty-unicode-placeholders? (make-parameter #f))

(define (kitty-graphics-supported?)
  (and (current-kitty-graphics?) #t))

(define (kitty-unicode-placeholders-supported?)
  (and (current-kitty-graphics?)
       (current-kitty-unicode-placeholders?)
       #t))

;; ── 缓存结构 ─────────────────────────────────────────────

;; kind: 'image | 'unicode
(struct kitty-placement (image-id placement-id rows columns kind)
  #:transparent)

;; images    : hash id -> kitty-image
;; placements: hash (image-id . placement-id) -> kitty-placement
(struct kitty-image-cache (images placements next-placement-id)
  #:mutable
  #:transparent)

(define (make-kitty-image-cache)
  (kitty-image-cache (make-hash) (make-hash) 1))

(define current-kitty-image-cache
  (make-parameter (make-kitty-image-cache)))

(define (placement-key image-id placement-id)
  (cons image-id placement-id))

(define (kitty-cache-clear! [cache (current-kitty-image-cache)])
  (set-kitty-image-cache-images! cache (make-hash))
  (set-kitty-image-cache-placements! cache (make-hash))
  (set-kitty-image-cache-next-placement-id! cache 1)
  (void))

(define (kitty-cache-empty? [cache (current-kitty-image-cache)])
  (and (zero? (hash-count (kitty-image-cache-images cache)))
       (zero? (hash-count (kitty-image-cache-placements cache)))))

(define (kitty-cache-image image-id [cache (current-kitty-image-cache)])
  (hash-ref (kitty-image-cache-images cache) image-id #f))

(define (kitty-cache-placement image-id placement-id
                               [cache (current-kitty-image-cache)])
  (hash-ref (kitty-image-cache-placements cache)
            (placement-key image-id placement-id)
            #f))

(define (kitty-cache-placements [cache (current-kitty-image-cache)])
  (for/list ([p (in-hash-values (kitty-image-cache-placements cache))]) p))

(define (remove-placements-for-image! cache image-id)
  (define ps (kitty-image-cache-placements cache))
  (for ([k (in-list (hash-keys ps))])
    (when (= (car k) image-id)
      (hash-remove! ps k))))

(define (placement-id-used? cache pid)
  (for/or ([p (in-list (kitty-cache-placements cache))])
    (= (kitty-placement-placement-id p) pid)))

(define (find-free-placement-id cache lo hi)
  (for/first ([n (in-range lo (add1 hi))]
              #:unless (placement-id-used? cache n))
    n))

(define (alloc-placement-id! cache #:limit [limit #xFFFFFF])
  (define start (kitty-image-cache-next-placement-id cache))
  (define pid
    (or (and (<= start limit) (find-free-placement-id cache start limit))
        (find-free-placement-id cache 1 limit)
        (error 'kitty-place-image "placement id space exhausted")))
  (set-kitty-image-cache-next-placement-id! cache (add1 pid))
  pid)

(define (register-placement! cache p)
  (hash-set! (kitty-image-cache-placements cache)
             (placement-key (kitty-placement-image-id p)
                            (kitty-placement-placement-id p))
             p))

;; ── 能力探测 ─────────────────────────────────────────────

;; 发 APC 查询。只在 raw 模式、应用事件循环开始前调用。
;; 非 kitty 终端可能把 APC 泄漏到屏幕，因此必须显式 opt-in。
(define (kitty-unicode-query)
  (query 'kitty-unicode
         format-kitty-feature-query
         kitty-unicode-feature-reply?))

(define (probe-kitty-graphics!
         #:in [in (current-input-port)]
         #:out [out (current-output-port)]
         #:timeout [timeout 0.30]
         #:idle [idle 0.05])
  (define-values (graphics? unicode?)
    (with-handlers ([exn? (λ (e)
                            (eprintf "kitty graphics probe failed: ~a\n"
                                    (exn-message e))
                            (values #f #f))])
      (define-values (_raw results)
        (run-queries/raw (list (kitty-graphics-query) (kitty-unicode-query))
                         #:in in #:out out
                         #:timeout timeout #:idle idle))
      (values (and (hash-ref results 'kitty-graphics #f) #t)
              (and (hash-ref results 'kitty-unicode #f) #t))))
  (current-kitty-graphics? (or graphics? unicode?))
  (current-kitty-unicode-placeholders? unicode?)
  graphics?)

;; ── 输出原语 ─────────────────────────────────────────────

(define (put-chunks! chunks)
  (for ([b (in-list chunks)]) (put-bytes b))
  (flush!))

(define (graphics-ok? force?)
  (or force? (kitty-graphics-supported?)))

(define (unicode-ok? force?)
  (or force? (kitty-unicode-placeholders-supported?)))

(define (put-kitty-graphics-command control payload #:force? [force? #f])
  (if (graphics-ok? force?)
      (begin
        (put-chunks! (format-kitty-graphics-command control payload))
        #t)
      #f))

;; 确保图片数据已经在终端里。返回是否真的传输了。
(define (ensure-transmitted! cache img #:force? [force? #f])
  (define id (kitty-image-id img))
  (define prev (kitty-cache-image id cache))
  (cond
    [(and (not force?) prev (equal? prev img))
     #f]
    [else
     (when prev
       ;; 终端在重新传输同一 id 时会丢弃旧 placement。
       (remove-placements-for-image! cache id))
     (put-chunks! (format-kitty-transmit img))
     (hash-set! (kitty-image-cache-images cache) id img)
     #t]))

;; ── 普通图片 placement ───────────────────────────────────

(define (find-unicode-placement cache image-id rows columns)
  (for/first ([p (in-list (kitty-cache-placements cache))]
              #:when (and (= (kitty-placement-image-id p) image-id)
                          (eq? (kitty-placement-kind p) 'unicode)
                          (= (kitty-placement-rows p) rows)
                          (= (kitty-placement-columns p) columns)))
    p))

;; 在当前位置显示图片。返回 kitty-placement 或 #f。
(define (kitty-place-image img
                           #:placement-id [placement-id #f]
                           #:columns [columns #f]
                           #:rows [rows #f]
                           #:force? [force? #f])
  (and (graphics-ok? force?)
       (let* ([cache (current-kitty-image-cache)]
              [id (kitty-image-id img)]
              [pid (or placement-id (alloc-placement-id! cache))])
         (ensure-transmitted! cache img)
         (put-chunks! (format-kitty-place id pid
                                          #:columns columns
                                          #:rows rows))
         (define p (kitty-placement id pid rows columns 'image))
         (register-placement! cache p)
         p)))

(define (kitty-place-image-at row col img
                              #:placement-id [placement-id #f]
                              #:columns [columns #f]
                              #:rows [rows #f]
                              #:force? [force? #f])
  (and (graphics-ok? force?)
       (begin
         (cursor-move row col)
         (kitty-place-image img
                            #:placement-id placement-id
                            #:columns columns
                            #:rows rows
                            #:force? force?))))

(define (put-kitty-image img #:placement-id [placement-id #f]
                         #:columns [columns #f]
                         #:rows [rows #f]
                         #:force? [force? #f])
  (and (kitty-place-image img
                          #:placement-id placement-id
                          #:columns columns
                          #:rows rows
                          #:force? force?)
       #t))

(define (put-kitty-image-at row col img
                            #:placement-id [placement-id #f]
                            #:columns [columns #f]
                            #:rows [rows #f]
                            #:force? [force? #f])
  (and (kitty-place-image-at row col img
                             #:placement-id placement-id
                             #:columns columns
                             #:rows rows
                             #:force? force?)
       #t))

;; ── Unicode placeholder ──────────────────────────────────

;; 创建不可见的 virtual placement（不输出占位文本）。
(define (kitty-place-unicode-image img rows columns
                                   #:placement-id [placement-id #f]
                                   #:force? [force? #f])
  (and (unicode-ok? force?)
       (let* ([cache (current-kitty-image-cache)]
              [id (kitty-image-id img)]
              [mode (placeholder-color-mode)]
              [limit (if (eq? mode 'truecolor) #xFFFFFF #xFF)]
              [pid (or placement-id (alloc-placement-id! cache #:limit limit))])
         (ensure-transmitted! cache img #:force? #f)
         (put-chunks! (format-kitty-virtual-placement id pid columns rows))
         (define p (kitty-placement id pid rows columns 'unicode))
         (register-placement! cache p)
         p)))

(define (placeholder-color-mode)
  (case (features-color (current-features))
    [(truecolor) 'truecolor]
    [(256) '256]
    [else '16]))

;; 创建 virtual placement 并在 (row,col) 输出 rows×columns 个占位字符。
(define (put-kitty-unicode-placeholder-at row col img rows columns
                                          #:placement-id [placement-id #f]
                                          #:background [background #f]
                                          #:force? [force? #f])
  (and (unicode-ok? force?)
       (let* ([cache (current-kitty-image-cache)]
              [id (kitty-image-id img)]
              [existing
               (if placement-id
                   (kitty-cache-placement id placement-id cache)
                   (find-unicode-placement cache id rows columns))]
              [p
               (if (and existing
                        (eq? (kitty-placement-kind existing) 'unicode)
                        (= (kitty-placement-rows existing) rows)
                        (= (kitty-placement-columns existing) columns))
                   existing
                   (kitty-place-unicode-image img rows columns
                                              #:placement-id placement-id
                                              #:force? force?))])
         (and p
              (let* ([pid (kitty-placement-placement-id p)]
                     [bytes (format-kitty-unicode-placeholder
                             id pid rows columns
                             #:row row #:col col
                             #:color-mode (placeholder-color-mode)
                             #:background background)])
                (put-bytes bytes)
                (flush!)
                #t)))))

;; ── 删除 ─────────────────────────────────────────────────

(define (kitty-placement-delete image-id placement-id #:force? [force? #f])
  (and (graphics-ok? force?)
       (begin
         (put-chunks! (format-kitty-delete-placement
                       image-id #:placement-id placement-id))
         (hash-remove! (kitty-image-cache-placements (current-kitty-image-cache))
                       (placement-key image-id placement-id))
         #t)))

(define (kitty-image-delete id #:force? [force? #f])
  (and (graphics-ok? force?)
       (let ([cache (current-kitty-image-cache)])
         (put-chunks! (format-kitty-graphics-delete id))
         (hash-remove! (kitty-image-cache-images cache) id)
         (remove-placements-for-image! cache id)
         #t)))

(define (kitty-image-delete-all #:force? [force? #f])
  (and (graphics-ok? force?)
       (begin
         (put-chunks! (format-kitty-graphics-delete-all))
         (kitty-cache-clear!)
         #t)))
