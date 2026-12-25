# kremvax.el: design of the first version

Date: 2026-12-18. Status: designed, with the decisions in section 8
taken as recommended. All eight phases of section 5 are built, the
last being the release, 0.1.0-alpha3.

`kremvax.el` is an Emacs client for Kremvax. It runs the `kremvax`
command with `--json` and draws what it prints. It has no Nostr code
of its own: trust, who is known in a thread, reading modes and runs of
hidden posts are all decided in Rust, and the Elisp only draws them and
sends keys back as commands. It's a demonstration and an invitation to
the Emacs community. The GUI stays the main client; this one aims for
parity with it in its first version. After that, if people use it, it
may be brought up to date with the GUI from time to time, and two
front ends on one `--json` output are a good test of Kremvax's
semantics. People are welcome to fork it, or to write a native Elisp
client or a Gnus backend (`nnkremvax`).

The contract it relies on is `docs/json-output.md` in the main
repository (Kremvax 0.1.0-alpha.21 or later; 0.1.0-alpha.8 until
2026-12-24).

## Summary

- **Eight screens,** each a buffer with its own mode: groups
  (`M-x kremvax`), a group's threads, a thread, a compose buffer,
  Browse, People for trust and mutes, and Replies to you and Likes
  (both added 2026-12-24).
- **Gnus-like keys:** `n`/`p` to the next and previous unread, `SPC` to
  read on through everything new, `^` to a post's parent, `a` for a new
  thread, `f` or `r` to reply and `F` or `R` to reply quoting, `g` to
  sync, `q` to go back.
- **The same keys on a post wherever it is:** `t` trust its author, `x`
  don't trust them, `m` mute them, `M` mute the thread, `/` the reading
  mode. Each acts on a post id, so you never type a name.
- **One process per action.** Reading runs `kremvax` synchronously
  (about 0.1 s for a 700-thread group in a debug build). `sync` and
  `browse --scan` run in the background, one at a time, with
  `Kremvax[sync]` or `Kremvax[scan]` in the mode line, and reading
  still works while they run.
- **Errors by kind,** each with its own way out: no identity offers to
  make one, a name two people use offers both keys to choose from, and
  so on.
- **Built-in libraries only,** one file, and a phased order of work in
  which each phase is tried by hand before the next.

## 1. Screens

### Groups: `M-x kremvax`

```text
Kremvax · alice · People you don't know: collapse · synced 12:04

      2  Replies to you        3 threads
      1  Likes                   4 posts

     11  comp.lang.lisp        4 threads     64 posts hidden
      6  test.kremvax          2 threads    859 posts hidden
```

From `groups`. The number is unread posts. "Posts hidden" is what the
reading mode hides (`hidden_posts`), shown only when it isn't zero. The
first line above the groups, from `replies`, is Replies to you, below.
The second, from `likes --peek`, is Likes, with the number of your posts
that have new likes, in grey, since there is nothing to read. Point
starts on the first line with something unread, or else on the first
group. The header also names the home when it isn't the usual one, so a test
home under `/tmp` is never mistaken for yours.

| Key | Does |
|---|---|
| `RET`, `SPC` | Open the group's threads, or Replies to you, or Likes |
| `n`, `p` | Next, previous group with unread posts, or Replies to you; never Likes |
| `u` | Unsubscribe from the group at point (asks) |
| `U` | Subscribe to a group by name, completing from the groups seen |
| `j` | Look into any group without subscribing |
| `R` | Replies to you |
| `L` | Likes of your posts |
| `B` | Browse |
| `T` | People: whom you trust and don't, and what you muted |
| `a` | New thread in the group at point |
| `/` | Reading mode: everyone, collapse or trusted |
| `g` | Sync |
| `q` | Quit: bury the Kremvax buffers |
| `?` | The keys of this screen |

### A group's threads

```text
comp.lang.lisp · collapse · subscribed

 ● Macros vs. functions for DSLs     Mara Lindqvist ✓ via Guy Steele   5 +11 hidden  2h
 ● Explaining the condition system   Guy Steele ✓                      0  +5 hidden  3h
   …
 ── 6 threads from people you don't know: RET shows them
 ── 1 thread you muted: RET shows it
```

From `threads GROUP`. `●` marks unread posts. The marks are the CLI's:
`✓`, `✓ via bob`, `✗` for someone you don't trust, and `!` for someone
with the name of a person you trust but another key. Hovering on a mark
shows the whole path (you → alice → bob) or the warning in words.
`threads` lists every thread with flags; the Elisp sorts them into
three parts: the threads shown, the ones started by people you don't
know (`hidden`), and the ones you muted (`muted` not null). The last two
start folded, as in the GUI.

| Key | Does |
|---|---|
| `RET`, `SPC` | Open the thread (on a folded line: unfold it) |
| `n`, `p` | Next, previous thread with unread posts |
| `N`, `P` | Next, previous thread |
| `t`, `x`, `m` | Trust, don't trust, mute the thread's author, or undo it (as in a thread) |
| `M` | Mute or unmute the thread |
| `u` | Subscribe or unsubscribe |
| `S` | Scan your relays for this group's new posts |
| `a`, `/`, `g`, `?` | As in groups |
| `q` | Back to groups |

A sync asks only about the groups you follow, so above the threads of
any other group are two lines that say so, with `S` and `u` as the ways
on (added 2026-12-24; see [replies-to-you.md](replies-to-you.md)).

### Replies to you

```text
   From                          Subject                               Group                   Age
 ● Don Knuth                     A question about VT220s               alt.folklore.computers  3m    mentions you
 ● nooga ✓                       Who remembers their first terminal?   test.kremvax            5m
   nooga ✓                       Macros or functions?                  comp.lang.lisp          2h
 ── 9 posts from people you don't know left out: / changes that
```

From `replies`: the replies to your posts, the posts in threads you
started, and the posts that mention you, in any group, the newest
first (added 2026-12-24; see [replies-to-you.md](replies-to-you.md)).
`mentions you` marks a post that is only a mention. What your mutes and
the reading mode leave out is counted below the list, since `replies`
gives only the numbers.

| Key | Does |
|---|---|
| `RET`, `SPC` | Open the reply in its thread, with point on it |
| `n`, `p` | Next, previous unread reply |
| `N`, `P` | Next, previous reply |
| `t`, `x`, `m` | Trust, don't trust, mute the person who wrote it |
| `M` | Mute the thread it is in |
| `/`, `g`, `?` | As in groups |
| `q` | Back to where you opened it |

What you mute leaves the list, so `m` and `M` are undone in People.

### Likes of your posts

```text
   Liked by                          Your post                             Group           Age
 ● Mara Lindqvist ✓ and 1 other      Macros or functions?                  comp.lang.lisp  2m
   nooga ✓                           A VT220, amber, borrowed from work …  test.kremvax    3h
 ── 6 likes from people you don't know not counted: / changes that
```

From `likes`: your posts that people like, in any group, the one with
the latest like first (added 2026-12-24; see
[likes-of-your-posts.md](likes-of-your-posts.md)). A thread you started
shows its subject, and a reply its first words. A dot marks the posts
with new likes, and those people are named first.

Opening the list runs `likes`, which settles every like. Any other
redraw runs `likes --peek`, since the list may be out of sight, so what
a sync brings meanwhile stays new. `q` settles it, unless there is more
by then than the list shows. The dots stay until the list is opened
again.

| Key | Does |
|---|---|
| `RET`, `SPC` | Open the post in its thread, with point on it |
| `n`, `p` | Next, previous post with new likes |
| `N`, `P` | Next, previous post |
| `L` | Say who likes the post, and whose likes don't count |
| `t`, `x`, `m` | Trust, don't trust, mute a person who likes the post; asks which one if there are several |
| `M` | Mute the thread it is in |
| `/`, `g`, `?` | As in groups |
| `q` | Back to where you opened it |

### A thread

```text
Macros vs. functions for DSLs                   comp.lang.lisp · collapse

Mara Lindqvist ✓ via Guy Steele · 2026-12-18 10:14 · new
  Do you reach for macros or plain functions when building a DSL?

  Guy Steele ✓ · 10:31 · new
    Functions first. A macro earns its place when …

    (3 posts from people you don't know)

  Lena Novak · muted
```

From `show POST`, drawn from `lines` as in the walkthrough's `kv-show`:
a run of hidden posts is one line, and `RET` on it shows the posts in
place, which are already in `posts`. The Elisp adds only what `lines`
leaves to the front end:

- **Muted people's posts** are in `lines` like any other, with
  `"muted": true`. They draw as one line that keeps its place, as in
  the GUI, and `RET` shows one.
- **In trusted mode** the hidden posts are left out, not folded. The
  header counts them ("12 posts from people you don't know left out"),
  and `A` shows everything.
- **New posts.** `show` reports which posts were unread, then marks the
  thread read. The buffer remembers which were new when it opened, so
  redrawing it after a trust or a mute keeps the "new" marks.
- **A post** shows a changed subject, "(deleted)" for a null body, "not
  sent yet" while `pending`, and "not the Guy Steele you trust" for a
  namesake. Indentation is a `line-prefix` and `wrap-prefix` on the
  text rather than spaces, so long lines wrap under their post and
  copied text has no indentation in it. Links are clickable
  (`goto-address`), and `>` quotes and `` `code` `` get faces of their
  own; no other Markdown.
- **Mentions** show by name, such as `@nooga ✓`, in place of their
  `nostr:` link, with how you stand with the person in a tooltip
  (added 2026-12-24; see [mentions.md](mentions.md)).

- **Likes** show as a heart and a number at the end of the post's first
  line, `♡ 4`, or `♥ 4` when you are one of them, with who they are in
  a tooltip. A post with no likes that count has none (added
  2026-12-24; see [likes.md](likes.md)).

- **Older quotes,** a quote inside a quote of more than three lines, fold
  into `(older quotes: RET shows them)`, on the line that says whose words
  they are. Which ones is Kremvax's rule: `older_quotes` gives their places
  in the body. An open one stays open until you leave the thread (added
  2026-12-24; see [older-quotes.md](older-quotes.md)).

- **As a tree,** with `T`: one line for each post, above the post you are
  reading, in a window of its own (added 2026-12-24; below, under "A thread
  as a tree").

- **In a group you don't follow,** a line below the last post says that
  later posts may be missing, and that `S` looks for them: a mention
  arrives with the posts above it and nothing below (added 2026-12-24).

Opening a thread marks all of it read, as `kremvax show` does (the GUI
marks posts as they scroll into view). A thread out of sight, or a sync
that nobody asked for, marks nothing: the thread is read with `show
--peek`, and drawn again if it has no new posts. If it has, the header line
counts them, and `g` shows them (since 2026-12-24).

| Key | Does |
|---|---|
| `SPC` | Scroll; at the end, the next thread with unread posts, then the next group (Gnus). From Replies to you, the next unread reply, then your groups; Replies to you counts as the first group. From Likes, straight on to the first of those with something unread |
| `DEL`, `S-SPC` | Scroll back |
| `T` | Switch between all the posts and a tree |
| `n`, `p` | Next, previous new post |
| `N`, `P` | Next, previous post |
| `^` | The post's parent |
| `RET` | Show a folded run, a muted post or an older quote, or fold it again. On a line with nothing folded, all the older quotes of the post. A click on what is folded does the same |
| `A` | Everything in the thread, or back to the reading mode |
| `f`, `r` | Reply to the post at point, with only the subject |
| `F`, `R` | Reply to the post at point, quoting it |
| `a` | New thread in this group |
| `t` | Trust the author, or stop trusting them (asks) |
| `x` | Don't trust the author, or undo it (asks if you trust them yourself) |
| `m`, `M` | Mute or unmute the author, the thread |
| `l` | Like the post, or take your like back |
| `L` | Say who likes the post, and whose likes don't count |
| `C` | Delete your own post (asks), as Gnus cancels an article |
| `w`, `W` | Copy the post's id, the author's `npub`; on a mention, `W` copies that of the person mentioned |
| `S` | Scan your relays for this group's new posts |
| `/`, `g`, `?` | As in groups; after a sync the thread reloads if it has new posts |
| `q` | Back to the threads, or to Replies to you, or Likes |

After `t`, `x`, `m` or `M`, every Kremvax buffer redraws, and point
stays on the same line of the same post, or on the post's first line
if that line is gone, and the window stays scrolled as it was (since
2026-12-24; point used to go to the first line). The lines of a body are
numbered for this, so it also holds when an older quote above opens or
folds. When `trust` returns `namesakes`, the echo area
warns that someone else you trust uses the same name. `M` works
anywhere in the thread, not only on a post. A change to your trust
list goes to your relays at the next sync.

After `l`, the thread is redrawn from what `like` and `unlike` print,
not with `show`, which would mark new posts read. A like is for someone else, as a post
is, so it starts a sync, unless `kremvax-sync-after-post` is nil. `l`
refuses your own posts, deleted ones, and what is folded.

Decided 2026-12-18: `t` doesn't start a sync, unlike subscribing (and
unlike the GUI, which syncs at once and offers Undo). The echo area
says the list goes out with the next sync (`g`). This keeps to
decision 3 (background syncs only at startup and after posting), keeps
the namesake warning in the echo area rather than replacing it with
the sync's messages, and lets a mistaken trust be undone before your
relays see it. The cost: "✓ via" marks for the people someone new
trusts appear only after the next sync.

### A thread as a tree

```text
 Macros vs. functions for DSLs · comp.lang.lisp · People you don't know: collapsed
   2d  Mara Lindqvist ✓  I'm building a small DSL for describing build steps, a
   2d  Guy Steele ✓      ├─Functions first, always. A macro only earns its keep
   2d  Mara Lindqvist ✓  │ ├─That's the part I kept missing: a thin macro over a
   1d  Gerry Sussman ✓   │ │ └─Exactly. And when you do test the macro, macroex
       1 post            │ │   └─from someone you don't know: RET shows it
   1d  Alan Kay          │ └─Counterpoint: with a lambda in every step, the dec
 ● 1d  Guy Steele ✓      │   └─Fair, but the macro can keep that look while the
```

`T` shows a thread this way, in two windows, with one post below the tree
(added 2026-12-24; see [tree-view.md](tree-view.md)). `kremvax-thread-view`
holds the view that threads open in, and `T` sets it until Emacs ends.

- **The tree is the thread's buffer,** drawn in another way, so what works
  on a post in a thread works on its line. `*kremvax post*`, in
  `kremvax-post-mode`, is drawn along with it and never runs `kremvax show`
  itself. Its keys act on the tree and leave you where you are.
- **The lines come from `lines`,** as those of all the posts do. Kremvax
  gives the words: `excerpt`, and `new_subject` where the subject changes.
  The Elisp works out only what joins the lines, from their depths.
- **Reading uses `show --peek`,** and `mark-read` for each post shown. The
  lists count again when you leave the thread.
- **The tree is as high as its lines need,** up to a third. A height that
  you gave it, by dragging the line below it, stays.

The keys are those of a thread. What differs:

| Key | Does |
|---|---|
| `n`, `p`, `N`, `P`, `^` | Go to a post as in a thread, and show it below |
| `RET`, a click | Show the post on this line below. On the post shown, its older quotes; on a folded run, its posts as lines |
| `SPC` | Scroll the post below; at its end, the next new post, then the next thread. On the line of another post, show that one |
| `DEL`, `S-SPC` | Scroll the post below back |
| `f`, `r` | Reply, with the post still above the draft. `F`, `R` and `a` give the draft both windows, as Gnus does |

### Compose

`a` runs `post GROUP --draft`, or `post --draft` in the groups buffer
when point isn't on a group. `F` and `R` run `reply POST --draft`, and
`f` and `r` keep only that draft's headers, as Gnus's followup quotes
nothing. The draft goes into a buffer in `kremvax-compose-mode`, made
from `text-mode`, with the `Group:` and `Subject:` headers in their
own face, quoted lines in `kremvax-quote`, and the keys in the header
line. Point waits at the first header with no value (after `Subject: `
for a new thread), or else at the end, below the quote for a reply.

- `C-c C-c` sends the buffer on standard input to `post --file -` or
  `reply POST --file -`, closes it, redraws every Kremvax buffer with
  point on the new post, and starts a sync in the background, as the
  GUI does after you post, unless `kremvax-sync-after-post` is nil.
- A `draft` error (an empty subject, say), or any other, leaves the
  buffer open with the message: `Not sent: a new thread needs a
  subject`.
- `@nooga` in a draft mentions the nooga you trust, and a pasted `npub`
  anyone. Kremvax finds them; the echo area says whom the post
  mentions, and, after the sync, which `@words` named nobody you trust
  (added 2026-12-24; see [mentions.md](mentions.md)).
- `C-c C-k` throws the draft away, asking first if you wrote anything.
- `C` in a thread deletes your own post at point with `delete POST
  --yes`, after asking, and syncs as after posting. It refuses someone
  else's post, or one already deleted, before asking; `not_your_post`
  from Kremvax says the same.

Decided 2026-12-18, when building phase 5:

1. **The reply keys.** **Decided:** Gnus's way. `f` and `r` start a
   reply with only its subject, and `F` and `R` quote the post, as
   Kremvax's own draft does; the GUI and `kremvax reply` always quote.
2. **Where a new thread goes.** **Decided:** the draft's `Group:`
   header, as Newsgroups: in Gnus. The draft is sent with `post --file
   -`, without GROUP: given both, Kremvax refuses a header that differs
   from GROUP with a `usage` error, which kremvax.el would report as a
   bug of its own.
3. **A sync after `D`** (`C` since phase 8). **Decided:** yes, as
   after posting, under the same `kremvax-sync-after-post`. A deletion
   can't be undone anyway, unlike a trust, and the request should
   reach your relays before more copies spread.

### Browse

```text
Groups on your relays · last 30 days · scanned 12:10

   alt.folklore.computers                    2 threads   17 posts   17 people  13m
 ▾ comp                         12 groups   26 threads  158 posts  115 people  1m
     comp.editors                             1 thread    4 posts    4 people  19m
   ▾ comp.lang                   7 groups   18 threads  112 posts   80 people  1m
       comp.lang.awk                          1 thread    6 posts    6 people  3m
       comp.lang.lisp                       11 threads   70 posts   51 people  1m  subscribed
       …
   ▸ comp.os                     2 groups    5 threads   29 posts   27 people  4m
 ▸ sci                           3 groups    3 threads   13 posts   13 people  4m
   test.kremvax                            702 threads  856 posts  855 people  1m
 ▸ Other clients                 3 groups
```

From `browse`, which reads only the local store. Each line counts the
threads and posts of the last 30 days (`recent_threads` and
`recent_posts` of `total`), then everyone who has posted there
(`people`, of every post stored), and how long ago the last post was. A branch, marked `▸`, or `▾` when unfolded,
says how many groups it holds and counts them all. A name that is only
a branch with one name under it is skipped, as the CLI and the GUI
skip it, so `alt` and `alt.folklore` don't show. Branches start
folded, and so does "Other clients": the groups with posts only from
other Nostr clients, such as hashtag groups.

The first time you open Browse in a session, for each home, it runs
`browse --scan` in the background, with `[scan]` in the mode line and
"scanning..." in the header line, then every Kremvax buffer redraws.
A scan of a branch prints only that branch, so Browse reads `browse`
again after any scan. Unlike the GUI, looking into a group doesn't
scan it first; `C-u S` on its line does.

| Key | Does |
|---|---|
| `TAB` | Fold or unfold the branch on this line |
| `RET`, `SPC` | Look into the group on this line: its threads, without subscribing. On a line that is only a branch, fold or unfold it |
| `n`, `p` | Next, previous line |
| `u` | Subscribe to the group on this line, or unsubscribe (asks) |
| `S` | Scan your relays again |
| `C-u S` | Scan only the branch or group on this line (`browse PREFIX --scan`) |
| `g`, `?` | As in groups |
| `q` | Back |

A thread list opened from Browse goes back to Browse with `q`.

Decided 2026-12-18, when building phase 6:

1. **The lines.** The sketch put `subscribed` in the column where a
   branch counts its groups, and showed every level of a branch.
   **Decided:** as the CLI and the GUI draw them. A branch with one
   name under it is skipped. `subscribed` goes at the end of the line,
   so that a branch that is a group too, such as `comp.lang`, can say
   it, and every line shows its people and age.
2. **Posts the reading mode hides.** Kremvax counts them among every
   post stored, while Browse counts the last 30 days, so a line could
   say "76 posts … 77 hidden"; and until you trust anyone, collapse
   hides nearly every post. **Decided:** left out of Browse. A group's
   thread list shows what is hidden once you look in, and the groups
   buffer keeps its count. The GUI shows them, as a badge.

### People

```text
 People · trust depth 3: + and - change it · synced 12:04

You
   Name         alice
   Public key   npub1…
   Secret key   ~/.local/share/kremvax/secret.key: keep a backup, and never share it
   Config       ~/.config/kremvax/config.toml
   Relays       wss://nos.lol, wss://relay.primal.net
   Kremvax      0.1.0-alpha.9, ~/.cargo/bin/kremvax
   kremvax.el   0.1.0-alpha5

People you trust (✓), on your public trust list
   Ken Thompson     npub1c8g38a…tkrd
   Avery            npub19w6vft…8xlk
   Guy Steele       npub1cky0ha…u7gk

Trusted through them, at trust depth 3 (✓ via)
   Mara Lindqvist   npub1tleve2…09xm  via Guy Steele
   Blake            npub1r2syly…qaqw  via Avery
   Casey            npub1eca3gs…7yg3  via Avery → Blake

People you don't trust (✗), kept on this machine
   Rex              npub1skax40…2f6m

Muted, kept on this machine
   Lena Novak       npub1fetapj…ew9m
   "Which Common Lisp for a new project?" in comp.lang.lisp
```

From `trusted` and `muted`: the people you trust, the people you trust
through them, the people you don't trust, and the people and threads
you muted. Above them, from `whoami`, `profile`, `relays` and
`version`, is you (added 2026-12-19, in 0.1.0-alpha5; see
[you-in-people.md](you-in-people.md)). On each line a key undoes it (`untrust`, `distrust`,
`undistrust`, `unmute`). `+` and `-` change the trust depth, and `T`
trusts someone by the `npub` they gave you, or by name. Typing a name
is the only way to reach `several_people` (see section 2).

Each list is in Kremvax's order: the people you trust most recent
first, the people trusted through them nearest first. A person shows
their short `npub`, `!` beside the name of someone with the name of a
person you trust, and, if muted, their trust mark. A muted thread
whose first post isn't stored shows as "A thread not stored here".
An empty part says how to fill it. After a change, point stays on the
same person, even when they move to another part, so the same key
undoes it.

| Key | Does |
|---|---|
| `t` | On someone you trust: stop trusting them (asks). On anyone else: trust them yourself |
| `x` | On someone you don't trust: undo it. On anyone else: mark them as someone you don't trust (asks if you trust them yourself) |
| `m` | Unmute the person on the line, or mute them |
| `M` | Unmute the thread on the line |
| `T` | Trust someone by the `npub` they gave you, or by name; point goes to them |
| `+`, `-` | Trust depth one more, one less, from 1 to `max` |
| `RET` | Open the thread you muted on this line |
| `n`, `p` | Next, previous person or thread |
| `W` | Copy the `npub` of the person on the line, or yours on your Public key line |
| `g`, `?` | As in groups |
| `q` | Back |

The messages are those of `t`, `x`, `m` and `M` on a post. `T` names
the person with their key, and when Kremvax has no profile for them
yet, says the next sync fetches it. `+` and `-` run `trust-depth` to
learn the depth and its `max`, then `trust-depth N`, and change
nothing at either end. Like `t`, none of them starts a sync.

Decided 2026-12-18, when building phase 7:

1. **The keys on a line.** **Decided:** the keys on a post. `t`, `x`,
   `m` and `M` act on the person or the thread on the line as they do
   on a post, with the same questions and messages: `t` on someone you
   trust asks, then stops trusting them; `x` on someone you trust
   through others marks them as someone you don't trust (the GUI's
   "Don't trust"), and on someone you don't trust undoes it; `m`
   unmutes a person, and `M` a thread. One key for one meaning,
   wherever the person shows.
2. **People's own `T`.** **Decided:** `T`, as designed. It trusts
   someone by the `npub` they gave you, or by name, as `U` subscribes
   to a group by name while `u` acts on the line. Nothing else in
   People uses it, so `T T` from the groups buffer trusts someone by
   key.
3. **What `+` and `-` say.** **Decided:** whom the depth now reaches,
   in the CLI's words ("Trust depth 3: you trust the people on your
   trust list, the people they trust, and the people those trust"),
   and, going deeper, that the people farther away are marked after the
   next sync. No sync starts, as with `t`. At 1, or at the most, they
   say so and change nothing. As built, going deeper says "trust lists
   not fetched yet come with the next sync": Kremvax keeps the trust
   lists it fetched, so a depth lowered and raised again reaches the
   people on them at once.
4. **The people you trust through others.** **Decided:** all of them,
   nearest first, each with the whole path, such as "via Avery → Blake
   → Casey". The GUI lists 50; at depth 3 on public relays there may be
   thousands, which a buffer holds, and `C-s` finds anyone.

## 2. Calling `kremvax`

All of it goes through two functions.

**`kremvax--run`** runs `kremvax --json [--home DIR] ARGS…` with
`call-process`, with standard error in a file of its own, and parses
the output with `json-parse-buffer :object-type 'alist :null-object nil
:false-object nil`. An empty array comes back as `[]`, which is true,
so the code tests arrays with `seq-empty-p`. Exit code 0 returns the
object. An `error` object signals `kremvax-error`, carrying its kind
and fields. Anything else, such as output that isn't JSON or a crash,
signals an error with the exit code and the first line of standard
error.

**`kremvax--run-async`** does the same with `make-process` and a
callback, for `sync` and `browse --scan`. One of them runs at a time:
`g` during a sync says so, and a sync or a scan asked for while the
other runs, or a sync after posting, waits for it to end. While one
runs, the Kremvax buffers show `Kremvax[sync]` or `Kremvax[scan]` in
the mode line (`mode-line-process`). When a sync ends,
the echo area says what happened ("Synced: 12 new posts, 1
sent.  2 new replies to you.  1 of your posts has new likes", or how many
relays weren't reached, didn't take what was sent, or caught up with what
they had missed; "nothing new to read" when only likes, profiles or posts
you don't see arrived; with no groups followed, that only replies to you
and likes of your posts were fetched), the full report goes to `*kremvax sync*`
(each relay, what it still lacks and why, and anything not sent), and the
open Kremvax buffers redraw. When a scan ends, the echo area says how many new posts or
profiles it stored, and names each relay that wasn't reached, with its
problem. Reading while a sync runs is safe: reads made during a
`browse --scan` all succeeded.

Errors, by kind:

| Kind | Emacs does |
|---|---|
| `not_initialized` | Offers to make an identity: asks for relays (the two public defaults, saying anyone can read them, or a URL) and your name, then runs `init` and `profile set --name`. For a key you already have, it says to run `kremvax init --import` in a terminal, so the secret key never passes through Emacs |
| `several_people` | `completing-read` over the `npubs`, each noted with what you know of them (you trust them, through whom, you don't trust them, you muted them), then runs the command again with the one chosen |
| `thread_missing`, `sync_first` | Offers to sync |
| `no_relays` | Says how to add one |
| `unreached` | Names each relay and its problem |
| `draft` | Shows the message; the compose buffer stays |
| `usage` | A bug in kremvax.el: shows the message and asks for a report |
| Any other | Shows the message |

With `kremvax-sync-interval` set, a sync also starts that many minutes
after the last one ended, for as long as there is a Kremvax buffer. Nobody
asked for it, so it ends quietly: once you have paused for two seconds and
no prompt is open, the buffers redraw, and the echo area speaks only of new
replies, mentions and likes ("Kremvax: 1 new reply to you"). In a tree, new
posts get a line and a dot, still unread. All the posts of a thread are left
alone if there are new ones, since showing them would mark them read; the
header line counts them, and `g` shows them. A failure shows only in
the header lines. Pressing `g` while it runs makes it a sync like any other
(added 2026-12-24; see [timed-sync.md](timed-sync.md)).

`M-x kremvax-sync-details` shows that report. What each relay lacks, and
what no relay has yet, are from `kremvax outbox`, which runs after each
sync: `sync` itself doesn't say that a relay refused a post. A relay that
was connected but accepted fewer items than were sent didn't take them
all. One that lacks nothing and accepted more than were sent has caught
up. `g` there syncs (added 2026-12-24; see
[missed-relays.md](missed-relays.md)).

**Text from other people** (names, subjects, bodies) is cleaned before
it's inserted, as the CLI's text output cleans it: control characters
other than newline and tab go, and so do the bidirectional controls
(U+200E, U+200F, U+202A to U+202E, U+2066 to U+2069). It's never used
as a format string.

## 3. The startup check

`M-x kremvax`:

1. Finds `kremvax-program`. If it isn't there, says how to install
   Kremvax and how to set the variable.
2. Runs `kremvax version --json` once per session. Unless `version` is
   0.1.0-alpha.21 or later, it stops with "Kremvax 0.1.0-alpha.21 or
   later is needed", and which one it found (since 2026-12-24; until
   then, 0.1.0-alpha.8 would do).
3. Runs `profile`. `not_initialized` offers `init`, as above. `init`
   gives `secret_key_file`, and the groups buffer says where the new
   key is until you subscribe to a group or start again (added
   2026-12-19, for kremvax.el#1).
4. Shows the groups, and starts a sync in the background.

## 4. Customization

| Variable | Default | |
|---|---|---|
| `kremvax-program` | `"kremvax"` | A name on `exec-path`, or a full path |
| `kremvax-home` | nil | A directory, passed as `--home`. Nil uses `KREMVAX_HOME` if Emacs has it, else Kremvax's usual home |
| `kremvax-sync-on-start` | t | Sync when `M-x kremvax` starts |
| `kremvax-sync-after-post` | t | Sync after sending a post, deleting one, or liking one |
| `kremvax-sync-interval` | nil | Minutes between background syncs, or nil for none (built 2026-12-24; see [timed-sync.md](timed-sync.md)) |
| `kremvax-indent` | 2 | Columns per level in a thread |
| `kremvax-thread-view` | `posts` | How a thread opens: `posts`, or `tree`. `T` sets it until Emacs ends (added 2026-12-24; see [tree-view.md](tree-view.md)) |
| Faces | | `kremvax-trusted`, `-distrusted`, `-namesake`, `-new`, `-liked`, `-muted`, `-hidden`, `-quote`, `-code`, `-subject`, `-header`, `-subscribed`, `-note`, `-shown` |

`--home` is used rather than `setenv`, so Emacs's own environment is
left alone.

## 5. Order of work

One phase at a time. Each ends with a walkthrough in
`docs/walkthroughs/`, run first by me against a local relay filled with
the samples, then tried by you, before the next starts. Each adds ERT
tests that run in `emacs --batch` against a stand-in `kremvax`: a
small script that prints JSON recorded from the sample relay, so the
tests need neither Rust nor a relay.

1. **Groups and the startup check.** `M-x kremvax`, the version check,
   making an identity, the groups buffer, `u` and `U`, sync in the
   background with the mode line, and errors by kind.
2. **Threads.** Open a group: marks, unread, hidden counts, the two
   folded parts, `n`/`p`/`N`/`P`, `j`, and the reading mode, which
   redraws everything.
3. **A thread.** Drawn from `lines`: bodies, new posts, folded runs,
   muted posts, `A`, `^`, `SPC` reading on through threads and groups,
   links and quotes.
4. **Trust and mute** from the threads and the thread: `t`, `x`, `m`,
   `M`, redrawing in place, the namesake warning.
5. **Writing.** New thread, reply, send, sync after posting, "not sent
   yet", delete.
6. **Browse.** The tree, scanning, looking into a group, subscribing.
7. **People.** The lists with their undos, trust depth, trust by `npub`
   or name, and `several_people`.
8. **Release.** README with a screenshot and install steps; clean
   byte-compile, `checkdoc` and `package-lint`; tests in CI on each
   supported Emacs; then the GitHub repository and the r/emacs post, as
   decided below.

Decided 2026-12-18, when building phase 8, all as recommended:

1. **Keys before the release.** Once the r/emacs post is out, a
   changed key breaks people's habits; before it, only the walkthroughs
   know the keys. Gnus's summary binds `C` to cancelling an article,
   Usenet's way of deleting your own post, and `D` to marking read
   backward. **Decided:** deleting your own post moves from `D` to `C`,
   and `D` is left unbound. Every other key stays; a wider review waits
   for what people say, before MELPA.
2. **The version.** Emacs's `version-to-list` refuses Kremvax's dotted
   `0.1.0-alpha.1`, so the versions here are spelled `0.1.0-alpha2`.
   **Decided:** first `0.1.0-alpha1`, the version already in the
   header. Then, while building, it turned out that package-vc takes
   the last commit that changed the `Version:` line as the last
   release: what `use-package :vc` installs unless told otherwise, and
   `C-u M-x package-vc-install` too. The line had said `0.1.0-alpha1`
   since phase 1, so a release that kept it would install phase 1.
   **Decided** (asked again): `0.1.0-alpha2`, set by the release
   commit, which is tagged `v0.1.0-alpha2` when it's made; you push the
   tag. In effect, alpha1 was phase 1. Every later release changes the
   `Version:` line too. `0.1.0` comes when it goes to MELPA. No GitHub
   Release page: the README is the page.

   Then CI, the first to run phases 5 to 8, failed on Emacs 29: Browse
   called `string-pad`, which Emacs 30 autoloads from `subr-x` and 29
   doesn't, and kremvax.el didn't require `subr-x`. The alpha2 commit
   was already pushed, and as the last to change `Version:` it would
   stay what package-vc installs. **Decided** (asked again):
   `0.1.0-alpha3`, the fix and the new version in one commit, tagged
   `v0.1.0-alpha3`; the `v0.1.0-alpha2` tag, never pushed, is
   deleted.
3. **The screenshot.** **Decided:** GUI Emacs 30.2, `emacs -Q` with the
   built-in `modus-operandi` theme, a thread list above a thread: trust
   marks, a folded run of strangers, a muted post and new posts, from
   the samples on a local relay. Made with `x-export-frames` and kept
   as `docs/screenshot.png`, under about 150 KB.
4. **`package-lint`.** It isn't built in, but decision 5 is about the
   package, not the tools around it. **Decided:** `make lint` installs
   it from MELPA into `.lint/`, which git ignores, and runs it; `make
   all` stays offline. CI runs `make lint` once, on the newest Emacs.
5. **The r/emacs post.** **Decided:** drafted for your approval, and
   posted by you once you've tried phase 8, pushed, and CI is green.
   Kremvax is built from source, as the README says; prebuilt binaries
   follow in the main repository, with a comment in the thread when
   they come.
6. **Notes for the main repository.** Prebuilt binaries (section 6),
   and a gap found in phase 7: `unmute thread ID` looks for the thread
   first, so a muted thread whose first post isn't stored, which
   `muted` lists, can't be unmuted. **Decided:** each is written up as
   the brief for a session in the Kremvax repository, to start when you
   want; nothing is filed publicly.
7. **The walkthrough.** **Decided:** install from the checkout into a
   clean Emacs (`package-vc-install-from-checkout`, with an
   `--init-directory` of its own), start Emacs again to see the
   autoloads work, then a tour of every screen on the samples. It's
   dated like the others, and the README and the post link it as the
   way to try kremvax.el without going public. As built, that Emacs
   also starts with `-q`: with no init file in the init directory,
   package.el saved its list of installed packages into `~/.emacs`,
   and Emacs loads a `~/.emacs` before anything else. Started again, it
   takes `-f package-activate-all`, which `-q` otherwise skips.

## 6. Not in the first version

- Importing a key you already have, relays and the profile beyond your
  name: the CLI does these (`init --import`, `relay add`, `profile
  set`).
- The outbox as a screen of its own; `*kremvax sync*` shows anything
  not sent, and what each relay lacks (since 2026-12-24).
- Images, and Markdown beyond quotes, code and links.
- Read marks the CLI doesn't have: mark unread, catch up a group.
- A Gnus backend or Nostr in Elisp: left for the community, and named
  in the README as an invitation.

A note for the main repository rather than this one: today an Emacs
user has to install Rust and build `kremvax` from source. Prebuilt
`kremvax` binaries for Linux and macOS on GitHub Releases would make
the r/emacs invitation much easier to accept.

## 7. Layout of the repository

`kremvax.el` (one file until it grows past about 2,000 lines), `test/`
(ERT tests, the stand-in `kremvax` and its recorded JSON), `docs/`
(the design documents in `design/`, the walkthroughs and the README's
screenshot), `README.md`, `LICENSE`, the `Makefile`, and
`.github/workflows/`.

Decided 2026-12-18, when building phase 6: `kremvax.el` stays one file
through the release, though it is already past 2,000 lines. It keeps
decision 5's "a single file anyone can read before forking". This is
revisited only if the file grows much larger.

## 8. Decisions

Decided 2026-12-18: all seven as recommended.

1. **How far toward the GUI at launch.**
   (a) Reading only: groups, threads, a thread, marks, reading modes.
   (b) Reading and writing, trust and mute, sync, Browse and People:
   everything you'd do daily in the GUI, with the rest left to the CLI
   as in section 6.
   (c) Also relays, the profile, importing a key and the outbox.
   **Recommended:** (b). It answers the spam question in Emacs itself,
   from `t`, `x` and `/`, and (c) adds screens you'd use once.
   **Decided:** (b).
2. **What `g` does.** Sync, as in Gnus, where `g` is "get new news";
   every buffer redraws by itself after each action, so a key just for
   redrawing is rarely needed. Or redraw from the local store, with `G`
   to sync, as in notmuch.
   **Recommended:** `g` syncs, since "Gnus-like" is the aim.
   **Decided:** `g` syncs.
3. **Background syncs.** At startup and after posting only, with
   `kremvax-sync-interval` for anyone who wants more. Or also every five
   minutes, as the GUI does by default.
   **Recommended:** startup and after posting. Emacs stays open for
   days, and Gnus users expect to press `g`.
   **Decided:** at startup and after posting.
4. **Minimum Emacs.** 27.1 (the first with JSON in C), 28.1, 29.1 or
   30.1. Emacs 27 to 29 parse JSON only when built with libjansson
   (most distribution builds are); 30 always can.
   **Recommended:** 29.1, the version in Ubuntu 24.04 and everything
   since. It brings `package-vc-install`, the way to install before
   MELPA (decision 7), and `string-pixel-width` to line up names in
   any script. 28.1 would cost little more and reach Debian 12, if
   that matters to you. You'd try it on 30.2; CI would check 29.
   **Decided:** 29.1.
5. **Libraries.** Built-in only, or allow a dependency such as
   `transient` (menus) or `markdown-mode` (compose).
   **Recommended:** built-in only. Nothing to install but Kremvax, and
   a single file anyone can read before forking.
   **Decided:** built-in only.
6. **Licence.** GPL-3.0-or-later, or MIT OR Apache-2.0 like the main
   project. MELPA and NonGNU ELPA accept both.
   **Recommended:** GPL-3.0-or-later. It's the custom for Emacs
   packages, it lets code be borrowed from Emacs and Gnus, and GNU ELPA
   takes nothing else (it also asks for copyright assignment to the
   FSF). The Rust side is untouched, since kremvax.el only runs the
   `kremvax` program.
   **Decided:** GPL-3.0-or-later.
7. **The GitHub repository.** When to create `dharmatech/kremvax.el`.
   **Recommended:** public once phase 3 works, so CI can check Emacs
   29, but announced on r/emacs only after phase 8. Install from GitHub
   at first (`package-vc-install` on Emacs 29 and later, or a clone on
   the `load-path`), and send it to MELPA once people have used it for
   a few weeks.
   **Decided:** as recommended. Creating the repository, pushing and
   sending it to MELPA each wait for your go-ahead at the time.
