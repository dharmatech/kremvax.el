# Walkthrough: replies to you

> A journal entry, not kept up to date (see [README](README.md)).
> Written 2026-12-24 for kremvax.el on top of `b3ab6d3` (0.1.0-alpha6),
> before the change was committed, with Kremvax v0.1.0-alpha.20. Linux.

Kremvax fetches the replies to you at every sync, in any group, whether
you follow it or not. kremvax.el didn't show them. This change,
[designed here](../design/replies-to-you.md), puts **Replies to you** above
your groups, says after a sync how many are new, and says which groups a
sync doesn't keep up to date.

It is the second step in bringing kremvax.el up to Kremvax
0.1.0-alpha.20.

Five people take part: **alice**, who is you, and follows no groups;
**nooga**, whom you trust; **Mara Lindqvist**, whom nooga trusts; and
**Don Knuth** and **Rex**, whom you don't know.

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
export PATH="$HOME/src/kremvax/target/debug:$PATH"
export KREMVAX_HOME=/tmp/kremvax-walkthrough/alice
RELAY=ws://127.0.0.1:7780
nooga() { kremvax --home /tmp/kremvax-walkthrough/nooga "$@"; }
mara()  { kremvax --home /tmp/kremvax-walkthrough/mara "$@"; }
rex()   { kremvax --home /tmp/kremvax-walkthrough/rex "$@"; }
knuth() { kremvax --home /tmp/kremvax-walkthrough/knuth "$@"; }
npub()  { "$1" --json whoami | jq -r .npub; }
post()  { printf 'Subject: %s\n\n%s\n' "$3" "$4" | "$1" --json post "$2" --file - | jq -r .id; }
reply() { printf '\n%s\n' "$3" | "$1" --json reply "$2" --file - | jq -r .id; }
kremvax --version
```

**You should see** `kremvax 0.1.0-alpha.20`.

## 2. Five people, and two threads

```bash
for p in kremvax nooga mara rex knuth; do $p init --relay $RELAY > /dev/null; done
kremvax profile set --name alice
nooga profile set --name nooga
mara profile set --name "Mara Lindqvist"
rex profile set --name Rex
knuth profile set --name "Don Knuth"
nooga trust $(npub mara)
LISP=$(post nooga comp.lang.lisp 'Macros or functions?' 'Which do you reach for first?')
EDITORS=$(post mara comp.editors 'Tabs or spaces?' 'The old question.')
for p in nooga mara rex knuth; do $p sync; done
```

**You should see**, for each, that you aren't subscribed to any groups,
so only replies and likes were fetched.

## 3. You write, following nothing

You look at the groups on the relay, start a thread in one, and answer
nooga in another. You subscribe to neither:

```bash
kremvax trust $(npub nooga)
kremvax browse --scan
FIRST=$(post kremvax test.kremvax 'Who remembers their first terminal?' 'Mine was a VT220, amber.')
MINE=$(reply kremvax $LISP 'Functions, until they repeat themselves.')
kremvax sync
```

**You should see** both groups in the tree, then the sync send your
posts.

## 4. They answer

```bash
for p in nooga mara rex; do $p browse --scan > /dev/null; done
reply nooga $MINE 'Same here, and then a macro.'; sleep 1
WYSE=$(reply mara $FIRST 'A Wyse 50, green.'); mara sync > /dev/null
nooga browse --scan > /dev/null; sleep 1
reply nooga $WYSE 'Green was easier on the eyes.'; sleep 1
CARDS=$(reply nooga $EDITORS "nostr:$(npub kremvax) used punched cards, so neither."); sleep 1
post knuth alt.folklore.computers 'A question about VT220s' "nostr:$(npub kremvax) had one, I hear. Which color?"; sleep 1
reply rex $FIRST 'Nobody cares.'
for p in nooga rex knuth; do $p sync > /dev/null; done
mara browse --scan > /dev/null; reply mara $CARDS 'Punched cards had tabs.'; mara sync > /dev/null
```

**You should see** five ids, one for each post that isn't kept in a
variable. Six posts are for you: four replies, and two mentions of you
in groups where you never wrote.

## 5. The line above your groups

From the second terminal, so that Emacs gets its `PATH` and
`KREMVAX_HOME`:

```bash
emacs -Q -L ~/src/kremvax.el -l kremvax &
```

`M-x kremvax RET`. **You should see**, once the sync ends:

```text
      6  Replies to you    4 threads

You follow no groups yet.  U subscribes to one, such as nostr.apps.kremvax,
and B browses the groups on your relays.  Replies to you arrive either way.
```

and in the echo area:

```text
Synced: 8 new.  4 new replies to you and 2 new mentions of you.  You follow no groups, so only replies to you were fetched
```

The 8 are six posts and two people's profiles.

## 6. The list

Press `RET` on that line, or `R` anywhere in this buffer. **You should
see** six lines, the newest first, all with a dot:

```text
   From                          Subject                               Group                   Age
 ● Rex                           Who remembers their first terminal?   test.kremvax            1m
 ● Don Knuth                     A question about VT220s               alt.folklore.computers  1m    mentions you
 ● nooga ✓                       Tabs or spaces?                       comp.editors            1m    mentions you
 ● nooga ✓                       Who remembers their first terminal?   test.kremvax            1m
 ● Mara Lindqvist ✓ via nooga    Who remembers their first terminal?   test.kremvax            1m
 ● nooga ✓                       Macros or functions?                  comp.lang.lisp          1m
```

## 7. Read one in its thread

Press `n` three times, to nooga's reply in `Who remembers their first
terminal?`, and `RET`. **You should see** the whole thread, with point on
nooga's `Green was easier on the eyes.`, and not on Mara's post above it,
which is new too. `p` goes back to Mara's.

At the end is `You don't follow test.kremvax, so later posts may be
missing: S looks for them`.

Press `q`. **You should see** the list again, on the same reply. Rex's,
nooga's and Mara's lines have no dot now: they are in one thread, and
opening it marked it all read.

## 8. Read on with SPC

Press `RET` to open it again, then `SPC`. **You should see** the next
unread reply down the list, nooga's `Same here, and then a macro.` in
`Macros or functions?`.

`SPC` again: nothing is left below, so it starts from the top, with Don
Knuth's `@alice had one, I hear. Which color?`, the first post of a
thread.

`SPC` again: nooga's `@alice used punched cards, so neither.` in `Tabs or
spaces?`.

## 9. The posts below a mention

Mara answered nooga there, but **you should see** only two posts, and
below them:

```text
You don't follow comp.editors, so later posts may be missing: S looks for them
```

Press `S`. **You should see** `Scanned your relays for comp.editors: 1
new post or profile`, and Mara's `Punched cards had tabs.`, marked `new`,
with point still on nooga's post.

Press `SPC` until **you see** `No more unread posts`. Then `q` for the
list, where no line has a dot, and `q` for the groups, where `Replies to
you` has no number.

## 10. One more arrives

In the terminal, nooga answers you again, and starts a thread:

```bash
reply nooga $FIRST 'Did it have the good keyboard?'
post nooga test.kremvax 'Keyboards worth keeping' 'Which one would you save from a fire?'
nooga sync > /dev/null
```

In Emacs, press `g`. **You should see** a `1` beside `Replies to you`,
and:

```text
Synced: 1 new.  1 new reply to you.  You follow no groups, so only replies to you were fetched
```

The new thread isn't for you, so it didn't come.

## 11. A group you don't follow

Press `j`, then `test.kremvax RET`. **You should see** your thread, and
above it:

```text
You don't follow test.kremvax, so a sync doesn't bring its new posts.
S looks for them now, u subscribes.  Replies to you arrive either way.
```

Press `u`. **You should see** the two lines go, and once the sync ends,
nooga's `Keyboards worth keeping`.

Press `q`. **You should see** nooga's reply counted in both places:

```text
      1  Replies to you    4 threads

      2  test.kremvax      2 threads
```

## 12. From the replies to your groups

Press `R`, then `RET`. **You should see** the thread, on `Did it have the
good keyboard?`, and no line about following at the end.

Press `SPC`. **You should see** `No more unread replies to you; SPC goes
on to test.kremvax`. Press it again, and **you should see** `Keyboards
worth keeping`.

Press `q` for the threads of `test.kremvax`, on that thread, and `q` for
the groups. Neither line has a number now.

## 13. Trust and mute from the list

Press `R`, and `N` to Rex's line. Press `m`. **You should see** `Muted
Rex: their posts are hidden here; nothing was published`, the line gone,
and below the list:

```text
 ── 1 post from people or in threads you muted left out
```

Press `/`, then `c` to collapse people you don't know. **You should
see** Don Knuth's line go too, and:

```text
 ── 1 post from people you don't know left out: / changes that
```

Press `q`. **You should see** `1 post hidden` on the line of `Replies to
you`.

## 14. Clean up

Quit Emacs with `C-x C-c`. Stop the relay with Ctrl-C in the first
terminal, then:

```bash
rm -rf /tmp/kremvax-walkthrough
```

Your own home in `~/.local/share/kremvax` was never used.

## Notes from trying it

**2026-12-24, dharmatech, Linux.** Claude ran every part, then parts 1 to
4 again from the start, and opened a graphical Emacs with alice's groups
on the screen. dharmatech tried it there, from a shorter list of the same
steps, and then asked for the release.

Corrected while Claude ran it: the first sync brings 8 new, not 9. The
run also found a curly apostrophe in the line below a thread, which the
tests had missed.
