# racket-tui

A terminal UI library for Racket — mouse, true color, bracketed paste, window resize.

> **Linux / Android(Termux).** 本项目直接绑定 Linux 的 `termios` / `signalfd` / `ioctl`，不兼容其他系统。
> Termux 用的是 Racket BC，`(system-type 'os*)` 返回 `'android`（底层仍是 Linux 内核 + bionic），已在守卫里一并放行。
> Termux 的 SELinux 不给 app 读 `/proc/self/task/*/status`，resize 的全线程掩码校验会自动跳过（可用 `TUI_RESIZE_PROC_CHECK=1` 强制）。
> 在非 Linux/Android 上 `(require tui)` 会因 FFI 符号（`tcgetattr` / `signalfd`）不存在而在加载时报错。

![Demo](a.gif)

## Tutorial

- English (Scribble, for the Racket documentation site): [`cursor/index.scrbl`](cursor/index.scrbl)
- 中文（GitHub 版）: [`cursor/README.md`](cursor/README.md)

## Install

```bash
raco pkg install https://github.com/lu96-wow/racket-tui.git
or
raco pkg install racket-tui
```

### Termux

在 Termux 安装前需要先装 `libsqlite` 库，否则文档（Scribble）构建失败：

```bash
pkg install libsqlite
raco pkg install racket-tui
```

或者跳过文档构建：

```bash
raco pkg install --no-docs racket-tui
```

包名由 `info.rkt` 指定为 `tui`，安装后：

```racket
(require tui)
```

## Uninstall

```bash
raco pkg uninstall racket-tui
```

## Development

```bash
git clone https://github.com/lu96-wow/racket-tui.git
cd racket-tui
raco pkg install --link
```

## Quick Start

窗口起始点为: (1 1)

```racket
#lang racket

(require tui)

;; Method 1: Direct output (immediately displayed)
(with-tui
 (λ ()
   (screen-clear)
   (cursor-hide)
   (put-rgb-fg 255 100 0 "Hello TUI!")
   (put-at 5 10 "Direct output")
   (sleep 2)))

;; Method 2: Batch output with put-format-bytes (auto collect + flush)
;; format-reset only needs to be called once at the end
(with-tui
 (λ ()
   (screen-clear)
   (put-format-bytes
    (format-cursor-move 5 10)
    (format-rgb-fg 0 255 0) #"Green text"
    (format-cursor-move 6 10)
    (format-256-fg 46) #"Bright green"
    format-reset)
   (sleep 2)))
```

## Char Backend (AI-driven debugging, no TTY)

`tui/char` is a drop-in mirror of the output / input / style API whose output
goes to an in-memory character grid instead of the terminal. It renders each
frame as plain text (no escape codes), which makes it easy for AI agents, tests
and CI to inspect UI state without a terminal.

```racket
(require tui)        ; real terminal
(require tui/char)   ; character grid
```

```racket
#lang racket
(require tui/char)

(parameterize ([current-screen-size (cons 6 30)])   ; 尺寸走 parameter，同 base
 (with-tui
  (λ ()
    (put-bytes
     (bytes-append
      format-screen-clear
      (format-cursor-move 1 1)
      (format-rgb-fg 255 255 0 "=== TUI Demo ===")
      (format-cursor-move 3 1)
      (format-256-fg 46 "count = 42")))
    (displayln (char-frame)))))
```

```
=== TUI Demo ===

count = 42
```

Highlights:

- `tui/char` is an **independent test sandbox**, not a drop-in for `tui`: it
  implements the output / input / style / event concepts itself (same names for
  convenience), and the intended flow is to get an app working against it, then
  port it to `tui` by hand. `tui` carries no char-specific code. Capability
  probing (`probe-caps`, `features`, `current-features`,
  `use-color-from-features!`, …) is `tui`-only; `tui/char` infers its color tier
  from `$TERM` and adds a debug-only layer (`current-screen-size`, frame
  history/diffs, input DSL).
- **No termios / FFI**: runs on any platform and sandbox (non-Linux, CI, AI
  environments); `tui` itself is Linux-only.
- `format-*` returns ops instead of ANSI bytes, so there is **no ANSI parsing** on
  the main path; a parser is kept only as a test oracle.
- `bytes-append` is shadowed (module-local) to make the batch idiom work as-is.
- Query cursor position and per-cell attributes on demand.
- Scripted input with an ergonomic DSL (`char-input-push! "hello" 'ctrl #\c
  'paste "..." 'resize 40 120`) + full event loop with `build-input` /
  `loop-input/stop`, so it runs headless.
- Bounded by design: blocking input by default, frame deduplication, and a
  `char-run` runner that renders once per scripted event — headless loops never
  spin or flood frames. `char-run #:diff? #t` returns the first frame followed by
  one diff per change.
- Lazy observation: deduped frames go into a bounded in-memory history
  (`char-history`, `char-history-ref`) so colors/attributes stay queryable. Frame
  dedup covers text **and** styles, `char-diff` / `char-style-diff` (and
  `char-log-enable!`) print **only what changed**, and the full frame / per-cell
  styles are fetched on demand (`char-frame`, `screen-styled-cells`,
  `screen-attr-ranges`).
- Real-time debugging: a producer thread feeds `char-input-push!` while a
  blocking `loop-input/stop` draws and `char-log-enable!` streams only the diffs
  — see `demo/char-live-debug.rkt`.

Full documentation: [`base-char/README.md`](base-char/README.md).

## Kitty Backend (explicit kitty keyboard / graphics)

`tui/kitty` is the explicit kitty startup path. It reuses the whole `base`
terminal/output stack and adds the kitty keyboard protocol plus optional
kitty graphics; it is not a fork of `base`.

```racket
(require tui)        ; ANSI/default entry
(require tui/kitty)  ; explicit kitty entry (also re-exports the base API)
```

### Startup

```racket
(require tui/kitty)

(with-kitty
 (λ ()
   (screen-clear)
   (define ev (read-event))
   ...))
```

- `#:flags` defaults to `1` (disambiguate). Use `#:flags 3` for
  press/repeat/release.
- `#:strict? #f` (default) falls back to ANSI when the terminal does not answer
  the kitty keyboard query; `#:strict? #t` raises instead.
- `#:probe-graphics? #f` (default) keeps all graphics/APC queries off.
- Mirrored lifecycle helpers: `with-kitty-nobuffer`,
  `with-kitty-nobuffer-echo`, `tui-init-kitty`,
  `tui-init-kitty-no-buffer`, `tui-init-kitty-no-buffer-echo`,
  `tui-exit-kitty`.

### One event type

ANSI and kitty both arrive as `key-event`; no second branch is required:

```racket
(define ev (read-event))
(match ev
  [(key-event key mods)
   (list key mods
         (key-event-type ev)      ; 'press / 'repeat / 'release
         (key-event-text ev)      ; #f for plain ANSI
         (key-event-shifted-key ev)
         (key-event-base-key ev))])
```

Generic accessors work for both backends:

```racket
key-event-type key-event-text
key-event-shifted-key key-event-base-key
key-event-press? key-event-repeat? key-event-release?
mods-super? mods-hyper? mods-meta? mods-caps-lock? mods-num-lock?
```

Plain ANSI events return `'press` / `#f` for the kitty-specific accessors.

### build-input

`tui/kitty` exports the kitty-aware `build-input`:

```racket
(build-input
 #:key         (λ (key mods) ...)
 #:text        (λ (s) ...)
 #:key-release (λ (key mods) ...)
 #:key-repeat  (λ (key mods) ...)
 #:any         (λ (ev) ...))
```

Release events are not delivered to `#:key` by default. Repeat events use
`#:key-repeat` when provided. Super/Hyper/Meta are not treated as text;
CapsLock/NumLock do not block text input.

### Graphics

```racket
(with-kitty #:probe-graphics? #t
 (λ ()
   (define img (kitty-image 1 2 1 'rgb #"\0\0\0\0\0\0"))
   (put-kitty-image img)))
```

`kitty-image` mirrors kitty's control keys directly: `'rgb` (`f=24`, 3 B/px),
`'rgba` (`f=32`, 4 B/px, straight alpha), `'png` (`f=100`), and `'indexed` /
`'indexed-alpha` (`f=8` / `f=16`, palette indices). `data` is either the payload
bytes or a `kitty-payload` created with `make-kitty-payload`, which selects the
medium (`'direct`, `'file`, `'temp-file`, `'shm`) and the optional `o=z`
compression / `S` size / `O` offset. No decoding, scaling or color conversion
happens here: bytes are forwarded verbatim apart from the base64 + chunking that
the protocol requires.

```racket
;; the terminal reads the file itself (t=f); we never open it
(put-kitty-image
 (kitty-image 1 #f #f 'png
              (make-kitty-payload "/tmp/frame.png" #:medium 'file)))
```

Bring your own decoder: the byte layouts above are what `racket/draw`,
`pict`, `2htdp/image`, `images/flomap`, and catalog packages such as `tiff` or
`opencv` can produce. Channel order, premultiplied alpha, row padding and
float/HDR data are the caller's responsibility; `file/gzip`'s `deflate` is raw
RFC 1951, not the RFC 1950 ZLIB that `o=z` expects.

- `put-kitty-image` / `put-kitty-image-at` are gated: they return `#f` when
  graphics were not detected; use `#:force? #t` to send anyway.
- Images are cached by id: the first placement transmits (`a=t`), later
  placements reuse it (`a=p`). Same id with changed data retransmits and
  invalidates that id's placements.
- `kitty-place-image` accepts an explicit placement id; reusing it moves/replaces
  the placement. `kitty-placement-delete`, `kitty-image-delete` and
  `kitty-image-delete-all` update the cache.
- `a=t` / `a=p` use `q=2`, so the terminal does not emit acknowledgements into
  the input stream.

```racket
;; explicit placement / scaled placement
(kitty-place-image img #:placement-id 7)
(put-kitty-image-at 5 10 img #:columns 24 #:rows 8)

;; cache queries
(kitty-cache-image 1)
(kitty-cache-placement 1 7)
(kitty-cache-placements)
(kitty-cache-empty?)
```

### Unicode placeholder

```racket
;; transmit + virtual placement + 2x3 placeholder block
(put-kitty-unicode-placeholder-at
 5 10 img 2 3
 #:placement-id 7
 #:background #f)

;; only the invisible virtual placement
(kitty-place-unicode-image img 2 3 #:placement-id 7)
```

Placeholder cells use `U+10EEEE`. Row/column and the high image-id byte are
encoded with combining diacritics; the image id becomes the foreground color and
the placement id becomes the underline color. Truecolor uses a 24-bit id plus a
high-byte diacritic; 256/16-color mode is limited to 8-bit ids. The diacritic
table limits `rows`/`columns` to 297.

Probing (`#:probe-graphics? #t`) sends both the basic graphics query and the
Unicode-placeholder feature query `a=q,i=31,e=T,U=1`. Results are available as
`current-kitty-graphics?` and `current-kitty-unicode-placeholders?`.

### Demos

```bash
racket demo/kitty-input.rkt     # raw/event/callback, all mods, scrollable log
racket demo/kitty-graphics.rkt  # normal placement + Unicode placeholder
```

`demo/kitty-input.rkt` uses `↑/↓`, `PgUp/PgDn`, `Home/End` and the mouse wheel
to scroll the log; `Ctrl/Alt + navigation` keys are logged as normal events.

### Notes

- `read-event/raw` is low-level and may return `EVENT-READY` for kitty keys;
  application code should use `read-event` / `build-input`.
- No built-in image decoder: pass RGB/RGBA/PNG bytes, or use `#:medium 'file`
  and let the terminal read the file. Image libraries are not dependencies.
- No animation frames or relative placements.
- tmux/screen does not automatically enable the kitty keyboard protocol.
- `tui/char` does not emulate the kitty byte stream.

Full documentation: [`base-kitty/README.md`](base-kitty/README.md).

## Output System

### Immediate Output Functions (put- prefix)

Output directly to the terminal, displayed immediately:

```racket
;; Basic output
(put "Hello")
(put-string "text")
(put-bytes #"bytes")
(put-char #\A)
(put-byte 65)
(put-newline)

;; Cursor control
(cursor-up 1)
(cursor-down 1)
(cursor-left 1)
(cursor-right 1)
(cursor-move 5 10)
(cursor-col 20)
(cursor-home)
(cursor-hide)
(cursor-show)

;; Screen control
(screen-clear)
(screen-clear-below)
(screen-clear-above)
(line-clear)
(line-clear-right)
(line-clear-left)
(line-clear-row 3)   ; clear row 3, keep cursor where it was
(buffer-alt-enable)
(buffer-alt-disable)

;; Scrolling (VT100 DECSTBM + SU/SD/IL/DL)
(scroll-region 2 20)   ; region rows 2..20 (1-based, inclusive); homes cursor
(scroll-up 1)          ; scroll region up 1 line (cursor unchanged)
(scroll-down 1)
(line-insert 1)        ; insert blank line(s) at cursor row
(line-delete 1)
(scroll-region-reset)  ; restore full-screen region; homes cursor

;; Positioned output
(put-at 5 10 "Text")
(put-at! 5 10 "Text")
```

相对光标移动（`cursor-up/down/left/right`）的 `n = 0` 按 `1` 处理，与终端
`CSI 0 A/B/C/D` 的语义一致。

### Color Output (Immediate)

```racket
;; 16-color
(clr-red) (bclr-blue)    ; 立即上色的 thunk（= (color-fg 1) / (color-bg 4)）
(put-styled 'error "Error message")

;; True color (RGB)
(put-rgb-fg 255 100 0 "Orange text")
(put-rgb-bg 0 0 255 "Blue background")
(put-rgb-fg-bg 255 255 0 0 0 255 "Yellow text on blue background")

;; 256-color
(put-256-fg 46 "Bright green")
(put-256-bg 124 "Dark red background")

;; Positioned color output
(put-rgb-fg-at 5 10 255 128 0 "Orange text")
(put-rgb-fg-at! 5 10 255 128 0 "Orange text")
```

## Format Functions (format- prefix)

Return byte strings without outputting, used for batch collection:

```racket
;; Use put-format-bytes for one-shot collection + output
;; format-reset only needed once at the end
(put-format-bytes
 format-screen-clear
 format-cursor-hide
 (format-cursor-move 5 10)
 (format-cursor-up 2)
 (format-cursor-home)

 (format-rgb-fg 255 0 0) #"Red"
 (format-rgb-bg 0 0 255) #"Blue"
 (format-256-fg 46) #"Green"
 (format-rgb-fg-bg 255 255 0 0 0 255) #"Yellow/Blue"

 (format-styled (style->bytes 'error) "Bold Red")
 format-reset)
```

## Available Format Functions

| Function | Description | Equivalent Output Function |
|------|------|--------------|
| (format-cursor-move row col) | Move cursor | cursor-move |
| (format-cursor-up n) | Cursor up | cursor-up |
| (format-cursor-down n) | Cursor down | cursor-down |
| (format-cursor-left n) | Cursor left | cursor-left |
| (format-cursor-right n) | Cursor right | cursor-right |
| (format-cursor-col n) | Move to column | cursor-col |
| format-cursor-home | Home position | cursor-home |
| format-cursor-hide | Hide cursor | cursor-hide |
| format-cursor-show | Show cursor | cursor-show |
| format-screen-clear | Clear screen | screen-clear |
| format-screen-clear-below | Clear below | screen-clear-below |
| format-screen-clear-above | Clear above | screen-clear-above |
| format-line-clear | Clear line | line-clear |
| format-line-clear-right | Clear right | line-clear-right |
| format-line-clear-left | Clear left | line-clear-left |
| (format-line-clear-row row) | Clear given row, cursor restored | (line-clear-row row) |
| (format-scroll-region top bottom) | Set scroll region (DECSTBM) | scroll-region |
| format-scroll-region-reset | Reset scroll region | scroll-region-reset |
| (format-scroll-up n) | Scroll region up (SU) | scroll-up |
| (format-scroll-down n) | Scroll region down (SD) | scroll-down |
| (format-line-insert n) | Insert lines (IL) | line-insert |
| (format-line-delete n) | Delete lines (DL) | line-delete |
| format-buffer-alt-enable | Enable alt buffer | buffer-alt-enable |
| format-buffer-alt-disable | Disable alt buffer | buffer-alt-disable |
| format-reset | Reset styling | style-reset |
| (format-rgb-fg r g b v) | RGB foreground bytes | put-rgb-fg |
| (format-rgb-bg r g b v) | RGB background bytes | put-rgb-bg |
| (format-rgb-fg-bg fr fg fb br bg bb v) | RGB fg+bg bytes | put-rgb-fg-bg |
| (format-256-fg n v) | 256 foreground bytes | put-256-fg |
| (format-256-bg n v) | 256 background | put-256-bg |
| (format-styled style-bytes v) | Styled text | put-styled |

## Scrolling

滚动区域是 VT100/ECMA-48 基线能力，不做能力探测；目标终端（xterm、VTE、
kitty、foot、WezTerm、tmux、Linux console 等）都支持。

> **注意：这里是“整行、全宽”滚动。**
> `DECSTBM` 只设置上下边界，`SU/SD/IL/DL` 都以整行为单位作用于整个终端宽度。
> 任意矩形（只滚某几列）不是 VT100 基线能力：`demo/scroll.rkt` 的矩形框是
> **应用层 viewport**，通过逐格重绘实现，不是终端原生矩形滚动。
> 终端原生左右边界需要 `DECSLRM`（`CSI ?69h` + `CSI Pl;Pr s`），当前未实现，
> 且支持度不如垂直滚动。

```racket
;; 只滚 row 2..20。DECSTBM 会把光标归位到 (1,1)，tracked cursor 同步更新。
(scroll-region 2 20)
(put-at 2 1 "new line")   ; 重画区域顶部
(scroll-up 1)             ; 区域整体上滚，底部出现空行
(scroll-region-reset)     ; 恢复全屏

;; 在光标行插入/删除行（光标不动）
(cursor-move 5 1)
(line-insert 1)
(line-delete 1)
```

- `scroll-up` / `scroll-down` / `line-insert` / `line-delete` 的 `n` 为 0 时按 1 处理。
- `n` 超过区域高度时只作用于整个区域，不会越界。
- 光标在滚动区域外时，`line-insert` / `line-delete` 是 no-op（与 xterm 一致）。
- 这些原语只控制**应用输出**，不控制终端模拟器的 scrollback 历史。
- 滚轮输入已经支持：`#:mouse` 回调会收到 `action = 'scroll`，`button` 为 `'up`/`'down`；
  用它将 viewport 的 top-index 加/减即可。
- 备用屏下没有 scrollback；主屏下的自然输出滚动会进入终端历史。
- `tui-exit` / `with-tui` 退出时会自动发送 `CSI r` 恢复全屏区域，避免把会话状态留给 shell。

底层等价序列：`CSI top;bottom r`、`CSI n S`、`CSI n T`、`CSI n L`、`CSI n M`。

交互演示（全屏字符 + 可拖动矩形框 + 方向键滚动框内内容）：

```bash
racket demo/scroll.rkt
```

- 方向键：框内字符向对应方向滚动
- 鼠标左键拖动框：移动窗口
- 框内滚轮：上下滚动
- `q` / `Esc`：退出

## Style System

样式是**命名的颜色+属性集合**：先注册（`style-define!`），后按名使用。
颜色和属性都是 thunk，按注册顺序依次输出转义序列。

### 定义与使用

```racket
;; 定义：颜色 + 属性 任意组合，顺序即应用顺序
(style-define! 'fancy clr-yellow bclr-blue attr-bold attr-underline)

;; 直接输出带样式文本（自动 reset）
(put-styled 'fancy "Combined style")

;; 带位置输出
(put-styled-at  5 10 'fancy "fixed position")  ; 不改变跟踪光标
(put-styled-at! 5 10 'fancy "updates cursor")  ; 更新跟踪光标
```

### 双 registry 自动回退（256 / 16 色）

每个样式同时注册在 256 色表和 16 色表里。`tui-init` 探测终端能力后（`use-color-from-features!`）选当前表：

| 构造器 | 256 色终端 | 16 色终端 |
|--------|-----------|-----------|
| `clr-*` `bclr-*` `attr-*` | 同值 | 同值 |
| `(color-fg* c256 c16)` | c256 | c16 |

```racket
;; 同一样式在不同终端自动选色
(style-define! 'status (color-fg* 46 2) attr-bold)  ; 256: 亮绿 / 16: 绿
```

### 批量输出（format 形态）

```racket
(put-format-bytes
 (format-styled 'title "Title")
 (format-styled 'info "body text"))   ; 每个 format-styled 自带 reset
```

### style->bytes 预计算

```racket
(define title-bytes (style->bytes 'title))   ; 缓存转义序列，避免重复查找
(put-bytes (bytes-append title-bytes (format-content "Hi") format-reset))
```

### 内置样式

库预注册了一批语义化样式，可直接使用：

```racket
(put-styled 'error "错误")  (put-styled 'warning "警告")
(put-styled 'info "信息")   (put-styled 'success "成功")
(put-styled 'title "标题")  (put-styled 'heading "标题行")
```

完整清单：基本 `red green blue yellow cyan magenta white`；级别 `error warning info success`；
文本 `title subtitle heading border border-bold`；控件 `button button-hover button-pressed button-disabled`；
菜单 `menu-item menu-selected menu-key menu-shortcut`；列表 `list-item list-selected list-alternate`；
对话框 `dialog-title dialog-body dialog-button dialog-highlight`；状态 `status-bar status-good status-warning status-bad`；
输入 `input-normal input-focus input-error`；其他 `cursor selection scroll-track scroll-thumb`。

### 注意

- 未定义的样式名是 **no-op**（`style-apply!`/`style->bytes` 输出空，不报错）
- `style-define!` 同名重复定义会覆盖
- `current-registry` 是 parameter，可用 `parameterize` 临时切换表（`use-16color!`/`use-256color!` 即设置它）

## Input Design

`read-event` returns a normalized `event?` struct — the event type is
determined by semantics, not by byte encoding. `build-input` is the
recommended high-level dispatcher built on top of it.

### Events

```racket
(require tui)

(define ev (read-event))         ;; 阻塞，返回 event?
;; event? 是以下之一:
;;   (key-event key mods)          key: char? | symbol?（'up 'tab 'enter ...）
;;   (paste-event bytes text)      原始字节 + 解码后的 string
;;   (mouse-event action button x y mods)
;;   (resize-event rows cols)
;;   (null-event)                  仅 read-event-noblock
;;   (other-event type data mods)  无法识别的序列
```

修饰键是 `mods` 结构体，用 `mods-ctrl?` / `mods-alt?` / `mods-shift?` 读取，
`(mods->list m)` 可转回旧的三元组。

### Recommended: build-input

`build-input` 直接可用（`(require tui)` 即可）：

```racket
(define handler
  (build-input
    #:text    (lambda (s) (insert-text s))          ;; 可打印字符 + 粘贴
    #:key     (lambda (key mods) ...)               ;; 其余所有键
    #:up      (lambda () (cursor-up 1))
    #:down    (lambda () (cursor-down 1))
    #:left    (lambda () (cursor-left 1))
    #:right   (lambda () (cursor-right 1))
    #:enter   (lambda () (newline))
    #:mouse   (lambda (action button x y mods) ...)
    #:resize  (lambda (rows cols) (printf "Window: ~ax~a\n" rows cols))
    #:any     (lambda (ev) (printf "Unhandled: ~a\n" ev))))

;; One-line event loop; handler 的类型是 (-> event? any)
(loop-input handler)
```

All keyword arguments are optional. Supported events:

| Argument | Callback Signature | Description |
|----------|-------------------|-------------|
| `#:key` | `(lambda (key mods) ...)` | 每个未被快捷回调 / `#:text` 消费的键；`key` 是 **char?**（可打印或控制字符）或 **symbol?**（`'up` `'tab` `'enter` `'escape` `'backspace` `'del` `'backtab` 等）；`mods` 是 **mods 结构体** |
| `#:text` | `(lambda (str) ...)` | **文本输入统一通道**；`str` 是 **string?**（一个可打印字符，或整段粘贴内容） |
| `#:paste` | `(lambda (bytes) ...)` | 原始粘贴字节；未设置时粘贴并入 `#:text` |
| `#:mouse` | `(lambda (action button x y mods) ...)` | `action` 是 **symbol**（`'press`/`'release`/`'move`/`'scroll`）；`button` 是 `'left`/`'middle`/`'right`，滚轮为 `'up`/`'down`，移动为 `#f`；`x`/`y` 是 **exact-nonnegative-integer?** 坐标 + `mods` |
| `#:resize` | `(lambda (rows cols) ...)` | Window resize；`rows`/`cols` 是 **exact-positive-integer?** |
| `#:null` | `(lambda () ...)` | No input event，无参数 |
| `#:any` | `(lambda (ev) ...)` | Fallback；`ev` 是 **event?** 结构体（`key-event` / `paste-event` / `mouse-event` / `resize-event` / `null-event` / `other-event`） |
| `#:tab` / `#:backtab` / `#:space` / `#:enter` / `#:backspace` / `#:escape` | `(lambda () ...)` | 无修饰命名键快捷回调，无参数。`#:backspace` 同时匹配终端 Backspace 常用字节 `0x7F` 与 `^H`(`0x08`) |
| `#:up` / `#:down` / `#:left` / `#:right` | `(lambda () ...)` | 无修饰方向键，无参数 |
| `#:delete` / `#:insert` / `#:home` / `#:end` / `#:pageup` / `#:pagedown` | `(lambda () ...)` | 无修饰功能键，无参数 |

Dispatch order (built-in): `null > resize > paste > mouse > key`. Within a
key: 快捷回调（仅限无修饰命名键）> `#:text`（可打印且无 Ctrl/Alt）>
`#:key` > `#:any`. 修饰过的命名键（如 Ctrl+Up）总是走 `#:key`。

**顺序保证**：单字节特殊键（`tab`/`enter`/`escape`/`backspace`）和
`#\space` 在通用字符处理 **之前** 判定，因此它们绝不会被投递到 `#:text`
或 `#:key`；`#\space` 在设置了 `#:space` 时由 `#:space` 优先消费。

### Low-level: read-event/raw

字节级解析器保留用于调试或自定义协议，返回 `(values type data mods)`：

```racket
(let-values ([(type data mods) (read-event/raw)])
  (cond
    [(event-mouse? type)
     (let-values ([(x y) (get-mouse-pos data)])
       (printf "Mouse ~a,~a" x y))]
    [(event-up? type) (cursor-up 1)]
    [(event-ctrl? type) (printf "Ctrl+~a" (ctrl->char data))]
    [(event-resize? type)
     (printf "~a×~a" (get-resize-rows data) (get-resize-cols data))]))
```

### CSI extension hook

`base` exposes a generic hook for protocol extensions:

```racket
(current-csi-event-parser)   ; #f or (-> bytes (or/c event? #f))
```

It receives an already-framed CSI byte string after paste/mouse handling and
before legacy ANSI parsing. Returning an event claims the sequence; returning
`#f` falls back to the normal ANSI parser. Claimed events are surfaced as
`(values EVENT-READY event #f)` from `read-event/raw`, and `normalize-event`
passes them through unchanged.

`tui/kitty` uses this hook for the kitty keyboard protocol; custom protocols can
use the same mechanism without copying the read loop.

### Loop macros

`(loop-input handler ...)`, `(loop-input-noblock handler ...)`,
`(loop-input/stop stop? handler ...)`, `(loop-input-noblock/stop stop? handler ...)`.
每个 `handler` 都是 `(-> event? any)`。


## Lifecycle Management

`with-tui` / `with-tui-nobuffer` / `with-tui-nobuffer-echo` 是**普通函数**，接受一个 thunk（lambda）。
内部用 `dynamic-wind` 保证 body 无论正常返回还是抛异常都执行清理；body 的异常会自然向外传播，
不会静默吞掉。`tui-exit` 的每个清理步骤都是防御性的：某一步失败只打印 warning，不中断其余清理。

```racket
(with-tui
 (λ ()
   (screen-clear)
   (put "Hello")
   (read-event)))

(tui-init)
(tui-exit)

(with-tui-nobuffer
 (λ () (put "Output in main buffer")))
```

> ⚠️ 不要在 body 里用 `(exit)` 退出——`exit` 会直接终止进程，**不会**运行清理（终端会留在 raw 模式/alt buffer）。
> 需要退出时用 `running?` 标志 + `loop-input/stop`（见下方 Complete Example）。

## 能力探测（Capability Detection）

`tui-init` 在进入 raw 模式后、启用任何功能之前，先向终端发只读查询
（DA1/DA2、DECRQM、XTGETTCAP、OSC、XTWINOPS），组装能力记录，再经 `features-of`
得到一个**保守**的 `features` 值：不支持 / 未知一律视为关。**不读 `$TERM` 猜测。**
alt 备用屏（1049）、SGR 鼠标（1006）、括号粘贴（2004）等只在被确认支持时才启用，
退出时按逆序关闭。探测异常会降级为最保守默认，不会导致 TUI 起不来。

```racket
(with-tui
 (λ ()
   (define f (current-features))     ; 本次会话已确认的能力
   (when (features-mouse? f) ...)    ; 按能力分支
   ...))
```

- `(probe-caps #:in #:out #:profile #:env ...)` — 探测（须在 raw 模式后调用；异常返回 `#f`）。
  默认查 `'standard` 档，覆盖 identity / XTGETTCAP / kitty / 颜色 / 尺寸 / 鼠标 / 粘贴 / 备用屏 / sync / 键盘模式。
- `(features-of caps)` — 能力记录 → `features`（纯函数、保守）。
- `(current-features)` — 当前会话的 `features`（`tui-init` 设置，`tui-exit` 恢复）。
- `(features-color f)` — `'16` / `'256` / `'truecolor`；`tui-init` 据此用
  `use-color-from-features!` 选命名样式的 registry。直接 `put-rgb-*` / `put-256-*` 不受影响（始终发出）。

`tui/char` 后端不做探测（没有终端），不提供这些名字。

## Buffer

```racket
#lang racket
(require tui)

(with-tui-nobuffer
 (λ ()
   (define buffer-content
     (list
      format-screen-clear
      (format-cursor-move 0 0)
      (format-rgb-fg 255 255 0) #"=== Demo ===" format-reset
      (format-cursor-move 2 0)
      (format-rgb-fg 0 255 0) #"Line 1" format-reset
      (format-cursor-move 3 0)
      (format-rgb-fg 0 255 0) #"Line 2" format-reset
      (format-cursor-move 4 0)
      (format-rgb-fg 0 255 0) #"Line 3" format-reset))

   ;; Concatenate all byte strings
   (define screen (apply bytes-append buffer-content))

   ;; Output all at once
   (put-bytes screen)))
```

## Complete Example

```racket
#lang racket

(require tui)

(define (draw-ui)
  (define buffer
    (bytes-append
     format-screen-clear
     (format-cursor-move 0 0)
     (format-rgb-fg 255 255 0) #"=== TUI Demo ===" format-reset
     (format-cursor-move 2 0)
     (format-rgb-fg 0 255 0) #"Press 'q' to quit" format-reset
     (format-cursor-move 4 0)
     (format-rgb-fg 255 0 0) #"Hello, TUI!" format-reset
     (format-cursor-move 6 0)
     (format-256-fg 46) #"UTF-8 support: 你好世界" format-reset))
  (put-bytes buffer))

(with-tui
 (λ ()
   (cursor-hide)
   (define running? #t)
   (define handler
     (build-input
       #:key (lambda (key mods)
               (when (eqv? key #\q)
                 (set! running? #f)))))  ;; press q to quit
   ;; Wrap handler to render before each event
   (define (render-and-handle ev)
     (handler ev)
     (draw-ui))
   (loop-input/stop (not running?) render-and-handle)))
```

More examples can be found in the `demo/` directory.

## UI Framework (WIP)

声明式 UI 层（Elm 风格：state / update / view / message）已从本仓库移除，正在重新设计中。

当前版本只提供底层终端能力（输出 / 输入 / 颜色 / 光标 / 缓冲），上层组件框架（`button`、`input`、`text-area`、`list-box` 等）与运行循环 `run-app` 暂不提供。

## Flush Mode

```racket
(set-immediate-mode!)    ;; put- functions flush immediately (default)
(set-buffered-mode!)     ;; put- functions buffer output
(flush!)                 ;; Manual flush
```

## API Conventions（命名规则）

整个 API 由两张表（前缀、后缀）+ 三条规律（put/format 对称、参数顺序、颜色三档同构）构成。**记住这些规律，就能推导出绝大多数函数名和签名**，不需要逐个查文档。

### Prefix（前缀决定行为模式）

| Prefix | Meaning | Example |
|--------|---------|---------|
| `put-` | 立即输出到终端（默认每次 flush） | `put`, `put-string` |
| `format-` | 返回 byte string，不输出；配合 `put-bytes` / `put-format-bytes` 批量拼接 | `format-cursor-move` |
| `cursor-` `screen-` `line-` `buffer-` | 光标 / 屏幕 / 行 / 备用缓冲操作（立即输出） | `cursor-move`, `screen-clear` |
| `clr-` | 16 色前景构造器（= `(color-fg n)`） | `clr-red` |
| `bclr-` | 16 色背景构造器（= `(color-bg n)`） | `bclr-blue` |
| `attr-` | SGR 属性构造器（输出对应转义序列的 thunk） | `attr-bold` |
| `color-` `color256-` `color-rgb-` | 颜色构造器（返回 thunk，供 `style-define!` 使用） | `color-fg`, `color256-fg` |
| `style-` | 样式系统（定义 / 应用 / 重置 / 取字节） | `style-define!`, `style->bytes` |
| `event-` | 输入事件谓词 / 访问器 | `event-key?`, `mouse-x` |
| `current-` | 参数（`current-registry`）或光标跟踪变量（`current-cursor-row/col`） | `current-cursor-row` |

### Suffix（后缀决定副作用）

| Suffix | Meaning | Example |
|--------|---------|---------|
| `!` | 有副作用：更新光标跟踪状态 / 修改终端模式 | `put-at!`, `style-define!`, `set-buffered-mode!` |
| `?` | 谓词，返回 boolean | `event-key?`, `terminal?` |
| `-at` | 带位置参数（`row col` 在最前）；用 DECSC/DECRC 由终端保存/恢复光标，**不改变**跟踪光标 | `put-fg-at`, `format-styled-at` |
| `-at!` | 带位置 + **更新**跟踪光标 | `put-fg-at!`, `put-at!` |
| `-base` | 纯转义序列：不带内容、不带 reset | `put-fg-base`, `format-rgb-fg-base` |

### 规律一：put / format 对称

同一个能力几乎都有 `put-`（立即输出）和 `format-`（返回 bytes）两种形态，**参数完全一致**：

```racket
(put-fg 1 "x")                  ; = (put-bytes (format-fg 1 "x"))
(put-rgb-fg-at 1 1 255 0 0 "x") ; = (put-bytes (format-rgb-fg-at 1 1 255 0 0 "x"))
(put-cursor-save)               ; = (put-bytes format-cursor-save)
```

例外（设计使然）：
- `put-at` ↔ `format-content-at`（名字不同，`-at` 即 content 形态）
- `format-styled*` 只有 format 形态（批量拼接时末尾统一 `format-reset`，put 形态无意义）
- `put` / `put-bytes` 等输出入口无 format 对应，`format-content` 承担类型转换

### 规律二：参数顺序

1. **内容 `v`（string / bytes / char / 数字）永远是最后一个参数**
2. **定位函数的 `row col` 永远在最前**
3. 颜色参数在中间：16/256 色是 `n`；RGB 是 `r g b`；前景+背景是 `fr fg fb br bg bb`（6 个，先前景后背景）

```racket
(put-rgb-fg-bg-at row col fr fg fb br bg bb v)  ; 完整形态示例
```

### 规律三：颜色三档同构

16 色 / 256 色 / RGB 三档同名同构，只有颜色参数不同（`n` / `n` / `r g b`）：

```racket
(put-fg n v)           (put-256-fg n v)           (put-rgb-fg r g b v)
(put-fg-at r c n v)    (put-256-fg-at r c n v)    (put-rgb-fg-at r c r g b v)
(put-fg-base n)        (put-256-fg-base n)        (put-rgb-fg-base r g b)
```

知道任意一档的形态，就能推导出另外两档。

### 标准 API 分类

| Category | 代表函数 |
|----------|---------|
| 生命周期 | `with-tui` / `with-tui-nobuffer` / `with-tui-nobuffer-echo`（接 thunk）、`tui-init` / `tui-exit` 家族、`enable-mouse!` / `enable-bracketed-paste!` |
| 基础输出 | `put` `put-bytes` `put-string` `put-char` `put-byte` `put-newline` `put-format-bytes` |
| 定位输出 | `put-at` `put-at!` 及所有 `-at` / `-at!` 变体 |
| 光标 | `cursor-move` `cursor-up` `cursor-hide` `cursor-show`、`put-cursor-save` / `put-cursor-restore` |
| 屏幕 / 行 / 缓冲 | `screen-clear*` `line-clear*` `buffer-alt-enable/disable` |
| 滚动 | `scroll-region` `scroll-region-reset` `scroll-up` `scroll-down` `line-insert` `line-delete` |
| 颜色 | `put-fg/bg` `put-rgb-*` `put-256-*`（含 `-base`、`-at`、`-at!` 三档变体） |
| 样式 | `style-define!` `style-apply!` `style-reset` `style->bytes`、`put-styled*` / `format-styled*`、构造器 `color-*` `attr-*` `clr-*` `bclr-*` |
| 格式（返回 bytes） | 所有 `format-*` |
| 输入 | `read-event` `read-event-noblock`（返回 **event?**）、`build-input` `loop-input` `loop-input/stop`；低层：`read-event/raw` + `event-*` 谓词 |
| 终端 | `terminal?` `enter-raw-mode!` `exit-raw-mode!` `get-window-size` `resize-monitor-start/stop` |
| 平台 | `android?` `termux?` `termux-home` `termux-prefix` |
| 光标跟踪 | `current-cursor-row` `current-cursor-col` `set-cursor!` `get-cursor` `update-cursor!` |
| 配置常量 | `ESCDELAY` `CSI-MAX-BYTES` `PASTE-MAX-BYTES` `UTF8-READ-TIMEOUT` `PASTE-READ-TIMEOUT` |

## Linux FFI 常量（硬编码）

`base/terminal/base.rkt` 的 `struct termios` 布局与标志位常量直接硬编码，不再需要编译 C 程序生成。这些值在 Linux 上是固定的：

- **标志位**（`ICANON` `ECHO` `ISIG` `IEXTEN` `IXON` `OPOST` `ICRNL` `INLCR` `IGNCR` `OCRNL` `ONLCR`、`VMIN` `VTIME`、`TCSAFLUSH`）：来自内核 `asm-generic/termbits.h`，在 x86/arm/aarch64/riscv/ppc/mips/sparc 上一致
- **结构体偏移**（`iflag=0` `oflag=4` `lflag=12` `c_cc=17`）：glibc 与 musl 一致
- **`TERMIOS-SIZE=60`**：glibc 为 60（NCCS=32），musl 为 36（NCCS=19）；固定用 60 对两者都安全（缓冲区不小于 libc 实际读写长度）

唯一例外是 alpha 架构（termios 布局不同），本项目不面向它。若移植到非 Linux/非常规架构，只需修改 `base/terminal/base.rkt` 顶部常量。

> Note: Only tested in xterm / qterminal.