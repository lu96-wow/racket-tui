#lang scribble/manual

@(require (for-label "kitty.rkt"))

@title{Kitty Backend (@tt{tui/kitty})}
@author["lu96-wow"]

@defmodule[tui/kitty]

@tt{tui/kitty} is an explicit startup path for terminals that support the kitty
keyboard protocol. It reuses the whole @tt{base} terminal/output stack; it is
not a fork. After changing @racket[(require tui)] to
@racket[(require tui/kitty)], the existing output, style and input APIs remain
available. Its @racket[build-input] is a superset of the base one.

@section{Entry and lifecycle}

@racketblock[
(require tui/kitty)

(with-kitty
 (lambda ()
   (screen-clear)
   (define ev (read-event))
   ...))
]

@defproc[(with-kitty [thunk (-> any)]
                     [#:flags flags exact-nonnegative-integer? 1]
                     [#:strict? strict? boolean? #f]
                     [#:probe-graphics? probe-graphics? boolean? #f])
         any]{
Starts a kitty session, runs @racket[thunk], and tears the session down
afterwards. Exceptions and multiple values behave exactly as in
@racket[with-tui]: cleanup runs through @racket[dynamic-wind], and an exception
from @racket[thunk] is re-raised after cleanup.
}

@defproc[(with-kitty-nobuffer [thunk (-> any)]
                              [#:flags flags exact-nonnegative-integer? 1]
                              [#:strict? strict? boolean? #f]
                              [#:probe-graphics? probe-graphics? boolean? #f])
         any]{
Like @racket[with-kitty], but stays on the main screen buffer (as
@racket[tui-init-no-buffer]).
}

@defproc[(with-kitty-nobuffer-echo [thunk (-> any)]
                                   [#:flags flags exact-nonnegative-integer? 1]
                                   [#:strict? strict? boolean? #f]
                                   [#:probe-graphics? probe-graphics? boolean? #f])
         any]{
Like @racket[with-kitty-nobuffer], but keeps terminal echo enabled.
}

@defproc[(tui-init-kitty [#:flags flags exact-nonnegative-integer? 1]
                         [#:strict? strict? boolean? #f]
                         [#:probe-graphics? probe-graphics? boolean? #f])
         void?]{
Manual entry point, symmetric with @racket[tui-init]: probes the terminal,
enters the base session, pushes the kitty keyboard flags with
@tt{CSI > flags u}, installs the kitty CSI parser, optionally probes kitty
graphics, and records the state needed by @racket[tui-exit-kitty]. Raises if a
kitty session is already active. If initialization fails partway, the
already-changed state is rolled back before the error is re-raised.
}

@defproc[(tui-init-kitty-no-buffer [#:flags flags exact-nonnegative-integer? 1]
                                   [#:strict? strict? boolean? #f]
                                   [#:probe-graphics? probe-graphics? boolean? #f])
         void?]
@defproc[(tui-init-kitty-no-buffer-echo [#:flags flags exact-nonnegative-integer? 1]
                                        [#:strict? strict? boolean? #f]
                                        [#:probe-graphics? probe-graphics? boolean? #f])
         void?]
Like @racket[tui-init-kitty], but without the alternate screen buffer
(@racket[tui-init-no-buffer]) or with echo enabled
(@racket[tui-init-no-buffer-echo]).

@defproc[(tui-exit-kitty) void?]{
Deletes the images created in the session (when the image cache is non-empty),
pops the keyboard flags with @tt{CSI < u} @emph{before} the alternate screen is
closed, then calls @racket[tui-exit]. Finally it restores the previous CSI
parser, key protocol, graphics parameters and image cache. Does nothing when no
kitty session is active.
}

@itemlist[
  @item{@racket[#:flags] defaults to @racket[1] (disambiguate) and must be in
        @racket[0] to @racket[kitty-keyboard-flags-max]; use @racket[3] for
        press/repeat/release.}
  @item{@racket[#:strict?] defaults to @racket[#f]: if the terminal does not
        answer the kitty keyboard probe, print a warning and fall back to ANSI.
        With @racket[#t], raise an error instead.}
  @item{@racket[#:probe-graphics?] defaults to @racket[#f]. Enabling it sends
        the graphics and Unicode-placeholder APC queries.}
]

@defproc[(enable-kitty-keyboard! [#:flags flags exact-nonnegative-integer? 1]) void?]{
Pushes the given flag set with @tt{CSI > flags u} and flushes. The flags are
stacked, so the matching @racket[disable-kitty-keyboard!] pops one level.
}

@defproc[(disable-kitty-keyboard!) void?]{
Pops the keyboard flags pushed by @racket[enable-kitty-keyboard!] with
@tt{CSI < u} and flushes.
}

@defproc[(with-synchronized-output [thunk (-> any)]) any]{
Runs @racket[thunk] between @tt{DECSET 2026} / @tt{DECRST 2026} (synchronized
updates) when @racket[features-sync?] reports support; otherwise calls
@racket[thunk] directly.
}

@defproc[(format-kitty-keyboard-enable [flags exact-nonnegative-integer?]) bytes?]{
Returns the push sequence @tt{CSI > flags u} as bytes without writing them.
Raises if @racket[flags] is outside @racket[0] to
@racket[kitty-keyboard-flags-max].
}

@defthing[format-kitty-keyboard-disable bytes?]{
The pop sequence @tt{CSI < u}.
}

@defthing[format-kitty-keyboard-query bytes?]{
The flags query @tt{CSI ? u}; the terminal replies with @tt{CSI ? flags u}.
}

@defthing[kitty-keyboard-flags-max exact-positive-integer?]{
The largest accepted keyboard flag value (@racket[31]). Bit 1 disambiguates
escape codes, 2 reports event types, 4 reports alternate keys, 8 reports all
keys as escape codes, and 16 reports associated text.
}

@section{Unified events}

User code only needs to handle @racket[key-event]. A
@racket[kitty-key-event] is a subtype, but a separate branch is not required.

@defstruct*[(kitty-mods mods) ([super? boolean?]
                               [hyper? boolean?]
                               [meta? boolean?]
                               [caps-lock? boolean?]
                               [num-lock? boolean?])]{
Extra modifier state reported by the kitty protocol. It is a subtype of
@racket[mods], so @racket[mods?], @racket[mods-ctrl?], @racket[mods-alt?] and
@racket[mods-shift?] keep working. The additional accessors are
@racket[kitty-mods-super?], @racket[kitty-mods-hyper?],
@racket[kitty-mods-meta?], @racket[kitty-mods-caps-lock?] and
@racket[kitty-mods-num-lock?]; the generic predicates below are usually more
convenient.
}

@defstruct*[(kitty-key-event key-event) ([event-type (or/c 'press 'repeat 'release)]
                                         [text (or/c string? #f)]
                                         [shifted-key (or/c char? #f)]
                                         [base-key (or/c char? #f)])]{
A key event produced by the kitty parser. The @racket[key] and @racket[mods]
fields are inherited from @racket[key-event], so @racket[key-event?],
@racket[key-event-key], @racket[key-event-mods] and
@racket[(match ev [(key-event k m) ...])] keep working.
@racket[kitty-key-event-key-event] returns the same value viewed as a plain
@racket[key-event]. @racket[text] is the associated text reported with flag 16;
@racket[shifted-key] and @racket[base-key] are the alternate keys reported with
flag 4.
}

@defproc[(kitty-key->event [k kitty-key?]) event?]{
Converts a parsed @racket[kitty-key] into a @racket[kitty-key-event]. A pure
text event (key code @racket[0]) takes its key from the first character of the
text; an event with neither a key nor text becomes an @racket[other-event].
}

@defproc[(key-event-type [ev key-event?]) (or/c 'press 'repeat 'release)]
@defproc[(key-event-text [ev key-event?]) (or/c string? #f)]
@defproc[(key-event-shifted-key [ev key-event?]) (or/c char? #f)]
@defproc[(key-event-base-key [ev key-event?]) (or/c char? #f)]
@defproc[(key-event-press? [ev key-event?]) boolean?]
@defproc[(key-event-repeat? [ev key-event?]) boolean?]
@defproc[(key-event-release? [ev key-event?]) boolean?]
Generic accessors that work for both ANSI and kitty key events. Plain ANSI
events report @racket['press] and @racket[#f] for the kitty-specific fields.

@defproc[(mods-super? [m any/c]) boolean?]
@defproc[(mods-hyper? [m any/c]) boolean?]
@defproc[(mods-meta? [m any/c]) boolean?]
@defproc[(mods-caps-lock? [m any/c]) boolean?]
@defproc[(mods-num-lock? [m any/c]) boolean?]
Additional modifier predicates. They return @racket[#f] for a plain ANSI
@racket[mods], so they are safe to call on any event's modifiers.

@racketblock[
(define ev (read-event))
(match ev
  [(key-event key mods)
   (list key
         mods
         (key-event-type ev)     ; 'press | 'repeat | 'release
         (key-event-text ev)     ; string | #f
         (key-event-shifted-key ev)
         (key-event-base-key ev))])
]

The low-level @racket[read-event/raw] interface may return
@racket[EVENT-READY] for kitty keys; application logic should use
@racket[read-event] or @racket[build-input].

@section{build-input}

@defproc[#:link-target? #f (build-input
          [#:key on-key (or/c (-> (or/c char? symbol?) mods? any) #f) #f]
          [#:text on-text (or/c (-> string? any) #f) #f]
          [#:paste on-paste (or/c (-> bytes? any) #f) #f]
          [#:mouse on-mouse (or/c (-> symbol? (or/c symbol? #f) exact-nonnegative-integer? exact-nonnegative-integer? mods? any) #f) #f]
          [#:resize on-resize (or/c (-> exact-positive-integer? exact-positive-integer? any) #f) #f]
          [#:null on-null (or/c (-> any) #f) #f]
          [#:any on-any (or/c (-> event? any) #f) #f]
          [#:tab on-tab (or/c (-> any) #f) #f]
          [#:backtab on-backtab (or/c (-> any) #f) #f]
          [#:space on-space (or/c (-> any) #f) #f]
          [#:enter on-enter (or/c (-> any) #f) #f]
          [#:backspace on-backspace (or/c (-> any) #f) #f]
          [#:escape on-escape (or/c (-> any) #f) #f]
          [#:up on-up (or/c (-> any) #f) #f]
          [#:down on-down (or/c (-> any) #f) #f]
          [#:left on-left (or/c (-> any) #f) #f]
          [#:right on-right (or/c (-> any) #f) #f]
          [#:delete on-delete (or/c (-> any) #f) #f]
          [#:insert on-insert (or/c (-> any) #f) #f]
          [#:home on-home (or/c (-> any) #f) #f]
          [#:end on-end (or/c (-> any) #f) #f]
          [#:pageup on-pageup (or/c (-> any) #f) #f]
          [#:pagedown on-pagedown (or/c (-> any) #f) #f]
          [#:key-release on-key-release (or/c (-> (or/c char? symbol?) mods? any) #f) #f]
          [#:key-repeat on-key-repeat (or/c (-> (or/c char? symbol?) mods? any) #f) #f])
         (-> event? any)]{
The @tt{tui/kitty} event handler builder. It accepts every keyword of the base
@racket[build-input] plus @racket[#:key-release] and @racket[#:key-repeat], and
dispatches events the same way otherwise.

Release events are not delivered to @racket[#:key] by default (they go to
@racket[#:key-release] when provided, otherwise to @racket[#:any]). Repeat
events go to @racket[#:key-repeat] when provided, otherwise they are treated as
presses. Super/Hyper/Meta are routed to @racket[#:key] instead of being treated
as text, while CapsLock/NumLock do not block text input. Multi-codepoint
associated text (flag 16) is delivered to @racket[#:text].
}

@section{Keyboard parser coverage}

The parser is a pure function over one already-framed CSI sequence; it never
reads a port and never changes a parameter.

@defstruct*[kitty-key ([key (or/c char? symbol? #f)]
                       [mods (list/c boolean? boolean? boolean? boolean? boolean? boolean? boolean? boolean?)]
                       [event-type (or/c 'press 'repeat 'release)]
                       [text (or/c string? #f)]
                       [shifted (or/c char? #f)]
                       [base (or/c char? #f)]
                       [raw bytes?])]{
The intermediate representation produced by @racket[parse-kitty-csi].
@racket[mods] is @racket[(list ctrl? alt? shift? super? hyper? meta?
caps-lock? num-lock?)], and @racket[key] is @racket[#f] for a pure text event.
Note that @racket[kitty-key-event-type] is the @racket[event-type] accessor of
this struct (the name is generated from the field name), while
@racket[kitty-key-event-event-type] is the accessor of
@racket[kitty-key-event]; for events prefer the generic
@racket[key-event-type].
}

@defproc[(parse-kitty-csi [seq bytes?]) (or/c kitty-key? #f)]{
Parses a complete @tt{CSI} sequence. Returns @racket[#f] when @racket[seq] is
not a kitty keyboard event, so the caller can fall back to the legacy ANSI
parser.
}

@defproc[(kitty-key-code->key [code exact-nonnegative-integer?]) (or/c char? symbol? #f)]{
Maps a kitty key code to a @racket[key-event] key: @racket['escape], @racket['enter],
@racket['tab], @racket['backspace], @racket[#\space], a @racket[char?], a named
symbol for the Private Use Area functional keys (@racket['f13]--@racket['f24],
@racket['kp-*], @racket['caps-lock], ...), or an unlisted @racket['kitty-N]
symbol. Code @racket[0] (pure text) yields @racket[#f].
}

@defproc[(kitty-modifier-mask [encoded (or/c exact-nonnegative-integer? #f)])
         (list/c boolean? boolean? boolean? boolean? boolean? boolean? boolean? boolean?)]{
Decodes kitty's encoded modifier value (@racket[1] plus a bitmask) into
@racket[(list ctrl? alt? shift? super? hyper? meta? caps-lock? num-lock?)].
}

@defproc[(kitty-event-type [n (or/c exact-nonnegative-integer? #f)]) (or/c 'press 'repeat 'release)]{
Maps the encoded event type to @racket['press] (@racket[1]), @racket['repeat]
(@racket[2]) or @racket['release] (@racket[3]); other values are treated as
@racket['press].
}

@defproc[(kitty-csi-final? [b byte?]) boolean?]{
True when the byte @racket[b] is a final byte this parser handles: @tt{u},
@tt{~}, @tt{A}--@tt{F}, @tt{H}, @tt{P}, @tt{Q}, @tt{S} or @tt{Z}.
}

The parser handles:

@itemlist[
  @item{@tt{CSI unicode-key-code:alternate-key-codes ; modifiers:event-type ; text u}}
  @item{@tt{CSI number ; modifiers:event-type ~}}
  @item{@tt{CSI 1 ; modifiers:event-type [ABCDEFHPQS]}}
  @item{press / repeat / release and all kitty modifiers}
  @item{alternate shifted key, base layout key and associated text}
  @item{F1--F24, KP keys, CapsLock/ScrollLock/NumLock/Menu/PrintScreen/Pause}
  @item{@tt{CSI ? flags u} query replies are ignored}
  @item{@tt{CSI 1;5R} is left to the Cursor Position Report, not treated as F3}
]

Unrecognized sequences fall back to the base ANSI parser, including
@tt{modifyOtherKeys}.

@section{Graphics cache and placements}

Graphics output is opt-in and gated on a successful probe:

@racketblock[
(with-kitty #:probe-graphics? #t
 (lambda ()
   (define img (kitty-image 1 2 1 'rgb #"\0\0\0\0\0\0"))
   (put-kitty-image img)))
]

@defstruct*[kitty-image ([id exact-positive-integer?]
                         [width (or/c exact-positive-integer? #f)]
                         [height (or/c exact-positive-integer? #f)]
                         [format (or/c 'rgb 'rgba 'png 'indexed 'indexed-alpha)]
                         [data (or/c bytes? kitty-payload?)])]{
An image to transmit, described exactly as kitty's @tt{f}, @tt{s}, @tt{v} and
payload are. @racket[id] is in @racket[1] to @racket[4294967295].

@racket[format] selects the pixel format: @racket['rgb] (@tt{f=24}, 3 bytes
per pixel), @racket['rgba] (@tt{f=32}, 4 bytes per pixel), @racket['png]
(@tt{f=100}, the terminal reads the dimensions from the PNG), @racket['indexed]
(@tt{f=8}, 1 byte palette index per pixel) or @racket['indexed-alpha]
(@tt{f=16}, palette index plus alpha). For every format except @racket['png]
@racket[width] and @racket[height] are required; for direct transmission the
payload length is checked against @math{width x height x} bytes per pixel.

@racket[data] is either the payload bytes (direct transmission, @tt{t=d},
uncompressed) or a @racket[kitty-payload] that selects the medium and the
optional compression / size / offset. This library never decodes, resamples,
color-converts or re-encodes image data: the payload is forwarded verbatim
(after the base64 encoding and 4096-byte chunking that the protocol itself
requires).
}

@defstruct*[kitty-payload ([data (or/c bytes? path-string?)]
                           [medium (or/c 'direct 'file 'temp-file 'shm)]
                           [compression (or/c #f 'zlib)]
                           [offset (or/c #f exact-nonnegative-integer?)]
                           [size (or/c #f exact-positive-integer?)])]{
The @tt{t}, @tt{o}, @tt{S} and @tt{O} control keys of one image payload.
@racket[medium] says where the terminal gets the data:

@itemlist[
  @item{@racket['direct] (@tt{t=d}): @racket[data] is the payload as
        @racket[bytes?]; this library base64-encodes and chunks it.}
  @item{@racket['file] (@tt{t=f}) / @racket['temp-file] (@tt{t=t}):
        @racket[data] is a path; the terminal reads the file and this library
        never opens it. For @racket['temp-file] the path should contain
        @filepath{tty-graphics-protocol} so that kitty deletes it after
        reading.}
  @item{@racket['shm] (@tt{t=s}): @racket[data] is a POSIX shared-memory
        object name.}
]

@racket[compression] adds @tt{o=z} when @racket['zlib]; the data must already be
zlib-compressed by the caller. @racket[offset] (@tt{O}) and @racket[size]
(@tt{S}) select a slice of a file or shared-memory object. @racket[offset] is
not allowed with @racket['direct], and compressed PNG data sent directly
requires @racket[size].
}

@defproc[(make-kitty-payload [data (or/c bytes? path-string?)]
                             [#:medium medium (or/c 'direct 'file 'temp-file 'shm) 'direct]
                             [#:compression compression (or/c #f 'zlib) #f]
                             [#:offset offset (or/c #f exact-nonnegative-integer?) #f]
                             [#:size size (or/c #f exact-positive-integer?) #f])
         kitty-payload?]{
Keyword constructor for @racket[kitty-payload].
}

@defparam[current-kitty-graphics? on? boolean?]{
Whether kitty graphics were detected (or forced) for the current session. Set
by @racket[probe-kitty-graphics!] and restored by @racket[tui-exit-kitty].
}

@defproc[(kitty-graphics-supported?) boolean?]{
True when @racket[current-kitty-graphics?] is true.
}

@defparam[current-kitty-unicode-placeholders? on? boolean?]{
Whether the terminal reported the Unicode-placeholder feature (@tt{U=1}).
}

@defproc[(kitty-unicode-placeholders-supported?) boolean?]{
True when both graphics and Unicode placeholders are available.
}

@defproc[(probe-kitty-graphics! [#:in in input-port? (current-input-port)]
                                [#:out out output-port? (current-output-port)]
                                [#:timeout timeout real? 0.30]
                                [#:idle idle real? 0.05])
         boolean?]{
Sends the basic graphics query and the Unicode-placeholder feature query
@tt{a=q,i=31,e=T,U=1}, then sets @racket[current-kitty-graphics?] and
@racket[current-kitty-unicode-placeholders?] from the replies. Must run in raw
mode before the application event loop starts. Returns whether basic graphics
support was detected, and @racket[#f] on error.
}

@defstruct*[kitty-placement ([image-id exact-positive-integer?]
                             [placement-id exact-positive-integer?]
                             [rows (or/c exact-positive-integer? #f)]
                             [columns (or/c exact-positive-integer? #f)]
                             [kind (or/c 'image 'unicode)])]{
One placement of an image, as recorded by the cache. @racket[kind] is
@racket['image] for a normal placement and @racket['unicode] for a virtual
placement used by Unicode placeholders.
}

@defstruct*[kitty-image-cache ([images hash?]
                               [placements hash?]
                               [next-placement-id exact-positive-integer?])
            #:mutable #:transparent]{
The per-session transmission and placement cache. @racket[images] maps an image
id to a @racket[kitty-image]; @racket[placements] maps
@racket[(cons image-id placement-id)] to a @racket[kitty-placement].
}

@defparam[current-kitty-image-cache cache kitty-image-cache?]{
The cache used by the output functions. @racket[tui-init-kitty] installs a
fresh cache and @racket[tui-exit-kitty] restores the previous one.
}

@defproc[(make-kitty-image-cache) kitty-image-cache?]{
Creates an empty cache.
}

@defproc[(kitty-cache-clear! [cache kitty-image-cache? (current-kitty-image-cache)]) void?]{
Empties @racket[cache] without sending anything to the terminal.
}

@defproc[(kitty-cache-empty? [cache kitty-image-cache? (current-kitty-image-cache)]) boolean?]{
True when no image and no placement is cached.
}

@defproc[(kitty-cache-image [image-id exact-positive-integer?]
                            [cache kitty-image-cache? (current-kitty-image-cache)])
         (or/c kitty-image? #f)]
@defproc[(kitty-cache-placement [image-id exact-positive-integer?]
                                [placement-id exact-positive-integer?]
                                [cache kitty-image-cache? (current-kitty-image-cache)])
         (or/c kitty-placement? #f)]
@defproc[(kitty-cache-placements [cache kitty-image-cache? (current-kitty-image-cache)])
         (listof kitty-placement?)]
Cache queries.

@defproc[(put-kitty-graphics-command [control string?]
                                     [payload bytes?]
                                     [#:force? force? boolean? #f])
         boolean?]{
Formats and writes one graphics command. Returns @racket[#f] without writing
when graphics are unavailable and @racket[force?] is @racket[#f].
}

@defproc[(kitty-place-image [img kitty-image?]
                            [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                            [#:columns columns (or/c exact-positive-integer? #f) #f]
                            [#:rows rows (or/c exact-positive-integer? #f) #f]
                            [#:force? force? boolean? #f])
         (or/c kitty-placement? #f)]{
Transmits @racket[img] if the cache does not already hold that exact image,
then places it at the current cursor position. Returns the placement, or
@racket[#f] when graphics are unavailable and @racket[force?] is @racket[#f].
}

@defproc[(kitty-place-image-at [row exact-nonnegative-integer?]
                               [col exact-nonnegative-integer?]
                               [img kitty-image?]
                               [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                               [#:columns columns (or/c exact-positive-integer? #f) #f]
                               [#:rows rows (or/c exact-positive-integer? #f) #f]
                               [#:force? force? boolean? #f])
         (or/c kitty-placement? #f)]{
Like @racket[kitty-place-image], but first moves the cursor to
@racket[row]x@racket[col].
}

@defproc[(put-kitty-image [img kitty-image?]
                          [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                          [#:columns columns (or/c exact-positive-integer? #f) #f]
                          [#:rows rows (or/c exact-positive-integer? #f) #f]
                          [#:force? force? boolean? #f])
         boolean?]
@defproc[(put-kitty-image-at [row exact-nonnegative-integer?]
                             [col exact-nonnegative-integer?]
                             [img kitty-image?]
                             [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                             [#:columns columns (or/c exact-positive-integer? #f) #f]
                             [#:rows rows (or/c exact-positive-integer? #f) #f]
                             [#:force? force? boolean? #f])
         boolean?]
Boolean-returning variants of @racket[kitty-place-image] and
@racket[kitty-place-image-at].

@defproc[(kitty-placement-delete [image-id exact-positive-integer?]
                                 [placement-id exact-positive-integer?]
                                 [#:force? force? boolean? #f])
         boolean?]
@defproc[(kitty-image-delete [id exact-positive-integer?]
                             [#:force? force? boolean? #f])
         boolean?]
@defproc[(kitty-image-delete-all [#:force? force? boolean? #f]) boolean?]
Delete one placement (@tt{d=i}, keeping the image data), one image and all of
its placements (@tt{d=I}), or every image (@tt{d=A}, which also clears the
cache).

@racketblock[
;; First call: a=t transmit + a=p place. Second call: only a=p.
(put-kitty-image img)
(put-kitty-image img)

;; Explicit placement id; reusing it replaces the previous placement.
(kitty-place-image img #:placement-id 7)
(kitty-place-image-at 5 10 img #:placement-id 7)

;; Scaled placement
(put-kitty-image-at 5 10 img #:columns 24 #:rows 8)

(kitty-cache-image 1)
(kitty-cache-placement 1 7)
(kitty-cache-placements)
(kitty-cache-empty?)

(kitty-placement-delete 1 7)   ; d=i, keep image data
(kitty-image-delete 1)         ; d=I, delete image and placements
(kitty-image-delete-all)       ; d=A, also clears the cache
]

Images are cached by id. Reusing the same id with identical data avoids
retransmission; changing the data retransmits and invalidates that id's cached
placements. @tt{a=t} and @tt{a=p} use @tt{q=2} so the terminal does not send
acknowledgements into the input stream.

@section[#:tag "kitty-decoders"]{Bring your own decoder}

@tt{tui/kitty} deliberately contains no image decoder. Kitty itself accepts only
the following payloads, and this library forwards them unchanged, so whatever
your image library produces can be handed over directly if it fits one of these
shapes:

@tabular[#:sep @hspace[1]
  (list (list @bold{format} @bold{kitty key} @bold{payload layout} @bold{size keys})
        (list @racket['rgb]      @tt{f=24}  "3 bytes per pixel, R,G,B, row-major" "s, v required")
        (list @racket['rgba]     @tt{f=32}  "4 bytes per pixel, R,G,B,A, row-major, straight (non-premultiplied) alpha" "s, v required")
        (list @racket['indexed]  @tt{f=8}   "1 byte palette index per pixel" "s, v required")
        (list @racket['indexed-alpha] @tt{f=16} "1 byte index + 1 byte alpha per pixel" "s, v required")
        (list @racket['png]      @tt{f=100} "a complete PNG file" "s, v optional"))]

Rules for a zero-conversion hand-off:

@itemlist[
  @item{No stride or row padding: exactly
        @math{width x height x bytes-per-pixel} bytes, packed.
        Crop or repack yourself if the source buffer is padded.}
  @item{Rows go top to bottom, pixels left to right; there is no flip.}
  @item{Colors are sRGB, and alpha is @emph{straight}, not premultiplied.}
  @item{Bytes are in RGB/RGBA order. Buffers in ARGB, BGRA, BGR or float form
        must be reordered by the caller.}
  @item{Pixels are 8 bits per channel; HDR/float content must be converted
        before it reaches this API.}
]

Racket libraries that decode into one of these shapes:

@tabular[#:sep @hspace[1]
  (list (list @bold{library} @bold{what it gives you} @bold{hand-off})
        (list @racketmodname[racket/draw]
              @elem{@racket[read-bitmap] decodes PNG, JPEG, GIF, BMP, XBM and XPM;
                    @tt{get-argb-pixels} on a @racket[bitmap%] returns ARGB with
                    straight alpha by default; @tt{save-file} writes PNG}
              @elem{pass a PNG path as @racket['png]; or move A behind RGB and
                    pass @racket['rgba]})
        (list @racket[pict]
              @elem{@racket[pict->argb-pixels] returns four bytes per pixel
                    (A, R, G, B)}
              @elem{rotate A to the end and pass @racket['rgba]})
        (list @racketmodname[images/flomap]
              @elem{@racket[bitmap->flomap] returns ARGB floats with the color
                    channels multiplied by alpha}
              @elem{unpremultiply and quantize to 8 bits yourself, or pass a PNG
                    file})
        (list @racketmodname[2htdp/image]
              @elem{@racket[bitmap/file] loads an image file;
                    @racket[image->color-list] gives per-pixel color objects}
              @elem{pass the PNG file path as @racket['png]})
        (list @elem{@tt{tiff} (catalog package)}
              @elem{FFI to libtiff; decodes any TIFF to RGBA pixels}
              @elem{pass the RGBA buffer as @racket['rgba]})
        (list @elem{@tt{riff} (catalog package)}
              @elem{FFI to libFLIF}
              @elem{pass decoded pixels as @racket['rgba]})
        (list @elem{@tt{opencv} (catalog package)}
              @elem{FFI to OpenCV (@tt{cv::Mat} pixel buffers)}
              @elem{pass RGB/RGBA buffers directly})
        (list @elem{@tt{png-image} (catalog package)}
              @elem{inspects and edits PNG chunks (not a pixel decoder)}
              @elem{pass the PNG bytes as @racket['png]}))]

Nothing in this list is a dependency of @tt{tui}. The zero-conversion paths
cover most cases:

@racketblock[
;; 1. The terminal reads the file itself (t=f); we never open it.
(put-kitty-image
 (kitty-image 1 #f #f 'png
              (make-kitty-payload "/tmp/frame.png" #:medium 'file)))

;; 2. The caller already has RGBA bytes (e.g. from the tiff package).
(put-kitty-image
 (kitty-image 2 640 480 'rgba rgba-bytes))

;; 3. The caller compressed the bytes itself; we only add o=z.
(put-kitty-image
 (kitty-image 3 640 480 'rgba
              (make-kitty-payload zlib-bytes #:compression 'zlib)))
]

@racket[o=z] means RFC 1950 ZLIB (two-byte header plus an Adler-32 trailer),
not raw RFC 1951 deflate. In the main distribution, @racketmodname[file/gzip]'s
@racket[deflate] produces raw deflate without the ZLIB wrapper, so it cannot be
passed directly; use a ZLIB-capable library. This library does not add,
strip or verify the wrapper.

@racket['indexed] and @racket['indexed-alpha] require kitty 0.50.0 or newer;
@racket[probe-kitty-graphics!] only checks the basic graphics query, so treat
these formats as opt-in for recent terminals.

@section{Unicode placeholders}

Unicode placeholders require graphics support and the terminal's
@tt{U=1} feature.

@defproc[(kitty-place-unicode-image [img kitty-image?]
                                    [rows exact-positive-integer?]
                                    [columns exact-positive-integer?]
                                    [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                                    [#:force? force? boolean? #f])
         (or/c kitty-placement? #f)]{
Transmits @racket[img] if needed and creates an invisible virtual placement
(@tt{a=p} with @tt{U=1}) sized @racket[rows]x@racket[columns]. Returns that
placement, or @racket[#f] when Unicode placeholders are unavailable and
@racket[force?] is @racket[#f].
}

@defproc[(put-kitty-unicode-placeholder-at [row exact-nonnegative-integer?]
                                           [col exact-nonnegative-integer?]
                                           [img kitty-image?]
                                           [rows exact-positive-integer?]
                                           [columns exact-positive-integer?]
                                           [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                                           [#:background background (or/c #f byte? (list/c byte? byte? byte?)) #f]
                                           [#:force? force? boolean? #f])
         boolean?]{
Creates (or reuses) the matching virtual placement and writes a
@racket[rows]x@racket[columns] block of placeholder cells starting at
@racket[row]x@racket[col]. @racket[background] is @racket[#f] (transparent), a
256-color index, or an @racket[(list r g b)]. Returns @racket[#t] when output
was produced.
}

@defproc[(format-kitty-unicode-placeholder [image-id exact-positive-integer?]
                                           [placement-id (or/c exact-positive-integer? #f)]
                                           [rows exact-positive-integer?]
                                           [columns exact-positive-integer?]
                                           [#:row row (or/c exact-nonnegative-integer? #f) #f]
                                           [#:col col (or/c exact-nonnegative-integer? #f) #f]
                                           [#:color-mode color-mode (or/c 'truecolor '256 '16) 'truecolor]
                                           [#:background background (or/c #f byte? (list/c byte? byte? byte?)) #f])
         bytes?]{
Returns the SGR setup plus the placeholder text as bytes without writing them.
When @racket[row] and @racket[col] are given, each row is preceded by a cursor
move; when they are omitted, the caller is responsible for positioning. Color
mode limits which image/placement ids fit: 24 bits in truecolor, 8 bits in
256/16-color mode.
}

@defthing[kitty-placeholder-char string?]{
The Unicode placeholder character @tt{U+10EEEE}.
}

@defproc[(kitty-placeholder-diacritic [n exact-nonnegative-integer?]) char?]{
Returns the combining diacritic that encodes index @racket[n] (@racket[0] to
@racket[296]) in a placeholder cell.
}

@racketblock[
;; Transmit, create a virtual placement, and draw a 2x3 placeholder block.
(put-kitty-unicode-placeholder-at
 5 10 img 2 3
 #:placement-id 7
 #:background #f)

;; Only create the virtual placement.
(kitty-place-unicode-image img 2 3 #:placement-id 7)
]

Placeholder cells use @tt{U+10EEEE}. Row/column and the high image-id byte are
encoded with combining diacritics; the image id is written as the foreground
color and the placement id as the underline color. In truecolor mode the low 24
bits of the image id use RGB and the high byte uses a third diacritic; in
256/16-color mode ids are limited to 8 bits. @racket[rows] and
@racket[columns] are limited to 297 by the diacritic table.

@section{Low-level formatters}

Byte-level helpers for applications that build their own APC commands. None of
them write to the terminal; the @tt{put-*} / @tt{kitty-*} functions above call
them.

@defproc[(format-kitty-graphics-command [control string?] [payload bytes?])
         (listof bytes?)]{
Base64-encodes @racket[payload], splits it into 4096-byte chunks and returns one
APC (@tt{ESC _ G ... ESC \}) per chunk, with @tt{m=1} on every chunk but the
last. @racket[control] is prefixed to the first chunk; it must not contain
@tt{m}. An empty payload still produces one command.
}

@defproc[(format-kitty-graphics-query) (listof bytes?)]{
The recommended capability query (a 1x1 RGB image plus @tt{a=q}).
}

@defproc[(format-kitty-graphics-delete [id exact-positive-integer?]) (listof bytes?)]
@defproc[(format-kitty-graphics-delete-all) (listof bytes?)]
Delete one image (@tt{d=I}) or all images (@tt{d=A}).

@defproc[(format-kitty-image [img kitty-image?]
                             [#:cursor-move? cursor-move? boolean? #f]
                             [#:quiet? quiet? boolean? #t])
         (listof bytes?)]{
Transmit-and-display (@tt{a=T}). By default the cursor is not moved (@tt{C=1})
and terminal replies are suppressed (@tt{q=2}).
}

@defproc[(format-kitty-transmit [img kitty-image?] [#:quiet? quiet? boolean? #t])
         (listof bytes?)]{
Transmit only (@tt{a=t}), for later use with @racket[format-kitty-place].
}

@defproc[(format-kitty-place [image-id exact-positive-integer?]
                             [placement-id (or/c exact-positive-integer? #f)]
                             [#:columns columns (or/c exact-positive-integer? #f) #f]
                             [#:rows rows (or/c exact-positive-integer? #f) #f]
                             [#:x x (or/c exact-integer? #f) #f]
                             [#:y y (or/c exact-integer? #f) #f]
                             [#:z z (or/c exact-integer? #f) #f]
                             [#:cursor-move? cursor-move? boolean? #f]
                             [#:quiet? quiet? boolean? #t])
         (listof bytes?)]{
Place an already-transmitted image (@tt{a=p}), optionally scaled to
@racket[columns]x@racket[rows] cells. @racket[placement-id] may be @racket[#f]
to let the terminal assign one.
}

@defproc[(format-kitty-virtual-placement [image-id exact-positive-integer?]
                                          [placement-id (or/c exact-positive-integer? #f)]
                                          [columns exact-positive-integer?]
                                          [rows exact-positive-integer?]
                                          [#:quiet? quiet? boolean? #t])
         (listof bytes?)]{
The invisible virtual placement (@tt{a=p,U=1}) that Unicode placeholders refer
to.
}

@defproc[(format-kitty-delete-placement [image-id exact-positive-integer?]
                                        [#:placement-id placement-id (or/c exact-positive-integer? #f) #f])
         (listof bytes?)]{
Delete the placement(s) of one image while keeping its data (@tt{a=d,d=i}).
}

@defthing[format-kitty-feature-query bytes?]{
The Unicode-placeholder feature query @tt{a=q,i=31,e=T,U=1}.
}

@defproc[(kitty-unicode-feature-reply? [raw bytes?]) boolean?]{
True when @racket[raw] looks like a reply to @racket[format-kitty-feature-query]
(that is, it contains @tt{e=T} and @tt{U=1}).
}

@section{Demos and limitations}

@racketblock[
racket demo/kitty-input.rkt
racket demo/kitty-graphics.rkt
]

@tt{demo/kitty-input.rkt} shows raw/event/callback layers, kitty event types,
all modifiers and a scrollable log. @tt{demo/kitty-graphics.rkt} shows a normal
placement and a Unicode-placeholder rendering.

Known limitations: no built-in image decoder (see @secref{kitty-decoders}); no
animation frames or relative placements; 256/16-color Unicode placeholders have
a small id space; tmux/screen does not automatically enable the kitty keyboard
protocol; @tt{tui/char} does not emulate the kitty byte stream.

