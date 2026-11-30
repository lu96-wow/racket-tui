#lang racket

;; ════════════════════════════════════════════════════════════════
;; base-kitty/event.rkt —— kitty 事件扩展
;;
;; 关键：kitty-key-event 是 base key-event 的子类型，kitty-mods 是
;; base mods 的子类型。因此：
;;   · 现有 (key-event? ev) 对 kitty 事件仍为 #t
;;   · 现有 (match ev [(key-event k m) ...]) 仍能匹配
;;   · mods->list / no-mods? 等旧访问器继续工作
;;
;; 用户不需要分别处理 key-event 和 kitty-key-event：统一按 key-event
;; 匹配，再用下面的通用访问器读取额外信息：
;;   key-event-type / key-event-text / key-event-shifted-key / key-event-base-key
;;   mods-super? / mods-hyper? / mods-meta? / mods-caps-lock? / mods-num-lock?
;; kitty-key-event-* / kitty-mods-* 仍然保留，供需要明确区分实现时使用。
;; ════════════════════════════════════════════════════════════════

(require "../base/io/event.rkt"
         "key-parse.rkt")

(provide (struct-out kitty-mods)
         (struct-out kitty-key-event)
         kitty-key->event
         ;; 统一访问器：对 base key-event 和 kitty-key-event 都有效
         key-event-type key-event-text
         key-event-shifted-key key-event-base-key
         key-event-press? key-event-repeat? key-event-release?
         mods-super? mods-hyper? mods-meta? mods-caps-lock? mods-num-lock?)

(struct kitty-mods mods
  (super? hyper? meta? caps-lock? num-lock?)
  #:transparent)

(struct kitty-key-event key-event
  (event-type   ; 'press | 'repeat | 'release
   text         ; string | #f
   shifted-key  ; char? | #f
   base-key)    ; char? | #f
  #:transparent)

;; ── 统一访问器 ───────────────────────────────────────────
;; base key-event 没有 event-type/text 字段，统一返回最保守的默认值。
;; 这样调用方只写 (key-event? ev) + 这些访问器，不需要知道底层类型。

(define (key-event-type ev)
  (cond
    [(kitty-key-event? ev) (kitty-key-event-event-type ev)]
    [(key-event? ev) 'press]
    [else (error 'key-event-type "expected key-event, got ~a" ev)]))

(define (key-event-text ev)
  (cond
    [(kitty-key-event? ev) (kitty-key-event-text ev)]
    [(key-event? ev) #f]
    [else (error 'key-event-text "expected key-event, got ~a" ev)]))

(define (key-event-shifted-key ev)
  (cond
    [(kitty-key-event? ev) (kitty-key-event-shifted-key ev)]
    [(key-event? ev) #f]
    [else (error 'key-event-shifted-key "expected key-event, got ~a" ev)]))

(define (key-event-base-key ev)
  (cond
    [(kitty-key-event? ev) (kitty-key-event-base-key ev)]
    [(key-event? ev) #f]
    [else (error 'key-event-base-key "expected key-event, got ~a" ev)]))

(define (key-event-press? ev)   (eq? (key-event-type ev) 'press))
(define (key-event-repeat? ev)  (eq? (key-event-type ev) 'repeat))
(define (key-event-release? ev) (eq? (key-event-type ev) 'release))

;; 对 base mods 返回 #f；对 kitty-mods 返回实际位。
(define (mods-super? m)     (and (kitty-mods? m) (kitty-mods-super? m)))
(define (mods-hyper? m)     (and (kitty-mods? m) (kitty-mods-hyper? m)))
(define (mods-meta? m)      (and (kitty-mods? m) (kitty-mods-meta? m)))
(define (mods-caps-lock? m) (and (kitty-mods? m) (kitty-mods-caps-lock? m)))
(define (mods-num-lock? m)  (and (kitty-mods? m) (kitty-mods-num-lock? m)))

;; Ctrl/Shift 下尽量维持 base 的旧约定：
;;   · legacy Ctrl+a 给出 #\A
;;   · legacy Shift+a 给出 #\A
;; 有 alternate shifted key 时优先用它（flag 4）。
(define (normalize-key key mods shifted)
  (cond
    [(not (char? key)) key]
    [(and (list-ref mods 2) (char? shifted)) shifted]
    [(and (or (list-ref mods 0) (list-ref mods 2))
          (char<=? #\a key #\z))
     (char-upcase key)]
    [else key]))

(define (kitty-key->event k)
  (define raw-mods (kitty-key-mods k))
  (define mods (apply kitty-mods raw-mods))
  (define text (kitty-key-text k))
  (define event-type (kitty-key-event-type k))
  (define shifted (kitty-key-shifted k))
  (define key0 (normalize-key (kitty-key-key k) raw-mods shifted))
  ;; 纯 text 事件（key code 0）没有键码，用 text 的首字符做 key。
  (define key
    (or key0
        (and text (positive? (string-length text)) (string-ref text 0))))
  (if (or key (and text (positive? (string-length text))))
      (kitty-key-event key mods event-type text
                       shifted (kitty-key-base k))
      (other-event 'kitty k mods)))
