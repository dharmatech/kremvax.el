# Walkthrough: likes of your posts

> A journal entry, not kept up to date (see [README](README.md)).
> Written 2026-12-24 for kremvax.el on top of `6956cf7` (0.1.0-alpha8),
> before the change was committed, with Kremvax v0.1.0-alpha.20. Linux.

When someone likes one of your posts, in any group, a sync now says so.
**Likes**, the second line of the groups buffer, counts your posts with
new likes, and `L` opens the list. How it was decided is in
[likes-of-your-posts.md](../design/likes-of-your-posts.md).

It is the fourth step in bringing kremvax.el up to Kremvax
0.1.0-alpha.20.

Seven people take part: **alice**, who is you; **nooga**, whom you trust;
**Mara Lindqvist**, whom nooga trusts; **Bill Joy** and **Dan Ingalls**,
whom you don't know; someone else who calls themselves **nooga**; and
someone who never set a name. Some are named after real people; what they
say here is made up.

It takes about fifteen minutes. You need Emacs 29.1 or later, `jq`, and
the Kremvax repository in `~/src/kremvax`.

## 1. Get ready

Compile kremvax.el, so that Emacs doesn't load an older compiled copy,
then build Kremvax's command and examples:

```bash
make -C ~/src/kremvax.el compile
cd ~/src/kremvax
git describe --tags
cargo build -p kremvax-cli
cargo build -p kremvax-client --examples
```

**You should see** `v0.1.0-alpha.20`, perhaps with something after it,
then the builds finish.

In a first terminal, in `~/src/kremvax`, start a relay on your machine:

```bash
target/debug/examples/local-relay 7780
```

**You should see** `Relay running at ws://127.0.0.1:7780. Press Ctrl-C
to stop.` Leave it running.

Everything else happens in a second terminal. Put the build on your
`PATH`, and give each person a home of their own. Plain `kremvax` is
you:

```bash
cd ~/src/kremvax
export PATH="$HOME/src/kremvax/target/debug:$HOME/src/kremvax/target/debug/examples:$PATH"
export KREMVAX_HOME=/tmp/kremvax-walkthrough/alice
RELAY=ws://127.0.0.1:7780
nooga()    { kremvax --home /tmp/kremvax-walkthrough/nooga "$@"; }
mara()     { kremvax --home /tmp/kremvax-walkthrough/mara "$@"; }
joy()      { kremvax --home /tmp/kremvax-walkthrough/joy "$@"; }
ingalls()  { kremvax --home /tmp/kremvax-walkthrough/ingalls "$@"; }
other()    { kremvax --home /tmp/kremvax-walkthrough/other "$@"; }
nameless() { kremvax --home /tmp/kremvax-walkthrough/nameless "$@"; }
npub()  { "$1" --json whoami | jq -r .npub; }
post()  { printf 'Subject: %s\n\n%s\n' "$3" "$4" | "$1" --json post "$2" --file - | jq -r .id; }
reply() { printf '\n%s\n' "$3" | "$1" --json reply "$2" --file - | jq -r .id; }
kremvax --version
```

**You should see** `kremvax 0.1.0-alpha.20`.

## 2. Seven people, and three posts of yours

You follow only `test.kremvax`, and post in two other groups as well:

```bash
OTHERS="nooga mara joy ingalls other nameless"
for p in kremvax $OTHERS; do $p init --relay $RELAY > /dev/null; $p subscribe test.kremvax > /dev/null; done
kremvax profile set --name alice > /dev/null
nooga profile set --name nooga > /dev/null
mara profile set --name "Mara Lindqvist" > /dev/null
joy profile set --name "Bill Joy" > /dev/null
ingalls profile set --name "Dan Ingalls" > /dev/null
other profile set --name nooga > /dev/null
nooga trust $(npub mara) > /dev/null
for p in $OTHERS; do $p subscribe comp.lang.lisp > /dev/null; $p subscribe comp.editors > /dev/null; done
TERMINAL=$(post nooga test.kremvax 'Who remembers their first terminal?' 'Mine printed on paper. What was yours?')
for p in $OTHERS; do $p sync > /dev/null; done
kremvax trust $(npub nooga) > /dev/null
kremvax sync > /dev/null
AMBER=$(reply kremvax $TERMINAL 'A VT220, amber, borrowed from work and never quite returned.')
MACROS=$(post kremvax comp.lang.lisp 'Macros or functions?' 'Which do you reach for first?')
TABS=$(post kremvax comp.editors 'Tabs or spaces, 1978 edition' 'I found a manual that takes a side.')
kremvax sync > /dev/null
for p in $OTHERS; do $p sync > /dev/null; done
```

## 3. Likes, old and new

Five likes that you have seen, since `kremvax likes` shows them to you:

```bash
for p in mara joy; do $p like $MACROS > /dev/null; done
for p in nooga ingalls nameless; do $p like $AMBER > /dev/null; done
for p in $OTHERS; do $p sync > /dev/null; done
kremvax sync > /dev/null
kremvax likes | head -1
```

**You should see** `People like 2 posts of yours, 2 with new likes.`

Then three more likes, and a reply from Mara, which you haven't heard of
yet:

```bash
sleep 1; for p in ingalls other; do $p like $TABS > /dev/null; done
sleep 1; joy like $AMBER > /dev/null
reply mara $MACROS 'Functions first. A macro earns its place.' > /dev/null
for p in $OTHERS; do $p sync > /dev/null; done
```

## 4. The news

From the second terminal, so that Emacs gets its `PATH` and
`KREMVAX_HOME`:

```bash
emacs -Q -L ~/src/kremvax.el -l kremvax &
```

`M-x kremvax RET`. Once the sync ends, **you should see**, at the bottom,
that it counted your posts and named nobody:

```text
Synced: 5 new posts or updates.  1 new reply to you.  2 of your posts have new likes
```

**You should see** in the buffer:

```text
      1  Replies to you     1 thread
      2  Likes               3 posts

      1  test.kremvax       1 thread
```

The 2 is grey, and Likes isn't bold: there is nothing to read. Press
`M-<`, then `n`. **You should see** point go to `test.kremvax`, past Likes.

## 5. The list

Press `L`. **You should see:**

```text
   Liked by                          Your post                             Group           Age
 ● Bill Joy and 3 others             A VT220, amber, borrowed from work …  test.kremvax    1m
 ● Dan Ingalls and nooga !           Tabs or spaces, 1978 edition          comp.editors    1m
   Mara Lindqvist ✓ and Bill Joy     Macros or functions?                  comp.lang.lisp  1m
```

The dots mark the posts with new likes. On the first line, three people
liked the post before, one of them nooga, whom you trust; Bill Joy is
named because his like is the new one. The `nooga !` on the second line
is not the nooga you trust.

Press `L`. **You should see** everyone who likes the post on this line:

```text
nooga ✓, Dan Ingalls, Bill Joy and 1 other like this
```

`n` goes to the second line. `n` again says `No more posts with new
likes`, and `N` goes on to the third.

Press `P` twice, then `RET`. **You should see** the thread, with point on
your own post, and `♡ 4` after its date. Press `q`: you are back on the
same line, and the dots are still there.

Press `q` again. **You should see** no number beside Likes: opening the
list counted as seeing them.

## 6. A like while the list is open

Press `L`. **You should see** the same three lines, now without dots.

In the terminal, Dan Ingalls likes your thread about macros, and Bill Joy
takes back his like of your VT220:

```bash
ingalls like $MACROS > /dev/null; ingalls sync > /dev/null
joy unlike $AMBER > /dev/null; joy sync > /dev/null
```

In Emacs, press `g`. **You should see** `Synced: 2 new posts or updates.
1 of your posts has new likes`, and the thread about macros move to the
top with a dot:

```text
 ● Dan Ingalls and 2 others          Macros or functions?                  comp.lang.lisp  now
   Dan Ingalls and nooga !           Tabs or spaces, 1978 edition          comp.editors    3m
   nooga ✓ and 2 others              A VT220, amber, borrowed from work …  test.kremvax    3m
```

Nothing says that Bill Joy changed his mind. Only his name is gone.

Press `q`. **You should see** no number beside Likes: you had the list
before you when the like came, so leaving it counts as seeing that one
too.

## 7. Mute someone who likes your posts

Press `L`, and go to the line of the thread about tabs. Press `m`. **You
should see** the question which one, since two people like it:

```text
Mute which of them?
```

Press `TAB` to see both, with their keys. Type `n`, then `TAB` and `RET`,
to choose the other nooga. **You should see** `Muted nooga: their posts
are hidden here; nothing was published`, only Dan Ingalls on that line,
and below the list:

```text
 ── 1 like from people or in threads you muted not counted
```

Press `q` for the groups, then `T`. **You should see** that nooga in the
last part, under what you muted. `m` on that line takes it back. Press
`q`, then `L` for the list again.

## 8. Read on from here

Go to the line about your VT220, and press `RET`, then `SPC`. **You
should see:**

```text
End of the thread; SPC goes on to the replies to you
```

Press `SPC` once more. **You should see** Mara's reply in the thread about
macros. Press `q` for the replies to you, and `q` again for the groups.

## 9. A flood

In the terminal, 2,500 made-up keys like one of your posts:

```bash
sample-bad-actors like-flood $RELAY --post $AMBER
```

In Emacs, press `g`. The sync takes a few seconds. **You should see** that
one post has new likes, not two thousand:

```text
Synced: 2000 new posts or updates.  1 of your posts has new likes
```

and a 1 beside Likes. Now press `/`, then `c`, to collapse people you
don't know. **You should see** the 1 go: none of those likes count.

Press `L`. **You should see** two lines without dots, naming only people
you trust, and below them how many likes aren't counted: about 2,000.
Your thread about tabs isn't listed, since only strangers like it.

Press `/`, then `e`. **You should see** `nooga ✓ and 2002 others`, or so,
and no dot: opening the list settled the ones it left out too.

## 10. Clean up

Quit Emacs with `C-x C-c`. Stop the relay with Ctrl-C in the first
terminal, then:

```bash
rm -rf /tmp/kremvax-walkthrough
```

Your own home in `~/.local/share/kremvax` was never used.

## Notes from trying it

**2026-12-24, Claude, before handing it over.** Ran every step in a
terminal Emacs, then parts 1 to 3 again from the start. Corrected part 9:
with strangers collapsed, the thread about tabs leaves the list. Also ran
it following no groups: the messages say that replies to you and likes of
your posts arrive either way.

**2026-12-24, dharmatech, Linux.** Tried it in a graphical Emacs that
Claude had set up with these commands, from a shorter list of the same
steps, and then asked for the release. No changes asked for.
