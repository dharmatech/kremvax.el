# Walkthrough: folding older quotes

> A journal entry, not kept up to date (see [README](README.md)).
> Written 2026-12-24 for kremvax.el on top of `b46c205`
> (0.1.0-alpha11), before the change was committed, with Kremvax
> v0.1.0-alpha.21. Linux.

A reply quotes the whole post it answers, with the quotes in it. After a
few replies, the new words are below a screen of old ones. This change,
[designed here](../design/older-quotes.md), folds a long quote inside a
quote into `(older quotes: RET shows them)`. After a sync, kremvax.el now
also says how many new posts there are to read.

You are **alice**. You trust **Alan Kay**, **Don Knuth** and **nooga**. The
people are named after real ones; what they say here is made up.

It takes about ten minutes. You need Emacs 29.1 or later, `jq`, the
Kremvax repository in `~/src/kremvax`, and Kremvax 0.1.0-alpha.21.

## 1. Get ready

```bash
make -C ~/src/kremvax.el compile
kremvax --version
```

**You should see** kremvax.el compile, then `kremvax 0.1.0-alpha.21` or
later. If it is older, or not found, `git pull` in `~/src/kremvax` and run
`cargo install --path crates/kremvax-cli` there.

In a terminal of its own, build and start a relay on your machine:

```bash
cd ~/src/kremvax
cargo build -p kremvax-client --example local-relay
target/debug/examples/local-relay 7780
```

**You should see** `Relay running at ws://127.0.0.1:7780. Press Ctrl-C to
stop.` Leave it running.

## 2. People and posts

In another terminal, paste all of this. It takes about fifteen seconds:

```bash
bash <<'SETUP'
W=/tmp/kremvax-walkthrough; RELAY=ws://127.0.0.1:7780
mkdir -p $W
as() { local who=$1; shift; kremvax --home $W/$who "$@"; }
person() {
  as $1 init --relay $RELAY; as $1 subscribe test.kremvax
  as $1 profile set --name "$2"; as $1 sync
} > /dev/null
npub() { as $1 --json whoami | jq -r .npub; }
# Post what comes on standard input, and print the post's id.
new() { as $1 --json post test.kremvax --file - | jq -r .id; as $1 sync > /dev/null; sleep 1; }
reply() { as $1 --json reply $2 --file - | jq -r .id; as $1 sync > /dev/null; sleep 1; }
# A reply that quotes all of the post, as the GUI starts one.
quoting() { as $1 sync > /dev/null; { as $1 reply $2 --draft; echo "$3"; } | reply $1 $2; }

person alice alice
person kay "Alan Kay"
person don "Don Knuth"
person nooga nooga
for p in kay don nooga; do as alice trust $(npub $p) > /dev/null; done

FIRST=$(new alice <<'EOF'
Subject: Who remembers their first terminal?

Mine was a VT220, amber, borrowed from work.
It weighed as much as a small dog.
The keyboard was the best part.
I never quite returned it.
EOF
)
KAY=$(quoting kay $FIRST "An ADM-3A. The arrow keys were on h j k l, and vi still has them there.")
DON=$(quoting don $KAY "Mine printed on paper. It was loud.")
quoting nooga $DON "Paper never crashed, nostr:$(npub kay)!" > /dev/null

SECOND=$(new kay <<'EOF'
Subject: Two questions about old keyboards

Which key did you wear out first?
Mine was the space bar.
It had a dent in the middle.
My thumb still looks for it.

And what did you do about it?
I turned the key around.
Then it had two dents.
Nobody noticed.
EOF
)
as don sync > /dev/null
reply don $SECOND > /dev/null <<'EOF'

Alan Kay wrote:
> Which key did you wear out first?
> Mine was the space bar.
> It had a dent in the middle.
> My thumb still looks for it.

The backslash, of all keys.

> And what did you do about it?
> I turned the key around.
> Then it had two dents.
> Nobody noticed.

I wrote a program that needed fewer of them.
EOF

# For part 7.
cat > $W/updates <<EOF
kremvax --home $W/kay profile set --about "Dynabooks." > /dev/null
kremvax --home $W/kay like $FIRST > /dev/null
kremvax --home $W/kay sync > /dev/null
echo "Alan Kay changed his profile and likes your post."
EOF
cat > $W/answer <<EOF
kremvax --home $W/don profile set --about "Books." > /dev/null
printf '\nIt still works, by the way.\n' | kremvax --home $W/don reply $FIRST --file - > /dev/null
kremvax --home $W/don sync > /dev/null
echo "Don Knuth changed his profile and answered you."
EOF
SETUP
```

It prints nothing. Then start Emacs as alice:

```bash
KREMVAX_HOME=/tmp/kremvax-walkthrough/alice emacs -Q -L ~/src/kremvax.el -l kremvax -f kremvax &
```

**You should see** your groups, and in the echo area, once the sync ends:

```text
Synced: 5 new posts.  3 new replies to you
```

It used to say `5 new posts or updates`, also when all five were likes.

## 3. The older quotes are folded

Go to `test.kremvax` with `n`, press `RET`, then `RET` on `Who remembers
their first terminal?`. **You should see** four posts, and point on the
first new one, Alan Kay's. That one quotes your whole post: what a post
answers is never folded. In the next two, the quote inside the quote is.
This is the last one:

```text
nooga ✓ · 2026-12-24 16:02 · new
  Don Knuth wrote:
  > Alan Kay wrote: (older quotes: RET shows them)
  >
  > Mine printed on paper. It was loud.

  Paper never crashed, @Alan Kay ✓!
```

## 4. Open and fold them

Press `n` twice, which takes you to the first line of nooga's post, and
then `RET`. **You should see** all of the older quotes, those of Alan Kay
and yours, and the button says `RET hides them`. Point is still on the
first line.

Go down to `Paper never crashed` and press `RET`. **You should see** them
fold, with point still on `Paper never crashed`.

Open them again, go up to a line in the middle of them, such as `The
keyboard was the best part.`, and press `RET`. **You should see** them
fold, with point on the line of the button.

Open them once more, and press `g`. **You should see** `Synced: nothing
new`, and the quotes still open.

## 5. Click

Click on `(older quotes: RET shows them)` in Don Knuth's post. It lights up
under the mouse. **You should see** the quotes open, and a click on
`(older quotes: RET hides them)` folds them.

The other folded lines of a thread take a click too now. Press `m` on Alan
Kay's post. **You should see** the post become one line, `Alan Kay · muted:
RET shows it`. Click on it, and the post opens. Click on `muted: RET hides
it`, and it folds. Press `m` there to unmute Alan Kay.

## 6. A post with several

Press `q` to go back to the threads, and open `Two questions about old
keyboards`. Don Knuth answered between the lines. Nothing is folded there:
it is all what the post answers.

Go to Don Knuth's post with `N`, and press `F` to reply quoting it. **You
should see** the whole post quoted in the draft, with nothing folded.
Write a line, such as `Mine was the F key.`, and press `C-c C-c`. **You
should see** your post in the thread, with two buttons:

```text
alice · 2026-12-24 16:05
  Don Knuth wrote:
  > Alan Kay wrote: (older quotes: RET shows them)
  >
  > The backslash, of all keys.
  >
  > (older quotes: RET shows them)
  >
  > I wrote a program that needed fewer of them.

  Mine was the F key.
```

On the second button's line, press `RET`. **You should see** only that
quote open. On `Mine was the F key.`, press `RET`. **You should see** the
first one open too. `RET` there again folds both.

## 7. What a sync says

In any terminal:

```bash
bash /tmp/kremvax-walkthrough/updates
```

**You should see** `Alan Kay changed his profile and likes your post.` In
Emacs, press `g`. **You should see:**

```text
Synced: nothing new to read.  1 of your posts has new likes
```

Then:

```bash
bash /tmp/kremvax-walkthrough/answer
```

Press `g` in Emacs again. **You should see:**

```text
Synced: 1 new post.  1 new reply to you
```

`M-x kremvax-sync-details` says `2 new` for the relay: it counts Don
Knuth's profile too.

## 8. Clean up

Quit Emacs with `C-x C-c`. Stop the relay with Ctrl-C in its terminal,
then:

```bash
rm -r /tmp/kremvax-walkthrough
```

Your own home in `~/.local/share/kremvax` was never used.

## Notes from trying it

**2026-12-24, Claude, before handing it over.** Ran every step in a
terminal Emacs, with these commands.

**2026-12-24, dharmatech, Linux.** Tried parts 3 to 7 in a graphical Emacs
that Claude had set up with these commands: "It works". No changes asked
for.
