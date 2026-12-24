# A sync every few minutes in Emacs

Date: 2026-12-24. Status: built as decided, with all five decisions taken
as recommended.

`kremvax-sync-interval` was promised in [the first design](design.md),
off unless you set it, and never built. It is a small step between
[likes of your posts](likes-of-your-posts.md) and the next feature that
brings kremvax.el up to Kremvax 0.1.0-alpha.20.

## Why

- **You hear of a reply only when you ask.** kremvax.el syncs when it
  starts, after you post or like something, and on `g`. The GUI also syncs
  every five minutes.
- **Emacs stays open for days,** often on something other than Kremvax.

## The proposal

```elisp
(setq kremvax-sync-interval 5)
```

Five minutes after the last sync ended, whatever started it, another one
runs in the background. It says something only if there is news for you:

```text
Kremvax: 1 new reply to you.  1 of your posts has new likes
```

New posts in your groups only change the numbers in your Kremvax buffers.

If you have a thread open, the timed sync leaves it as it is, and its
header line says what is waiting:

```text
 test.kremvax · People you don't know: shown · synced 13:36 · 1 new post here: g shows it
```

Both are a prototype's real output, on a private relay.

If you press `g` while a timed sync is running, it reports as any other
sync does. The shortest interval is one minute.

## Decisions

Decided 2026-12-24: all five as recommended.

1. **What a timed sync says.**
   - a. Only news for you: new replies, new mentions, and new likes of
     your posts, counted and not named, as now. Otherwise nothing.
   - b. New posts in your groups as well.
   - c. Nothing. You see the numbers when you look at Kremvax.

   Recommendation: a. With b, a busy group would interrupt you every five
   minutes. With c, you still wouldn't hear of a reply while you work on
   something else.
   **Decided:** only news for you.

2. **When it says so, and redraws your Kremvax buffers.**
   - a. Once you have paused for two seconds, and no prompt is open. The
     message then stays until your next key.
   - b. As soon as the sync ends, as after `g`.

   Recommendation: a. While you type, a message is gone at your next key,
   so you would miss it. The redraw also stops Emacs for a moment: 0.1 s
   with 1,500 posts and updates stored.
   **Decided:** once you have paused.

3. **A thread you have open.** Kremvax marks a thread read when it is
   shown. In my test, a reply came while the thread was only on the
   screen. The sync showed the thread again, and the reply counted as read
   though nobody had seen it.
   - a. A timed sync leaves the thread alone, and the header line says how
     many new posts are waiting, as above. They stay unread until you
     press `g`, or open the thread again.
   - b. It shows them at once, as `g` does, and they count as read.
   - c. It leaves the thread alone and says nothing.

   Recommendation: a. With b, you could come back to your desk and find
   that nothing is unread. After `g`, or after you post, the thread is
   still shown again as now, since you are there.
   **Decided:** it is left alone, and the header line says what waits.

4. **When a timed sync fails,** because you are offline, say.
   - a. Only the header line says so, `sync failed 14:05`, and `M-x
     kremvax-sync-details` says why. It tries again after the interval.
   - b. A message too, for the first failure after a sync that worked.
   - c. A message each time.

   Recommendation: a. On a laptop, being offline is normal, and there is
   nothing you need to do.
   **Decided:** only the header line.

5. **How long it goes on.**
   - a. As long as there is a Kremvax buffer, on the screen or not. `q` in
     the groups buffer only puts it out of sight, so it goes on. Killing
     the buffers stops it, and `M-x kremvax` starts it again.
   - b. Only while a Kremvax buffer is on the screen.
   - c. From when Emacs starts, before you open Kremvax.

   Recommendation: a. With b, you wouldn't hear of a reply while you work
   on something else. With c, Emacs would connect to your relays without
   your having asked for Kremvax.
   **Decided:** as long as there is a Kremvax buffer.

## Good to know

If the GUI runs on the same home, whichever of the two syncs first gets
the news, and the other says nothing about it. The numbers in Emacs are
right after its next sync. Two syncs of one home at the same time did no
harm in my test.

## Left for later

- **A sign in the mode line** of every buffer while there is news, as some
  mail and chat packages have. Worth it only if you find that you miss the
  message.
- **Showing the new posts of an open thread at once, still unread.** That
  needs a way to show a thread without marking it read, which the tree
  view needs from Kremvax anyway.

## Work

- kremvax.el only: one variable, one timer, and a quiet way for a sync to
  end.
- Tests with a short interval and the stand-in: news and no news, a
  failure, a prompt open, typing, an open thread, `g` while it runs, a
  sync or scan already running, changing the variable, and killing the
  buffers.
- The README, the help and `docs/design/design.md`. A dated walkthrough.
- Released as 0.1.0-alpha10, once tried.

Settled while building:

- The header line names the waiting posts right after the group, and not at
  the end, so that a narrow window doesn't cut them off.
- `g` shows the waiting posts at once, before its sync ends, so it works
  offline too.
- A prompt also means a search with `C-s`, or a question that takes one
  key, such as `/`.
- If two timed syncs end before you pause, their news is told together.
- Set in your init file or with Customize, the interval counts at once.
  Changed with `setq` later, it counts from the next sync, or from the next
  redraw if there was none before.
- `M-x kremvax-sync-details` now says why a sync failed even when no relay
  was asked, since a timed one doesn't say it.
- Fixed on the way: when a sync brought posts into an open thread, they
  counted as read, but the groups buffer still said they were unread. It is
  now redrawn after the thread.
