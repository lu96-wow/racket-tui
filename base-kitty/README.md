# base-kitty

`tui/kitty` 的显式 kitty 启动路径。

它不是 `base` 的 fork：

- 读取循环、raw mode、resize、光标状态、ANSI 输出、颜色/样式 registry、
  mouse/paste/alt 全部复用 `base`；
- kitty 只新增键盘协议解析、生命周期协商和 graphics 输出；
- ANSI 和 kitty 在用户侧都表现为 `key-event`，不需要写两套事件分支。

```racket
(require tui/kitty)   ; 替代 (require tui)
```

`tui/kitty` 还重新导出了 `base` 的全部 API，因此把 `(require tui)` 改成
`(require tui/kitty)` 后，原有输出/输入/样式调用继续可用。

## 启动与生命周期

```racket
(with-kitty
 (λ ()
   (screen-clear)
   (define ev (read-event))
   ...))
```

参数：

```racket
(with-kitty thunk
            #:flags flags
            #:strict? strict?
            #:probe-graphics? probe?)
```

| 参数 | 默认 | 说明 |
|------|------|------|
| `#:flags` | `1` | kitty progressive enhancement flags |
| `#:strict?` | `#f` | 未探测到 kitty 键盘协议时是否报错 |
| `#:probe-graphics?` | `#f` | 是否发 APC graphics / Unicode placeholder 查询 |

`#:strict? #f` 时，不支持的终端会打印 warning 并回退 ANSI。  
`#:strict? #t` 时，直接报错。

flags：

| bit | 含义 |
|----:|------|
| 1 | disambiguate escape codes |
| 2 | report event types（repeat/release） |
| 4 | report alternate keys |
| 8 | report all keys as escape codes |
| 16 | report associated text（需要和 8 一起用） |

常用：

```racket
(with-kitty #:flags 1 ...)   ; 默认，只做无歧义解析
(with-kitty #:flags 3 ...)   ; press + repeat + release
```

与 `base` 对称的变体：

```racket
with-kitty-nobuffer
with-kitty-nobuffer-echo
tui-init-kitty
tui-init-kitty-no-buffer
tui-init-kitty-no-buffer-echo
tui-exit-kitty
```

进入时：

```text
tui-init (raw/probe/alt/mouse/paste)
  -> CSI > flags u
  -> 安装 kitty CSI parser
  -> 可选探测 kitty graphics
```

退出时：

```text
删除本会话创建的图片
  -> CSI < u
  -> tui-exit (关闭 alt/mouse/paste)
  -> 恢复 parser / protocol / graphics 参数 / image cache
```

> 当前实现同一时间只允许一个 kitty 会话；不要嵌套 `with-kitty`。  
> 在 `with-tui` 外层里嵌套 `with-kitty` 不受支持。

## 结构

| 文件 | 职责 |
|------|------|
| `key-parse.rkt` | 纯 kitty CSI 解析器（`;` 字段、`:` 子字段、mods、event-type、alternate、text、PUA 功能键） |
| `event.rkt` | `kitty-mods` / `kitty-key-event`，以及统一访问器 |
| `input.rkt` | 把 parser 安装到 base 的 `current-csi-event-parser` |
| `build-input.rkt` | 包装 base `build-input`，处理 release/repeat/多码点 text |
| `keys.rkt` | `CSI > flags u` / `CSI < u` / `CSI ? u` |
| `tui.rkt` | `with-kitty` / `tui-init-kitty` / `tui-exit-kitty` |
| `graphics.rkt` | kitty graphics APC 纯格式化与分块 |
| `output.rkt` | `put-kitty-image` 等，带能力门控、缓存和 placement |

## 统一事件模型

用户只需要处理一种事件：`key-event`。  
`kitty-key-event` 是它的子类型，但不需要单独写分支。

```racket
(define ev (read-event))
(match ev
  [(key-event key mods)
   (list key
         mods
         (key-event-type ev)     ; 'press | 'repeat | 'release
         (key-event-text ev)     ; string | #f
         (key-event-shifted-key ev)
         (key-event-base-key ev))])
```

统一访问器对 base 和 kitty 事件都有效：

| 访问器 | 普通 ANSI | kitty |
|--------|-----------|-------|
| `key-event-type` | `'press` | `'press` / `'repeat` / `'release` |
| `key-event-text` | `#f` | associated text 或 `#f` |
| `key-event-shifted-key` | `#f` | shifted key 或 `#f` |
| `key-event-base-key` | `#f` | base layout key 或 `#f` |
| `key-event-press?` | `#t` | event-type 为 press 时 `#t` |
| `key-event-repeat?` | `#f` | event-type 为 repeat 时 `#t` |
| `key-event-release?` | `#f` | event-type 为 release 时 `#t` |

统一 mods 访问器：

```racket
mods-super?
mods-hyper?
mods-meta?
mods-caps-lock?
mods-num-lock?
```

对普通 ANSI `mods` 返回 `#f`；对 kitty-mods 返回实际值。

原有 `kitty-key-event` / `kitty-mods` 访问器仍保留，用于需要明确区分实现的场景：

```racket
(kitty-key-event? ev)
(kitty-key-event-event-type ev)
(kitty-key-event-text ev)
(kitty-mods-super? mods)
```

但它们不是使用 `tui/kitty` 的必要条件。

## build-input

`tui/kitty` 导出的是 kitty 增强版 `build-input`：

```racket
(build-input
 #:key         (λ (key mods) ...)
 #:text        (λ (s) ...)
 #:key-release (λ (key mods) ...)
 #:key-repeat  (λ (key mods) ...)
 #:paste       (λ (bytes) ...)
 #:mouse       (λ (action button x y mods) ...)
 #:resize      (λ (rows cols) ...)
 #:any         (λ (ev) ...))
```

行为：

- `press` 正常走 `#:key` / `#:text` / 快捷回调；
- `release` 默认**不**落到 `#:key`，只走 `#:key-release`；
- `repeat` 有 `#:key-repeat` 就单独回调，否则按 press 交给 base；
- Super/Hyper/Meta 不会被误当普通文本键或快捷回调；
- CapsLock / NumLock 不阻止文本输入；
- 多码点 associated text 走 `#:text`。

`loop-input` / `loop-input/stop` 与 base 相同，读取的是统一后的 `read-event`。

## 低层 `read-event/raw`

`read-event/raw` 仍然存在，但它是字节级调试接口。  
kitty CSI 被扩展 parser 处理后会返回：

```racket
(values EVENT-READY <normalized-event> #f)
```

普通 ANSI 事件仍然是 `(values 'key ... / 'ctrl ... / ...)`。  
应用逻辑应使用 `read-event` 或 `build-input`，不要依赖 raw 层的 `type`。

## 键盘协议解析

`base-kitty/key-parse.rkt` 支持：

```text
CSI unicode-key-code:alternate-key-codes ; modifiers:event-type ; text u
CSI number ; modifiers:event-type ~
CSI 1 ; modifiers:event-type [ABCDEFHPQS]
```

覆盖：

- press / repeat / release；
- shift / alt / ctrl / super / hyper / meta / caps lock / num lock；
- alternate shifted key 和 base layout key；
- associated text（多码点）；
- Escape / Enter / Tab / Backspace；
- 方向键 / Home / End / PgUp / PgDn / Insert / Delete；
- F1–F24；
- CapsLock / ScrollLock / NumLock / Menu / PrintScreen / Pause；
- KP 键；
- `CSI ? flags u` 查询回复会被忽略；
- `CSI 1;5R` 不映射为 F3，避免和 CPR 冲突；
- 不认领的序列回退到 base ANSI 解析（包括 modifyOtherKeys）。

## Graphics

默认不输出 APC，也不探测。显式探测：

```racket
(with-kitty #:probe-graphics? #t
 (λ ()
   (define img (kitty-image 1 2 1 'rgb #"\0\0\0\0\0\0"))
   (put-kitty-image img)))
```

`probe-kitty-graphics!` 会同时发：

- 基础 graphics 查询；
- Unicode placeholder feature query：`a=q,i=31,e=T,U=1`。

结果保存在：

```racket
(current-kitty-graphics?)
(current-kitty-unicode-placeholders?)
```

`put-kitty-image` / `put-kitty-image-at` 在未探测到支持时返回 `#f`；  
需要强制发送时用 `#:force? #t`。

### kitty-image

```racket
(struct kitty-image (id width height format data))
```

| 字段 | 说明 |
|------|------|
| `id` | `1..4294967295` |
| `width` / `height` | RGB/RGBA 必需；PNG 可为 `#f` |
| `format` | `'rgb` / `'rgba` / `'png` |
| `data` | 原始像素或 PNG 字节 |

RGB/RGBA 会校验数据长度：`w*h*3` 或 `w*h*4`。

### 图片缓存与 placement

`current-kitty-image-cache` 是会话级 parameter，保存已传输图片和 placement。
测试/嵌套场景可以显式创建并 parameterize：

```racket
(make-kitty-image-cache)
(kitty-cache-clear!)
```

```racket
;; 第一次：a=t 传输 + a=p 放置；第二次：只发 a=p
(put-kitty-image img)
(put-kitty-image img)

;; 显式 placement id（同 id 再次放置会替换，可用于移动）
(kitty-place-image img #:placement-id 7)
(kitty-place-image-at 5 10 img #:placement-id 7)

;; 缩放/裁切 placement
(put-kitty-image-at 5 10 img #:columns 24 #:rows 8)

;; 查询
(kitty-cache-image 1)
(kitty-cache-placement 1 7)
(kitty-cache-placements)
(kitty-cache-empty?)

;; 删除
(kitty-placement-delete 1 7)   ; d=i，保留图片数据
(kitty-image-delete 1)         ; d=I，删除图片与 placement
(kitty-image-delete-all)       ; d=A，同时清空缓存
```

行为：

- 同一 image id + 相同数据只传输一次；
- 同 id 数据变化会重新传输，并清掉该 id 的 placement 缓存；
- placement 用 `(image-id . placement-id)` 唯一标识；
- 自动分配 placement id；
- `a=t` / `a=p` 默认带 `q=2`，避免终端回 ACK 污染输入流；
- 普通 placement 默认带 `C=1`，不移动光标。

`with-kitty` 退出时如果缓存非空，会自动发送 `kitty-image-delete-all`。

### Unicode placeholder

要求终端支持 kitty graphics 且支持 Unicode placeholders（通常需要 kitty 0.28+）。

```racket
;; 传输图片、创建 virtual placement，并输出 2x3 个占位字符
(put-kitty-unicode-placeholder-at
 5 10 img 2 3
 #:placement-id 7
 #:background #f)

;; 只创建 virtual placement（不输出文本）
(kitty-place-unicode-image img 2 3 #:placement-id 7)
```

实现：

- 占位字符为 `U+10EEEE`；
- 行/列/高位 image-id 用 combining diacritic 编码；
- image id 写入前景色；
- placement id 写入下划线色；
- 前景/下划线颜色模式来自 `current-features`：
  - truecolor：24-bit image id，高位 byte 用第三个 diacritic；
  - 256/16 色：8-bit image id / placement id；
- 每个占位行都会显式 `CSI row;col H`，避免自动换行破坏布局；
- 输出末尾自动 `SGR 0`。

限制：

- `rows` / `columns` 最大为 297（diacritic 表长度）；
- 256/16 色模式下 image id 和 placement id 必须 `<= 255`；
- truecolor 模式下 placement id 最大 `0xFFFFFF`；
- 透明背景用 `#:background #f`，也可以传 `(r g b)` 或 256 色索引。

### 低层格式化函数

需要自己拼字节时可用：

```racket
format-kitty-graphics-command
format-kitty-graphics-query
format-kitty-graphics-delete
format-kitty-graphics-delete-all
format-kitty-image
format-kitty-transmit
format-kitty-place
format-kitty-virtual-placement
format-kitty-delete-placement
format-kitty-feature-query
kitty-unicode-feature-reply?
format-kitty-unicode-placeholder
kitty-placeholder-char
kitty-placeholder-diacritic
```

它们都只返回字节/列表，不写端口。

## Demo

```bash
# 输入事件调试（raw / event / callback，含滚动视口）
racket demo/kitty-input.rkt

# 普通 placement + Unicode placeholder
racket demo/kitty-graphics.rkt
```

`demo/kitty-input.rkt` 中：

- `↑/↓`、`PgUp/PgDn`、`Home/End`、鼠标滚轮滚动日志；
- `Ctrl/Alt + 导航键` 会作为普通输入事件记录；
- `q` / `Ctrl+Q` 退出。

## 已知限制

- 没有图片文件加载器；需要调用方提供 RGB/RGBA/PNG 数据；
- 未实现 animation frames、relative placement、Unicode placeholder 的
  underline color 冲突处理；
- 256/16 色模式下 Unicode placeholder 的 id 空间较小；
- tmux/screen 下不会自动启用 kitty 键盘协议，需要用户显式处理；
- `tui/char` 不包含 kitty parser；它接收已经规范化的事件，不模拟 kitty 字节流；
- `#:probe-graphics?` 会发 APC，非 kitty 终端可能泄漏到屏幕，所以默认关闭。
