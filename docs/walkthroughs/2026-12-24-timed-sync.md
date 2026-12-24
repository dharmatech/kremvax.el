# Walkthrough: a sync every few minutes

> A journal entry, not kept up to date (see [README](README.md)).
> Written 2026-12-24 for kremvax.el on top of `00c4402` (0.1.0-alpha9),
> before the change was committed, with Kremvax v0.1.0-alpha.20. Linux.

With `kremvax-sync-interval` set, kremvax.el syncs every few minutes, and
tells you when someone replied to you, mentioned you or liked a post of
yours. How it was decided is in [timed-sync.md](../design/timed-sync.md).

Three people take part: **alice**, who is you; **nooga**, whom you trust;
and **Mara Lindqvist**, whom nooga trusts. What they say here is made up.

It takes about fifteen minutes, some of it waiting: the interval here is
one minute, the shortest there is. You need Emacs 29.1 or later, `jq`, and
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
nooga() { kremvax --home /tmp/kremvax-walkthrough/nooga "$@"; }
mara()  { kremvax --home /tmp/kremvax-walkthrough/mara "$@"; }
npub()  { "$1" --json whoami | jq -r .npub; }
post()  { printf 'Subject: %s\n\n%s\n' "$3" "$4" | "$1" --json post "$2" --file - | jq -r .id; }
reply() { printf '\n%s\n' "$3" | "$1" --json reply "$2" --file - | jq -r .id; }
kremvax --version
```

**You should see** `kremvax 0.1.0-alpha.20`.

## 2. Three people and a thread

```bash
for p in kremvax nooga mara; do $p init --relay $RELAY > /dev/null; $p subscribe test.kremvax > /dev/null; done
kremvax profile set --name alice > /dev/null
nooga profile set --name nooga > /dev/null
mara profile set --name "Mara Lindqvist" > /dev/null
nooga trust $(npub mara) > /dev/null
TERMINAL=$(post nooga test.kremvax 'Who remembers their first terminal?' 'Mine printed on paper. What was yours?')
for p in nooga mara; do $p sync > /dev/null; done
kremvax trust $(npub nooga) > /dev/null
kremvax sync > /dev/null
AMBER=$(reply kremvax $TERMINAL 'A VT220, amber, borrowed from work and never quite returned.')
kremvax sync > /dev/null
for p in nooga mara; do $p sync > /dev/null; done
```

## 3. Every minute

From the second terminal, start Emacs with the interval set, as you would
set it in your init file:

```bash
emacs -Q -L ~/src/kremvax.el -l kremvax --eval '(setq kremvax-sync-interval 1)' &
```

`M-x kremvax RET`. **You should see** the usual first sync, with its
message, and `synced` and the time in the header line.

Now nooga starts another thread:

```bash
post nooga test.kremvax 'Terminals I still miss' 'The VT100, mostly.' > /dev/null; nooga sync > /dev/null
```

Wait, without pressing anything in Emacs. Within a minute, **you should
see** the time in the header line change, and one more unread post beside
`test.kremvax`. Nothing is said at the bottom: this isn't news for you.

## 4. News while you do something else

Press `C-x b`, then `*scratch* RET`. Mara answers your post, and nooga
likes it:

```bash
reply mara $AMBER 'Amber was the right choice.' > /dev/null; mara sync > /dev/null
nooga like $AMBER > /dev/null; nooga sync > /dev/null
```

Type in `*scratch*` for about a minute. **You should see** nothing said
while you type. Then stop. Two seconds later, **you should see**

```text
Kremvax: 1 new reply to you.  1 of your posts has new likes
```

It stays until your next key.

## 5. An open thread

`M-x kremvax RET`, then `R`, and `RET` on Mara's reply. nooga answers in
the same thread:

```bash
reply nooga $TERMINAL 'And it was loud.' > /dev/null; nooga sync > /dev/null
```

Wait. Within a minute, **you should see** the header line change, but not
the thread:

```text
 test.kremvax · 1 new post here: g shows it · People you don't know: shown · synced 13:59
```

The post is still unread, as the terminal says too:

```bash
kremvax --json groups | jq .groups[0].unread
```

**You should see** `2`: this post, and nooga's other thread.

Press `g`. **You should see** nooga's post at once, marked `new`. Press
`q` twice. **You should see** 1 beside `test.kremvax`. It said 2 here
before this change, though you had just read one of them.

## 6. A prompt

nooga mentions you:

```bash
post nooga test.kremvax 'A question about VT220s' "Did yours hum too, nostr:$(npub kremvax)?" > /dev/null; nooga sync > /dev/null
```

In Emacs, press `M-x`, and wait for more than a minute. **You should see**
the prompt, and nothing beside it. Press `C-g`. Two seconds later, **you
should see** `Kremvax: 1 new mention of you`.

## 7. Offline

Stop the relay with Ctrl-C in the first terminal, and wait. Within a
minute, **you should see** `sync failed` and the time in the header line,
and nothing new at the bottom.

`M-x kremvax-sync-details RET`. **You should see** why:

```text
ws://127.0.0.1:7780: not reached
  could not connect: Connection refused (os error 111)
```

Start the relay again, with the same command. Within a minute, **you
should see** `synced` in the header line again.

## 8. Turn it off

`M-x customize-set-variable RET kremvax-sync-interval RET`, then
`None RET`. **You should see** the time in the header line stay as it is.

It also stops by itself once no Kremvax buffer is left. `q` in the groups
buffer doesn't stop it, since that only puts the buffer out of sight.

## 9. Clean up

Quit Emacs with `C-x C-c`. Stop the relay with Ctrl-C in the first
terminal, then:

```bash
rm -rf /tmp/kremvax-walkthrough
```

Your own home in `~/.local/share/kremvax` was never used.

## Notes from trying it

**2026-12-24, Claude, before handing it over.** Ran every step in a
terminal Emacs, on the real one-minute timer, as four parts side by side,
each with a relay and homes of its own: parts 3 and 4, 5, 6, and 7 and 8.
Typed for a minute in part 4: nothing was said until three seconds after
the last key.

**2026-12-24, dharmatech, Linux.** Tried parts 4 to 6 in a graphical Emacs
that Claude had set up with these commands, with a script for what the
others do, and then asked for the release. No changes asked for.
