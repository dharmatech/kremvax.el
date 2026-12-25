# Folding older quotes in Emacs

Date: 2026-12-24. Status: built as decided, with all five decisions taken
as recommended.

The sixth of eight features that bring kremvax.el up to Kremvax's GUI,
after [relays that missed a post](missed-relays.md). Kremvax's JSON has
what it needs since 0.1.0-alpha.21. The same release makes the sync
message say how many new posts there are to read.

## Why

- **Old words bury the new ones.** A reply quotes the whole post it
  answers, with the quotes in it. The post below, the third reply in its
  thread, is 11 lines of quotes and one new line.
- **"5 new posts or updates" doesn't say if there is anything to read.**
  It can be five posts, or five likes.

## The proposal

A quote inside a quote is folded when it takes more than three lines, as
in the GUI. Kremvax decides which ones. What the post answers stays:

```text
nooga ✓ · 2026-12-24 15:36 · new
  Don Knuth wrote:
  > Alan Kay wrote: (older quotes: RET shows them)
  >
  > Mine printed on paper. It was loud.

  Paper never crashed, @Alan Kay ✓!
```

`RET` shows all of the quote, however deep, and `RET` again folds it:

```text
  Don Knuth wrote:
  > Alan Kay wrote: (older quotes: RET hides them)
  > > Grace Hopper wrote:
  > > > Mine was a VT220, amber, borrowed from work.
  > > > It weighed as much as a small dog.
  > > > The keyboard was the best part.
  > > > I never quite returned it.
  > >
  > > An ADM-3A. The arrow keys were on *h j k l*, and that is why vi has them there.
  >
  > Mine printed on paper. It was loud.
```

If you answer between the lines, a post can have several older quotes, each
with a button of its own.

The sync message counts posts to read, and says so when there are none:

```text
Synced: 1 new post.  1 new reply to you
Synced: nothing new to read.  1 of your posts has new likes
```

The posts are a prototype's real output, on a private relay. The sync
messages are written by hand, from the numbers that Kremvax gave there.

## Decisions

Decided 2026-12-24: all five as recommended.

1. **Where `RET` works.** After `n`, `N` or `SPC`, point is often on
   another line than the button.
   - a. Anywhere in the post. On a button's line it opens that quote, and
     elsewhere in the post all of its older quotes.
   - b. Only on the button's line, as for the other folded lines now.
   - c. As b, and `TAB` goes to the next button, as in Gnus.

   Recommendation: a. After `n`, one key is enough, and most posts have
   only one older quote. `TAB` can still be added later.
   **Decided:** anywhere in the post.

2. **Whether you can click it.** In kremvax.el only links answer to a click
   today.
   - a. Yes, and the other folded lines in a thread too: muted posts, and
     posts from people you don't know. They look the same, so they should
     act the same.
   - b. Yes, but only older quotes.
   - c. No, only `RET`.

   Recommendation: a.
   **Decided:** a click works, on every folded line in a thread.

3. **What the button says.**
   - a. `(older quotes: RET shows them)`, like the other folded lines in a
     thread.
   - b. `[Show older quotes]`, as in the GUI.
   - c. As a, with how much there is: `(7 lines of older quotes: RET shows
     them)`.

   Recommendation: a. It names the key. With c, the number would rarely
   change whether you open it.
   **Decided:** `(older quotes: RET shows them)`.

4. **Whether you can turn folding off.**
   - a. No, as in the GUI. `RET` opens the quotes of one post.
   - b. With an option, `kremvax-fold-older-quotes`, on unless you change
     it.
   - c. `A`, which shows everyone's posts whatever the reading mode, opens
     every older quote too.

   Recommendation: a. The quoted words are nearly always in the posts
   above. With c, looking at what strangers wrote would also bring back all
   the old quotes. If someone asks, b is easy to add.
   **Decided:** no.

5. **What the sync message says when something arrived, but nothing to
   read.** It can be likes, changed profiles, or posts that you muted or
   that your reading mode hides.
   - a. `Synced: nothing new to read`. When nothing at all arrived, it
     stays `Synced: nothing new`.
   - b. `Synced: nothing new` in both cases.
   - c. `Synced: 3 updates`.

   Recommendation: a. With b, the message can say `nothing new` and then
   that your posts have new likes. With c, a hidden post would be called an
   update.
   **Decided:** `nothing new to read`.

## Good to know

- An open quote stays open while you read the thread, also after `g`. It is
  folded again once you leave the thread, as the other folded lines are.
- Only reading changes. `F` still quotes the whole post in your reply.
- `C-s` doesn't find words in a folded quote. It finds them in the post they
  come from, if that is in the thread.
- `M-x kremvax-sync-details` still counts everything each relay brought, so
  its numbers can be higher than the message's. The message after a scan
  stays as it is, since Kremvax doesn't count the posts to read there.

## Work

- kremvax.el only. It will need Kremvax 0.1.0-alpha.21 or later.
- Tests from JSON recorded with alpha.21: one and several older quotes, one
  with no line that says whose words it holds, a mention inside one,
  characters that Emacs takes out, a deleted post, and point staying where
  it was after `RET`.
- The README, the help and `docs/design/design.md`. A dated walkthrough.
- Released as 0.1.0-alpha12, once tried.

Settled while building:

- `RET` on a line of an open quote folds that quote, and point goes to its
  button. Elsewhere in the post, `RET` opens the quotes that are still
  folded, and folds them all once they are all open.
- On the first line of a muted post that you opened, `RET` folds the post,
  as before. On its other lines, it opens the older quotes.
- Point stays on its line when a quote above it opens or folds. It now also
  stays there when the line reads differently, as when you trust someone it
  mentions. It used to go to the first line of the post.
- `t`, `x`, `m`, `l` and the reply keys work on a quote's button as on any
  other line of the post.
- Drawing a thread of 1,000 long posts takes 0.11 s, and `RET` 0.07 s.
