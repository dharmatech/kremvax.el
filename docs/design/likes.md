# Likes in Emacs

Date: 2026-12-24. Status: built as decided, with all seven decisions taken
as recommended.

The third of eight features that bring kremvax.el up to Kremvax
0.1.0-alpha.20, after [mentions](mentions.md) and
[replies to you](replies-to-you.md). Kremvax got likes in 0.1.0-alpha.13.
Likes of your own posts, as a list and as news after a sync, are the
fourth feature.

## Why

- **Emacs doesn't show likes.** Every sync already fetches those in the
  groups you follow, and the GUI and `kremvax show` show them.
- **You can't like a post from Emacs,** or take a like back.

## The proposal

A post that people like has a heart and a number at the end of its first
line. The heart is filled, and red, when you are one of them:

```text
nooga ✓ · 2026-12-24 12:33 · new · ♡ 4
  Mine printed on paper. What was yours?

  Bill Joy · 2026-12-24 12:33 · new · ♥ 4
    An ADM-3A. The arrows on its H, J, K and L keys stuck with me.

  alice · 2026-12-24 12:33 · ♡ 2
    A VT220, amber, borrowed from work and never quite returned.
```

This is a prototype's real output, on a private relay. A post nobody
likes has no heart, and neither has a deleted one.

`l` likes the post at point, and pressed again, takes that back. The
heart changes at once, and nothing gets marked read. `L` says who likes
the post, you first, then the people you trust. So does resting the mouse
on the heart:

```text
Mara Lindqvist ✓, Bill Joy, Dan Ingalls and 1 other like this
```

Whose likes count is up to Kremvax: those of the people whose posts this
thread would show you. A mute or another reading mode changes the numbers
at once.

What `l` says:

| On | It says |
|---|---|
| Someone's post | `You like Bill Joy's post; syncing to send it` |
| One you like | `You no longer like Bill Joy's post; syncing to take that back` |
| Your own post | `You can't like your own post` |
| A deleted post | `That post was deleted` |
| A folded line | `RET shows what is folded here first` |

`L` works on your own posts too.

## Decisions

Decided 2026-12-24: all seven as recommended.

1. **How likes show on a post.**
   - a. A heart and a number at the end of its first line, as above and
     in the GUI.
   - b. A line below the post, with up to three names, as in
     `kremvax show`:

     ```text
     nooga ✓ · 2026-12-24 12:33 · new
       Mine printed on paper. What was yours?
       ♥ 4: Mara Lindqvist ✓, Bill Joy, Dan Ingalls and 1 more
     ```

   Recommendation: a. It takes no extra lines, and will fit the tree view
   later. With b you see who without asking, but anyone can put a name of
   their choosing under anyone's post, just by liking it.
   **Decided:** a heart and a number.

2. **How to see who likes a post,** if you choose 1a.
   - a. `L` says it in the echo area, and the heart has a tooltip.
   - b. `L` shows and hides a line of names below the post, as in 1b.
   - c. Only the tooltip, as in the GUI.

   Recommendation: a. With c you need a mouse, and b is one more thing
   that can be open or closed. In the groups buffer, `L` is kept for the
   likes of your posts, so it would be about who likes something in both.
   **Decided:** `L`, and a tooltip.

3. **The key that likes a post.** Gnus has no likes to take a key from.
   - a. `l`. In Gnus, Info, Help and EWW, `l` goes back to what you read
     last. kremvax.el has no such command, but a Gnus user may press it
     out of habit and like a post by mistake. The heart and the message
     show it, and `l` again takes it back.
   - b. `!`, which reacts to a message in telega. In Gnus it ticks an
     article, to keep it.
   - c. `f`, as in mastodon.el. It is taken: `f` replies here, as in Gnus.

   Recommendation: a.
   **Decided:** `l`.

4. **Whether a like starts a sync.**
   - a. Yes, as posting does, unless `kremvax-sync-after-post` is nil.
     Like five posts in a row, and one sync runs, then one more for the
     rest.
   - b. No, it waits for the next sync, as `t` does. A like pressed by
     mistake can then be taken back before anyone sees it.
   - c. Yes, once you have stopped typing for some seconds.

   Recommendation: a. A like is meant for someone else, as a post is, and
   the GUI sends it at once. With b, it goes nowhere until you press `g`.
   **Decided:** yes, as posting does.

5. **Likes that don't count,** from people you muted, or people you don't
   know when the reading mode hides them.
   - a. Only `L` and the tooltip mention them:

     ```text
     Mara Lindqvist ✓ likes this.  Not counted: 3 from people you don't know
     ```

     A post with no other likes has no heart.
   - b. The post's line mentions them too: `♡ 1 (3 not counted)`.
   - c. Nothing mentions them.

   Recommendation: a, as in the GUI. In Collapse, b would be on most posts
   that have likes, and would bring back the noise you chose to hide.
   **Decided:** only `L` and the tooltip.

6. **Where `l` works.**
   - a. Only in a thread.
   - b. In Replies to you as well, on the reply on the line.

   Recommendation: a. Replies to you shows neither the text of a reply nor
   its likes, and `kremvax replies` doesn't give them, so `l` couldn't
   tell whether you like it already. `RET` then `l` does it.
   **Decided:** only in a thread.

7. **A group you don't follow.** Kremvax fetches other people's likes only
   in the groups you follow, and a scan with `S` doesn't bring them. In my
   test, a post that two people like showed no heart, and `♥ 1` once I
   liked it. After subscribing and a sync, it was `♥ 3`. Likes of your own
   posts arrive either way.
   - a. `L` says so there:

     ```text
     No likes here yet.  You don't follow comp.editors, so other people's likes aren't fetched
     ```

   - b. The line below the last post, which says that later posts may be
     missing, says it too.
   - c. Nothing says so.

   Recommendation: a. A missing like matters less than a missing post, and
   that line is long already.
   **Decided:** `L` says so.

## Left for later

- **Likes of your posts,** next: a line under Replies to you, opened with
  `L`, and how many are new after a sync.
- **What `Synced: 3 new` counts.** It includes likes, so it can say 3 when
  there is nothing new to read. It does so today. The next feature changes
  that message anyway.

## Work

- kremvax.el only. `like` and `unlike` print the post's likes after the
  change, so the thread is redrawn from that, without `show`, which would
  mark new posts read. They took 0.02 s, even on a post with 1,747 likes.
- Tests from JSON recorded with alpha.20: likes in each reading mode and
  with a mute, people without a profile, a flood of likes, liking and
  taking back, your own post, a deleted one, a folded line, a group you
  don't follow, and with `kremvax-sync-after-post` off.
- The README, the help of a thread and `docs/design/design.md`. A dated
  walkthrough.
- Released as 0.1.0-alpha8, once tried.

Settled while building:

- Someone without a profile is counted, not named, as in the GUI: a key
  says nothing to a reader, and in a flood there are only keys. You are
  always named.
- If you liked a post elsewhere since the thread was drawn, in the GUI
  say, `l` says `You already like Bill Joy's post`, and only the heart
  changes.
- Fixed on the way: when a sync ended, or after `t`, `x` or `m`, point
  went back to the first line of the post you were reading, and the
  window scrolled there. `l` starts a sync while you read, so it would
  have done that each time. Every Kremvax buffer now stays on the same
  line and scrolled to the same place.
