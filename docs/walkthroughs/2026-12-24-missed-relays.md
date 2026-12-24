# Walkthrough: relays that missed a post

> A journal entry, not kept up to date (see [README](README.md)).
> Written 2026-12-24 for kremvax.el on top of `108aeea` (0.1.0-alpha10),
> before the change was committed, with Kremvax v0.1.0-alpha.20. Linux.

What you write goes to all your relays, and counts as sent once one of
them takes it. Now kremvax.el also says when another one didn't, whether
that relay was down or refused it, and when it has caught up. How it was
decided is in [missed-relays.md](../design/missed-relays.md).

You are **alice**, with three relays on your own machine: 7780 works, 7781
is down at first, and 7782 refuses every post. **nooga** uses only 7781.
What they say here is made up.

It takes about ten minutes. You need Emacs 29.1 or later, `jq`, Python 3,
and the Kremvax repository in `~/src/kremvax`.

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

In a first terminal, start the relay that works and the one that refuses.
7781 stays down for now:

```bash
cd ~/src/kremvax
target/debug/examples/local-relay 7780 &
python3 ~/src/kremvax.el/test/refusing-relay.py 7782 &
```

**You should see** a line from each, with its address.

Everything else happens in a second terminal. Put the build on your
`PATH`, and give each person a home of their own. Plain `kremvax` is
you:

```bash
cd ~/src/kremvax
export PATH="$HOME/src/kremvax/target/debug:$PATH"
export KREMVAX_HOME=/tmp/kremvax-walkthrough/alice
nooga() { kremvax --home /tmp/kremvax-walkthrough/nooga "$@"; }
kremvax --version
```

**You should see** `kremvax 0.1.0-alpha.20`.

## 2. Two people

```bash
kremvax init --relay ws://127.0.0.1:7780 --relay ws://127.0.0.1:7781 --relay ws://127.0.0.1:7782 > /dev/null
kremvax profile set --name alice > /dev/null
kremvax subscribe test.kremvax > /dev/null
kremvax sync > /dev/null
nooga init --relay ws://127.0.0.1:7781 > /dev/null
nooga profile set --name nooga > /dev/null
nooga subscribe test.kremvax > /dev/null
```

Then start Emacs from the same terminal:

```bash
emacs -Q -L ~/src/kremvax.el -l kremvax &
```

`M-x kremvax RET`. **You should see** `Synced: nothing new, 1 relay not
reached (M-x kremvax-sync-details)`.

## 3. A post that one relay takes

Press `a`. The group is filled in already. Type a subject, then `M->` and a
line of text, and press `C-c C-c`. **You should see**, once the sync ends:

```text
Synced: nothing new, 1 sent, 1 relay not reached, 1 relay didn't take it (M-x kremvax-sync-details)
```

`M-x kremvax-sync-details RET`. **You should see**, below the time of the
sync:

```text
ws://127.0.0.1:7780: 0 new, 2 already here
ws://127.0.0.1:7781: not reached
  could not connect: Connection refused (os error 111)
  still lacks 2 of your posts or updates, which it gets once it is reached
ws://127.0.0.1:7782: 0 new, 0 already here
  still lacks 2 of your posts or updates
  last problem: blocked: this relay takes posts from its members only

A relay that didn't take something is asked again after a day, for a week.
If it never does, `kremvax relay remove URL' in a terminal removes it.
```

The 2 are your post and your name. Leave this window open: each sync
writes it again.

Press `g`. **You should see** only `Synced: nothing new, 1 relay not
reached (M-x kremvax-sync-details)`. That 7782 didn't take your post was
said once, and the details still have it.

## 4. The relay comes back

In the first terminal, start the relay that was down:

```bash
target/debug/examples/local-relay 7781 &
```

In Emacs, press `g`. **You should see** `Synced: nothing new, 1 relay
caught up`, and in the details:

```text
ws://127.0.0.1:7781: 0 new, 2 already here
  took 2 of your posts or updates that it had missed
```

Now nooga can read your post, and answers it:

```bash
nooga sync > /dev/null
THREAD=$(nooga --json threads test.kremvax | jq -r '.threads[0].id')
printf '\n%s\n' 'It got here late, but it got here.' | nooga --json reply $THREAD --file - | jq -r .subject
nooga sync > /dev/null
```

**You should see** the subject of your post. In Emacs, press `g`. **You
should see** `1 new reply to you` in the message. The details no longer
say anything about 7781 but its counts.

## 5. A post that no relay takes

In the first terminal, stop 7780 and 7781, so that only the relay that
refuses is left:

```bash
kill %1 %3
```

In Emacs, start another thread with `a`, and send it. **You should see**
`Synced: nothing new, 1 not sent, 2 relays not reached (M-x
kremvax-sync-details)`, and in the details, with your own subject:

```text
Not sent yet; tried again at the next sync:
  Thread in test.kremvax: "Is anybody there?"
    ws://127.0.0.1:7782: blocked: this relay takes posts from its members only
```

It isn't among what 7782 `still lacks`: that counts only what another
relay has.

Start 7780 again in the first terminal:

```bash
target/debug/examples/local-relay 7780 &
```

Press `g`. **You should see** `1 sent, 1 relay not reached, 1 relay didn't
take it`, and `Not sent yet` gone from the details.

## 6. Remove the relay that refuses

In the second terminal:

```bash
kremvax relay remove ws://127.0.0.1:7782
```

In Emacs, press `g`. **You should see** the details without 7782, and
without the two lines at the end. 7781 still lacks your last post.

## 7. Clean up

Quit Emacs with `C-x C-c`. In the first terminal, stop the relays:

```bash
kill $(jobs -p)
```

Then, in either terminal:

```bash
rm -rf /tmp/kremvax-walkthrough
```

Your own home in `~/.local/share/kremvax` was never used.

## Notes from trying it

**2026-12-24, Claude, before handing it over.** Ran every step in a
terminal Emacs, with these commands.

**2026-12-24, dharmatech, Linux.** Tried parts 3 to 5 in a graphical Emacs
that Claude had set up with these commands, with a script for what happens
in the terminal, and then asked for the release. No changes asked for.
