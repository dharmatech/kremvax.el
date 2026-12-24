# Likes of your posts in Emacs

Date: 2026-12-24. Status: built as decided, with all eight decisions
taken as recommended.

The fourth of eight features that bring kremvax.el up to Kremvax
0.1.0-alpha.20, after [mentions](mentions.md),
[replies to you](replies-to-you.md) and [likes](likes.md). Kremvax got
this in 0.1.0-alpha.14, and its JSON already has everything needed here.

## Why

- **Someone likes your post, and Emacs doesn't say so.** Every sync
  fetches the likes of your posts, in any group. To see one, you have to
  open the right thread and notice the heart.
- **`Synced: 1 new` can mean nothing you can find.** It counts likes too,
  and even a like that someone took back.

## The proposal

Under Replies to you is a line for the likes of your posts, with a grey
number: how many of your posts have new likes.

```text
      1  Replies to you     1 thread
      3  Likes               4 posts

      3  test.kremvax      2 threads
```

`L` opens the list, the latest like first:

```text
   Liked by                          Your post                             Group                   Age
 ● Mara Lindqvist ✓ and 1 other      It hummed in B flat.                  alt.folklore.computers  now
 ● Bill Joy and 3 others             A VT220, amber, borrowed from work …  test.kremvax            1m
 ● nooga ! and Dan Ingalls           Tabs or spaces, 1978 edition          comp.editors            1m
   Mara Lindqvist ✓ and Bill Joy     Macros or functions?                  comp.lang.lisp          1m
```

Both are a prototype's real output, on a private relay.

A dot marks the posts with new likes, and the people whose likes are new
are named first. A thread you started shows its subject, and a reply its
first words. The `nooga !` on the third line is someone else using the
name of the nooga you trust.

`RET` opens the post in its thread, with point on it, and marks the thread
read, as from any list. `L` says who likes the post on the line, as it
does in a thread. `n` and `p` go to the next and previous dot, `N` and `P`
to the next and previous post. `/`, `g` and `?` are as everywhere. `q` in
the thread goes back to this list, and `q` in the list goes back to where
you opened it.

Whose likes count is up to Kremvax, as for the hearts. The rest are only
counted, below the list:

```text
   nooga ✓                           A VT220, amber, borrowed from work …  test.kremvax            1m
 ── 6 likes from people you don't know not counted: / changes that
 ── 1 like from people or in threads you muted not counted
```

## Decisions

Decided 2026-12-24: all eight as recommended.

1. **Where it shows.**
   - a. A line under Replies to you, always there, as above. The number is
     grey and the name never bold, since there is nothing to read. It
     counts posts, not people: in my test, 2,500 made-up keys liked one
     post, and that added 1. With strangers collapsed, it added nothing.
   - b. The same line, but only while there are new likes.
   - c. No line, only the list and its key.

   Recommendation: a, as in the GUI. With b, your groups move down and up
   as likes come and go.
   **Decided:** a line that is always there.

2. **Whether `n` and `SPC` stop at that line.**
   - a. No. `n` goes to the next line with something unread, and `SPC`
     reads on through replies and groups, past the likes. You open them
     with `L`, or with `RET` on the line.
   - b. Yes, both, as they do at Replies to you.

   Recommendation: a. Those keys take you through what you haven't read,
   and a like has no text.
   **Decided:** neither stops there.

3. **What a line shows.**
   - a. One line for each post: who likes it, in a few words, which post,
     its group, and how long ago the latest like was.
   - b. One line for each like, as Replies to you has one for each reply.
   - c. The post first, with a heart and a number, and names only with
     `L`.

   Recommendation: a. With b, that flood would be about 2,000 lines. With
   c, you don't see who, which is the news.
   **Decided:** one line for each post.

4. **When likes stop being new.** Kremvax settles all of them at once, not
   one post at a time.
   - a. When you open the list, and again when you leave it with `q`. A
     sync that ends while the list is open adds dots, but settles nothing.
   - b. Only when you open it. A like that came while you were looking
     would still be counted after `q`, until you open the list again.
   - c. Each time the list is redrawn, as in the GUI. In Emacs the list
     may be behind another buffer, and you would miss those likes.

   Recommendation: a. In all three, the dots stay until you next open the
   list, even after `RET`, so you can go through them one by one.
   **Decided:** when you open the list, and when you leave it with `q`.

5. **Trusting or muting someone who likes your post.** In the thread, `m`
   mutes whoever wrote the post, and that is you. So today neither Emacs
   nor the GUI lets you mute someone who only likes.
   - a. In the list, `t`, `x` and `m` act on the person on the line. If
     there are several, they ask which one, from the ten at most that
     Kremvax names. `M` mutes the thread, and its posts leave the list.
   - b. Only `M`.

   Recommendation: a. Anyone can like all your posts under an ugly name,
   and this list is where you would see it.
   **Decided:** `t`, `x` and `m`, asking which one, and `M`.

6. **What `SPC` does at the end of a thread opened from the list.**
   - a. Goes on to what you haven't read: Replies to you, then your
     groups.
   - b. Opens the next post with new likes.
   - c. What it does now: the next unread thread in the same group, even a
     group you don't follow.

   Recommendation: a. With b, it would take you through posts you wrote
   yourself.
   **Decided:** on to what you haven't read.

7. **What the sync message says.**
   - a. How many of your posts, as for replies:

     ```text
     Synced: 9 new.  1 new reply to you.  3 of your posts have new likes
     Synced: 1 new.  1 of your posts has new likes
     ```

   - b. Who, when it is one post, as in the GUI: `nooga ✓ and 2 others
     liked your post`.

   Recommendation: a. You chose this for replies, because a stranger could
   otherwise put a name of their choosing in your echo area. Liking a post
   is even easier than answering it.
   **Decided:** how many of your posts.

8. **What `9 new` says,** since it also counts likes, profiles and likes
   taken back.
   - a. `Synced: 9 new posts or updates`, in the GUI's words, and `Synced:
     nothing new` for none.
   - b. Only the posts there are to read. Kremvax's JSON doesn't give that
     number, so it would need an addition there first.
   - c. Leave it as it is.

   Recommendation: a now. The features from folding older quotes on need a
   Kremvax release anyway, so b could come with that one.
   **Decided:** `new posts or updates`, for now.

## Left for later

- **A sync every few minutes** (`kremvax-sync-interval`), promised in the
  first design and never built. Without it you hear of a like or a reply
  only when you press `g`, post, or start Emacs. I recommend it as a small
  step of its own, right after this one, and off unless you set it. One
  thing to decide then: a message every few minutes would get in the way,
  so it should probably speak only when there is news for you.
- **Which likes are new, in the thread itself.** The GUI doesn't say
  either.

## Work

- kremvax.el only.
- Drawing the groups buffer runs a third command, `kremvax likes --peek`.
  It took 0.02 s with 2,000 likes on one post.
- With no groups followed, the messages say that replies to you *and likes
  of your posts* arrive either way.
- Tests from JSON recorded with alpha.20: new and seen likes, a like that
  comes while the list is open or out of sight, one taken back, people
  without a name, someone with a trusted person's name, a flood, each
  reading mode, a muted person and a muted thread, no likes yet, and
  `SPC` and `q` along the whole way.
- The README, the help of each buffer and `docs/design/design.md`. A dated
  walkthrough.
- Released as 0.1.0-alpha9, once tried.

Settled while building:

- `q` settles only what the list shows. If there is more by then, such as
  likes that the GUI fetched into the same home, they stay new.
- `SPC` at the end of a thread closes the list, as it closes a thread
  list, but settles nothing: you may not have looked at the list since.
- A dot goes when the people it was for take their likes back, or when
  you mute them.
- Two people are named only if both names fit. Otherwise it is one name
  and a number.
- In a crowd, `t`, `x` and `m` offer only the people Kremvax names, and
  the question says so: `Mute which of them (13 of the 2003 who like
  this)?`
