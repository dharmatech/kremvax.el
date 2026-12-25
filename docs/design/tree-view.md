# A tree view of a thread in Emacs

Date: 2026-12-24. Status: built as decided, with all six decisions taken
as recommended.

The seventh of eight features that bring kremvax.el up to Kremvax's GUI,
after [folding older quotes](older-quotes.md). Kremvax's JSON has what it
needs since 0.1.0-alpha.21, which kremvax.el already requires.

## Why

- **A long thread is a lot of scrolling.** Emacs shows every post in full,
  so you can't see at a glance who answered whom, or go straight to what
  one person said.
- **Opening a thread marks all of it read,** also the posts you never got
  to.

## The proposal

`T` in a thread switches between all posts, as now, and a tree with one
line for each post, above the post you are reading:

```text
 Macros vs. functions for DSLs · comp.lang.lisp
       2d  Mara Lindqvist ✓  I'm building a small DSL for describing build st
       2d  Guy Steele ✓      ├─Functions first, always. A macro only earns it
       2d  Mara Lindqvist ✓  │ ├─That's the part I kept missing: a thin macro
       1d  Gerry Sussman ✓   │ │ └─Exactly. And when you do test the macro, m
           1 post            │ │   └─from someone you don't know: RET shows it
       1d  Alan Kay          │ └─Counterpoint: with a lambda in every step, t
 ●     1d  Guy Steele ✓      │   └─Fair, but the macro can keep that look whi
       1d  Hal Abelson ✓     ├─muted
 ●     1d  Mara Lindqvist ✓  │ └─I hadn't thought of reading ASDF's source. T
           2 posts           └─from people you don't know: RET shows them
------------------------------------------------------------------------------
Alan Kay · 2026-12-22 18:04
  Counterpoint: with a lambda in every step, the *declarative* part gets lost.
  Half the value of a DSL is that it reads like a description, not like code.
```

- **The line of the post below is shaded,** here Alan Kay's.
- **A line shows** a dot while the post is new, its age, who wrote it, and
  the start of what they wrote, without quotes. Where a reply changes the
  subject, the new subject comes first.
- **Only the post you see is marked read,** as soon as it shows, as in the
  GUI. The dots go as you read.
- **The keys are those of a thread now,** and work in both windows. `n` and
  `p` go to the next and previous new post, `N` and `P` to any post, and
  `^` to the parent. `SPC` scrolls the post, then goes to the next new one,
  then to the next thread. `q` closes both windows.

The tree and the post are a prototype's real output, on a private relay,
cut at the edge of the window.

## Decisions

Decided 2026-12-24: all six as recommended.

1. **The layout.**
   - a. Two windows, the tree above the post, as in the GUI and in Gnus.
   - b. One window, where the post opens under its own line in the tree.
   - c. One window, with the tree above all the posts. A line takes you to
     its post.

   Recommendation: a. The tree stays in view and keeps its shape however
   long the post is. With b, a long post pushes the rest of the tree off the
   screen. With c, you still scroll through everything.
   **Decided:** two windows, the tree above the post.

2. **Which view a thread opens in.**
   - a. The one you used last, until you quit Emacs. An option,
     `kremvax-thread-view`, says which one Emacs starts with: all posts,
     unless you change it.
   - b. As a, but `T` also saves your choice for the next time you start
     Emacs, as the GUI does.
   - c. Always all posts. `T` is for one thread.

   Recommendation: a. With b, a key you press while reading would write to
   your init file.
   **Decided:** the one you used last, until you quit Emacs.

3. **What shows a post.**
   - a. The keys above, `RET` and a click. The arrows, `C-n`, `C-v` and
     `C-s` only move point, as in Gnus. `l`, `f` and the other keys for a
     post act on the line point is on.
   - b. Every move. The post below is always the one point is on, as in the
     GUI.

   Recommendation: a. In Emacs, point also moves when you scroll or search.
   With b, `C-v` through a long tree would show a post on every screen, and
   mark it read.
   **Decided:** those keys, `RET` and a click. Moving point shows nothing.

4. **Where the names go.**
   - a. In a column of their own, with the tree in front of the words, as
     above.
   - b. In the tree, as in the GUI, and as Gnus indents its authors:

     ```text
            2d  Mara Lindqvist ✓  I'm building a small DSL for describing build
            2d  ├─Guy Steele ✓  Functions first, always. A macro only earns its
            2d  │ ├─Mara Lindqvist ✓  That's the part I kept missing: a thin ma
            1d  │ │ └─Gerry Sussman ✓  Exactly. And when you do test the macro,
     ```

   Recommendation: a. You can run down the column to find someone, and the
   names stay in place however deep the thread goes.
   **Decided:** in a column of their own.

5. **Where you write a reply.** A draft now takes over the window you are
   in. In the tree, that would be a small one.
   - a. As in Gnus. With `f`, which doesn't quote, the post stays above the
     draft. With `F`, the draft takes both windows. Sending it or throwing
     it away brings the tree back.
   - b. In the post's window, under the tree.
   - c. In both windows, for `f` too.

   Recommendation: a. With b or c, `f` hides the post you are answering.
   **Decided:** as in Gnus.

6. **What this release does for open threads.** Today a timed sync doesn't
   add new posts to an open thread, because showing them would mark them
   read. A thread that is out of sight keeps its old trust marks until `g`,
   for the same reason. Kremvax can now show a thread without marking it
   read.
   - a. Fix both in the tree. Among all posts, fix only the trust marks,
     and only while no new posts are waiting there.
   - b. Fix both in both views.
   - c. Leave both for later.

   Recommendation: a. In the tree, a new post simply gets a dot. Among all
   posts, the header line already says how many are waiting, and b would
   first need a new rule for when a post there counts as read.
   **Decided:** both in the tree, and only the trust marks among all
   posts.

## Good to know

- A thread opens at its first new post, or at its first post when nothing is
  new. From Replies to you or Likes, it opens at the post you chose.
- `RET` on a folded line shows its posts as lines of the tree. On a muted
  post, it shows the post below. On the post already shown, it opens the
  older quotes. `N` and `P` pass over muted posts, as now.
- `T` keeps your place. Switching to all posts marks the whole thread read,
  as opening it does now.
- The tree is as high as its lines need, up to a third of the window. You
  can drag the line between the two.
- The numbers in your groups and thread lists go down when you leave the
  thread, not at each post. With 12,000 posts stored, counting them again
  takes over a second.
- In Kremvax the switch is a button, so it has no key to follow. `T T` turns
  threading on and off in Gnus. In the groups buffer, `T` is still People.
- In the prototype, drawing a tree of 1,000 lines takes 0.08 s, and marking
  a post read 0.003 s.

## Left for later

- **Folding a branch of the tree,** which the GUI doesn't have either.

## Work

- kremvax.el only.
- Tests from recorded JSON: the lines that join the posts, a changed
  subject, folded, muted and deleted posts, what each key shows and marks
  read, switching, replying, and both windows after `q`.
- The README, the help and `docs/design/design.md`. A dated walkthrough.
- Released as 0.1.0-alpha13, once tried.

Settled while building:

- After `T` from all the posts, the posts that said `new` there have a dot in
  the tree until you get to each, though Kremvax already counts them read.
- Muting the person whose post is below folds it to one line there, as among
  all the posts. `RET` shows it, and folds it again.
- Showing a post that is muted, or that the reading mode hides, marks it read
  too. It didn't count as unread, and now won't if you unmute the person.
- After `C-x 1` in either window, the next key that shows a post brings the
  other one back. `q` still goes back to the list.
- After you send a reply, it shows below the tree. If you delete a post and
  its line goes, the post above it shows.
- `DEL` and `S-SPC` scroll the post back from the tree too.
- The age is as wide as it needs to be, which leaves more room for the words.
- In a window too short for both, Emacs says so and marks nothing read.
- When you trust someone whose posts were folded, those posts are new. In a
  tree they show at once, with dots. Among all the posts of a thread out of
  sight, they wait for `g`, as other new posts do.
- A thread out of sight is now read again whenever the lists are redrawn. It
  takes a few milliseconds, but 0.7 s for a thread of 1,000 posts.
- In a thread of 1,000 posts, `N` takes 0.07 s.
