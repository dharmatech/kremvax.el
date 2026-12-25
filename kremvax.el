;;; kremvax.el --- Usenet-style discussions on Nostr, with Kremvax  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Eduardo Cavazos

;; Author: Eduardo Cavazos
;; Version: 0.1.0-alpha13
;; Package-Requires: ((emacs "29.1"))
;; Keywords: comm, news
;; URL: https://github.com/dharmatech/kremvax.el
;; SPDX-License-Identifier: GPL-3.0-or-later

;; This file is not part of GNU Emacs.

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Kremvax is a Usenet-style discussion system on Nostr:
;; https://github.com/dharmatech/kremvax.
;;
;; This package is a front end for its command-line tool.  It runs
;; `kremvax --json' for each action and draws what it prints.  It has
;; no Nostr code of its own: trust, reading modes and what to hide are
;; all decided by `kremvax', and only drawn here.
;;
;; It needs Kremvax 0.1.0-alpha.21 or later.  Start with M-x kremvax.
;; M-x kremvax-whoami says who you are, and where your secret key is;
;; People (T) has the rest.  M-x kremvax-version says which versions of
;; kremvax.el and Kremvax are running.

;;; Code:

(require 'seq)
(require 'subr-x)
(require 'text-property-search)
(require 'goto-addr)

;;;; Customization

(defgroup kremvax nil
  "Read and write Kremvax discussions."
  :group 'news
  :prefix "kremvax-"
  :link '(url-link :tag "Kremvax" "https://github.com/dharmatech/kremvax"))

(defcustom kremvax-program "kremvax"
  "The `kremvax' program: a file name, or a name to look for.
A name without a slash is looked for in the variable `exec-path'."
  :type 'string)

(defcustom kremvax-home nil
  "Kremvax's home directory, passed to `kremvax' as `--home'.
Nil uses the KREMVAX_HOME environment variable if Emacs has it, and
otherwise Kremvax's usual home."
  :type '(choice (const :tag "The usual home, or KREMVAX_HOME" nil)
                 (directory :tag "Directory")))

(defcustom kremvax-sync-on-start t
  "Whether \\[kremvax] starts a sync in the background when it starts."
  :type 'boolean)

(defcustom kremvax-sync-after-post t
  "Whether to sync in the background after you post, delete or like a post.
The sync sends it to your relays at once.  Otherwise it waits for the
next sync."
  :type 'boolean)

(defcustom kremvax-sync-interval nil
  "Minutes between syncs in the background, or nil for none.
They are counted from the end of the last sync, whatever started it,
and 1 is the least.  Such a sync says something only when it brings
new replies to you, mentions of you or likes of your posts, once you
have stopped typing.  It leaves an open thread as it is, so that its
new posts don't count as read, and says in the header line how many
there are.

This goes on as long as there is a Kremvax buffer, on the screen or
not."
  :type '(choice (const :tag "None" nil)
                 (number :tag "Minutes" :value 5))
  :set (lambda (symbol value)
         (set-default-toplevel-value symbol value)
         ;; Not yet there when this file is loading.
         (when (fboundp 'kremvax--sync-schedule)
           (kremvax--sync-schedule))))

(defcustom kremvax-indent 2
  "How many columns each level of replies is indented in a thread."
  :type 'natnum)

(defcustom kremvax-thread-view 'posts
  "How a thread is shown when you open it.
The value `posts' is all its posts, one after another, and `tree' is
one line for each post, above the post you are reading.
\\<kremvax-thread-mode-map>\\[kremvax-thread-toggle-tree] in a thread switches between them, and sets this until you
quit Emacs."
  :type '(choice (const :tag "All posts" posts)
                 (const :tag "A tree, above one post" tree)))

(defface kremvax-unread '((t :inherit bold))
  "Face for groups with posts you haven't read.")

(defface kremvax-hidden '((t :inherit shadow))
  "Face for counts of the posts the reading mode hides.")

(defface kremvax-trusted '((t :inherit success))
  "Face for the mark of people you trust: ✓, or ✓ via someone.")

(defface kremvax-distrusted '((t :inherit error))
  "Face for the mark of people you don't trust: ✗.")

(defface kremvax-namesake '((t :inherit warning))
  "Face for the mark of someone with the name of a person you trust: !.")

(defface kremvax-new '((t :inherit (bold font-lock-function-name-face)))
  "Face for \"new\" on the posts you hadn't read.")

(defface kremvax-author '((t :inherit bold))
  "Face for the name of a post's author.")

(defface kremvax-liked '((t :inherit error))
  "Face for the heart of a post you like.")

(defface kremvax-subject '((t :inherit bold))
  "Face for a thread's subject, and for a reply that changes it.")

(defface kremvax-muted '((t :inherit shadow))
  "Face for the posts of people you muted.")

(defface kremvax-quote '((t :inherit font-lock-comment-face))
  "Face for quoted lines in a post, which start with >.")

(defface kremvax-code '((t :inherit font-lock-constant-face))
  "Face for code in a post: `inline' and in fenced blocks.")

(defface kremvax-header '((t :inherit font-lock-keyword-face))
  "Face for the names of a draft's headers, and the headings of People.")

(defface kremvax-note '((t :inherit warning))
  "Notes that a sync doesn't keep a group you don't follow up to date.")

(defface kremvax-shown
  '((((class color) (min-colors 88) (background light))
     :background "gray88" :extend t)
    (((class color) (min-colors 88) (background dark))
     :background "gray28" :extend t)
    (t :inherit highlight :extend t))
  "Face for the line of the post below, in the tree of a thread.")

(defface kremvax-subscribed '((t :inherit success))
  "Face for \"subscribed\" on the groups you follow, in Browse.")

(defconst kremvax-minimum-version "0.1.0-alpha.21"
  "The first Kremvax release this package works with.")

(defconst kremvax-version (package-get-version)
  "The version of kremvax.el, read from its Version: line.
\\[kremvax-version] shows it, with the version of Kremvax it runs.")

;;;; Text from other people

(defconst kremvax--unsafe-characters
  (rx (char (0 . 8) (11 . 31) (127 . 159)
            #x200e #x200f (#x202a . #x202e) (#x2066 . #x2069)))
  "Characters taken out of text from other people.
These are the control characters other than tab and newline, and the
bidirectional controls, as `kremvax' takes out of its own text output.")

(defun kremvax--clean (text)
  "TEXT without the characters in `kremvax--unsafe-characters'."
  (and text (replace-regexp-in-string kremvax--unsafe-characters "" text t t)))

(defun kremvax--clean-line (text)
  "TEXT cleaned and made one line, for names, groups and subjects."
  (and text (replace-regexp-in-string "[\t\n]+" " " (kremvax--clean text) t t)))

(defun kremvax--sentence (text)
  "TEXT with its first letter as a capital, and the rest as it is."
  (if (string-empty-p text)
      text
    (concat (upcase (substring text 0 1)) (substring text 1))))

(defun kremvax--count (n word)
  "N and WORD, with an s on WORD unless N is 1."
  (format "%d %s%s" n word (if (= n 1) "" "s")))

;;;; Running kremvax

(define-error 'kremvax-error "Kremvax")

(defun kremvax--error-kind (err)
  "The kind of the `kremvax-error' ERR, such as \"not_found\"."
  (nth 2 err))

(defun kremvax--error-data (err)
  "The error object of the `kremvax-error' ERR, with its extra fields."
  (nth 3 err))

(defun kremvax--program ()
  "The file name of the `kremvax' program, or a `user-error' if none."
  (or (executable-find (if (string-search "/" kremvax-program)
                           (expand-file-name kremvax-program)
                         kremvax-program))
      (user-error "Can't find the `%s' program: install Kremvax %s or later, or set `kremvax-program'"
                  kremvax-program kremvax-minimum-version)))

(defun kremvax--arguments (args)
  "The arguments to give `kremvax' for ARGS: `--json', `--home', then ARGS."
  (append '("--json")
          (and kremvax-home (list "--home" (expand-file-name kremvax-home)))
          args))

(defun kremvax--first-line (&rest texts)
  "The first line of the first of TEXTS that isn't blank."
  (let ((text (seq-find (lambda (text)
                          (and text (string-match-p "[^ \t\n]" text)))
                        texts)))
    (if text
        (car (split-string (string-trim text) "\n"))
      "nothing")))

(defun kremvax--parse (args status output errors)
  "What `kremvax ARGS' printed, parsed.
STATUS is its exit status, OUTPUT what it printed on standard output,
and ERRORS what it printed on standard error.  Signal `kremvax-error'
when it printed an error, and `error' when it printed no JSON."
  (let* ((parsed (condition-case nil
                     (list (json-parse-string output
                                              :object-type 'alist
                                              :null-object nil
                                              :false-object nil))
                   (json-error nil)))
         (value (car parsed))
         (problem (and (consp value) (alist-get 'error value))))
    (cond
     (problem
      (signal 'kremvax-error
              (list (or (alist-get 'message problem) "unknown error")
                    (or (alist-get 'kind problem) "error")
                    problem)))
     ((and parsed (eql status 0)) value)
     (t (error "`kremvax %s' failed (%s): %s"
               (string-join args " ")
               (if (integerp status) (format "exit status %d" status) status)
               (kremvax--first-line errors output))))))

(defun kremvax--call (args &optional input)
  "Run `kremvax' with ARGS and wait for it.
INPUT, a string, is given to it on standard input; without it,
standard input is empty.  Return its exit status, standard output and
standard error, as a list."
  (let ((program (kremvax--program))
        (errors (make-temp-file "kremvax-errors"))
        (default-directory (expand-file-name "~/"))
        (coding-system-for-read 'utf-8-unix)
        (coding-system-for-write 'utf-8-unix))
    (unwind-protect
        (with-temp-buffer
          (let ((status (if input
                            (apply #'call-process-region input nil program nil
                                   (list t errors) nil (kremvax--arguments args))
                          (apply #'call-process program nil (list t errors) nil
                                 (kremvax--arguments args)))))
            (list status
                  (buffer-substring-no-properties (point-min) (point-max))
                  (with-temp-buffer
                    (insert-file-contents errors)
                    (buffer-string)))))
      (delete-file errors))))

(defun kremvax--run (&rest args)
  "Run `kremvax --json ARGS' and return what it printed, parsed.
Signal `kremvax-error' when it printed an error."
  (apply #'kremvax--parse args (kremvax--call args)))

(defun kremvax--run-with-input (input &rest args)
  "Run `kremvax --json ARGS' with INPUT on standard input.
Return what it printed, parsed.  Signal `kremvax-error' when it
printed an error."
  (apply #'kremvax--parse args (kremvax--call args input)))

(defun kremvax--run-async (args callback on-error)
  "Run `kremvax --json ARGS' in the background, and return its process.
When it ends, call CALLBACK with what it printed, parsed, or ON-ERROR
with the error if it failed."
  (let* ((program (kremvax--program))
         (default-directory (expand-file-name "~/"))
         (output (generate-new-buffer " *kremvax output*" t))
         (errors (generate-new-buffer " *kremvax errors*" t))
         (stderr (make-pipe-process :name "kremvax errors" :buffer errors
                                    :coding 'utf-8-unix :noquery t
                                    :sentinel #'ignore)))
    (make-process
     :name "kremvax"
     :buffer output
     :stderr stderr
     :command (cons program (kremvax--arguments args))
     :coding 'utf-8-unix
     :connection-type 'pipe
     :noquery t
     :sentinel
     (lambda (process _event)
       (unless (process-live-p process)
         (let ((status (process-exit-status process))
               (out (with-current-buffer output (buffer-string)))
               (err (with-current-buffer errors (buffer-string))))
           (delete-process stderr)
           (kill-buffer output)
           (kill-buffer errors)
           (let ((value (condition-case problem
                            (list (kremvax--parse args status out err))
                          (error (funcall on-error problem) nil))))
             (when value
               (funcall callback (car value))))))))))

;;;; Errors

(defun kremvax--relay-problems (relays)
  "The RELAYS that weren't reached, each with its problems, in one line."
  (mapconcat (lambda (relay)
               (let ((problems (alist-get 'problems relay)))
                 (concat (kremvax--clean-line (alist-get 'url relay))
                         (if (seq-empty-p problems)
                             ""
                           (format " (%s)" (mapconcat #'kremvax--clean-line
                                                      problems "; "))))))
             (seq-remove (lambda (relay) (alist-get 'connected relay)) relays)
             ", "))

(defun kremvax--describe-error (err)
  "A sentence for people about the error ERR."
  (if (not (eq (car err) 'kremvax-error))
      (error-message-string err)
    (let ((message (kremvax--clean-line (cadr err)))
          (data (kremvax--error-data err)))
      (pcase (kremvax--error-kind err)
        ("usage"
         (concat "kremvax.el ran `kremvax' wrongly, which is a bug in "
                 "kremvax.el; please report it: " message))
        ("not_initialized"
         "Kremvax has no identity here yet: M-x kremvax offers to make one")
        ("no_relays"
         "You have no relays: add one with `kremvax relay add URL' in a terminal")
        ("sync_first"
         "Kremvax must fetch your profile and trust list from your relays before it changes them: sync first")
        ("not_your_post" "You can only delete your own posts")
        ("unreached"
         (concat "No relay could be reached: "
                 (kremvax--relay-problems (alist-get 'relays data))))
        (_ (concat "kremvax: " message))))))

(defmacro kremvax--with-errors (&rest body)
  "Run BODY, and show a `kremvax-error' it signals as a `user-error'."
  (declare (indent 0) (debug t))
  `(condition-case err
       (progn ,@body)
     (kremvax-error (user-error "%s" (kremvax--describe-error err)))))

;;;; Starting

(defvar kremvax--checked-program nil
  "The `kremvax' program that passed the version check.")

(defvar kremvax--version nil
  "What `kremvax --json version' printed, for `kremvax--checked-program'.")

(defvar kremvax--profile nil
  "Your profile, as `kremvax profile' printed it when Kremvax started.")

(defvar kremvax--new-npub nil
  "The npub of the identity \\[kremvax] just made, if it made one.")

(defvar kremvax--new-key-file nil
  "Where the identity \\[kremvax] just made keeps its secret key, or nil.")

(defun kremvax--version-list (version)
  "VERSION, such as \"0.1.0-alpha.20\", as a list that Emacs can compare.
Nil if it isn't like that."
  (ignore-errors
    (version-to-list
     (replace-regexp-in-string "\\(-[a-z]+\\)\\.\\([0-9]+\\)\\'" "\\1\\2" version))))

(defun kremvax--check-version ()
  "Make sure `kremvax-program' is a Kremvax recent enough.
One whose version can't be read is taken to be."
  (let ((program (kremvax--program)))
    (unless (equal program kremvax--checked-program)
      (pcase-let* ((`(,status ,output ,errors) (kremvax--call '("version")))
                   (version (ignore-errors
                              (kremvax--parse '("version") status output errors)))
                   (number (and (consp version) (alist-get 'version version))))
        (unless (stringp number)
          (user-error "Kremvax %s or later is needed, and `%s --json version' printed: %s"
                      kremvax-minimum-version program
                      (kremvax--clean-line (kremvax--first-line errors output))))
        (when-let* ((found (kremvax--version-list number)))
          (when (version-list-< found (kremvax--version-list kremvax-minimum-version))
            (user-error "Kremvax %s or later is needed, and %s is %s: update Kremvax, then try again"
                        kremvax-minimum-version (abbreviate-file-name program)
                        (kremvax--clean-line number))))
        (setq kremvax--checked-program program)
        (setq kremvax--version version)))))

(defun kremvax--program-version ()
  "Return Kremvax's version and where its program is, in one line.
Such as \"0.1.0-alpha.20, ~/.cargo/bin/kremvax\".  Call it after
`kremvax--check-version'."
  (format "%s, %s"
          (kremvax--clean-line (or (alist-get 'version kremvax--version) "unknown"))
          (if kremvax--checked-program
              (abbreviate-file-name kremvax--checked-program)
            "not checked yet")))

;;;###autoload
(defun kremvax-version ()
  "Say which versions of kremvax.el and Kremvax are running.
Kremvax's is the version of `kremvax-program', named with where it
was found, since another may come first on your PATH."
  (interactive)
  (message "%s"
           (concat "kremvax.el " (or kremvax-version "of an unknown version")
                   (condition-case err
                       (progn
                         (kremvax--check-version)
                         (concat ", Kremvax " (kremvax--program-version)))
                     (user-error (concat ".  " (error-message-string err)))))))

(defun kremvax--home-name ()
  "Return the name of the home for Kremvax to use, or nil for the usual one."
  (let ((home (or kremvax-home (getenv "KREMVAX_HOME"))))
    (and home (not (string-empty-p home))
         (abbreviate-file-name (expand-file-name home)))))

(defun kremvax--read-profile ()
  "Your profile, after offering to make an identity if there is none."
  (condition-case err
      (kremvax--run "profile")
    (kremvax-error
     (unless (equal (kremvax--error-kind err) "not_initialized")
       (signal (car err) (cdr err)))
     (kremvax--offer-identity)
     (kremvax--run "profile"))))

(defun kremvax--offer-identity ()
  "Offer to make an identity, since there is none."
  (let ((home (kremvax--home-name)))
    (pcase (car (read-multiple-choice
                 (if home
                     (format "Kremvax has no identity in %s yet" home)
                   "Kremvax has no identity yet")
                 '((?n "new" "Make a new identity")
                   (?k "key I have" "Use a key from another Nostr client")
                   (?q "quit" "Not now"))))
      (?n (kremvax--make-identity))
      (?k (user-error "To use a key you already have, run `kremvax%s init --import' in a terminal, then M-x kremvax again"
                      (if home
                          (concat " --home " (shell-quote-argument (expand-file-name home)))
                        "")))
      (_ (user-error "No identity yet")))))

(defun kremvax--make-identity ()
  "Make a new identity, asking for your name and your relays."
  (let* ((name (string-trim (read-string "Your name, as others will see it: ")))
         (relay (pcase (car (read-multiple-choice
                             "Relays: the public ones, where anyone can read what you post, or another"
                             '((?p "public" "relay.primal.net and relay.ditto.pub: anyone can read what you post there")
                               (?o "other" "A relay you name, such as ws://127.0.0.1:7777"))))
                  (?o (let ((url (string-trim (read-string "Relay (such as ws://127.0.0.1:7777): "))))
                        (if (string-empty-p url) (user-error "No relay given") url)))))
         (identity (apply #'kremvax--run "init" (and relay (list "--relay" relay)))))
    (unless (string-empty-p name)
      (kremvax--run "profile" "set" "--name" name))
    (setq kremvax--new-npub (alist-get 'npub identity))
    (setq kremvax--new-key-file (alist-get 'secret_key_file identity))
    (message "Made your identity: %s" kremvax--new-npub)))

(defun kremvax--short-npub (npub)
  "Return NPUB shortened, the way Kremvax names people with no name."
  (if (> (length npub) 18)
      (concat (substring npub 0 11) "…" (substring npub -4))
    npub))

(defun kremvax--profile-name ()
  "Your name, or your short npub if you have none."
  (or (kremvax--clean-line (alist-get 'name kremvax--profile))
      (let ((npub (alist-get 'npub kremvax--profile)))
        (and npub (kremvax--short-npub npub)))))

(defun kremvax--key-file-note (file)
  "Two lines saying that your secret key is in FILE, and to back it up."
  (format "\nYour secret key is in %s.\nKeep a backup: whoever has it can post as you.\n"
          (abbreviate-file-name file)))

;;;###autoload
(defun kremvax-whoami ()
  "Say who you are on Kremvax, and where your secret key is, in one line.
People, \\[kremvax-people], shows your whole npub, with \\<kremvax-people-mode-map>\\[kremvax-people-copy-npub] to copy it, and the rest.
Whoever has your secret key can post as you: keep a backup of it,
and never share it."
  (interactive)
  (kremvax--with-errors
    (kremvax--check-version)
    (let* ((me (kremvax--run "whoami"))
           (name (kremvax--clean-line (alist-get 'name (kremvax--run "profile"))))
           (npub (kremvax--short-npub (alist-get 'npub me))))
      (message "You are %s; secret key in %s"
               (if (seq-empty-p name) npub (format "%s (%s)" name npub))
               (abbreviate-file-name (alist-get 'secret_key_file me))))))

;;;; Syncing and scanning

;; One command runs in the background at a time: a sync, or a scan
;; for Browse.  One asked for meanwhile waits for it to end.

(defvar kremvax--sync-process nil
  "The `kremvax sync' running in the background, if any.")

(defvar kremvax--sync-again nil
  "Whether to sync when the command running in the background ends.
It is `quiet' for a sync that `kremvax-sync-interval' asked for.")

(defvar kremvax--sync-quiet nil
  "Whether nobody asked for the sync running, but `kremvax-sync-interval'.")

(defvar kremvax--sync-status nil
  "How the last sync of this session went, for header lines.")

(defvar kremvax--sync-notes nil
  "What to say after the next sync's own message, the oldest first.
The sync that sends a post replaces the message about the post before
there is time to read it, so a warning about the post goes here.")

(defvar kremvax--scan-process nil
  "The `kremvax browse --scan' running in the background, if any.")

(defvar kremvax--scans-waiting nil
  "The scans to run when the command running in the background ends.
Each is the name of a branch to scan, or nil to scan everything.")

(defvar kremvax--scan-status nil
  "How the last scan of this session went, for the header line of Browse.")

;; A sync every few minutes, for `kremvax-sync-interval'.  You may be
;; doing anything when it ends, so it waits until you pause before it
;; redraws, which takes a moment, and before it says something, which
;; your next key would erase.

(defvar kremvax--minute 60
  "How many seconds a minute of `kremvax-sync-interval' has.
The tests have less time.")

(defvar kremvax--pause 2
  "How many seconds without a key make a pause.")

(defvar kremvax--sync-timer nil
  "The timer for the next quiet sync, if it is set.")

(defvar kremvax--pause-timer nil
  "The timer that waits for a pause after a quiet sync, if it is set.")

(defvar kremvax--quiet-reports nil
  "What the quiet syncs printed that you haven't been told about.")

(defvar-local kremvax--refresh nil
  "The function that redraws this Kremvax buffer from the local store.")

(defun kremvax--syncing-p ()
  "Whether a sync is running."
  (process-live-p kremvax--sync-process))

(defun kremvax--scanning-p ()
  "Whether a scan is running."
  (process-live-p kremvax--scan-process))

(defun kremvax--busy-p ()
  "Whether a sync or a scan is running."
  (or (kremvax--syncing-p) (kremvax--scanning-p)))

(defun kremvax--mode-line ()
  "Return the text for the mode line of a Kremvax buffer, after its mode."
  (cond ((kremvax--syncing-p) "[sync]")
        ((kremvax--scanning-p) "[scan]")
        (t "")))

(defun kremvax--sync-start (&optional quiet)
  "Start a sync in the background.
With QUIET, it is one that `kremvax-sync-interval' asked for."
  (setq kremvax--sync-quiet quiet)
  (setq kremvax--sync-process
        (kremvax--run-async '("sync") #'kremvax--sync-done #'kremvax--sync-failed))
  (force-mode-line-update t))

(defun kremvax-sync (&optional note)
  "Send what you wrote and fetch new posts, in the background.
The Kremvax buffers redraw when it ends.  If a scan is running, the
sync starts when it ends.  In a thread that new posts are waiting
for, they show at once.  NOTE, from a program, is said in place of
\"Syncing...\"."
  (interactive)
  (kremvax--check-version)
  (unless note
    (kremvax--thread-show-waiting))
  ;; If a quiet one is running, you want to hear how it went now.
  (setq kremvax--sync-quiet nil)
  (cond
   ((and (kremvax--syncing-p) (not note))
    (message "Kremvax is already syncing"))
   ((kremvax--busy-p)
    (setq kremvax--sync-again t)
    (if note
        (message "%s; that starts when the %s running now ends"
                 note (if (kremvax--syncing-p) "sync" "scan"))
      (message "Kremvax is scanning; the sync starts when the scan ends")))
   (t
    (kremvax--sync-start)
    (message "%s" (or note "Syncing...")))))

(defun kremvax--new-for-you (report)
  "The new replies to you and mentions of you in the sync REPORT, or nil.
A mention here is a post that only mentions you."
  (let ((replies (length (alist-get 'replies report)))
        (mentions (length (alist-get 'mentions report))))
    (and (> (+ replies mentions) 0)
         (string-join
          (delq nil
                (list (pcase replies
                        (0 nil)
                        (1 "1 new reply to you")
                        (_ (format "%d new replies to you" replies)))
                      (and (> mentions 0)
                           (concat (kremvax--count mentions "new mention") " of you"))))
          " and "))))

(defun kremvax--newly-liked (report)
  "How many of your posts have new likes in the sync REPORT, or nil."
  (pcase (length (alist-get 'likes report))
    (0 nil)
    (1 "1 of your posts has new likes")
    (posts (format "%d of your posts have new likes" posts))))

(defun kremvax--outbox ()
  "What `kremvax outbox' prints, or nil if it fails.
Its items are what no relay has yet, and `missed' lists the relays
that lack something another relay has."
  (ignore-errors
    (kremvax--run "outbox")))

(defun kremvax--missed-by (relay outbox)
  "The entry of OUTBOX for what RELAY still lacks, or nil if nothing.
RELAY is one of those in a sync's report."
  (seq-find (lambda (missed)
              (equal (alist-get 'relay missed) (alist-get 'url relay)))
            (alist-get 'missed outbox)))

(defun kremvax--caught-up (relay sent outbox)
  "How much RELAY took of what it had missed, or 0 if it still lacks any.
SENT is how many items the sync sent, and OUTBOX what is left.  A
relay that lacks nothing took all of those, so whatever it accepted
beyond them is what it had missed."
  (if (or (null outbox) (kremvax--missed-by relay outbox))
      0
    (max 0 (- (or (alist-get 'accepted relay) 0) sent))))

(defun kremvax--sync-summary (report &optional outbox)
  "What the sync REPORT brought, for the echo area.
It counts the replies to you, and your posts with new likes, rather
than naming people, since anyone can write or like a post, under any
name.  Of the rest, it counts only the posts there are to read.  What
a relay counts as new is also profiles, likes, requests to delete
something, and the posts you muted or the reading mode hides.
OUTBOX, from `kremvax--outbox', tells which relays caught up."
  (let* ((relays (alist-get 'relays report))
         (new (seq-reduce (lambda (sum relay) (+ sum (or (alist-get 'new relay) 0)))
                          relays 0))
         (posts (or (alist-get 'new_posts report) 0))
         (sent (length (alist-get 'sent report)))
         (unsent (length (alist-get 'unsent report)))
         (unreached (seq-count (lambda (relay) (not (alist-get 'connected relay)))
                               relays))
         ;; REPORT gives no problem for these: only what they accepted.
         (untaken (seq-count (lambda (relay)
                               (and (alist-get 'connected relay)
                                    (< (or (alist-get 'accepted relay) 0) sent)))
                             relays))
         (caught-up (seq-count (lambda (relay)
                                 (> (kremvax--caught-up relay sent outbox) 0))
                               relays)))
    (string-join
     (delq nil
           (list
            (concat "Synced: "
                    (cond ((> posts 0) (kremvax--count posts "new post"))
                          ((> new 0) "nothing new to read")
                          (t "nothing new"))
                    (if (> sent 0) (format ", %d sent" sent) "")
                    (if (> unsent 0) (format ", %d not sent" unsent) "")
                    (if (> unreached 0)
                        (format ", %s not reached" (kremvax--count unreached "relay"))
                      "")
                    (if (> untaken 0)
                        (format ", %s didn't take %s" (kremvax--count untaken "relay")
                                (if (= sent 1) "it" "them all"))
                      "")
                    (if (> caught-up 0)
                        (format ", %s caught up" (kremvax--count caught-up "relay"))
                      "")
                    (if (> (+ unsent unreached untaken) 0)
                        " (M-x kremvax-sync-details)"
                      ""))
            (kremvax--new-for-you report)
            (kremvax--newly-liked report)
            ;; A sync asks only about the groups you follow, so that
            ;; "0 new" isn't read as "nothing out there".
            (and (assq 'groups report)
                 (seq-empty-p (alist-get 'groups report))
                 "You follow no groups, so only replies to you and likes of your posts were fetched")))
     ".  ")))

(defun kremvax--write-sync-details (relays sent outbox &optional problem)
  "Write what each of RELAYS did, and still lacks, to *kremvax sync*.
SENT is how many items the sync sent.  OUTBOX, from `kremvax--outbox',
has what each relay lacks, and what no relay has yet.
PROBLEM is what went wrong, if no relay was asked."
  (with-current-buffer (get-buffer-create "*kremvax sync*")
    (unless (derived-mode-p 'special-mode)
      (special-mode)
      (setq-local revert-buffer-function (lambda (&rest _) (kremvax-sync))))
    (let ((inhibit-read-only t)
          (untaken nil))
      (erase-buffer)
      (insert (format-time-string "Sync of %Y-%m-%d %H:%M:%S\n\n"))
      (when problem
        (insert "Failed: " problem "\n"))
      (seq-doseq (relay relays)
        (insert (kremvax--clean-line (alist-get 'url relay)) ": "
                (if (alist-get 'connected relay)
                    (format "%d new, %d already here"
                            (or (alist-get 'new relay) 0)
                            (or (alist-get 'duplicates relay) 0))
                  "not reached")
                "\n")
        (seq-doseq (problem (alist-get 'problems relay))
          (insert "  " (kremvax--clean-line problem) "\n"))
        (when (alist-get 'capped relay)
          (insert "  stopped at its limit; older posts were left out\n"))
        (let ((invalid (or (alist-get 'invalid relay) 0)))
          (when (> invalid 0)
            (insert (format "  dropped %s (bad signature, future date, or not what was asked for)\n"
                            (kremvax--count invalid "event")))))
        (let ((caught-up (kremvax--caught-up relay sent outbox)))
          (when (> caught-up 0)
            (insert (format "  took %d of your posts or updates that it had missed\n"
                            caught-up))))
        (when-let* ((missed (kremvax--missed-by relay outbox)))
          (let ((why (alist-get 'last_error missed)))
            (insert (format "  still lacks %d of your posts or updates%s\n"
                            (alist-get 'items missed)
                            (if why "" ", which it gets once it is reached")))
            (when why
              (setq untaken t)
              (insert "  last problem: " (kremvax--clean-line why) "\n")))))
      (unless (seq-empty-p (alist-get 'items outbox))
        (insert "\nNot sent yet; tried again at the next sync:\n")
        (seq-doseq (item (alist-get 'items outbox))
          (insert "  " (kremvax--sentence (kremvax--clean-line (alist-get 'description item))) "\n")
          (when-let* ((why (alist-get 'last_error item)))
            (insert "    " (kremvax--clean-line why) "\n"))))
      (when untaken
        (insert "\nA relay that didn't take something is asked again after a day, for a week.\n"
                "If it never does, `kremvax relay remove URL' in a terminal removes it.\n"))
      (set-buffer-modified-p nil)
      (goto-char (point-min)))))

(defun kremvax--background-ended ()
  "Update the mode lines, and start the command waiting, if any.
A sync goes before the scans.  It starts quietly, so that the echo
area still says how the command that ended went."
  (force-mode-line-update t)
  (cond (kremvax--sync-again
         (let ((quiet (eq kremvax--sync-again 'quiet)))
           (setq kremvax--sync-again nil)
           (kremvax--sync-start quiet)))
        (kremvax--scans-waiting
         (kremvax--scan-start (pop kremvax--scans-waiting)))))

(defun kremvax--sync-message (text)
  "Say TEXT, how a sync went, and then `kremvax--sync-notes'.
The notes are kept while another sync waits for this one to end,
since its message replaces this one."
  (message "%s" (string-join (cons text kremvax--sync-notes) ".  "))
  (unless kremvax--sync-again
    (setq kremvax--sync-notes nil)))

(defun kremvax--sync-done (report)
  "Tell what happened in the sync REPORT, and redraw the Kremvax buffers.
If nobody asked for the sync, that waits for a pause."
  (setq kremvax--sync-status (format-time-string "synced %H:%M"))
  (let ((outbox (kremvax--outbox)))
    (kremvax--write-sync-details (alist-get 'relays report)
                                 (length (alist-get 'sent report)) outbox)
    (if kremvax--sync-quiet
        (progn
          (push report kremvax--quiet-reports)
          (kremvax--wait-for-pause))
      (kremvax--refresh-all)
      (kremvax--sync-message (kremvax--sync-summary report outbox))))
  (kremvax--sync-schedule)
  (kremvax--background-ended))

(defun kremvax--sync-failed (err)
  "Show the error ERR that ended a sync.
If nobody asked for the sync, only header lines say that it failed."
  (setq kremvax--sync-status (format-time-string "sync failed %H:%M"))
  (let ((unreached (equal (kremvax--error-kind err) "unreached")))
    (kremvax--write-sync-details
     (and unreached (alist-get 'relays (kremvax--error-data err)))
     0 (kremvax--outbox)
     (and (not unreached) (kremvax--describe-error err))))
  (unless kremvax--sync-quiet
    (kremvax--sync-message (concat "Sync failed: " (kremvax--describe-error err))))
  (kremvax--sync-schedule)
  (kremvax--background-ended))

(defun kremvax--open-p ()
  "Whether there is a Kremvax buffer, on the screen or not."
  (seq-some (lambda (buffer) (buffer-local-value 'kremvax--refresh buffer))
            (buffer-list)))

(defun kremvax--sync-schedule ()
  "Set the timer for the next quiet sync, counting from now.
If `kremvax-sync-interval' is nil, or there is no Kremvax buffer,
there won't be one."
  (when kremvax--sync-timer
    (cancel-timer kremvax--sync-timer))
  (setq kremvax--sync-timer
        (and (numberp kremvax-sync-interval)
             (kremvax--open-p)
             (run-with-timer (* kremvax--minute (max 1 kremvax-sync-interval)) nil
                             #'kremvax--timed-sync))))

(defun kremvax--timed-sync ()
  "Sync quietly, since `kremvax-sync-interval' has passed.
The end of the sync sets the timer again."
  (setq kremvax--sync-timer nil)
  (when (and (numberp kremvax-sync-interval) (kremvax--open-p))
    (cond ((kremvax--syncing-p))
          ((kremvax--scanning-p)
           (unless kremvax--sync-again
             (setq kremvax--sync-again 'quiet)))
          (t (condition-case err
                 (kremvax--sync-start t)
               (error (kremvax--sync-failed err)))))))

(defun kremvax--prompting-p ()
  "Whether Emacs is asking you something, or searching as you type."
  (or (active-minibuffer-window)
      cursor-in-echo-area
      (buffer-local-value 'isearch-mode (window-buffer))))

(defun kremvax--wait-for-pause ()
  "Tell about the quiet syncs once you have paused, or now if you have.
A pause is `kremvax--pause' seconds without a key, and without a
prompt open."
  (when kremvax--pause-timer
    (cancel-timer kremvax--pause-timer)
    (setq kremvax--pause-timer nil))
  (let ((idle (current-idle-time)))
    (cond ((kremvax--prompting-p)
           (setq kremvax--pause-timer (run-with-timer 1 nil #'kremvax--wait-for-pause)))
          ((and idle (>= (float-time idle) kremvax--pause))
           (kremvax--tell-quietly))
          (t
           (setq kremvax--pause-timer
                 (run-with-idle-timer kremvax--pause nil #'kremvax--wait-for-pause))))))

(defun kremvax--tell-quietly ()
  "Redraw after the quiet syncs, and say if they brought news for you.
That marks nothing read.  If all the posts of a thread are open and
there are new ones, it isn't redrawn, but its header line counts them."
  (let* ((thread (get-buffer "*kremvax thread*"))
         (reports (nreverse kremvax--quiet-reports))
         (all (mapcar (lambda (key)
                        (cons key (seq-uniq (seq-mapcat (lambda (report)
                                                          (append (alist-get key report) nil))
                                                        reports))))
                      '(replies mentions likes)))
         (news (delq nil (list (kremvax--new-for-you all) (kremvax--newly-liked all)))))
    (setq kremvax--quiet-reports nil)
    (when (kremvax--open-p)
      (kremvax--refresh-all thread)
      (when thread
        (with-current-buffer thread
          (ignore-errors
            (kremvax--thread-draw 'quiet))))
      (when news
        (message "Kremvax: %s" (string-join news ".  "))))))

(defun kremvax--scan-what (prefix)
  "The scope of a scan of PREFIX, in words, or of everything if nil."
  (if prefix
      (concat "your relays for " (kremvax--clean-line prefix))
    "your relays"))

(defun kremvax--scan-start (prefix)
  "Start a scan of PREFIX in the background, or of everything if nil."
  (setq kremvax--scan-process
        (kremvax--run-async (append '("browse") (and prefix (list prefix)) '("--scan"))
                            (lambda (result) (kremvax--scan-done prefix result))
                            (lambda (err) (kremvax--scan-failed prefix err))))
  (process-put kremvax--scan-process 'kremvax-prefix prefix)
  (force-mode-line-update t))

(defun kremvax--scan (prefix)
  "Scan your relays in the background for PREFIX, or for every group if nil.
If a sync or another scan is running, the scan starts when it ends."
  (cond
   ((and (kremvax--scanning-p)
         (equal prefix (process-get kremvax--scan-process 'kremvax-prefix)))
    (message "Kremvax is already scanning %s" (kremvax--scan-what prefix)))
   ((kremvax--busy-p)
    (unless (member prefix kremvax--scans-waiting)
      (setq kremvax--scans-waiting (append kremvax--scans-waiting (list prefix))))
    (force-mode-line-update t)
    (message "Scanning %s when the %s running now ends"
             (kremvax--scan-what prefix) (if (kremvax--syncing-p) "sync" "scan")))
   (t
    (kremvax--scan-start prefix)
    (message "Scanning %s..." (kremvax--scan-what prefix)))))

(defun kremvax--scan-summary (prefix scan)
  "One line about SCAN, the report of a scan of PREFIX, for the echo area."
  (let* ((relays (alist-get 'relays scan))
         (new (seq-reduce (lambda (sum relay) (+ sum (or (alist-get 'new relay) 0)))
                          relays 0))
         (unreached (seq-count (lambda (relay) (not (alist-get 'connected relay)))
                               relays)))
    (concat "Scanned " (kremvax--scan-what prefix) ": "
            (pcase new
              (0 "nothing new")
              (1 "1 new post or profile")
              (_ (format "%d new posts or profiles" new)))
            (if (> unreached 0)
                (format "; %s not reached: %s" (kremvax--count unreached "relay")
                        (kremvax--relay-problems relays))
              ""))))

(defun kremvax--scan-done (prefix report)
  "Tell how the scan of PREFIX went, from REPORT, and redraw every buffer.
REPORT is what `kremvax browse --scan' printed."
  (setq kremvax--scan-status (format-time-string "scanned %H:%M"))
  (kremvax--refresh-all)
  (message "%s" (kremvax--scan-summary prefix (alist-get 'scan report)))
  (kremvax--background-ended))

(defun kremvax--scan-failed (_prefix err)
  "Show the error ERR that ended a scan."
  (setq kremvax--scan-status (format-time-string "scan failed %H:%M"))
  (let ((browse (get-buffer "*kremvax browse*")))
    (when browse
      (with-current-buffer browse
        (kremvax--browse-render))))
  (message "Scan failed: %s" (kremvax--describe-error err))
  (kremvax--background-ended))

(defun kremvax-sync-details ()
  "Show what the last sync did.
For each relay, that is what it brought, how much of what you wrote it
still lacks, and why.  Below them is what no relay has yet.  A relay
that couldn't be reached gets what it lacks once it can.  One that
didn't take something, or didn't answer, is asked again after a day,
for a week.  \\<special-mode-map>\\[revert-buffer] there syncs again."
  (interactive)
  (let ((buffer (get-buffer "*kremvax sync*")))
    (if buffer
        (display-buffer buffer)
      (message "No sync has ended yet in this session"))))

;;;; Redrawing

(defun kremvax--refresh-buffers (buffers)
  "Redraw BUFFERS, Kremvax buffers, from the local store.
Return whether that marked something read."
  (let ((read nil))
    (dolist (buffer buffers read)
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (condition-case err
              (when (eq (funcall kremvax--refresh) 'read)
                (setq read t))
            (error (message "%s" (kremvax--describe-error err)))))))))

(defun kremvax--refresh-all (&optional except)
  "Redraw every Kremvax buffer from the local store, but EXCEPT.
A thread comes last: `kremvax--followed-p' reads the groups buffer.
If it shows new posts, that marks them read, so the others are
redrawn once more."
  (let* ((buffers (seq-filter (lambda (buffer)
                                (and (buffer-local-value 'kremvax--refresh buffer)
                                     (not (eq buffer except))))
                              (buffer-list)))
         (thread-p (lambda (buffer)
                     (eq (buffer-local-value 'major-mode buffer) 'kremvax-thread-mode)))
         (others (seq-remove thread-p buffers)))
    (kremvax--refresh-buffers others)
    (when (kremvax--refresh-buffers (seq-filter thread-p buffers))
      (kremvax--refresh-buffers others))))

(defun kremvax--place-at (properties position)
  "Where POSITION is, so that `kremvax--find-place' can find it again.
PROPERTIES is a text property, or a list of them.  The place is a
list: for each property, its value on the line, and how many lines
below the first with that value the line is; the line's number; how
far into the line POSITION is; and the line's text."
  (save-excursion
    (goto-char position)
    (let ((line (line-beginning-position)))
      (list (mapcar (lambda (property)
                      (let ((value (get-text-property line property)))
                        (cons value
                              (if value
                                  (count-lines (or (previous-single-property-change
                                                    (min (1+ line) (point-max)) property)
                                                   (point-min))
                                               line)
                                0))))
                    (ensure-list properties))
            (line-number-at-pos)
            (- position line)
            (buffer-substring-no-properties line (line-end-position))))))

(defun kremvax--find-place (properties place)
  "The position of PLACE, from `kremvax--place-at' with PROPERTIES.
That is in the first line whose first property has the value it had,
or else in the first line whose second property has, and so on, or
else in the line with the same number.  When several lines have that
value, such as those of one post, it is the line it was, if its text
is still the same, or else the first."
  (pcase-let ((`(,values ,number ,column ,text) place))
    (save-excursion
      (let* ((below 0)
             (match (seq-some (lambda (pair)
                                (pcase-let ((`(,property ,value . ,lines) pair))
                                  (and value
                                       (progn (goto-char (point-min))
                                              (setq below lines)
                                              (text-property-search-forward
                                               property value t)))))
                              (seq-mapn #'cons (ensure-list properties) values))))
        (if (not match)
            (progn
              (goto-char (point-min))
              (forward-line (1- number))
              (when (and (eobp) (not (bobp)))
                (forward-line -1)))
          (goto-char (prop-match-beginning match))
          (when (> below 0)
            (forward-line below)
            (unless (and (< (point) (prop-match-end match))
                         (equal (buffer-substring-no-properties
                                 (point) (line-end-position))
                                text))
              (goto-char (prop-match-beginning match))
              (setq column 0))))
        (min (+ (point) column) (line-end-position))))))

(defun kremvax--saved-points ()
  "The markers where windows that showed this buffer before keep its point.
`quit-window' and `switch-to-buffer' put point back there when the
buffer is shown in the window again: they keep it in the window's
previous buffers and in its `quit-restore' parameter."
  (let ((buffer (current-buffer))
        (markers nil))
    (dolist (frame (frame-list))
      (dolist (window (window-list frame 'never))
        (dolist (entry (append (window-prev-buffers window)
                               (mapcar (lambda (name)
                                         (nth 1 (window-parameter window name)))
                                       '(quit-restore quit-restore-prev))))
          (let ((marker (and (proper-list-p entry) (nth 2 entry))))
            (when (and (eq (car-safe entry) buffer)
                       (markerp marker)
                       (eq (marker-buffer marker) buffer))
              (push marker markers))))))
    markers))

(defun kremvax--redraw (properties insert)
  "Erase this buffer and call INSERT to fill it again, keeping the place.
Point, in the buffer, in each window showing it, and where each window
that showed it before will put it back, goes back to the line whose
property has the value it had, or else to the same line.  Each window
showing it stays scrolled to the same line too.  PROPERTIES is that
text property, or a list of them, tried in turn."
  ;; In case this is the first Kremvax buffer, or the interval was nil.
  (unless (or kremvax--sync-timer (kremvax--syncing-p))
    (kremvax--sync-schedule))
  (let* ((place (lambda (position) (kremvax--place-at properties position)))
         (windows (get-buffer-window-list nil nil t))
         (markers (kremvax--saved-points))
         (here (funcall place (point)))
         (points (mapcar place (mapcar #'window-point windows)))
         (starts (mapcar place (mapcar #'window-start windows)))
         (saved (mapcar place (mapcar #'marker-position markers)))
         (inhibit-read-only t))
    (erase-buffer)
    (funcall insert)
    (set-buffer-modified-p nil)
    (goto-char (kremvax--find-place properties here))
    (seq-mapn (lambda (window start point)
                ;; If that leaves point out of view, Emacs scrolls to it.
                (set-window-start window (kremvax--find-place properties start) t)
                (set-window-point window (kremvax--find-place properties point)))
              windows starts points)
    (seq-mapn (lambda (marker place)
                (set-marker marker (kremvax--find-place properties place)))
              markers saved)))

(defun kremvax--next-line-where (property direction)
  "Go DIRECTION lines at a time to the next line where PROPERTY is set.
A number counts as set when it is above 0.  DIRECTION is 1 or -1.
Return nil, and stay, if there is none."
  (let ((found (save-excursion
                 (catch 'found
                   (while (zerop (forward-line direction))
                     (let ((value (get-text-property (point) property)))
                       (when (if (numberp value) (> value 0) value)
                         (throw 'found (point)))))))))
    (when found
      (goto-char found))))

;;;; Groups

(defvar-local kremvax--groups nil
  "What `kremvax groups' printed, for this buffer.")

(defvar-local kremvax--replies nil
  "What `kremvax replies' printed, for the groups buffer or Replies to you.")

(defvar-local kremvax--likes nil
  "What `kremvax likes' printed, for the groups buffer or Likes.")

(defvar-local kremvax--buffer-home nil
  "The home this groups buffer was drawn from, as `kremvax--home-name' says.")

(defvar-keymap kremvax-groups-mode-map
  :doc "Keys in the Kremvax groups buffer."
  "RET" #'kremvax-groups-open
  "SPC" #'kremvax-groups-open
  "n" #'kremvax-groups-next-unread
  "p" #'kremvax-groups-previous-unread
  "u" #'kremvax-unsubscribe
  "U" #'kremvax-subscribe
  "j" #'kremvax-threads
  "R" #'kremvax-replies
  "L" #'kremvax-likes
  "B" #'kremvax-browse
  "T" #'kremvax-people
  "a" #'kremvax-post
  "/" #'kremvax-reading-mode
  "g" #'kremvax-sync)

(define-derived-mode kremvax-groups-mode special-mode "Kremvax"
  "Major mode for Kremvax's groups buffer, the groups you follow.
Each line is a group, with the number of posts you haven't read.
The first line is Replies to you, in any group, followed or not:
\\<kremvax-groups-mode-map>\\[kremvax-replies] opens it from any line.  A reply in a group you follow
counts in both places, and reading it in either clears both.

The second line is Likes, your posts that people like, in any group.
Its number is how many of them have new likes, and \\[kremvax-likes] opens it from
any line.  \\[kremvax-groups-next-unread] passes it by, since there is nothing to read.

\\[kremvax-post] starts a new thread in the group on this line.
\\[kremvax-browse] browses every group seen on your relays, to find more.
\\[kremvax-people] shows the people you trust, and what you muted.

\\[kremvax-sync] syncs.  \\[kremvax-sync-details] says how that went with each
relay, and which of them lack something you wrote.

\\{kremvax-groups-mode-map}"
  :interactive nil
  (setq-local kremvax--refresh #'kremvax--groups-draw)
  (setq-local revert-buffer-function (lambda (&rest _) (kremvax--groups-draw)))
  (setq-local mode-line-process '(:eval (kremvax--mode-line)))
  (setq-local header-line-format '(:eval (kremvax--groups-header)))
  (setq truncate-lines t))

(defun kremvax--mode-words (mode)
  "What the reading MODE does to people you don't know, in words."
  (pcase mode
    ("everyone" "shown")
    ("collapse" "collapsed")
    ("trusted" "left out")
    (_ (kremvax--clean-line mode))))

(defun kremvax--groups-header ()
  "The header line of the groups buffer."
  (let ((mode (alist-get 'mode kremvax--groups))
        (home kremvax--buffer-home))
    (string-replace
     "%" "%%"
     (concat " "
             (string-join
              (delq nil
                    (list "Kremvax"
                          (kremvax--profile-name)
                          (and mode (concat "People you don't know: "
                                            (kremvax--mode-words mode)))
                          (if (kremvax--syncing-p) "syncing..." kremvax--sync-status)
                          (and home (concat "home " home))))
              " · ")))))

(defun kremvax--counts-line (name width unread threads hidden)
  "A line of the groups buffer: NAME, padded to WIDTH, and its counts.
They are the UNREAD posts, the THREADS, and the HIDDEN posts."
  (propertize
   (concat (format "%7s  " (if (> unread 0) unread ""))
           (propertize (truncate-string-to-width name width nil ?\s)
                       'face (and (> unread 0) 'kremvax-unread))
           (format "  %11s" (kremvax--count threads "thread"))
           (if (> hidden 0)
               (propertize (format "  %s hidden" (kremvax--count hidden "post"))
                           'face 'kremvax-hidden)
             "")
           "\n")
   'kremvax-unread-count unread))

(defun kremvax--group-line (group width)
  "The line for GROUP in the groups buffer, with its name padded to WIDTH."
  (let ((name (alist-get 'group group)))
    (propertize (kremvax--counts-line (kremvax--clean-line name) width
                                      (or (alist-get 'unread group) 0)
                                      (or (alist-get 'threads group) 0)
                                      (or (alist-get 'hidden_posts group) 0))
                'kremvax-group name)))

(defun kremvax--replies-line (width)
  "The line for Replies to you, above the groups, padded to WIDTH.
It counts the replies you haven't read, the threads they are all in,
and those that the reading mode hides."
  (let ((replies (alist-get 'replies kremvax--replies)))
    (propertize (kremvax--counts-line
                 "Replies to you" width
                 (seq-count (lambda (reply) (alist-get 'unread reply)) replies)
                 (length (delete-dups
                          (seq-map (lambda (reply) (alist-get 'thread reply)) replies)))
                 (or (alist-get 'hidden_replies kremvax--replies) 0))
                'kremvax-replies t)))

(defun kremvax--likes-line (width)
  "The line for Likes, below Replies to you, padded to WIDTH.
It counts the posts with new likes, quietly since there is nothing to
read, and all your posts that people like."
  (let ((posts (alist-get 'posts kremvax--likes)))
    (propertize
     (concat (propertize (format "%7s  "
                                 (pcase (seq-count (lambda (post)
                                                     (> (or (alist-get 'new post) 0) 0))
                                                   posts)
                                   (0 "")
                                   (new new)))
                         'face 'kremvax-hidden)
             (string-pad "Likes" width)
             (format "  %11s\n" (kremvax--count (length posts) "post")))
     'kremvax-likes t)))

(defun kremvax--groups-draw ()
  "Redraw the groups buffer from the local store."
  (let* ((data (kremvax--run "groups"))
         (groups (alist-get 'groups data))
         (width (seq-reduce (lambda (width group)
                              (max width (string-width (kremvax--clean-line
                                                        (alist-get 'group group)))))
                            groups 14)))
    (setq kremvax--groups data)
    (setq kremvax--replies (kremvax--run "replies"))
    ;; Without --peek, that would settle the likes.
    (setq kremvax--likes (kremvax--run "likes" "--peek"))
    (setq kremvax--buffer-home (kremvax--home-name))
    (kremvax--redraw
     '(kremvax-group kremvax-replies kremvax-likes)
     (lambda ()
       (insert (kremvax--replies-line width) (kremvax--likes-line width) "\n")
       (if (seq-empty-p groups)
           (progn
             (insert (substitute-command-keys
                      (concat "You follow no groups yet.  \\<kremvax-groups-mode-map>\\[kremvax-subscribe] subscribes to one, such as nostr.apps.kremvax,\n"
                              "and \\[kremvax-browse] browses the groups on your relays.  Replies to you and likes of\n"
                              "your posts arrive either way.\n")))
             (when kremvax--new-key-file
               (insert (kremvax--key-file-note kremvax--new-key-file))))
         (seq-doseq (group groups)
           (insert (kremvax--group-line group width))))))))

(defun kremvax--groups-start ()
  "Go to the first line with something unread, or else to the first group."
  (goto-char (point-min))
  (or (> (or (get-text-property (point) 'kremvax-unread-count) 0) 0)
      (kremvax--next-line-where 'kremvax-unread-count 1)
      (kremvax--next-line-where 'kremvax-group 1)))

;;;###autoload
(defun kremvax ()
  "Read Kremvax discussions, starting from the groups you follow.
The first time, check that `kremvax-program' is recent enough, offer
to make an identity if there is none, and start a sync."
  (interactive)
  (kremvax--with-errors
    (kremvax--check-version)
    (setq kremvax--new-npub nil)
    (setq kremvax--new-key-file nil)
    (setq kremvax--profile (kremvax--read-profile))
    (let* ((home (kremvax--home-name))
           (old (get-buffer "*kremvax*"))
           (starting (or (not old)
                         (not (equal home (buffer-local-value 'kremvax--buffer-home old)))))
           (buffer (get-buffer-create "*kremvax*")))
      (with-current-buffer buffer
        (unless (derived-mode-p 'kremvax-groups-mode)
          (kremvax-groups-mode))
        (kremvax--groups-draw)
        (when starting
          (kremvax--groups-start)))
      (pop-to-buffer-same-window buffer)
      (when (and starting kremvax-sync-on-start)
        (kremvax-sync (and kremvax--new-npub
                           (format "Made your identity, %s; syncing"
                                   kremvax--new-npub)))))))

(defun kremvax--group-at-point ()
  "The name of the group on this line, or nil."
  (get-text-property (line-beginning-position) 'kremvax-group))

(defun kremvax-groups-next-unread ()
  "Go to the next group with posts you haven't read."
  (interactive nil kremvax-groups-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count 1)
    (message "No more groups with unread posts")))

(defun kremvax-groups-previous-unread ()
  "Go to the previous group with posts you haven't read."
  (interactive nil kremvax-groups-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count -1)
    (message "No earlier groups with unread posts")))

(defun kremvax--node-groups (nodes)
  "The names of the groups in NODES from `kremvax browse', and under them."
  (seq-mapcat (lambda (node)
                (append (and (alist-get 'own node) (list (alist-get 'group node)))
                        (kremvax--node-groups (alist-get 'children node))))
              nodes))

(defun kremvax--seen-groups (&optional all)
  "The groups seen so far that you don't follow, from `kremvax browse'.
With ALL, the groups you follow too."
  (let ((browse (kremvax--run "browse")))
    (seq-filter (lambda (name)
                  (and (equal name (kremvax--clean-line name))
                       (or all
                           (not (seq-contains-p (alist-get 'subscribed browse) name)))))
                (kremvax--node-groups (vconcat (alist-get 'groups browse)
                                               (alist-get 'other_clients browse))))))

(defun kremvax--read-group (prompt &optional all)
  "Read a group's name with PROMPT, completing from the groups seen.
The groups you follow are left out of the completions, unless ALL."
  (let ((name (string-trim (completing-read prompt (kremvax--with-errors
                                                     (kremvax--seen-groups all))))))
    (when (string-empty-p name)
      (user-error "No group given"))
    name))

(defun kremvax-subscribe (group)
  "Subscribe to GROUP, then sync to fetch its posts.
Interactively, read its name, completing from the groups seen so far."
  (interactive (list (kremvax--read-group "Subscribe to group: ")))
  (kremvax--with-errors
    (let ((result (kremvax--run "subscribe" group)))
      (if (not (alist-get 'changed result))
          (message "You already follow %s" group)
        (kremvax--refresh-all)
        (kremvax-sync (format "Subscribed to %s; syncing to fetch its posts" group))))))

(defun kremvax-unsubscribe (group)
  "Unsubscribe from GROUP, the group on this line, after asking."
  (interactive (list (or (kremvax--group-at-point)
                         (user-error "No group on this line")))
               kremvax-groups-mode)
  (let ((name (kremvax--clean-line group)))
    (when (y-or-n-p (format "Unsubscribe from %s? " name))
      (kremvax--with-errors
        (kremvax--run "unsubscribe" group)
        (kremvax--refresh-all)
        (message "Unsubscribed from %s" name)))))

;;;; People

(defun kremvax--person-name (person)
  "The name of PERSON, an object from `kremvax --json', cleaned."
  (or (kremvax--clean-line (alist-get 'name person))
      (kremvax--short-npub (or (alist-get 'npub person) ""))))

(defun kremvax--person-marks (person &optional short)
  "Return the trust mark of PERSON, as in the `kremvax' text output.
The marks are ✓ for someone you trust, ✓ via bob for someone you trust
through bob, ✗ for someone you don't trust, and ! for someone with the
name of a person you trust but another key.  Each mark has a tooltip.
If SHORT, leave out who you trust someone through: the tooltip says."
  (let ((name (kremvax--person-name person))
        (via (alist-get 'via person)))
    (string-join
     (delq nil
           (list
            (cond
             ((alist-get 'distrusted person)
              (propertize "✗" 'face 'kremvax-distrusted
                          'help-echo "You don't trust them: nobody's vouch counts for them"))
             ((not (seq-empty-p via))
              (propertize (if short
                              "✓"
                            (concat "✓ via " (kremvax--person-name (elt via (1- (length via))))))
                          'face 'kremvax-trusted
                          'help-echo (concat "Trusted through others: you → "
                                             (mapconcat #'kremvax--person-name via " → ")
                                             " → " name)))
             ((alist-get 'trusted person)
              (propertize "✓" 'face 'kremvax-trusted 'help-echo "You trust them")))
            (and (alist-get 'shares_trusted_name person)
                 (propertize "!" 'face 'kremvax-namesake
                             'help-echo (concat "Not the " name
                                                " you trust: the same name, another key")))))
     " ")))

(defun kremvax--name-in-text (person)
  "PERSON's name and how you stand with them, to go in a sentence.
The name is followed by ✓ if you trust them, directly or through
others, or ✗ if you don't trust them.  A copy of the name of someone
you trust is spelled out, since a lone ! would read as punctuation."
  (let ((name (kremvax--person-name person)))
    (concat (propertize name 'face 'kremvax-author)
            (cond ((alist-get 'distrusted person)
                   (propertize " ✗" 'face 'kremvax-distrusted))
                  ((alist-get 'trusted person)
                   (propertize " ✓" 'face 'kremvax-trusted)))
            (and (alist-get 'shares_trusted_name person)
                 (propertize (format " (not the %s you trust)" name)
                             'face 'kremvax-namesake)))))

(defun kremvax--mention-help (person)
  "The tooltip of a mention of PERSON: their key, and how you stand with them."
  (let ((name (kremvax--person-name person))
        (path (kremvax--trust-path person)))
    (concat (kremvax--who person)
            (cond ((alist-get 'distrusted person) ".  You don't trust them")
                  (path (format ".  Trusted through others: you → %s → %s" path name))
                  ((alist-get 'trusted person) ".  You trust them"))
            (and (alist-get 'shares_trusted_name person)
                 (format ".  Not the %s you trust: the same name, another key" name)))))

(defun kremvax--replace (body parts)
  "BODY, a post's text, with PARTS of it replaced.
Each part is a list: where it starts, where it ends, and the text to
put there.  Kremvax counts the characters of BODY as it was written,
so BODY must not be cleaned yet.  No two parts may overlap."
  (let ((pieces nil)
        (at 0))
    (pcase-dolist (`(,start ,end ,text)
                   (sort (copy-sequence parts) (lambda (a b) (< (car a) (car b)))))
      (push (substring body at start) pieces)
      (push text pieces)
      (setq at end))
    (push (substring body at) pieces)
    (apply #'concat (nreverse pieces))))

(defun kremvax--mention-parts (mentions)
  "MENTIONS, a post's, from `kremvax show', as parts for `kremvax--replace'.
Each link becomes the name of the person it mentions, whose property
`kremvax-mention' is the person."
  (mapcar (lambda (mention)
            (let ((person (alist-get 'person mention)))
              (list (alist-get 'start mention)
                    (alist-get 'end mention)
                    (propertize (concat (propertize "@" 'face 'kremvax-author)
                                        (kremvax--name-in-text person))
                                'kremvax-mention person
                                'help-echo (kremvax--mention-help person)))))
          mentions))

(defun kremvax--name-mentions (body mentions)
  "BODY with the links of MENTIONS replaced by the people's names."
  (kremvax--replace body (kremvax--mention-parts mentions)))

(defun kremvax--person-cell (person width &optional short)
  "Return PERSON's name and trust mark, cut or padded to WIDTH columns.
The name is cut first, so that the marks stay.  SHORT is as in
`kremvax--person-marks'."
  (let* ((marks (kremvax--person-marks person short))
         (room (if (string-empty-p marks) width (- width 1 (string-width marks))))
         (name (truncate-string-to-width (kremvax--person-name person)
                                         (max 6 room) nil nil "…")))
    (truncate-string-to-width (if (string-empty-p marks) name (concat name " " marks))
                              width nil ?\s "…")))

(defun kremvax--age (time &optional now)
  "How long before NOW, or now, TIME was, shortly: 5m, 3h, 2d or a date.
TIME and NOW are in Unix seconds."
  (let ((seconds (- (or now (float-time)) time)))
    (cond ((< seconds 60) "now")
          ((< seconds 3600) (format "%dm" (floor seconds 60)))
          ((< seconds 86400) (format "%dh" (floor seconds 3600)))
          ((< seconds (* 7 86400)) (format "%dd" (floor seconds 86400)))
          ((< seconds (* 300 86400)) (format-time-string "%b %e" time))
          (t (format-time-string "%Y-%m-%d" time)))))

;;;; Reading mode

(defun kremvax--read-reading-mode ()
  "Read a reading mode, saying which one is set now."
  (let ((now (kremvax--with-errors (alist-get 'mode (kremvax--run "reading-mode")))))
    (cadr (read-multiple-choice
           (format "People you don't know (now %s)" (kremvax--mode-words now))
           '((?e "everyone" "Show everyone's posts")
             (?c "collapse" "Fold each run of posts by people you don't know into one line")
             (?t "trusted" "Show only the people you trust, and the people they reply to"))))))

(defun kremvax-reading-mode (mode)
  "Set the reading MODE, which decides what you see of people you don't know.
MODE is \"everyone\", \"collapse\" or \"trusted\".  Every Kremvax buffer
redraws in the new mode."
  (interactive (list (kremvax--read-reading-mode)))
  (kremvax--with-errors
    (let* ((result (kremvax--run "reading-mode" mode))
           (words (kremvax--mode-words (alist-get 'mode result))))
      (kremvax--refresh-all)
      (if (alist-get 'changed result)
          (message "People you don't know: %s" words)
        (message "People you don't know were already %s" words)))))

;;;; Threads

(defconst kremvax--subject-width 40
  "The width of the subject column in thread lists.")

(defconst kremvax--author-width 34
  "The width of the author column in thread lists.")

(defvar-local kremvax--group nil
  "The group this thread list shows.")

(defvar-local kremvax--threads nil
  "What `kremvax threads' printed, for this thread list.")

(defvar-local kremvax--unfolded nil
  "The folded parts of this thread list that are open.
They are `strangers', the threads started by people you don't know,
and `muted', the threads you muted.")

(defvar-local kremvax--return-to nil
  "The Browse buffer, if this thread list was opened from it.
Quitting the thread list goes back there rather than to the groups.")

(defvar-keymap kremvax-threads-mode-map
  :doc "Keys in a Kremvax thread list."
  "RET" #'kremvax-threads-open
  "SPC" #'kremvax-threads-open
  "n" #'kremvax-threads-next-unread
  "p" #'kremvax-threads-previous-unread
  "N" #'kremvax-threads-next
  "P" #'kremvax-threads-previous
  "t" #'kremvax-trust-author
  "x" #'kremvax-distrust-author
  "m" #'kremvax-mute-author
  "M" #'kremvax-mute-thread
  "u" #'kremvax-threads-toggle-subscription
  "S" #'kremvax-scan-group
  "a" #'kremvax-post
  "/" #'kremvax-reading-mode
  "g" #'kremvax-sync
  "q" #'kremvax-threads-quit)

(define-derived-mode kremvax-threads-mode special-mode "Kremvax Threads"
  "Major mode for a Kremvax thread list, the threads in one group.
Each line is a thread: its subject, the person who started it with
their trust marks, its replies, and how long ago its last post was.
A dot marks threads with posts you haven't read.  Threads started by
people you don't know, and threads you muted, are folded at the end.

\\<kremvax-threads-mode-map>The keys for trust and mutes act on the thread on this line and the
person who started it: \\[kremvax-trust-author] trusts them, \\[kremvax-distrust-author] marks them as someone you
don't trust, \\[kremvax-mute-author] mutes them, and \\[kremvax-mute-thread] mutes the thread.  Pressed again,
each undoes what it did.  Every Kremvax buffer redraws after each.

\\[kremvax-post] starts a new thread in this group.

A sync brings only the new posts of the groups you follow, and the
replies to you.  In a group you don't follow, \\[kremvax-scan-group] scans your relays
for its new posts, and \\[kremvax-threads-toggle-subscription] subscribes to it.

\\{kremvax-threads-mode-map}"
  :interactive nil
  (setq-local kremvax--refresh #'kremvax--threads-draw)
  (setq-local revert-buffer-function (lambda (&rest _) (kremvax--threads-draw)))
  (setq-local mode-line-process '(:eval (kremvax--mode-line)))
  (setq-local header-line-format '(:eval (kremvax--threads-header)))
  (setq truncate-lines t))

(defun kremvax--threads-header ()
  "The header line of a thread list."
  (let ((mode (alist-get 'mode kremvax--threads)))
    (string-replace
     "%" "%%"
     (concat " "
             (string-join
              (delq nil
                    (list (kremvax--clean-line kremvax--group)
                          (and mode (concat "People you don't know: "
                                            (kremvax--mode-words mode)))
                          (if (alist-get 'subscribed kremvax--threads)
                              "subscribed"
                            "not subscribed")
                          (if (kremvax--syncing-p) "syncing..." kremvax--sync-status)))
              " · ")))))

(defun kremvax--thread-line (thread now)
  "The line for THREAD in a thread list, with ages counted back from NOW."
  (let ((unread (or (alist-get 'unread thread) 0))
        (hidden (or (alist-get 'hidden_replies thread) 0))
        (muted (or (alist-get 'muted_replies thread) 0)))
    (propertize
     (concat " "
             (if (> unread 0)
                 (propertize "●" 'face 'kremvax-unread
                             'help-echo (format "%d unread" unread))
               " ")
             " "
             (propertize (truncate-string-to-width
                          (or (kremvax--clean-line (alist-get 'subject thread)) "")
                          kremvax--subject-width nil ?\s "…")
                         'face (and (> unread 0) 'kremvax-unread))
             "  "
             (kremvax--person-cell (alist-get 'author thread) kremvax--author-width)
             (format "  %7d  %-6s" (or (alist-get 'replies thread) 0)
                     (kremvax--age (alist-get 'last_post_at thread) now))
             (propertize
              (concat (if (> hidden 0) (format "  +%d hidden" hidden) "")
                      (if (> muted 0) (format "  +%d muted" muted) "")
                      (pcase (alist-get 'muted thread)
                        ("thread" "  (you muted this thread)")
                        ("author" "  (you muted its author)")
                        (_ "")))
              'face 'kremvax-hidden)
             "\n")
     'kremvax-thread (alist-get 'id thread)
     'kremvax-unread-count unread)))

(defun kremvax--insert-fold (fold threads what now)
  "Insert the folded part FOLD of a thread list, holding THREADS.
WHAT says what they are, with %s for how many threads.  NOW is for
their ages."
  (when threads
    (let ((open (memq fold kremvax--unfolded)))
      (insert (propertize
               (concat " ── "
                       (format what (kremvax--count (length threads) "thread"))
                       ": RET"
                       (if open " hides " " shows ")
                       (if (cdr threads) "them" "it")
                       "\n")
               'face 'kremvax-hidden
               'kremvax-fold fold))
      (when open
        (dolist (thread threads)
          (insert (kremvax--thread-line thread now)))))))

(defun kremvax--threads-render ()
  "Draw this thread list again from what `kremvax threads' printed."
  (let* ((threads (append (alist-get 'threads kremvax--threads) nil))
         (muted (seq-filter (lambda (thread) (alist-get 'muted thread)) threads))
         (strangers (seq-filter (lambda (thread)
                                  (and (alist-get 'hidden thread)
                                       (not (alist-get 'muted thread))))
                                threads))
         (shown (seq-remove (lambda (thread)
                              (or (alist-get 'hidden thread) (alist-get 'muted thread)))
                            threads))
         (name (kremvax--clean-line kremvax--group))
         (now (float-time)))
    (kremvax--redraw
     'kremvax-thread
     (lambda ()
       (unless (alist-get 'subscribed kremvax--threads)
         (insert (propertize
                  (concat (format "You don't follow %s, so a sync doesn't bring its new posts.\n"
                                  name)
                          (substitute-command-keys
                           "\\<kremvax-threads-mode-map>\\[kremvax-scan-group] looks for them now, \\[kremvax-threads-toggle-subscription] subscribes.  Replies to you arrive either way.\n"))
                  'face 'kremvax-note)
                 "\n"))
       (cond
        (threads
         (insert (propertize
                  (concat "   "
                          (truncate-string-to-width "Subject" kremvax--subject-width nil ?\s)
                          "  "
                          (truncate-string-to-width "Started by" kremvax--author-width nil ?\s)
                          "  Replies  Last\n")
                  'face 'kremvax-hidden))
         (dolist (thread shown)
           (insert (kremvax--thread-line thread now)))
         (kremvax--insert-fold 'strangers strangers "%s from people you don't know" now)
         (kremvax--insert-fold 'muted muted "%s you muted" now))
        ((alist-get 'subscribed kremvax--threads)
         (insert (format "\nNo threads in %s yet.\n" name)))
        (t
         (insert (format "No threads seen in %s yet.\n" name))))))))

(defun kremvax--threads-draw ()
  "Redraw this thread list from the local store."
  (setq kremvax--threads (kremvax--run "threads" kremvax--group))
  (kremvax--threads-render))

(defun kremvax-threads (group)
  "Show the threads in GROUP, whether you follow it or not.
Interactively, read its name, completing from the groups seen so far."
  (interactive (list (kremvax--read-group "Look into group: " t)))
  (kremvax--with-errors
    (kremvax--check-version)
    (let* ((name (format "*kremvax: %s*" (kremvax--clean-line group)))
           (from (and (derived-mode-p 'kremvax-browse-mode) (current-buffer)))
           (old (get-buffer name))
           (buffer (get-buffer-create name)))
      (condition-case err
          (with-current-buffer buffer
            (unless (derived-mode-p 'kremvax-threads-mode)
              (kremvax-threads-mode))
            (setq kremvax--group group
                  kremvax--return-to from)
            (kremvax--threads-draw)
            (unless old
              (goto-char (point-min))
              (or (kremvax--next-line-where 'kremvax-unread-count 1)
                  (kremvax--next-line-where 'kremvax-thread 1))))
        (error
         (unless old
           (kill-buffer buffer))
         (signal (car err) (cdr err))))
      (pop-to-buffer-same-window buffer))))

(defun kremvax-groups-open ()
  "Show the threads in the group on this line, or Replies to you, or Likes."
  (interactive nil kremvax-groups-mode)
  (let ((line (line-beginning-position)))
    (cond ((get-text-property line 'kremvax-replies) (kremvax-replies))
          ((get-text-property line 'kremvax-likes) (kremvax-likes))
          (t (kremvax-threads (or (kremvax--group-at-point)
                                  (user-error "No group on this line")))))))

(defun kremvax-threads-open ()
  "Open the thread on this line, or open or close a folded part."
  (interactive nil kremvax-threads-mode)
  (let ((fold (get-text-property (line-beginning-position) 'kremvax-fold))
        (thread (get-text-property (line-beginning-position) 'kremvax-thread)))
    (cond
     (fold
      (setq kremvax--unfolded (if (memq fold kremvax--unfolded)
                                  (remq fold kremvax--unfolded)
                                (cons fold kremvax--unfolded)))
      (kremvax--threads-render))
     (thread (kremvax-thread-show thread))
     (t (user-error "No thread on this line")))))

(defun kremvax-threads-next-unread ()
  "Go to the next thread with posts you haven't read."
  (interactive nil kremvax-threads-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count 1)
    (message "No more threads with unread posts")))

(defun kremvax-threads-previous-unread ()
  "Go to the previous thread with posts you haven't read."
  (interactive nil kremvax-threads-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count -1)
    (message "No earlier threads with unread posts")))

(defun kremvax-threads-next ()
  "Go to the next thread."
  (interactive nil kremvax-threads-mode)
  (unless (kremvax--next-line-where 'kremvax-thread 1)
    (message "No more threads")))

(defun kremvax-threads-previous ()
  "Go to the previous thread."
  (interactive nil kremvax-threads-mode)
  (unless (kremvax--next-line-where 'kremvax-thread -1)
    (message "No earlier threads")))

(defun kremvax-threads-toggle-subscription ()
  "Subscribe to this thread list's group, or unsubscribe from it."
  (interactive nil kremvax-threads-mode)
  (if (alist-get 'subscribed kremvax--threads)
      (kremvax-unsubscribe kremvax--group)
    (kremvax-subscribe kremvax--group)))

(defun kremvax-scan-group ()
  "Scan your relays for the new posts of this group, in the background.
A sync does that for the groups you follow; this looks into the group
of this thread list or thread, and the groups under it, whether you
follow it or not.  The Kremvax buffers redraw when the scan ends."
  (interactive nil kremvax-threads-mode kremvax-thread-mode)
  (kremvax--with-errors
    (kremvax--check-version)
    (kremvax--scan (kremvax--group-here))))

(defun kremvax-threads-quit ()
  "Close this thread list and go back to the groups, as Gnus does.
A thread list opened from Browse goes back to Browse."
  (interactive nil kremvax-threads-mode)
  (let ((back (if (buffer-live-p kremvax--return-to)
                  kremvax--return-to
                (get-buffer "*kremvax*"))))
    (quit-window t)
    (when back
      (switch-to-buffer back))))

;;;; A thread

(defvar-local kremvax--thread-id nil
  "The id of the thread this buffer shows, its first post.")

(defvar-local kremvax--show nil
  "What `kremvax show' printed, for this thread buffer.")

(defvar-local kremvax--new-posts nil
  "The ids of the posts that were unread when this thread was opened.
`kremvax show' marks a thread read, so the posts it reports as unread
are remembered here, and stay new when the thread is drawn again.")

(defvar-local kremvax--expanded nil
  "The folded lines of this thread that are open.
Each is (run . ID) for a run of hidden posts whose first post is ID,
or (muted . ID) for the post ID of someone you muted, or (older ID . N)
for the older quote N of the post ID, counting from 0.  The first two
are kept apart, since the first post of a run can become a muted post.")

(defvar-local kremvax--all nil
  "Whether this thread shows every post, whatever the reading mode.")

(defvar-local kremvax--next-group nil
  "The group \\<kremvax-thread-mode-map>\\[kremvax-thread-scroll] goes on to, once this group has nothing unread.
It is the symbol `replies' for Replies to you, which counts as the
first group.")

(defvar-local kremvax--reply nil
  "The id of the reply this thread was opened at, from Replies to you.
It is nil for a thread opened from anywhere else.")

(defvar-local kremvax--liked nil
  "Whether this thread was opened from Likes.")

(defvar-local kremvax--waiting 0
  "How many new posts of this thread a quiet sync brought.
They aren't shown, since that would mark them read.")

(defvar-local kremvax--followed nil
  "Whether you follow the group of this thread.")

(defvar-local kremvax--tree nil
  "Whether this thread is shown as a tree, above one of its posts.")

(defvar-local kremvax--shown nil
  "The id of the post shown below the tree of this thread, if any.
In the buffer of that post, it is the id too.")

(defvar-local kremvax--thread-buffer nil
  "The buffer of the thread, in the buffer of the post below its tree.")

(defvar-local kremvax--read-here nil
  "Whether posts were read in this tree that the lists count as unread.")

(defmacro kremvax--in-thread (&rest body)
  "Run BODY in the buffer of the thread.
In the window of the post below a tree, that is with the window of
the tree selected, and point there on the line of the post."
  (declare (indent 0) (debug t))
  `(kremvax--call-in-thread (lambda () ,@body)))

(defvar-keymap kremvax-thread-mode-map
  :doc "Keys in a Kremvax thread."
  "RET" #'kremvax-thread-toggle
  "SPC" #'kremvax-thread-scroll
  "S-SPC" #'kremvax-thread-scroll-back
  "DEL" #'kremvax-thread-scroll-back
  "T" #'kremvax-thread-toggle-tree
  "n" #'kremvax-thread-next-new
  "p" #'kremvax-thread-previous-new
  "N" #'kremvax-thread-next-post
  "P" #'kremvax-thread-previous-post
  "^" #'kremvax-thread-parent
  "A" #'kremvax-thread-toggle-all
  "t" #'kremvax-trust-author
  "x" #'kremvax-distrust-author
  "m" #'kremvax-mute-author
  "M" #'kremvax-mute-thread
  "f" #'kremvax-reply
  "r" #'kremvax-reply
  "F" #'kremvax-reply-with-quote
  "R" #'kremvax-reply-with-quote
  "a" #'kremvax-post
  "l" #'kremvax-like-post
  "L" #'kremvax-who-likes
  "C" #'kremvax-delete-post
  "w" #'kremvax-thread-copy-id
  "W" #'kremvax-thread-copy-npub
  "S" #'kremvax-scan-group
  "/" #'kremvax-reading-mode
  "g" #'kremvax-sync
  "q" #'kremvax-thread-quit)

(define-derived-mode kremvax-thread-mode special-mode "Kremvax Thread"
  "Major mode for a Kremvax thread, laid out by the reading mode.
Posts that were unread when the thread opened say new.  A run of
posts by people you don't know may be folded into one line, and a
muted person's post is one line too: \\<kremvax-thread-mode-map>\\[kremvax-thread-toggle] shows them.

What a post quotes from the post it answers shows in full.  Older
quotes inside that one fold away when they are long, and \\[kremvax-thread-toggle]
anywhere in the post shows them, or folds them again.  With several in
one post, \\[kremvax-thread-toggle] on the line of one acts on that one only.  Clicking on
what is folded works too.

\\[kremvax-thread-toggle-tree] switches between all the posts and a tree, with one line for each
post, above the post you are reading.  Threads you open later show the
same way.  In the tree:

- The keys that go to a post show it below, and so do \\[kremvax-thread-toggle] and a
  click on its line.  Moving point in other ways shows nothing.
- Only the post you see is marked read.  A dot marks the new ones.
- \\[kremvax-thread-scroll] scrolls the post, then goes to the next new one.
- \\[kremvax-thread-toggle] on the post shown opens its older quotes.
- The keys work in the window of the post too.

The keys for trust and mutes act on the post at point and its author:
\\[kremvax-trust-author] trusts them, \\[kremvax-distrust-author] marks them as someone you don't trust, \\[kremvax-mute-author] mutes
them, and \\[kremvax-mute-thread] mutes the whole thread.  Pressed again, each undoes what it
did.  Every Kremvax buffer redraws after each, and point stays on the
post.

To write, as in Gnus: f or r replies to the post at point, F or R
replies quoting it, and \\[kremvax-post] starts a new thread in this group.  Your
post shows at once, and says not sent yet until a sync sends it.
\\[kremvax-delete-post] deletes your own post at point, after asking, as Gnus
cancels an article.

A heart after a post's date says how many people like it, and is
filled if you do.  \\[kremvax-like-post] likes the post at point, or takes your like
back, and \\[kremvax-who-likes] says who likes it.  Likes are public.  Those of people
you muted, or whose posts the reading mode hides, don't count.

Someone a post mentions shows as @ and their name, with ✓ if you
trust them.  \\[kremvax-thread-copy-npub] on a mention copies that person's npub, and
anywhere else in the post, its author's.

In a group you don't follow, a reply to you or a mention of you
arrives with the posts above it, and nothing below.  \\[kremvax-scan-group] scans your
relays for the rest.

\\{kremvax-thread-mode-map}"
  :interactive nil
  (setq-local kremvax--refresh #'kremvax--thread-draw)
  (setq-local revert-buffer-function (lambda (&rest _) (kremvax--thread-draw 'always)))
  (setq-local mode-line-process '(:eval (kremvax--mode-line)))
  (setq-local header-line-format '(:eval (kremvax--thread-header)))
  (add-hook 'kill-buffer-hook #'kremvax--close-post nil t)
  (kremvax--thread-layout))

(defun kremvax--thread-layout ()
  "Have this buffer wrap long lines, or cut them if it is a tree."
  (visual-line-mode (if kremvax--tree -1 1))
  ;; After it, since turning it off puts back the value from before.
  (setq truncate-lines kremvax--tree))

(defun kremvax--left-out ()
  "Count the posts of this thread that the reading mode left out."
  (let ((drawn (make-hash-table)))
    (seq-doseq (line (alist-get 'lines kremvax--show))
      (if (alist-get 'post line)
          (puthash (alist-get 'post line) t drawn)
        (seq-doseq (index (alist-get 'hidden line))
          (puthash index t drawn))))
    (- (length (alist-get 'posts kremvax--show)) (hash-table-count drawn))))

(defun kremvax--thread-header ()
  "The header line of a thread."
  (let ((left-out (kremvax--left-out))
        (mode (alist-get 'mode kremvax--show)))
    (string-replace
     "%" "%%"
     (concat " "
             (string-join
              (delq nil
                    (list (and kremvax--tree
                               (kremvax--clean-line (alist-get 'subject kremvax--show)))
                          (kremvax--clean-line (alist-get 'group kremvax--show))
                          ;; Early, so that a narrow window doesn't cut it off.
                          (and (> kremvax--waiting 0)
                               (concat (kremvax--count kremvax--waiting "new post") " here: "
                                       (substitute-command-keys
                                        "\\<kremvax-thread-mode-map>\\[kremvax-sync]")
                                       (if (= kremvax--waiting 1) " shows it" " shows them")))
                          (and mode (concat "People you don't know: "
                                            (kremvax--mode-words mode)))
                          (cond (kremvax--all
                                 (substitute-command-keys
                                  "everything shown: \\<kremvax-thread-mode-map>\\[kremvax-thread-toggle-all] goes back"))
                                ((> left-out 0)
                                 (concat (kremvax--count left-out "post")
                                         " from people you don't know left out: "
                                         (substitute-command-keys
                                          "\\<kremvax-thread-mode-map>\\[kremvax-thread-toggle-all] shows them"))))
                          (pcase (alist-get 'muted kremvax--show)
                            ("thread" "you muted this thread")
                            ("author" "you muted its author"))
                          (if (kremvax--syncing-p) "syncing..." kremvax--sync-status)))
              " · ")))))

(defun kremvax--changed-subjects ()
  "The posts of this thread that change its subject, with their subjects.
Return a hash table from post id to the new subject."
  (let ((subjects (make-hash-table :test #'equal))
        (changed (make-hash-table :test #'equal))
        (root (alist-get 'subject kremvax--show)))
    (seq-doseq (post (alist-get 'posts kremvax--show))
      (let* ((id (alist-get 'id post))
             (parent (alist-get 'parent post))
             (inherited (or (and parent (gethash parent subjects)) root))
             (own (alist-get 'subject post)))
        (puthash id (or own inherited) subjects)
        (when (and own (not (equal own inherited)))
          (puthash id own changed))))
    changed))

(defvar-keymap kremvax--fold-map
  :doc "What a click does on text that opens or folds something in a thread.
With `follow-link', \\`mouse-1' does what \\`mouse-2' does here."
  "<mouse-2>" #'kremvax-thread-click)

(defun kremvax--fold-button (text face)
  "TEXT in FACE, to click on for what \\<kremvax-thread-mode-map>\\[kremvax-thread-toggle] does on its line."
  (propertize text 'face face
              'mouse-face 'highlight
              'follow-link t
              'keymap kremvax--fold-map))

(defun kremvax--number-lines (id body)
  "BODY, the text of the post ID, with the property `kremvax-line' on its lines.
It is ID and the number of the line.  A line can then be found again
after an older quote above it was opened or folded."
  (let ((number 0))
    (mapconcat (lambda (line)
                 (setq number (1+ number))
                 (propertize line 'kremvax-line (cons id number)))
               (string-lines body nil t)
               "")))

(defun kremvax--spread (property line)
  "Give all of LINE the value that PROPERTY has somewhere in it, if any."
  (when-let* ((at (text-property-not-all 0 (length line) property nil line)))
    (put-text-property 0 (length line) property
                       (get-text-property at property line) line))
  line)

(defun kremvax--older-quote-keys (post)
  "The older quotes of POST, as they are in `kremvax--expanded' when open."
  (seq-map-indexed (lambda (_ n) (cons 'older (cons (alist-get 'id post) n)))
                   (alist-get 'older_quotes post)))

(defun kremvax--older-quote-part (body start end key)
  "The part of BODY for the older quote KEY, for `kremvax--replace'.
Kremvax says to replace BODY from START to END with a button.  If the
quote is open, the button goes before it."
  (let* ((open (member key kremvax--expanded))
         (button (propertize
                  (kremvax--fold-button
                   (format "(older quotes: RET %s them)" (if open "hides" "shows"))
                   'kremvax-hidden)
                  'kremvax-toggle key))
         ;; START is the end of the line that says whose words these
         ;; are.  Without such a line, it is where the quote starts,
         ;; and the button needs a line of its own above an open one.
         (own-line (eq (string-match-p " *>" body start) start)))
    (list start
          (if open start end)
          (cond ((not own-line) (concat " " button))
                ((not open) button)
                (t (concat button "\n"
                           ;; The marks of the quotes around it.
                           (car (last (split-string (substring body 0 start) "\n")))))))))

(defun kremvax--post-text (post)
  "The text of POST, to be drawn.
Its older quotes are folded, except those open in `kremvax--expanded',
and the people it mentions are shown by name.  The property
`kremvax-toggle' of an older quote's lines is its key there."
  (let ((body (alist-get 'body post))
        (mentions (append (alist-get 'mentions post) nil))
        (parts nil))
    (when body
      (setq body (kremvax--number-lines (alist-get 'id post) body))
      (seq-mapn
       (lambda (quote key)
         (let ((start (alist-get 'start quote))
               (end (alist-get 'end quote)))
           (put-text-property start end 'kremvax-toggle key body)
           (unless (member key kremvax--expanded)
             (setq mentions (seq-remove (lambda (mention)
                                          (< start (alist-get 'start mention) end))
                                        mentions)))
           (push (kremvax--older-quote-part body start end key) parts)))
       (alist-get 'older_quotes post)
       (kremvax--older-quote-keys post)))
    (kremvax--body-text
     (and body (kremvax--replace body (append parts (kremvax--mention-parts mentions)))))))

(defun kremvax--body-text (text)
  "TEXT, a post's, cleaned and with faces for quotes and code.
A null TEXT is a deleted post."
  (if (null text)
      (propertize "(deleted)" 'face 'kremvax-hidden)
    (let ((fenced nil))
      (mapconcat
       (lambda (line)
         (kremvax--spread 'kremvax-line line)
         (kremvax--spread 'kremvax-toggle line)
         (cond
          ((string-match-p "\\`[ \t]*```" line)
           (setq fenced (not fenced))
           (propertize line 'face 'kremvax-hidden))
          (fenced (propertize line 'face 'kremvax-code))
          ((string-prefix-p ">" line)
           ;; Under the faces of the people it mentions.
           (add-face-text-property 0 (length line) 'kremvax-quote t line)
           line)
          (t (let ((start 0))
               (while (string-match "`[^`\n]+`" line start)
                 (add-face-text-property (match-beginning 0) (match-end 0)
                                         'kremvax-code nil line)
                 (setq start (match-end 0))))
             line)))
       (string-lines (string-trim-right (kremvax--clean text)) nil t)
       ""))))

(defun kremvax--indent (depth &optional more)
  "Spaces for a post at DEPTH, and MORE columns."
  (make-string (+ (* depth kremvax-indent) (or more 0)) ?\s))

(defun kremvax--likes-left-out (likes)
  "The people whose likes don't count in LIKES, in words, or nil if none."
  (let ((hidden (or (alist-get 'hidden likes) 0))
        (muted (or (alist-get 'muted likes) 0)))
    (and (> (+ hidden muted) 0)
         (string-join
          (delq nil
                (list (pcase hidden
                        (0 nil)
                        (1 "1 from someone you don't know")
                        (_ (format "%d from people you don't know" hidden)))
                      (pcase muted
                        (0 nil)
                        (1 "1 from someone you muted")
                        (_ (format "%d from people you muted" muted)))))
          " and "))))

(defun kremvax--likers (likes)
  "The names of the people in LIKES, \"You\" first if you are one.
Kremvax gives at most ten.  Someone with no name is left out: in a
crowd of new keys, there are only keys."
  (let ((people (append (alist-get 'people likes) nil)))
    (append (and (alist-get 'mine likes) (list "You"))
            (mapcar #'kremvax--name-in-text
                    (seq-remove (lambda (person)
                                  (equal (kremvax--person-name person)
                                         (kremvax--short-npub (alist-get 'npub person))))
                                (if (alist-get 'mine likes) (cdr people) people))))))

(defun kremvax--likes-text (post)
  "Who likes POST, and whose likes don't count, in words."
  (let* ((likes (alist-get 'likes post))
         (count (or (alist-get 'count likes) 0))
         (names (kremvax--likers likes))
         (others (- count (length names)))
         (left-out (kremvax--likes-left-out likes))
         ;; Kremvax fetches the likes of your own posts in any group.
         (missing (not (or kremvax--followed (alist-get 'mine post)))))
    (string-join
     (delq nil
           (list
            (cond (names
                   (concat (kremvax--and-list
                            (append names
                                    (pcase others
                                      ((pred (> 1)) nil)
                                      (1 '("1 other"))
                                      (_ (list (format "%d others" others))))))
                           (if (or (> count 1) (alist-get 'mine likes))
                               " like this"
                             " likes this")))
                  ((= count 1) "1 person likes this")
                  ((> count 1) (format "%d people like this" count))
                  (left-out "No likes that count")
                  (missing "No likes here yet")
                  (t "No likes yet"))
            (and left-out (concat "Not counted: " left-out))
            (and missing
                 (format "You don't follow %s, so other people's likes aren't fetched"
                         (kremvax--clean-line (alist-get 'group kremvax--show))))))
     ".  ")))

(defun kremvax--heart (post)
  "The end of POST's first line: a heart, and how many people like it.
It is filled if you like it, and empty text if nobody's like counts."
  (let* ((likes (alist-get 'likes post))
         (count (or (alist-get 'count likes) 0))
         (mine (alist-get 'mine likes)))
    (if (= count 0)
        ""
      (concat (propertize " · " 'face 'kremvax-hidden)
              (propertize (format "%s %d" (if mine "♥" "♡") count)
                          'face (if mine 'kremvax-liked 'kremvax-hidden)
                          'help-echo (kremvax--likes-text post))))))

(defun kremvax--insert-post (post depth changed &optional toggle)
  "Insert POST in full, at DEPTH.
CHANGED holds the subjects of the posts that change the subject.
TOGGLE, if non-nil, is the note for a muted post that can fold again."
  (let* ((id (alist-get 'id post))
         (author (alist-get 'author post))
         (new (and (member id kremvax--new-posts) t))
         (marks (kremvax--person-marks author))
         (subject (gethash id changed))
         (start (point)))
    (insert (propertize (kremvax--person-name author) 'face 'kremvax-author)
            (if (string-empty-p marks) "" (concat " " marks))
            (propertize (concat " · " (format-time-string
                                       "%Y-%m-%d %H:%M" (alist-get 'created_at post)))
                        'face 'kremvax-hidden)
            (if new (concat " · " (propertize "new" 'face 'kremvax-new)) "")
            (if (alist-get 'shares_trusted_name author)
                (propertize (concat " · not the " (kremvax--person-name author)
                                    " you trust")
                            'face 'kremvax-namesake)
              "")
            (if (alist-get 'pending post)
                (propertize " · not sent yet" 'face 'kremvax-hidden) "")
            (if (alist-get 'missing_parent post)
                (propertize " · a reply to a post not stored" 'face 'kremvax-hidden) "")
            (kremvax--heart post)
            (or toggle "")
            "\n")
    (add-text-properties start (point)
                         (list 'kremvax-post-start id
                               'kremvax-new-start new
                               'kremvax-toggle (and toggle (cons 'muted id))
                               'line-prefix (kremvax--indent depth)
                               'wrap-prefix (kremvax--indent depth)))
    (let ((body-start (point)))
      (when subject
        (insert (propertize (concat "Subject: " (kremvax--clean-line subject))
                            'face 'kremvax-subject)
                "\n"))
      (insert (kremvax--post-text post) "\n\n")
      (add-text-properties body-start (point)
                           (list 'line-prefix (kremvax--indent depth 2)
                                 'wrap-prefix (kremvax--indent depth 2))))
    (put-text-property start (point) 'kremvax-post id)))

(defun kremvax--insert-folded (text key depth &optional post)
  "Insert TEXT as a folded line at DEPTH, which RET opens by KEY.
POST is the id of the post it stands for, if it stands for one."
  (insert (kremvax--fold-button text 'kremvax-hidden) "\n\n")
  (add-text-properties (- (point) (length text) 2) (point)
                       (list 'kremvax-toggle key
                             'kremvax-post post
                             'line-prefix (kremvax--indent depth)
                             'wrap-prefix (kremvax--indent depth 1))))

(defun kremvax--run-key (run)
  "The key in `kremvax--expanded' of RUN, a run of hidden posts."
  (cons 'run (alist-get 'id (aref (alist-get 'posts kremvax--show) (aref run 0)))))

(defun kremvax--insert-line (line posts changed)
  "Insert LINE, from the `lines' of `kremvax show', with its POSTS.
CHANGED holds the subjects of the posts that change the subject."
  (let ((index (alist-get 'post line))
        (run (alist-get 'hidden line))
        (depth (or (alist-get 'depth line) 0)))
    (cond
     (index
      (let* ((post (aref posts index))
             (id (alist-get 'id post)))
        (cond
         ((not (alist-get 'muted post))
          (kremvax--insert-post post depth changed))
         ((member (cons 'muted id) kremvax--expanded)
          (kremvax--insert-post post depth changed
                                (concat (propertize " · " 'face 'kremvax-muted)
                                        (kremvax--fold-button "muted: RET hides it"
                                                              'kremvax-muted))))
         (t
          (kremvax--insert-folded
           (concat (kremvax--person-name (alist-get 'author post)) " · muted: RET shows it")
           (cons 'muted id) depth id)))))
     (run
      (let* ((key (kremvax--run-key run))
             (open (member key kremvax--expanded))
             (many (> (length run) 1)))
        (kremvax--insert-folded
         (format "(%s from people you don't know: RET %s)"
                 (kremvax--count (length run) "post")
                 (concat (if open "hides " "shows ") (if many "them" "it")))
         key depth)
        (when open
          (seq-doseq (index run)
            (kremvax--insert-post (aref posts index)
                                  (or (alist-get 'depth (aref posts index)) 0)
                                  changed))))))))

(defun kremvax--not-followed-note ()
  "What to say below a thread in a group you don't follow, or nil."
  (unless kremvax--followed
    (propertize
     (concat (format "You don't follow %s, so later posts may be missing: "
                     (kremvax--clean-line (alist-get 'group kremvax--show)))
             (substitute-command-keys
              "\\<kremvax-thread-mode-map>\\[kremvax-scan-group] looks for them\n"))
     'face 'kremvax-note)))

(defun kremvax--thread-render ()
  "Draw this thread again from what `kremvax show' printed.
From the post below a tree, that draws both."
  (cond ((buffer-live-p kremvax--thread-buffer)
         (with-current-buffer kremvax--thread-buffer
           (kremvax--thread-render)))
        (kremvax--tree (kremvax--tree-render))
        (t (kremvax--posts-render))))

(defun kremvax--posts-render ()
  "Draw all the posts of this thread again, one after another."
  (let ((posts (alist-get 'posts kremvax--show))
        (changed (kremvax--changed-subjects)))
    (kremvax--redraw
     ;; A line may be gone, in an older quote that was folded.  Then it
     ;; is the line of the quote's button.
     '(kremvax-line kremvax-toggle kremvax-post)
     (lambda ()
       (insert (propertize (or (kremvax--clean-line (alist-get 'subject kremvax--show)) "")
                           'face 'kremvax-subject)
               "\n\n")
       (if kremvax--all
           (seq-doseq (post posts)
             (kremvax--insert-post post (or (alist-get 'depth post) 0) changed))
         (seq-doseq (line (alist-get 'lines kremvax--show))
           (kremvax--insert-line line posts changed)))
       (goto-address-fontify (point-min) (point-max))
       (insert (or (kremvax--not-followed-note) ""))))))

(defun kremvax--followed-p (group)
  "Whether you follow GROUP.
The groups buffer knows, if there is one for the home in use: it is
redrawn after every change, and before a thread."
  (let* ((buffer (get-buffer "*kremvax*"))
         (data (if (and buffer
                        (equal (kremvax--home-name)
                               (buffer-local-value 'kremvax--buffer-home buffer)))
                   (buffer-local-value 'kremvax--groups buffer)
                 (kremvax--run "groups"))))
    (and (seq-find (lambda (entry) (equal (alist-get 'group entry) group))
                   (alist-get 'groups data))
         t)))

(defun kremvax--thread-take (data)
  "Show DATA, what `kremvax show' printed, keeping the posts that were new."
  (seq-doseq (post (alist-get 'posts data))
    (when (and (alist-get 'unread post)
               (not (member (alist-get 'id post) kremvax--new-posts)))
      (push (alist-get 'id post) kremvax--new-posts)))
  (setq kremvax--show data)
  (setq kremvax--waiting 0)
  (setq kremvax--followed (kremvax--followed-p (alist-get 'group data)))
  (kremvax--thread-render)
  (when (and kremvax--tree kremvax--shown (not (kremvax--post-by-id kremvax--shown)))
    (kremvax--tree-shown-gone)))

(defun kremvax--thread-draw (&optional how)
  "Read this thread again and redraw it, which can mark it read.
Return `read' if that marked new posts read.  A tree marks only the
post below it, so this marks nothing there.

All the posts together are read only if the thread is in a window, or
if HOW is `always'.  If it isn't, or if HOW is `quiet', nothing is
marked: it is redrawn if it has no new posts, and otherwise left as
it is, and its header line counts them."
  (if (and (not kremvax--tree)
           (or (eq how 'always)
               (and (not (eq how 'quiet))
                    (get-buffer-window (current-buffer) t))))
      (let ((data (kremvax--run "show" kremvax--thread-id)))
        (kremvax--thread-take data)
        (and (seq-some (lambda (post) (alist-get 'unread post))
                       (alist-get 'posts data))
             'read))
    (let* ((data (kremvax--run "show" kremvax--thread-id "--peek"))
           (unread (seq-count (lambda (post) (alist-get 'unread post))
                              (alist-get 'posts data))))
      (if (or kremvax--tree (= unread 0))
          (kremvax--thread-take data)
        (setq kremvax--waiting unread)
        (force-mode-line-update t))
      nil)))

(defun kremvax--thread-show-waiting ()
  "Show the new posts that the open thread is waiting to show.
That marks them read, so the other buffers are redrawn after it."
  (let ((buffer (get-buffer "*kremvax thread*")))
    (when (and buffer
               (> (buffer-local-value 'kremvax--waiting buffer) 0)
               (get-buffer-window buffer t))
      (with-current-buffer buffer
        (kremvax--with-errors
          (kremvax--thread-draw)))
      (kremvax--refresh-all buffer))))

(defun kremvax--threads-buffer (group)
  "The thread list of GROUP, if there is one."
  (get-buffer (format "*kremvax: %s*" (kremvax--clean-line group))))

(defun kremvax--list-behind ()
  "The list that this thread was opened from, if it is still there."
  (cond (kremvax--reply (get-buffer "*kremvax replies*"))
        (kremvax--liked (get-buffer "*kremvax likes*"))
        (t (kremvax--threads-buffer (alist-get 'group kremvax--show)))))

(defun kremvax--point-at (buffer property value)
  "Put point in BUFFER, if there is one, on the line whose PROPERTY is VALUE.
Windows that go back to BUFFER later go back to that line too."
  (when buffer
    (with-current-buffer buffer
      (let ((place (kremvax--line-with property value)))
        (when place
          (goto-char place)
          (dolist (marker (kremvax--saved-points))
            (set-marker marker place)))))))

(defun kremvax--show-whole-post ()
  "Scroll this window, if need be, to show all of the post at point.
A few lines above it stay in view."
  (let ((end (next-single-property-change (point) 'kremvax-post nil (point-max))))
    (unless (and (pos-visible-in-window-p (point))
                 (pos-visible-in-window-p (max (point) (- end 2))))
      (recenter (min 5 (/ (window-body-height) 4))))))

(defun kremvax-thread-show (id &optional from)
  "Show the thread that the post ID is in, and mark it read.
If `kremvax-thread-view' is `tree', show it as a tree, and mark only
the post below that read.

Point goes to the first new post.  FROM, from a program, is the list
that the post was chosen in, and then point goes to the post.  If it
is `replies', Replies to you, \\<kremvax-thread-mode-map>\\[kremvax-thread-scroll] at the end goes on to the next reply,
and if it is `likes', to what you haven't read."
  (interactive (list (string-trim (read-string "Post id: "))))
  (kremvax--with-errors
    (kremvax--check-version)
    (let* ((tree (eq kremvax-thread-view 'tree))
           (data (apply #'kremvax--run "show" id (and tree '("--peek"))))
           (buffer (get-buffer-create "*kremvax thread*"))
           (place nil))
      (kremvax--leave-post)
      (with-current-buffer buffer
        (unless (derived-mode-p 'kremvax-thread-mode)
          (kremvax-thread-mode))
        (unless (equal (alist-get 'id data) kremvax--thread-id)
          (setq kremvax--thread-id (alist-get 'id data)
                kremvax--new-posts nil
                kremvax--expanded nil
                kremvax--all nil
                kremvax--shown nil)
          ;; So that it isn't scrolled to where the last thread was.
          (let ((inhibit-read-only t))
            (erase-buffer)))
        (unless (eq tree kremvax--tree)
          (kremvax--set-tree tree))
        (setq kremvax--next-group nil
              kremvax--reply (and (eq from 'replies) id)
              kremvax--liked (eq from 'likes))
        (kremvax--thread-take data)
        (unless tree
          (setq place (and from (kremvax--line-with 'kremvax-post-start id)))
          (goto-char (or place (point-min)))
          (unless place
            (kremvax--next-line-where 'kremvax-new-start 1))))
      (kremvax--point-at (kremvax--threads-buffer (alist-get 'group data))
                         'kremvax-thread (alist-get 'id data))
      (when (eq from 'replies)
        (kremvax--point-at (get-buffer "*kremvax replies*") 'kremvax-reply id))
      (pop-to-buffer-same-window buffer)
      (when place
        (kremvax--show-whole-post))
      (when tree
        (kremvax--tree-start (and from id)))
      (setq kremvax--read-here nil)
      (kremvax--refresh-all buffer))))

(defun kremvax-thread-quit ()
  "Close this thread and go back.
A tree and the post below it close together."
  (interactive nil kremvax-thread-mode)
  (if (or kremvax--tree (buffer-live-p kremvax--thread-buffer))
      (kremvax--tree-quit)
    (quit-window t)))

(defun kremvax--toggle (keys)
  "Open what KEYS stand for in `kremvax--expanded', or fold it if all is open."
  (with-current-buffer (or kremvax--thread-buffer (current-buffer))
    (setq kremvax--expanded
          (if (seq-every-p (lambda (key) (member key kremvax--expanded)) keys)
              (seq-difference kremvax--expanded keys)
            (seq-union kremvax--expanded keys)))
    (kremvax--thread-render)))

(defun kremvax-thread-toggle ()
  "Show what is folded on this line, or fold it again.
That is a run of posts, a muted post, or an older quote.  Anywhere
else in a post, show all of its older quotes, or fold them if they all
show.

In a tree, show the post on this line below, or do that to the post if
it is there already."
  (interactive nil kremvax-thread-mode)
  (let* ((here (get-text-property (line-beginning-position) 'kremvax-toggle))
         (post (kremvax--post-at-point))
         (id (alist-get 'id post))
         (keys (if here (list here) (kremvax--older-quote-keys post))))
    (cond
     ((and kremvax--tree post (not (kremvax--shown-p id)))
      (when here
        (setq kremvax--expanded (seq-union kremvax--expanded keys)))
      (kremvax--tree-show id))
     (keys (kremvax--toggle keys))
     ((and kremvax--tree post)
      (message "This post is shown below"))
     (t (user-error "Nothing is folded here")))))

(defun kremvax-thread-click (event)
  "Show what is folded where you click, or fold it again.
EVENT is the click."
  (interactive "e" kremvax-thread-mode)
  (mouse-set-point event)
  (kremvax-thread-toggle))

(defun kremvax-thread-toggle-all ()
  "Show every post in this thread, or go back to the reading mode."
  (interactive nil kremvax-thread-mode)
  (kremvax--in-thread
    (setq kremvax--all (not kremvax--all))
    (kremvax--thread-render)
    (force-mode-line-update)))

(defun kremvax--thread-move (property direction none)
  "Go DIRECTION, 1 or -1, to the next line of the thread with PROPERTY.
In a tree, show the post there below.  If there is no such line, say
NONE."
  (kremvax--in-thread
    (cond ((not (kremvax--next-line-where property direction))
           (message "%s" none))
          (kremvax--tree
           (kremvax--tree-show (alist-get 'id (kremvax--post-at-point)))))))

(defun kremvax-thread-next-new ()
  "Go to the next post that was new.
In a tree, that is the next one you haven't read."
  (interactive nil kremvax-thread-mode)
  (kremvax--thread-move 'kremvax-new-start 1 "No more new posts"))

(defun kremvax-thread-previous-new ()
  "Go to the previous post that was new.
In a tree, that is the previous one you haven't read."
  (interactive nil kremvax-thread-mode)
  (kremvax--thread-move 'kremvax-new-start -1 "No earlier new posts"))

(defun kremvax-thread-next-post ()
  "Go to the next post."
  (interactive nil kremvax-thread-mode)
  (kremvax--thread-move 'kremvax-post-start 1 "No more posts"))

(defun kremvax-thread-previous-post ()
  "Go to the previous post."
  (interactive nil kremvax-thread-mode)
  (kremvax--thread-move 'kremvax-post-start -1 "No earlier posts"))

(defun kremvax--post-by-id (id)
  "The post ID of this thread, from what `kremvax show' printed, or nil."
  (and id (seq-find (lambda (post) (equal (alist-get 'id post) id))
                    (alist-get 'posts kremvax--show))))

(defun kremvax--post-at-point ()
  "The post at point, from what `kremvax show' printed, or nil.
In the window of the post below a tree, that is always the post."
  (kremvax--post-by-id (or (get-text-property (point) 'kremvax-post)
                           (and kremvax--thread-buffer kremvax--shown))))

(defun kremvax-thread-parent ()
  "Go to the post that the post at point replies to.
In a tree, show it below."
  (interactive nil kremvax-thread-mode)
  (kremvax--in-thread
    (let* ((post (or (kremvax--post-at-point) (user-error "No post here")))
           (parent (or (alist-get 'parent post)
                       (user-error "This is the first post")))
           (place (or (kremvax--line-with 'kremvax-post parent)
                      (user-error "Its parent is folded away: RET on the folded line shows it"))))
      (goto-char place)
      (when kremvax--tree
        (kremvax--tree-show parent)))))

(defun kremvax-thread-copy-id ()
  "Copy the full id of the post at point."
  (interactive nil kremvax-thread-mode)
  (let ((id (alist-get 'id (or (kremvax--post-at-point) (user-error "No post here")))))
    (kill-new id)
    (message "Copied the post's id, %s" id)))

(defun kremvax-thread-copy-npub ()
  "Copy the npub of the author of the post at point.
On a mention, copy that of the person it mentions."
  (interactive nil kremvax-thread-mode)
  (let* ((person (or (get-text-property (point) 'kremvax-mention)
                     (alist-get 'author (or (kremvax--post-at-point)
                                            (user-error "No post here")))))
         (npub (alist-get 'npub person)))
    (kill-new npub)
    (message "Copied %s's npub, %s" (kremvax--person-name person) npub)))

(defun kremvax--unread-threads (data)
  "The ids of the threads with unread posts in DATA, from `kremvax threads'.
Threads behind the line, of people you don't know or muted, are left out."
  (seq-keep (lambda (thread)
              (and (> (or (alist-get 'unread thread) 0) 0)
                   (not (alist-get 'hidden thread))
                   (not (alist-get 'muted thread))
                   (alist-get 'id thread)))
            (alist-get 'threads data)))

(defun kremvax--next-unread-thread (data current)
  "The id of the thread with unread posts after CURRENT in DATA.
DATA is what `kremvax threads' printed.  If none comes after CURRENT,
look from the top.  Threads behind the line are left out."
  (let* ((threads (append (alist-get 'threads data) nil))
         (after (cdr (seq-drop-while (lambda (thread)
                                       (not (equal (alist-get 'id thread) current)))
                                     threads)))
         (unread (lambda (thread)
                   (and (member (alist-get 'id thread) (kremvax--unread-threads data))
                        (not (equal (alist-get 'id thread) current))))))
    (alist-get 'id (or (seq-find unread after) (seq-find unread threads)))))

(defun kremvax--after (item items)
  "The first of ITEMS after ITEM, or else the first of ITEMS that isn't ITEM."
  (or (cadr (member item items))
      (seq-find (lambda (other) (not (equal other item))) items)))

(defun kremvax--next-unread-reply (data current thread)
  "The id of the unread reply to you after CURRENT in DATA, or nil.
DATA is what `kremvax replies' printed.  If none comes after CURRENT,
look from the top.  Replies in THREAD, the one being read, are left
out."
  (let* ((replies (append (alist-get 'replies data) nil))
         (after (cdr (seq-drop-while (lambda (reply)
                                       (not (equal (alist-get 'id reply) current)))
                                     replies)))
         (unread (lambda (reply)
                   (and (alist-get 'unread reply)
                        (not (equal (alist-get 'thread reply) thread))))))
    (alist-get 'id (or (seq-find unread after) (seq-find unread replies)))))

(defun kremvax--unread-groups (here)
  "The groups with unread posts, and HERE, in the order of the groups buffer.
Replies to you, as the symbol `replies', comes first.  Likes, as the
symbol `likes', is never one of them, since it has nothing to read."
  (append
   (and (or (eq here 'replies)
            (kremvax--next-unread-reply (kremvax--run "replies") nil kremvax--thread-id))
        '(replies))
   (seq-keep (lambda (entry)
               (and (or (> (or (alist-get 'unread entry) 0) 0)
                        (equal (alist-get 'group entry) here))
                    (alist-get 'group entry)))
             (alist-get 'groups (kremvax--run "groups")))))

(defun kremvax--open-first-unread (group)
  "Open the thread list of GROUP, then its first thread with unread posts.
If GROUP is `replies', open Replies to you, then the first unread one.
The list being left is closed, as Gnus does."
  (kremvax--close-post)
  (let ((old (kremvax--list-behind)))
    (when old
      (kill-buffer old)))
  (if (eq group 'replies)
      (kremvax--open-first-unread-reply)
    (kremvax-threads group)
    (let ((id (car (kremvax--unread-threads kremvax--threads))))
      (if id
          (kremvax-thread-show id)
        (message "Nothing unread in %s" (kremvax--clean-line group))))))

(defun kremvax--open-first-unread-reply ()
  "Open Replies to you, then the first reply there that you haven't read."
  (kremvax-replies)
  (let ((id (kremvax--next-unread-reply kremvax--replies nil nil)))
    (if id
        (kremvax-thread-show id 'replies)
      (message "No unread replies to you"))))

(defun kremvax-thread-next-unread-thread ()
  "Open the next thread with unread posts in this group.
In a thread opened from Replies to you, open the next unread reply
there.  When there is none, or the thread was opened from Likes, say
which group comes next; called again, open that group's first thread
with unread posts.  Replies to you counts as the first group."
  (interactive nil kremvax-thread-mode)
  (kremvax--with-errors
    (let* ((group (alist-get 'group kremvax--show))
           (here (cond (kremvax--reply 'replies) (kremvax--liked 'likes) (t group)))
           (next (cond
                  ((or kremvax--next-group kremvax--liked) nil)
                  (kremvax--reply
                   (kremvax--next-unread-reply (kremvax--run "replies")
                                               kremvax--reply kremvax--thread-id))
                  (t (kremvax--next-unread-thread (kremvax--run "threads" group)
                                                  kremvax--thread-id)))))
      (cond
       (kremvax--next-group
        (kremvax--open-first-unread kremvax--next-group))
       (next (kremvax-thread-show next (and kremvax--reply 'replies)))
       (t
        (let ((place (kremvax--after here (kremvax--unread-groups here))))
          (if (or (not place) (equal place here))
              (message "No more unread posts")
            (setq kremvax--next-group place)
            (message (substitute-command-keys
                      "%s; \\<kremvax-thread-mode-map>\\[kremvax-thread-scroll] goes on to %s")
                     (pcase here
                       ('replies "No more unread replies to you")
                       ('likes "End of the thread")
                       (_ (concat "No more unread threads in " (kremvax--clean-line group))))
                     (if (eq place 'replies)
                         "the replies to you"
                       (kremvax--clean-line place))))))))))

(defun kremvax-thread-scroll ()
  "Scroll on through the thread, then on to the next thread with unread posts.
From Replies to you, that is the next unread reply, and from Likes,
Replies to you or the first group with unread posts.

In a tree, show the post on this line below, or if it is there
already, scroll it, then go on to the next new post, and after the
last one, to the next thread."
  (interactive nil kremvax-thread-mode)
  (kremvax--in-thread
    (cond (kremvax--tree (kremvax--tree-scroll))
          ((< (window-end nil t) (point-max)) (scroll-up-command))
          (t (kremvax-thread-next-unread-thread)))))

(defun kremvax-thread-scroll-back (&optional arg)
  "Scroll the thread back, by ARG lines if you give a prefix argument.
In a tree, scroll the post below back."
  (interactive "^P" kremvax-thread-mode)
  (kremvax--in-thread
    (let ((window (and kremvax--tree (kremvax--post-window))))
      (if window
          (with-selected-window window
            (scroll-down-command arg))
        (scroll-down-command arg)))))

;;;; A thread as a tree

;; The tree is the thread's buffer, "*kremvax thread*", drawn with one
;; line for each post.  The post below it has a buffer of its own,
;; "*kremvax post*", which is only drawn along with the tree: it holds
;; the same `kremvax--show', and never reads the thread itself.

(defconst kremvax--tree-name-width 28
  "The width of the name column in a tree, at most.")

(defconst kremvax--tree-share 3
  "A tree takes at most one part in this many of its window's height.")

(define-derived-mode kremvax-post-mode kremvax-thread-mode "Kremvax Post"
  "Major mode for the post below the tree of a Kremvax thread.
The keys are those of the tree, so there is no need to go back there:
\\<kremvax-post-mode-map>\\[kremvax-thread-next-new] and \\[kremvax-thread-previous-new] show the next and previous new post here, \\[kremvax-thread-next-post] and \\[kremvax-thread-previous-post] any
post, and \\[kremvax-thread-parent] the post that this one answers.  \\[kremvax-thread-scroll] scrolls this post,
then goes on to the next new one.  \\[kremvax-thread-toggle] opens its older quotes.

\\[kremvax-thread-toggle-tree] shows all the posts of the thread instead, and \\[kremvax-thread-quit] closes the
thread.

\\{kremvax-post-mode-map}"
  :interactive nil
  ;; The tree draws this buffer.
  (setq-local kremvax--refresh nil)
  (setq-local header-line-format nil)
  (setq-local revert-buffer-function
              (lambda (&rest _)
                (with-current-buffer kremvax--thread-buffer
                  (revert-buffer))))
  (remove-hook 'kill-buffer-hook #'kremvax--close-post t))

(defun kremvax--tree-items ()
  "The lines of this thread's tree, in order.
Each is a list: its depth, and the post on it, or nil and the run of
hidden posts that it stands for, as `lines' of `kremvax show' has it."
  (let ((posts (alist-get 'posts kremvax--show)))
    (if kremvax--all
        (seq-map (lambda (post) (list (or (alist-get 'depth post) 0) post)) posts)
      (seq-mapcat
       (lambda (line)
         (let ((depth (or (alist-get 'depth line) 0))
               (run (alist-get 'hidden line)))
           (if (not run)
               (list (list depth (aref posts (alist-get 'post line))))
             (cons (list depth nil run)
                   (and (member (kremvax--run-key run) kremvax--expanded)
                        (seq-map (lambda (index)
                                   (let ((post (aref posts index)))
                                     (list (or (alist-get 'depth post) 0) post)))
                                 run))))))
       (alist-get 'lines kremvax--show)))))

(defun kremvax--guides (depths)
  "What joins each line of a tree to the line of the post it answers.
DEPTHS is the depth of each line, in order.  Return a string for each."
  (let ((later (make-bool-vector (+ 2 (apply #'max 0 depths)) nil))
        (guides nil))
    ;; From the last line up, LATER says for each depth whether a line
    ;; further down answers the same post.
    (dolist (depth (reverse depths) guides)
      (push (mapconcat (lambda (level)
                         (pcase (list (= level depth) (aref later level))
                           ('(nil nil) "  ")
                           ('(nil t) "│ ")
                           ('(t t) "├─")
                           (_ "└─")))
                       (number-sequence 1 depth)
                       "")
            guides)
      ;; What is further down at a deeper level answers another post.
      (dolist (deeper (number-sequence (1+ depth) (1- (length later))))
        (aset later deeper nil))
      (aset later depth t))))

(defun kremvax--tree-words (post)
  "The words on the line of POST in a tree: the start of what its author wrote.
A new subject goes before that."
  (let ((subject (kremvax--clean-line (alist-get 'new_subject post)))
        (excerpt (kremvax--clean-line (alist-get 'excerpt post))))
    (concat
     (if subject (concat (propertize subject 'face 'kremvax-subject) "  ") "")
     (cond ((alist-get 'muted post) (propertize "muted" 'face 'kremvax-muted))
           ((not excerpt) (propertize "(deleted)" 'face 'kremvax-hidden))
           ;; Kremvax gives a quote only for a post that has nothing else.
           ((string-prefix-p ">" excerpt) (propertize excerpt 'face 'kremvax-quote))
           (t excerpt)))))

(defun kremvax--insert-tree-line (item guide age age-width name-width)
  "Insert the line of ITEM, from `kremvax--tree-items', in a tree.
GUIDE joins it to the line of the post it answers.  AGE is how old the
post is, in AGE-WIDTH columns, and NAME-WIDTH is the width of the name."
  (pcase-let* ((`(,_ ,post ,run) item)
               (start (point))
               (id (alist-get 'id post))
               (key (cond (run (kremvax--run-key run))
                          ((alist-get 'muted post) (cons 'muted id))))
               (open (and key (member key kremvax--expanded)))
               (new (and post (member id kremvax--new-posts) t))
               (guide (propertize guide 'face 'kremvax-hidden)))
    (insert " " (if new (propertize "●" 'face 'kremvax-unread) " ") " "
            (propertize (string-pad age age-width nil t)
                        'face 'kremvax-hidden
                        'help-echo (and post (format-time-string
                                              "%Y-%m-%d %H:%M"
                                              (alist-get 'created_at post))))
            "  ")
    (if run
        (insert (propertize
                 (concat (string-pad (kremvax--count (length run) "post") name-width)
                         "  " guide
                         (if (= (length run) 1)
                             "from someone you don't know: RET "
                           "from people you don't know: RET ")
                         (if open "hides " "shows ")
                         (if (= (length run) 1) "it" "them"))
                 'face 'kremvax-hidden))
      (let ((name (kremvax--person-cell (alist-get 'author post) name-width t)))
        (add-face-text-property 0 (length name)
                                (cond ((or (alist-get 'muted post) (alist-get 'hidden post))
                                       'kremvax-hidden)
                                      (new 'kremvax-unread))
                                t name)
        (insert name "  " guide (kremvax--tree-words post))))
    (add-text-properties start (point)
                         (list 'mouse-face 'highlight
                               'follow-link t
                               'keymap kremvax--fold-map))
    (insert "\n")
    (add-text-properties start (point)
                         (list 'kremvax-toggle key
                               'kremvax-post id
                               ;; As with all the posts, moving from post to
                               ;; post passes over the muted ones.
                               'kremvax-post-start (and post (or open (not key)) id)
                               'kremvax-new-start new))
    (when (and id (equal id kremvax--shown))
      (add-face-text-property start (point) 'kremvax-shown t))))

(defun kremvax--tree-render ()
  "Draw this thread as a tree again, and the post below it."
  (let* ((items (kremvax--tree-items))
         (now (float-time))
         (ages (mapcar (lambda (item)
                         (if (nth 1 item)
                             (kremvax--age (alist-get 'created_at (nth 1 item)) now)
                           ""))
                       items))
         (age-width (apply #'max 0 (mapcar #'string-width ages)))
         (name-width
          (min kremvax--tree-name-width
               (apply #'max 0
                      (mapcar (lambda (item)
                                (let* ((author (alist-get 'author (nth 1 item)))
                                       (marks (and author (kremvax--person-marks author t))))
                                  (cond ((not author)
                                         (string-width (kremvax--count (length (nth 2 item)) "post")))
                                        ((string-empty-p marks)
                                         (string-width (kremvax--person-name author)))
                                        (t (+ (string-width (kremvax--person-name author))
                                              1 (string-width marks))))))
                              items)))))
    (kremvax--redraw
     '(kremvax-post kremvax-toggle)
     (lambda ()
       (seq-mapn (lambda (item guide age)
                   (kremvax--insert-tree-line item guide age age-width name-width))
                 items (kremvax--guides (mapcar #'car items)) ages)
       (insert (or (kremvax--not-followed-note) ""))))
    (kremvax--post-render)
    (kremvax--fit-tree)))

(defun kremvax--post-render ()
  "Draw the post below this tree again, if it has a buffer."
  (let ((buffer (get-buffer "*kremvax post*"))
        (id kremvax--shown)
        (index (seq-position (alist-get 'posts kremvax--show) kremvax--shown
                             (lambda (post id) (equal (alist-get 'id post) id))))
        (changed (kremvax--changed-subjects))
        (state (mapcar (lambda (variable) (cons variable (symbol-value variable)))
                       '(kremvax--show kremvax--thread-id kremvax--new-posts kremvax--expanded
                                       kremvax--followed))))
    (when (and buffer index)
      (with-current-buffer buffer
        (pcase-dolist (`(,variable . ,value) state)
          (set variable value))
        (unless (equal kremvax--shown id)
          (setq kremvax--shown id)
          ;; So that it starts at its top, wherever the last one was.
          (let ((inhibit-read-only t))
            (erase-buffer)))
        (kremvax--redraw
         '(kremvax-line kremvax-toggle kremvax-post)
         (lambda ()
           (kremvax--insert-line `((post . ,index) (depth . 0))
                                 (alist-get 'posts kremvax--show) changed)
           ;; Without the blank line after it, there is less to scroll.
           (delete-char -1)
           (goto-address-fontify (point-min) (point-max))))))))

;;; The windows of a tree and its post

(defun kremvax--post-window ()
  "The window of the post below the tree, on this frame, or nil."
  (let ((buffer (get-buffer "*kremvax post*")))
    (and buffer (get-buffer-window buffer))))

(defun kremvax--shown-p (id)
  "Whether the post ID is the one in the window below the tree."
  (and (equal id kremvax--shown) (kremvax--post-window)))

(defun kremvax--split (window side)
  "Split WINDOW, and return the new window on its SIDE, `above' or `below'."
  (let ((window-min-height 2))
    (condition-case nil
        (split-window window nil side)
      (error (user-error "This window is too small for a tree and a post")))))

(defun kremvax--open-post-window (tree)
  "Show the buffer of the post in a window below TREE, if it has none."
  (let ((thread (current-buffer))
        (buffer (get-buffer-create "*kremvax post*")))
    (with-current-buffer buffer
      (unless (derived-mode-p 'kremvax-post-mode)
        (kremvax-post-mode))
      (setq kremvax--thread-buffer thread))
    (unless (get-buffer-window buffer)
      (let ((window (kremvax--split tree 'below)))
        (set-window-buffer window buffer)
        (set-window-parameter window 'kremvax-post t)
        (set-window-parameter tree 'kremvax-height nil)))))

(defun kremvax--tree-window ()
  "The window of this tree, on this frame, or nil.
If only the post below it has one, as after \\[delete-other-windows] there, the
tree gets one above that again."
  (or (get-buffer-window)
      (let ((post (kremvax--post-window)))
        (when post
          (let ((window (kremvax--split post 'above)))
            (set-window-buffer window (current-buffer))
            (set-window-parameter post 'kremvax-post t)
            window)))))

(defun kremvax--fit-window (upper lower lines share)
  "Make the window UPPER, just above LOWER, as high as its LINES need.
It gets at most one part in SHARE of the height of both.  A height
that you gave it, by dragging the line between them, stays."
  (when (and upper lower
             (eq (window-next-sibling upper) lower)
             (window-combined-p upper))
    (let* ((height (window-pixel-height upper))
           (line (frame-char-height (window-frame upper)))
           (around (- height (window-body-height upper t)))
           (most (max line (* line (/ (- (/ (+ height (window-pixel-height lower)) share)
                                         around)
                                      line))))
           ;; Some characters can make a line higher than others.
           (needed (min most (max line (* line lines)
                                  (cdr (window-text-pixel-size upper nil nil nil most)))))
           (given (window-parameter upper 'kremvax-height)))
      (when (or (not given) (= given height))
        (ignore-errors
          (adjust-window-trailing-edge upper (- (+ around needed) height) nil t))
        (set-window-parameter upper 'kremvax-height (window-pixel-height upper)))
      (when (< needed most)
        (set-window-start upper (point-min) t)))))

(defun kremvax--fit-tree ()
  "Make the window of this tree as high as its lines need, up to a third."
  (kremvax--fit-window (get-buffer-window) (kremvax--post-window)
                       (count-lines (point-min) (point-max))
                       kremvax--tree-share))

(defun kremvax--close-post ()
  "Close the window of the post below the tree, and kill its buffer."
  (let ((buffer (get-buffer "*kremvax post*")))
    (when buffer
      (dolist (window (get-buffer-window-list buffer nil t))
        (when (and (window-parameter window 'kremvax-post)
                   (eq (window-deletable-p window) t))
          (delete-window window)))
      (kill-buffer buffer))))

(defun kremvax--leave-post ()
  "If the window of the post below a tree is selected, select the tree's."
  (when (and (derived-mode-p 'kremvax-post-mode)
             (buffer-live-p kremvax--thread-buffer))
    (select-window (or (with-current-buffer kremvax--thread-buffer
                         (kremvax--tree-window))
                       (selected-window)))))

(defun kremvax--call-in-thread (function)
  "Call FUNCTION in the buffer of the thread, for `kremvax--in-thread'."
  (cond ((not kremvax--thread-buffer) (funcall function))
        ((not (buffer-live-p kremvax--thread-buffer))
         (user-error "The thread of this post was closed"))
        (t
         (let ((id kremvax--shown))
           (with-current-buffer kremvax--thread-buffer
             (let ((window (kremvax--tree-window)))
               (if (not window)
                   (funcall function)
                 (with-selected-window window
                   (kremvax--goto-post id)
                   (funcall function)))))))))

;;; Moving in a tree

(defun kremvax--goto-post (id)
  "Go to the post ID in this thread, also in the windows showing it.
Return nil, and stay, if it has no line of its own."
  (let ((place (and id (kremvax--line-with 'kremvax-post id))))
    (when place
      (dolist (window (get-buffer-window-list nil nil t))
        (set-window-point window place))
      (goto-char place))))

(defun kremvax--mark-read (id)
  "Mark the post ID read, now that you can see it below this tree.
Kremvax counts no post as unread that is muted or that the reading
mode hides.  Marked now, it won't count later either, if that changes."
  (let ((post (kremvax--post-by-id id)))
    (when (or (member id kremvax--new-posts)
              (alist-get 'hidden post)
              (and (alist-get 'muted post)
                   (member (cons 'muted id) kremvax--expanded)))
      (when (alist-get 'changed (kremvax--with-errors (kremvax--run "mark-read" id)))
        (setq kremvax--read-here t))
      (setq kremvax--new-posts (delete id kremvax--new-posts)))))

(defun kremvax--tree-show (id)
  "Show the post ID below this tree, with point on its line, and mark it read."
  (let ((window (kremvax--tree-window)))
    (kremvax--goto-post id)
    (setq kremvax--shown id)
    (unwind-protect
        ;; Out of sight, nobody has read it.
        (when window
          (kremvax--open-post-window window)
          (kremvax--mark-read id))
      (kremvax--tree-render))))

(defun kremvax--first-line-where (property)
  "Go to the first line of this buffer where PROPERTY is set.
Return nil if there is none."
  (goto-char (point-min))
  (or (get-text-property (point) property)
      (kremvax--next-line-where property 1)))

(defun kremvax--tree-start (id)
  "Show the post ID below this tree, or else the first new post.
If nothing is new, that is the first post, and if every post is folded
away, none."
  (if (or (kremvax--goto-post id)
          (kremvax--first-line-where 'kremvax-new-start)
          (kremvax--first-line-where 'kremvax-post-start))
      (kremvax--tree-show (alist-get 'id (kremvax--post-at-point)))
    (kremvax--close-post)
    (setq kremvax--shown nil)))

(defun kremvax--tree-shown-gone ()
  "Show another post below this tree, since the one that was there is gone.
It was your own, and you deleted it.  Point is where its line was, so
the line above it is that of the post it answered, or near it."
  (setq kremvax--shown nil)
  (when (kremvax--post-window)
    (unless (kremvax--next-line-where 'kremvax-post-start -1)
      (kremvax--first-line-where 'kremvax-post-start))
    (kremvax--tree-start (alist-get 'id (kremvax--post-at-point)))))

(defun kremvax--tree-scroll ()
  "Go on reading in this tree, for `kremvax-thread-scroll'."
  (let ((id (get-text-property (line-beginning-position) 'kremvax-post-start))
        (window (kremvax--post-window)))
    (cond ((and id (not (kremvax--shown-p id)))
           (kremvax--tree-show id))
          ((and window (< (window-end window t)
                          (with-current-buffer (window-buffer window) (point-max))))
           (with-selected-window window
             (scroll-up-command)))
          ((kremvax--next-line-where 'kremvax-new-start 1)
           (kremvax--tree-show (alist-get 'id (kremvax--post-at-point))))
          (t (kremvax-thread-next-unread-thread)))))

(defun kremvax--set-tree (tree)
  "Have this thread shown as a tree if TREE, or else as all its posts.
The buffer is empty until it is drawn."
  (setq kremvax--tree tree
        kremvax--shown nil)
  (unless tree
    (kremvax--close-post))
  (kremvax--thread-layout)
  (let ((inhibit-read-only t))
    (erase-buffer)))

(defun kremvax-thread-toggle-tree ()
  "Show this thread as a tree above one post, or show all its posts.
Point stays on the post it is on.  Threads that you open later show in
the same way, until you quit Emacs: that is `kremvax-thread-view'.

A tree marks only the post you see read.  Showing all the posts marks
the whole thread read."
  (interactive nil kremvax-thread-mode)
  (kremvax--in-thread
    (let* ((tree (not kremvax--tree))
           (id (or (get-text-property (point) 'kremvax-post)
                   kremvax--shown
                   ;; On a folded line, the post above it.
                   (save-excursion
                     (and (kremvax--next-line-where 'kremvax-post -1)
                          (get-text-property (point) 'kremvax-post)))))
           (data (if tree
                     kremvax--show
                   (kremvax--with-errors
                     (kremvax--run "show" kremvax--thread-id)))))
      (setq kremvax-thread-view (if tree 'tree 'posts))
      (kremvax--set-tree tree)
      (kremvax--thread-take data)
      (if tree
          (kremvax--tree-start id)
        (kremvax--goto-post id)
        (kremvax--show-whole-post)
        (setq kremvax--read-here nil)
        (kremvax--refresh-all (current-buffer))))))

(defun kremvax--tree-quit ()
  "Close this tree and the post below it, and go back to the list."
  (kremvax--leave-post)
  (with-current-buffer (or kremvax--thread-buffer (current-buffer))
    (let ((list (kremvax--list-behind))
          (read kremvax--read-here))
      (kremvax--close-post)
      (quit-window t)
      ;; The window may be a new one, which has shown nothing else.
      (when (and list
                 (not (buffer-local-value 'kremvax--refresh (window-buffer))))
        (switch-to-buffer list))
      ;; Not at every post: on a big home, counting takes a second.
      (when read
        (kremvax--refresh-all)))))

;;; Writing from a tree

(defun kremvax--draft-window (thread post)
  "Select a window for a draft, in place of the tree in the buffer THREAD.
If POST is the id of a post, show the post above that window.
Otherwise the window takes the place of the post too."
  (with-current-buffer thread
    (when post
      (kremvax--tree-show post))
    (let ((upper (kremvax--tree-window))
          (lower (kremvax--post-window)))
      (cond ((not upper))
            ((and post lower)
             (set-window-buffer upper (window-buffer lower))
             (set-window-parameter upper 'kremvax-height nil)
             (kremvax--fit-window upper lower
                                  (with-current-buffer (window-buffer lower)
                                    (count-lines (point-min) (point-max)))
                                  2)
             (select-window lower))
            (t (select-window upper)
               (kremvax--close-post))))))

(defun kremvax--tree-return (thread)
  "Close the window of this draft, and bring back the tree in THREAD."
  (let* ((draft (current-buffer))
         (window (get-buffer-window draft))
         (post (kremvax--post-window)))
    (if (and post (eq (window-next-sibling post) window))
        (progn
          (set-window-buffer window (window-buffer post))
          (set-window-buffer post thread)
          (set-window-parameter window 'kremvax-post t)
          (set-window-parameter post 'kremvax-height nil)
          (select-window post)
          (kill-buffer draft))
      (quit-window t window)
      (unless (get-buffer-window thread)
        (switch-to-buffer thread)))
    (with-current-buffer thread
      (when kremvax--shown
        (kremvax--tree-show kremvax--shown)))))

;;;; Replies to you

(defconst kremvax--reply-author-width 28
  "The width of the author column in Replies to you.")

(defconst kremvax--reply-subject-width 36
  "The width of the subject column in Replies to you.")

(defconst kremvax--reply-group-width 24
  "The most that the group column in Replies to you takes.")

(defvar-keymap kremvax-replies-mode-map
  :doc "Keys in Kremvax's Replies to you."
  "RET" #'kremvax-replies-open
  "SPC" #'kremvax-replies-open
  "n" #'kremvax-replies-next-unread
  "p" #'kremvax-replies-previous-unread
  "N" #'kremvax-replies-next
  "P" #'kremvax-replies-previous
  "t" #'kremvax-trust-author
  "x" #'kremvax-distrust-author
  "m" #'kremvax-mute-author
  "M" #'kremvax-mute-thread
  "/" #'kremvax-reading-mode
  "g" #'kremvax-sync
  "q" #'kremvax-replies-quit)

(define-derived-mode kremvax-replies-mode special-mode "Kremvax Replies"
  "Major mode for Replies to you, the newest first.
They are the replies to your posts, the posts in threads you started,
and the posts that mention you, in any group, whether you follow it or
not.  Each line is one: who wrote it, with their trust marks, its
subject and group, and how long ago it was.  A dot marks the ones you
haven't read.

\\<kremvax-replies-mode-map>RET opens the reply on this line in its thread.  That marks the
whole thread read, and the other replies in it too.  At the end of
the thread, SPC goes on to the next unread reply, and after the last
one, to your groups.

\\[kremvax-trust-author] trusts the person who wrote the reply on this line, \\[kremvax-distrust-author] marks
them as someone you don't trust, \\[kremvax-mute-author] mutes them, and \\[kremvax-mute-thread] mutes the
thread.  What you mute leaves the list; People unmutes it.  What your
mutes and the reading mode leave out is counted below the list.

\\{kremvax-replies-mode-map}"
  :interactive nil
  (setq-local kremvax--refresh #'kremvax--replies-draw)
  (setq-local revert-buffer-function (lambda (&rest _) (kremvax--replies-draw)))
  (setq-local mode-line-process '(:eval (kremvax--mode-line)))
  (setq-local header-line-format '(:eval (kremvax--replies-header)))
  (setq truncate-lines t))

(defun kremvax--replies-header ()
  "The header line of Replies to you."
  (let ((mode (alist-get 'mode kremvax--replies)))
    (string-replace
     "%" "%%"
     (concat " "
             (string-join
              (delq nil
                    (list "Replies to you"
                          (and mode (concat "People you don't know: "
                                            (kremvax--mode-words mode)))
                          (if (kremvax--syncing-p) "syncing..." kremvax--sync-status)))
              " · ")))))

(defun kremvax--reply-line (reply group-width now)
  "The line for REPLY in Replies to you.
GROUP-WIDTH is the width of the group column, and its age is counted
back from NOW."
  (let ((unread (alist-get 'unread reply)))
    (propertize
     (concat " "
             (if unread
                 (propertize "●" 'face 'kremvax-unread 'help-echo "unread")
               " ")
             " "
             (kremvax--person-cell (alist-get 'author reply) kremvax--reply-author-width)
             "  "
             (propertize (truncate-string-to-width
                          (or (kremvax--clean-line (alist-get 'subject reply)) "")
                          kremvax--reply-subject-width nil ?\s "…")
                         'face (and unread 'kremvax-unread))
             "  "
             (truncate-string-to-width (kremvax--clean-line (alist-get 'group reply))
                                       group-width nil ?\s "…")
             (format "  %-4s" (kremvax--age (alist-get 'created_at reply) now))
             (if (and (alist-get 'mentions_you reply)
                      (not (alist-get 'to_your_post reply))
                      (not (alist-get 'in_your_thread reply)))
                 (propertize "  mentions you" 'face 'kremvax-hidden)
               "")
             "\n")
     'kremvax-reply (alist-get 'id reply)
     'kremvax-unread-count (if unread 1 0))))

(defun kremvax--replies-left-out ()
  "Lines that count the replies your mutes and the reading mode leave out."
  (let ((hidden (or (alist-get 'hidden_replies kremvax--replies) 0))
        (muted (or (alist-get 'muted_replies kremvax--replies) 0)))
    (propertize
     (concat
      (if (> hidden 0)
          (concat (format " ── %s from people you don't know left out: "
                          (kremvax--count hidden "post"))
                  (substitute-command-keys
                   "\\<kremvax-replies-mode-map>\\[kremvax-reading-mode] changes that\n"))
        "")
      (if (> muted 0)
          (format " ── %s from people or in threads you muted left out\n"
                  (kremvax--count muted "post"))
        ""))
     'face 'kremvax-hidden)))

(defun kremvax--replies-draw ()
  "Redraw Replies to you from the local store."
  (setq kremvax--replies (kremvax--run "replies"))
  (let* ((replies (alist-get 'replies kremvax--replies))
         (width (min kremvax--reply-group-width
                     (seq-reduce (lambda (width reply)
                                   (max width (string-width (kremvax--clean-line
                                                             (alist-get 'group reply)))))
                                 replies 5)))
         (left-out (kremvax--replies-left-out))
         (now (float-time)))
    (kremvax--redraw
     'kremvax-reply
     (lambda ()
       (cond
        ((not (seq-empty-p replies))
         (insert (propertize
                  (concat "   "
                          (string-pad "From" kremvax--reply-author-width) "  "
                          (string-pad "Subject" kremvax--reply-subject-width) "  "
                          (string-pad "Group" width) "  Age\n")
                  'face 'kremvax-hidden))
         (seq-doseq (reply replies)
           (insert (kremvax--reply-line reply width now))))
        ((string-empty-p left-out)
         (insert "\nNo replies to you yet.  When someone answers one of your posts, posts in a\n"
                 "thread you started, or mentions you, it shows here after a sync, whatever\n"
                 "groups you follow.\n")))
       (insert left-out)))))

;;;###autoload
(defun kremvax-replies ()
  "Show the replies to you, the newest first, whatever groups you follow.
They are the replies to your posts, the posts in threads you started,
and the posts that mention you."
  (interactive)
  (kremvax--with-errors
    (kremvax--check-version)
    (let* ((old (get-buffer "*kremvax replies*"))
           (buffer (get-buffer-create "*kremvax replies*")))
      (condition-case err
          (with-current-buffer buffer
            (unless (derived-mode-p 'kremvax-replies-mode)
              (kremvax-replies-mode))
            (kremvax--replies-draw)
            (unless old
              (goto-char (point-min))
              (or (kremvax--next-line-where 'kremvax-unread-count 1)
                  (kremvax--next-line-where 'kremvax-reply 1))))
        (error
         (unless old
           (kill-buffer buffer))
         (signal (car err) (cdr err))))
      (pop-to-buffer-same-window buffer))))

(defun kremvax--reply-at-point ()
  "The id of the reply on this line of Replies to you, or an error."
  (or (get-text-property (line-beginning-position) 'kremvax-reply)
      (user-error "No reply on this line")))

(defun kremvax-replies-open ()
  "Open the reply on this line in its thread, and mark the thread read."
  (interactive nil kremvax-replies-mode)
  (kremvax-thread-show (kremvax--reply-at-point) 'replies))

(defun kremvax-replies-next-unread ()
  "Go to the next reply you haven't read."
  (interactive nil kremvax-replies-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count 1)
    (message "No more unread replies")))

(defun kremvax-replies-previous-unread ()
  "Go to the previous reply you haven't read."
  (interactive nil kremvax-replies-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count -1)
    (message "No earlier unread replies")))

(defun kremvax-replies-next ()
  "Go to the next reply."
  (interactive nil kremvax-replies-mode)
  (unless (kremvax--next-line-where 'kremvax-reply 1)
    (message "No more replies")))

(defun kremvax-replies-previous ()
  "Go to the previous reply."
  (interactive nil kremvax-replies-mode)
  (unless (kremvax--next-line-where 'kremvax-reply -1)
    (message "No earlier replies")))

(defun kremvax-replies-quit ()
  "Close Replies to you and go back to where you opened it."
  (interactive nil kremvax-replies-mode)
  (quit-window t))

;;;; Likes of your posts

(defvar-local kremvax--likes-new nil
  "Whose likes were new since Likes was opened, as an alist.
It goes from the id of each post to a list of public keys.  Kremvax
no longer calls these likes new, since opening Likes settled them.")

(defvar-local kremvax--likes-settled nil
  "Whether Kremvax was told that you have seen the likes drawn here.")

(defconst kremvax--likers-width 32
  "The width of the column in Likes that says who likes a post.")

(defconst kremvax--liked-post-width 36
  "The width of the column in Likes that says which post it is.")

(defvar-keymap kremvax-likes-mode-map
  :doc "Keys in Kremvax's Likes."
  "RET" #'kremvax-likes-open
  "SPC" #'kremvax-likes-open
  "n" #'kremvax-likes-next-new
  "p" #'kremvax-likes-previous-new
  "N" #'kremvax-likes-next
  "P" #'kremvax-likes-previous
  "L" #'kremvax-who-likes
  "t" #'kremvax-trust-author
  "x" #'kremvax-distrust-author
  "m" #'kremvax-mute-author
  "M" #'kremvax-mute-thread
  "/" #'kremvax-reading-mode
  "g" #'kremvax-sync
  "q" #'kremvax-likes-quit)

(define-derived-mode kremvax-likes-mode special-mode "Kremvax Likes"
  "Major mode for Likes, your posts that people like, in any group.
Each line is a post of yours: who likes it, the subject if it started
a thread or else its first words, its group, and how long ago the
latest like was.  The post with the latest like comes first.

A dot marks the posts with new likes, and those people are named
first.  Opening this list tells Kremvax that you have seen them all,
and the dots stay until you open it again.  Likes that a sync brings
while it is open get a dot too, and count as seen once you leave with
\\<kremvax-likes-mode-map>\\[kremvax-likes-quit].

RET opens the post on this line in its thread, and marks the thread
read.  \\[kremvax-who-likes] says who likes the post.

\\[kremvax-trust-author] trusts a person who likes the post on this line, \\[kremvax-distrust-author] marks them as
someone you don't trust, and \\[kremvax-mute-author] mutes them.  If there are several, it
asks which one, and in a crowd it offers only the first ones.  \\[kremvax-mute-thread]
mutes the thread that the post is in, and its posts leave the list.
People unmutes both.  The likes that your mutes and the reading mode
leave out are counted below the list.

\\{kremvax-likes-mode-map}"
  :interactive nil
  (setq-local kremvax--refresh #'kremvax--likes-draw)
  (setq-local revert-buffer-function (lambda (&rest _) (kremvax--likes-draw)))
  (setq-local mode-line-process '(:eval (kremvax--mode-line)))
  (setq-local header-line-format '(:eval (kremvax--likes-header)))
  (setq truncate-lines t))

(defun kremvax--likes-header ()
  "The header line of Likes."
  (let ((mode (alist-get 'mode kremvax--likes)))
    (string-replace
     "%" "%%"
     (concat " "
             (string-join
              (delq nil
                    (list "Likes of your posts"
                          (and mode (concat "People you don't know: "
                                            (kremvax--mode-words mode)))
                          (if (kremvax--syncing-p) "syncing..." kremvax--sync-status)))
              " · ")))))

(defun kremvax--listed-likers (post)
  "The people Kremvax names as liking POST, those whose likes are new first.
Return a cons of two lists: the people whose likes are new, since
Likes was opened too, and the others.  Kremvax names at most ten of
each."
  (let* ((new (append (alist-get 'new_people post) nil))
         (keys (append (mapcar (lambda (person) (alist-get 'pubkey person)) new)
                       (alist-get (alist-get 'id post) kremvax--likes-new nil nil #'equal)))
         (key-of (lambda (person) (alist-get 'pubkey person)))
         (listed (append (alist-get 'people (alist-get 'likes post)) nil))
         (new-p (lambda (person) (member (funcall key-of person) keys))))
    (cons (seq-uniq (append new (seq-filter new-p listed))
                    (lambda (one other)
                      (equal (funcall key-of one) (funcall key-of other))))
          (seq-remove new-p listed))))

(defun kremvax--newly-liked-p (post)
  "Whether POST has likes that are new, or were when Likes was opened.
Not if those people have taken them back since, or don't count now."
  (or (> (or (alist-get 'new post) 0) 0)
      (and (assoc (alist-get 'id post) kremvax--likes-new)
           (or (car (kremvax--listed-likers post))
               ;; Kremvax doesn't name everyone who likes it.
               (let ((likes (alist-get 'likes post)))
                 (> (or (alist-get 'count likes) 0)
                    (length (alist-get 'people likes))))))))

(defun kremvax--named-p (person)
  "Whether PERSON has a name of their own, and not only a key."
  (not (equal (kremvax--person-name person)
              (kremvax--short-npub (or (alist-get 'npub person) "")))))

(defun kremvax--name-in-list (person width)
  "PERSON's name, cut to fit WIDTH columns, and ✓, ✗ or ! after it.
Unlike `kremvax--person-marks', it leaves out whom you trust them
through."
  (let ((marks (concat (cond ((alist-get 'distrusted person)
                              (propertize " ✗" 'face 'kremvax-distrusted))
                             ((alist-get 'trusted person)
                              (propertize " ✓" 'face 'kremvax-trusted)))
                       (and (alist-get 'shares_trusted_name person)
                            (propertize " !" 'face 'kremvax-namesake)))))
    (concat (truncate-string-to-width (kremvax--person-name person)
                                      (max 6 (- width (string-width marks)))
                                      nil nil "…")
            marks)))

(defun kremvax--likers-cell (post)
  "Who likes POST, in a few words that fit the column of Likes.
Two people are named only if they are all there is, and both names
fit.  Someone with no name is only counted."
  (let* ((count (or (alist-get 'count (alist-get 'likes post)) 0))
         (listed (kremvax--listed-likers post))
         (named (seq-filter #'kremvax--named-p (append (car listed) (cdr listed))))
         (width kremvax--likers-width)
         (both (and (= count 2)
                    (cdr named)
                    (concat (kremvax--name-in-list (car named) width) " and "
                            (kremvax--name-in-list (cadr named) width))))
         (others (pcase count
                   (1 "")
                   (2 " and 1 other")
                   (_ (format " and %d others" (1- count))))))
    (cond ((and both (<= (string-width both) width)) both)
          (named (concat (kremvax--name-in-list (car named) (- width (string-width others)))
                         others))
          ((= count 1) "Someone")
          (t (format "%d people" count)))))

(defun kremvax--liked-post-title (post)
  "The words for POST in Likes, on one line, to tell it from your others.
That is the subject of a thread you started, or the first words of a
reply."
  (let ((excerpt (kremvax--clean-line (alist-get 'excerpt post))))
    (if (or (equal (alist-get 'id post) (alist-get 'thread post))
            (string-empty-p (or excerpt "")))
        (or (kremvax--clean-line (alist-get 'subject post)) "")
      excerpt)))

(defun kremvax--liked-post-line (post group-width now)
  "The line for POST in Likes.
GROUP-WIDTH is the width of the group column, and the age of its
latest like is counted back from NOW."
  (let* ((new (kremvax--newly-liked-p post))
         (who (truncate-string-to-width (kremvax--likers-cell post)
                                        kremvax--likers-width nil ?\s "…")))
    (when new
      (add-face-text-property 0 (length who) 'kremvax-unread t who))
    (propertize
     (concat " "
             (if new
                 (propertize "●" 'face 'kremvax-unread 'help-echo "new likes")
               " ")
             " "
             (propertize who 'help-echo (kremvax--your-likes-text post))
             "  "
             (truncate-string-to-width (kremvax--liked-post-title post)
                                       kremvax--liked-post-width nil ?\s "…")
             "  "
             (truncate-string-to-width (kremvax--clean-line (alist-get 'group post))
                                       group-width nil ?\s "…")
             (format "  %-4s" (kremvax--age (alist-get 'liked_at post) now))
             "\n")
     'kremvax-liked-post (alist-get 'id post)
     'kremvax-newly-liked new)))

(defun kremvax--your-likes-text (post)
  "Who likes POST, a post of yours from `kremvax likes', in words."
  (kremvax--likes-text (cons '(mine . t) post)))

(defun kremvax--likes-left-out-lines ()
  "Lines that count the likes your mutes and the reading mode leave out."
  (let ((hidden (or (alist-get 'hidden_likes kremvax--likes) 0))
        (muted (or (alist-get 'muted_likes kremvax--likes) 0)))
    (propertize
     (concat
      (if (> hidden 0)
          (concat (format " ── %s from people you don't know not counted: "
                          (kremvax--count hidden "like"))
                  (substitute-command-keys
                   "\\<kremvax-likes-mode-map>\\[kremvax-reading-mode] changes that\n"))
        "")
      (if (> muted 0)
          (format " ── %s from people or in threads you muted not counted\n"
                  (kremvax--count muted "like"))
        ""))
     'face 'kremvax-hidden)))

(defun kremvax--likes-take (opening)
  "Read your posts that people like, and remember whose likes are new.
When OPENING the list, that tells Kremvax that you have seen them.
Otherwise nothing is settled: the list may be out of sight."
  (setq kremvax--likes (if opening
                           (kremvax--run "likes")
                         (kremvax--run "likes" "--peek")))
  (setq kremvax--likes-settled opening)
  (when opening
    (setq kremvax--likes-new nil))
  (seq-doseq (post (alist-get 'posts kremvax--likes))
    (when (> (or (alist-get 'new post) 0) 0)
      (let ((keys (alist-get (alist-get 'id post) kremvax--likes-new nil nil #'equal)))
        (setf (alist-get (alist-get 'id post) kremvax--likes-new nil nil #'equal)
              (seq-union keys (mapcar (lambda (person) (alist-get 'pubkey person))
                                      (alist-get 'new_people post))))))))

(defun kremvax--likes-draw (&optional opening)
  "Redraw Likes from the local store.
OPENING it counts as seeing every like."
  (kremvax--likes-take opening)
  (let* ((posts (alist-get 'posts kremvax--likes))
         (width (min kremvax--reply-group-width
                     (seq-reduce (lambda (width post)
                                   (max width (string-width (kremvax--clean-line
                                                             (alist-get 'group post)))))
                                 posts 5)))
         (left-out (kremvax--likes-left-out-lines))
         (now (float-time)))
    (kremvax--redraw
     'kremvax-liked-post
     (lambda ()
       (cond
        ((not (seq-empty-p posts))
         (insert (propertize
                  (concat "   "
                          (string-pad "Liked by" kremvax--likers-width) "  "
                          (string-pad "Your post" kremvax--liked-post-width) "  "
                          (string-pad "Group" width) "  Age\n")
                  'face 'kremvax-hidden))
         (seq-doseq (post posts)
           (insert (kremvax--liked-post-line post width now))))
        ((string-empty-p left-out)
         (insert "\nNo likes yet.  When someone likes one of your posts, it shows here after a\n"
                 "sync, whatever groups you follow.\n")))
       (insert left-out)))))

;;;###autoload
(defun kremvax-likes ()
  "Show your posts that people like, the latest like first.
They are in any group, whether you follow it or not.  Those with new
likes are marked, and opening the list counts as seeing them all."
  (interactive)
  (kremvax--with-errors
    (kremvax--check-version)
    (let* ((old (get-buffer "*kremvax likes*"))
           (buffer (get-buffer-create "*kremvax likes*")))
      (condition-case err
          (with-current-buffer buffer
            (unless (derived-mode-p 'kremvax-likes-mode)
              (kremvax-likes-mode))
            (kremvax--likes-draw t)
            (goto-char (point-min))
            (or (kremvax--next-line-where 'kremvax-newly-liked 1)
                (kremvax--next-line-where 'kremvax-liked-post 1)))
        (error
         (unless old
           (kill-buffer buffer))
         (signal (car err) (cdr err))))
      (pop-to-buffer-same-window buffer)
      ;; The number in the groups buffer goes.
      (when kremvax--likes-new
        (kremvax--refresh-all buffer)))))

(defun kremvax--liked-post-at-point ()
  "The post on this line of Likes, or an error."
  (let ((id (get-text-property (line-beginning-position) 'kremvax-liked-post)))
    (or (and id
             (seq-find (lambda (post) (equal (alist-get 'id post) id))
                       (alist-get 'posts kremvax--likes)))
        (user-error "No post on this line"))))

(defun kremvax--choose-liker (post action)
  "The person who likes POST, or if there are several, the one you choose.
ACTION is what the key does to them, such as \"Mute\", for the question."
  (let* ((listed (kremvax--listed-likers post))
         (people (append (car listed) (cdr listed)))
         (count (or (alist-get 'count (alist-get 'likes post)) 0)))
    (if (and (= count 1) people)
        (car people)
      (let* ((choices (mapcar (lambda (person)
                                (cons (concat (kremvax--name-in-list person 40)
                                              (and (kremvax--named-p person)
                                                   (format " (%s)" (kremvax--short-npub
                                                                    (alist-get 'npub person)))))
                                      person))
                              people))
             (completion-ignore-case t)
             (choice (completing-read
                      (format "%s which of them%s? " action
                              (if (> count (length people))
                                  (format " (%d of the %d who like this)"
                                          (length people) count)
                                ""))
                      ;; In Kremvax's order, the people you trust first.
                      (lambda (string predicate how)
                        (if (eq how 'metadata)
                            '(metadata (display-sort-function . identity)
                                       (cycle-sort-function . identity))
                          (complete-with-action how choices string predicate)))
                      nil t)))
        (or (cdr (assoc choice choices))
            (user-error "No one chosen"))))))

(defun kremvax-likes-open ()
  "Open the post on this line in its thread, and mark the thread read."
  (interactive nil kremvax-likes-mode)
  (kremvax-thread-show (alist-get 'id (kremvax--liked-post-at-point)) 'likes))

(defun kremvax-likes-next-new ()
  "Go to the next post with new likes."
  (interactive nil kremvax-likes-mode)
  (unless (kremvax--next-line-where 'kremvax-newly-liked 1)
    (message "No more posts with new likes")))

(defun kremvax-likes-previous-new ()
  "Go to the previous post with new likes."
  (interactive nil kremvax-likes-mode)
  (unless (kremvax--next-line-where 'kremvax-newly-liked -1)
    (message "No earlier posts with new likes")))

(defun kremvax-likes-next ()
  "Go to the next post."
  (interactive nil kremvax-likes-mode)
  (unless (kremvax--next-line-where 'kremvax-liked-post 1)
    (message "No more posts")))

(defun kremvax-likes-previous ()
  "Go to the previous post."
  (interactive nil kremvax-likes-mode)
  (unless (kremvax--next-line-where 'kremvax-liked-post -1)
    (message "No earlier posts")))

(defun kremvax--likes-settle ()
  "Tell Kremvax that you have seen the likes drawn here.
Kremvax can only settle all of them, so if there are others by now,
such as those the graphical client fetched, leave them new."
  (unless kremvax--likes-settled
    (when (equal (kremvax--run "likes" "--peek") kremvax--likes)
      (kremvax--run "likes")
      (setq kremvax--likes-settled t))))

(defun kremvax-likes-quit ()
  "Close Likes and go back to where you opened it.
The likes that came while it was open count as seen."
  (interactive nil kremvax-likes-mode)
  (let ((new (seq-some (lambda (post) (> (or (alist-get 'new post) 0) 0))
                       (and (not kremvax--likes-settled)
                            (alist-get 'posts kremvax--likes)))))
    (condition-case err
        (kremvax--likes-settle)
      (error (message "%s" (kremvax--describe-error err))))
    (quit-window t)
    ;; The number in the groups buffer goes.
    (when new
      (kremvax--refresh-all))))

;;;; Trust and mute

(defun kremvax--trusted-directly-p (person)
  "Whether you trust PERSON yourself, rather than only through others."
  (and (alist-get 'trusted person) (seq-empty-p (alist-get 'via person))))

(defun kremvax--trust-path (person)
  "The people you trust PERSON through, as \"bob → carol\", or nil."
  (let ((via (alist-get 'via person)))
    (and (alist-get 'trusted person)
         (not (seq-empty-p via))
         (mapconcat #'kremvax--person-name via " → "))))

(defun kremvax--who (person)
  "PERSON's name and short npub, or the short npub if that is their name."
  (let ((name (kremvax--person-name person))
        (key (kremvax--short-npub (or (alist-get 'npub person) ""))))
    (if (equal name key) key (format "%s (%s)" name key))))

(defun kremvax--muted-author-p (person)
  "Whether you muted PERSON, from what `kremvax muted' prints."
  (let ((pubkey (alist-get 'pubkey person)))
    (and (seq-find (lambda (entry)
                     (equal (alist-get 'pubkey (alist-get 'author entry)) pubkey))
                   (alist-get 'authors (kremvax--run "muted")))
         t)))

(defun kremvax--target (&optional thread action)
  "What the keys for trust and mutes act on here, as a plist.
In a thread it is the post at point; in a thread list, the first post
of the thread on this line; in Replies to you, the reply on this line;
in Likes, a person who likes the post on this line, or the thread it
is in; in People, the person or the thread on this line.  The plist
holds :person, what names the author to `kremvax': the post's id,
which it takes as naming its author, or in Likes and People their
npub; :author, the author, as `kremvax --json' prints a person;
:author-muted, whether you muted them, or `ask' when only `kremvax
muted' can say; :thread, the id of the thread; :subject, its subject;
and :thread-muted, whether you muted the thread itself.  With THREAD,
only the thread is needed, so in a thread, point need not be on a
post.  In Likes, if several people like the post, ask which one;
ACTION says for what, such as \"Mute\"."
  (cond
   ((derived-mode-p 'kremvax-thread-mode)
    (let ((post (or (kremvax--post-at-point)
                    (and thread '((id) (author)))
                    (user-error "No post here"))))
      (list :person (alist-get 'id post)
            :author (alist-get 'author post)
            :author-muted (and (alist-get 'muted post) t)
            :thread kremvax--thread-id
            :subject (alist-get 'subject kremvax--show)
            :thread-muted (equal (alist-get 'muted kremvax--show) "thread"))))
   ((derived-mode-p 'kremvax-threads-mode)
    (let* ((id (or (get-text-property (line-beginning-position) 'kremvax-thread)
                   (user-error "No thread on this line")))
           (thread (seq-find (lambda (thread) (equal (alist-get 'id thread) id))
                             (alist-get 'threads kremvax--threads)))
           (muted (alist-get 'muted thread)))
      ;; A muted thread is reported before a muted author, so when
      ;; the thread is muted, its author may be muted too.
      (list :person id
            :author (alist-get 'author thread)
            :author-muted (pcase muted ("author" t) ("thread" 'ask))
            :thread id
            :subject (alist-get 'subject thread)
            :thread-muted (equal muted "thread"))))
   ((derived-mode-p 'kremvax-replies-mode)
    (let* ((id (kremvax--reply-at-point))
           (reply (seq-find (lambda (reply) (equal (alist-get 'id reply) id))
                            (alist-get 'replies kremvax--replies))))
      ;; What you muted isn't listed, so nothing here is muted.
      (list :person id
            :author (alist-get 'author reply)
            :thread (alist-get 'thread reply)
            :subject (alist-get 'subject reply))))
   ((derived-mode-p 'kremvax-likes-mode)
    (let* ((post (kremvax--liked-post-at-point))
           (person (and (not thread) (kremvax--choose-liker post action))))
      ;; Someone you muted isn't named here, and muted threads aren't listed.
      (list :person (alist-get 'npub person)
            :author person
            :thread (alist-get 'thread post)
            :subject (alist-get 'subject post))))
   ((derived-mode-p 'kremvax-people-mode)
    (kremvax--people-target thread))
   (t (user-error "Not in a Kremvax thread, thread list, Replies to you, Likes or People"))))

(defun kremvax--choose-person (err)
  "Ask which of the people in the `several_people' error ERR you mean.
Return their npub.  Each is noted with what you know of them, from
`kremvax trusted' and `kremvax muted'."
  (let* ((data (kremvax--error-data err))
         (npubs (append (alist-get 'npubs data) nil))
         (notes (kremvax--person-notes npubs))
         (completion-extra-properties
          (list :annotation-function
                (lambda (npub)
                  (let ((note (cdr (assoc npub notes))))
                    (if note (concat "  " note) "")))))
         (npub (completing-read
                (format "%d people are called %s, and anyone can copy a name: which key did they give you? "
                        (length npubs) (kremvax--clean-line (alist-get 'name data)))
                npubs nil t)))
    (if (string-empty-p npub)
        (user-error "No one chosen")
      npub)))

(defun kremvax--change (&rest args)
  "Run `kremvax ARGS', a change to trust or mutes, then redraw.
Return what it printed.  When Kremvax must sync before it can make
the change, offer to sync, and return nil.  When the person, the last
of ARGS, is a name that several people use, ask which one, and run
the command again with their npub."
  (let ((result
         (catch 'done
           (while t
             (condition-case err
                 (throw 'done (apply #'kremvax--run args))
               (kremvax-error
                (pcase (kremvax--error-kind err)
                  ("several_people"
                   (setq args (append (butlast args) (list (kremvax--choose-person err)))))
                  ((and "sync_first"
                        (guard (y-or-n-p "Kremvax must fetch your trust list from your relays before it changes it.  Sync now? ")))
                   (kremvax-sync "Syncing; try again when it ends")
                   (throw 'done nil))
                  (_ (user-error "%s" (kremvax--describe-error err))))))))))
    (when result
      (kremvax--refresh-all))
    result))

(defun kremvax--sync-key ()
  "The key for `kremvax-sync' here, for messages."
  (substitute-command-keys "\\[kremvax-sync]"))

(defun kremvax--namesake-warning (person namesakes)
  "A warning that you also trust NAMESAKES, who have PERSON's name.
Return nil if NAMESAKES is empty."
  (unless (seq-empty-p namesakes)
    (concat (propertize "Careful:" 'face 'kremvax-namesake)
            (format " you also trust %s called %s (%s).  "
                    (if (= (length namesakes) 1)
                        "someone else"
                      (format "%d other people" (length namesakes)))
                    (kremvax--person-name person)
                    (mapconcat (lambda (other)
                                 (let ((path (kremvax--trust-path other)))
                                   (concat (kremvax--short-npub (alist-get 'npub other))
                                           (if path (concat ", trusted through " path) ""))))
                               namesakes "; "))
            (format "Anyone can copy a name: if %s isn't the key they gave you, %s undoes it"
                    (kremvax--short-npub (alist-get 'npub person))
                    (substitute-command-keys "\\[kremvax-trust-author]")))))

(defun kremvax--trust (target)
  "Trust the author of TARGET, from `kremvax--target', and say so.
Return what `kremvax trust' printed, or nil if it didn't run.  A
TARGET with no :author, from \\[kremvax-trust], names them by :person
alone, and may hold :known, what People knew before, from
`kremvax--people-known'."
  (let ((result (kremvax--change "trust" (plist-get target :person))))
    (when result
      (let* ((person (alist-get 'person result))
             (known (plist-get target :known))
             (typed (not (plist-get target :author)))
             (before (or (plist-get target :author)
                         (kremvax--known-person known (alist-get 'pubkey person))))
             (muted (if typed
                        (kremvax--known-muted-p known (alist-get 'pubkey person))
                      (eq (plist-get target :author-muted) t)))
             (warning (kremvax--namesake-warning person (alist-get 'namesakes result)))
             (path (kremvax--trust-path before))
             (who (if (or typed warning) (kremvax--who person) (kremvax--person-name person))))
        (message
         "%s"
         (if (not (alist-get 'changed result))
             (format "You already trust %s" who)
           (concat "You trust " who
                   (cond (path (format " yourself now, not only through %s" path))
                         ((alist-get 'distrusted before)
                          ", and no longer mark them as someone you don't trust")
                         (t ""))
                   "; your trust list goes out with the next sync (" (kremvax--sync-key) ")"
                   (if (and typed
                            (equal (kremvax--person-name person)
                                   (kremvax--short-npub (alist-get 'npub person))))
                       ", which fetches their profile too"
                     "")
                   (if muted ".  You muted them, so their posts stay hidden" "")
                   (if warning (concat "\n" warning) ""))))
        result))))

(defun kremvax--untrust (target)
  "Stop trusting the author of TARGET, from `kremvax--target', and say so."
  (let ((result (kremvax--change "untrust" (plist-get target :person))))
    (when result
      (let* ((person (alist-get 'person result))
             (name (kremvax--person-name person))
             (path (kremvax--trust-path person)))
        (message
         "%s"
         (cond ((not (alist-get 'changed result))
                (format "You didn't trust %s yourself, so nothing changed" name))
               (t (concat (format "You no longer trust %s" name)
                          (if path (format " yourself, but still through %s" path) "")
                          "; your trust list changes at the next sync ("
                          (kremvax--sync-key) ")"))))))))

(defun kremvax-trust-author ()
  "Trust the author of the post at point, or stop trusting them.
In a thread list, that is the person who started the thread on this
line, in Likes, a person who likes the post on this line, and
in People, the person on this line.  Someone you trust only through
others becomes someone you trust yourself.  If you already trust them
yourself, ask, then stop.  Your trust list is public: the change goes
to your relays at the next sync.  If you also trust someone else by
the same name, say so, since anyone can copy a name."
  (interactive nil kremvax-threads-mode kremvax-thread-mode kremvax-replies-mode
               kremvax-likes-mode kremvax-people-mode)
  (let ((target (kremvax--target nil "Trust")))
    (if (not (kremvax--trusted-directly-p (plist-get target :author)))
        (kremvax--trust target)
      (when (y-or-n-p (format "Stop trusting %s? "
                              (kremvax--who (plist-get target :author))))
        (kremvax--untrust target)))))

(defun kremvax-distrust-author ()
  "Mark the author of the post at point as someone you don't trust, or undo it.
In a thread list, that is the person who started the thread on this
line, in Likes, a person who likes the post on this line, and
in People, the person on this line.  Nobody's trust counts for
someone you don't trust, and neither does their own trust list.  This
is kept on this machine, but if you trusted them yourself, it asks
first, and takes them off your trust list, which changes on your
relays at the next sync."
  (interactive nil kremvax-threads-mode kremvax-thread-mode kremvax-replies-mode
               kremvax-likes-mode kremvax-people-mode)
  (let* ((target (kremvax--target nil "Don't trust"))
         (author (plist-get target :author))
         (direct (kremvax--trusted-directly-p author)))
    (cond
     ((alist-get 'distrusted author)
      (let ((result (kremvax--change "undistrust" (plist-get target :person))))
        (when result
          (let* ((person (alist-get 'person result))
                 (name (kremvax--person-name person))
                 (path (kremvax--trust-path person)))
            (message "%s"
                     (cond ((not (alist-get 'changed result))
                            (format "You didn't mark %s as someone you don't trust, so nothing changed"
                                    name))
                           (path (format "You no longer mark %s as someone you don't trust, and trust them through %s again"
                                         name path))
                           (t (format "You no longer mark %s as someone you don't trust"
                                      name))))))))
     ((or (not direct)
          (y-or-n-p (format "You trust %s: stop, and mark them as someone you don't trust? "
                            (kremvax--who author))))
      (let ((result (kremvax--change "distrust" (plist-get target :person))))
        (when result
          (let ((name (kremvax--person-name (alist-get 'person result))))
            (message "%s"
                     (cond ((not (alist-get 'changed result))
                            (format "You already don't trust %s" name))
                           (direct
                            (format "You don't trust %s, and they are off your trust list, which changes at the next sync (%s)"
                                    name (kremvax--sync-key)))
                           (t (format "You don't trust %s: nobody's trust counts for them.  Kept on this machine; nothing was published"
                                      name)))))))))))

(defun kremvax--fold-muted-posts (person)
  "Fold again the posts of PERSON that RET showed in the thread buffer.
They are muted posts that were shown before PERSON was unmuted, and
should be folded now that PERSON is muted again."
  (let ((buffer (get-buffer "*kremvax thread*"))
        (pubkey (alist-get 'pubkey person)))
    (when buffer
      (with-current-buffer buffer
        (setq kremvax--expanded
              (seq-remove
               (lambda (key)
                 (and (eq (car key) 'muted)
                      (seq-find (lambda (post)
                                  (and (equal (alist-get 'id post) (cdr key))
                                       (equal (alist-get 'pubkey (alist-get 'author post))
                                              pubkey)))
                                (alist-get 'posts kremvax--show))))
               kremvax--expanded))))))

(defun kremvax-mute-author ()
  "Mute the author of the post at point, or unmute them.
In a thread list, that is the person who started the thread on this
line, in Likes, a person who likes the post on this line, and
in People, the person on this line.  A muted person's posts are hidden
here, and their likes don't count.  Mutes are kept on this machine:
nothing is published."
  (interactive nil kremvax-threads-mode kremvax-thread-mode kremvax-replies-mode
               kremvax-likes-mode kremvax-people-mode)
  (let* ((target (kremvax--target nil "Mute"))
         (author (plist-get target :author))
         (muted (if (eq (plist-get target :author-muted) 'ask)
                    (kremvax--with-errors (kremvax--muted-author-p author))
                  (plist-get target :author-muted))))
    (unless muted
      (kremvax--fold-muted-posts author))
    (let ((result (kremvax--change (if muted "unmute" "mute") "author"
                                   (plist-get target :person))))
      (when result
        (let ((name (kremvax--person-name (alist-get 'author result))))
          (message "%s"
                   (pcase (list muted (and (alist-get 'changed result) t))
                     ('(nil t) (format "Muted %s: their posts are hidden here; nothing was published"
                                       name))
                     ('(nil nil) (format "%s was already muted" name))
                     ('(t t) (format "Unmuted %s" name))
                     (_ (format "%s wasn't muted" name)))))))))

(defun kremvax-mute-thread ()
  "Mute the thread at point, or unmute it.
In People, that is the thread on this line.  A muted thread is folded
away at the end of its group's thread list.  Mutes are kept on this
machine: nothing is published."
  (interactive nil kremvax-threads-mode kremvax-thread-mode kremvax-replies-mode
               kremvax-likes-mode kremvax-people-mode)
  (let* ((target (kremvax--target t))
         (muted (plist-get target :thread-muted))
         (result (kremvax--change (if muted "unmute" "mute") "thread"
                                  (plist-get target :thread))))
    (when result
      (let ((subject (format "\"%s\""
                             (or (kremvax--clean-line
                                  (or (alist-get 'subject (alist-get 'thread result))
                                      (plist-get target :subject)))
                                 ""))))
        (message "%s"
                 (pcase (list muted (and (alist-get 'changed result) t))
                   ('(nil t) (format "Muted the thread %s; nothing was published" subject))
                   ('(nil nil) (format "The thread %s was already muted" subject))
                   ('(t t) (format "Unmuted the thread %s" subject))
                   (_ (format "The thread %s wasn't muted" subject))))))))

;;;; Writing

(defvar-local kremvax--draft-command nil
  "The `kremvax' command that sends this draft, without `--file -'.
It is (\"post\") for a new thread, whose Group header says where it
goes, or (\"reply\" POST) for a reply to the post POST.")

(defvar-local kremvax--draft-start nil
  "This draft as it was when it was started.
\\<kremvax-compose-mode-map>\\[kremvax-compose-kill] asks before throwing it away only when it changed.")

(defvar-local kremvax--draft-thread nil
  "The buffer of the thread, if this draft was started from its tree.")

(defvar-local kremvax--draft-what nil
  "What this draft is, for its header line, such as \"Reply to Kaz Ito\".")

(defvar-keymap kremvax-compose-mode-map
  :doc "Keys in a Kremvax draft."
  "C-c C-c" #'kremvax-compose-send
  "C-c C-k" #'kremvax-compose-kill)

(defun kremvax--headers-end ()
  "Where this draft's headers end: its first blank line, or its end."
  (save-excursion
    (goto-char (point-min))
    (if (re-search-forward "^[ \t]*$" nil t)
        (match-beginning 0)
      (point-max))))

(defun kremvax--match-header (limit)
  "Find the next header of this draft before LIMIT, for font lock.
Group 1 is the header's name and colon, and group 2 its value."
  (let ((end (min limit (kremvax--headers-end))))
    (and (< (point) end)
         (re-search-forward "^\\([A-Za-z-]+:\\)\\(.*\\)$" end t))))

(defvar kremvax-compose-font-lock-keywords
  '((kremvax--match-header
     (1 'kremvax-header)
     (2 (and (string-equal-ignore-case (match-string 1) "subject:") 'kremvax-subject)
        nil t))
    ("^>.*" 0 'kremvax-quote))
  "What font lock shows in a Kremvax draft: headers, and quoted lines.")

(define-derived-mode kremvax-compose-mode text-mode "Kremvax Draft"
  "Major mode for writing a Kremvax post: a new thread or a reply.
A draft is a few headers, a blank line, then the body, which is plain
text; start a line with > to quote.  A new thread has a Group header,
which says where it goes, and a Subject.  A reply has only a Subject,
which you may change, and goes to the group of its thread.

To mention someone you trust, write @ and their name, such as @nooga;
to mention anyone else, paste their npub.  They are told, whatever
groups they follow, unless it is in a quote or in code.

\\<kremvax-compose-mode-map>\\[kremvax-compose-send] sends the draft and closes it.  Your post shows at once in
the Kremvax buffers, and says not sent yet until a sync sends it to
your relays; one starts at once when `kremvax-sync-after-post' is
set.  If Kremvax can't post the draft (with no subject, say), it says
why, and the draft stays open.  \\[kremvax-compose-kill] throws the draft away.

\\{kremvax-compose-mode-map}"
  :interactive nil
  (setq-local font-lock-defaults '(kremvax-compose-font-lock-keywords t))
  (setq-local header-line-format '(:eval (kremvax--compose-header))))

(defun kremvax--compose-header ()
  "The header line of a draft."
  (string-replace
   "%" "%%"
   (concat " " kremvax--draft-what " · "
           (substitute-command-keys
            "\\<kremvax-compose-mode-map>\\[kremvax-compose-send] sends it · \\[kremvax-compose-kill] throws it away"))))

(defun kremvax--compose (draft command what &optional post)
  "Show DRAFT, the text `kremvax' started a draft with, in a new buffer.
COMMAND is the `kremvax' command that sends it, without `--file -',
and WHAT says what it is, such as \"Reply to Kaz Ito\".  Point waits
at the first header with no value, or else at the end.

From a tree, the draft takes the place of the tree and the post below
it, but if POST is the id of a post, that one stays above the draft."
  (let ((thread (if kremvax--tree (current-buffer) kremvax--thread-buffer))
        (buffer (generate-new-buffer
                 (format "*kremvax %s%s*" (downcase (substring what 0 1)) (substring what 1)))))
    (with-current-buffer buffer
      (kremvax-compose-mode)
      (insert (kremvax--clean draft))
      (setq kremvax--draft-command command
            kremvax--draft-thread thread
            kremvax--draft-start (buffer-string)
            kremvax--draft-what what)
      (set-buffer-modified-p nil)
      (goto-char (point-min))
      (unless (re-search-forward "^[A-Za-z-]+:[ \t]*$" (kremvax--headers-end) t)
        (goto-char (point-max))))
    (when (buffer-live-p thread)
      (kremvax--draft-window thread post))
    (pop-to-buffer-same-window buffer)))

(defun kremvax--group-here ()
  "The group for a new thread started here, or nil if there is none.
That is the group on this line in the groups buffer, or the group of
this thread list or thread."
  (cond ((derived-mode-p 'kremvax-groups-mode) (kremvax--group-at-point))
        ((derived-mode-p 'kremvax-threads-mode) kremvax--group)
        ((derived-mode-p 'kremvax-thread-mode) (alist-get 'group kremvax--show))))

(defun kremvax-post (&optional group)
  "Start a new thread in GROUP, in a buffer of its own.
Interactively, GROUP is the group on this line in the groups buffer,
or the group of this thread list or thread.  Without one, the draft's
Group header waits for you to fill it in.  The header decides where
the thread goes."
  (interactive (list (kremvax--group-here))
               kremvax-groups-mode kremvax-threads-mode kremvax-thread-mode)
  (kremvax--with-errors
    (kremvax--check-version)
    (let ((result (apply #'kremvax--run "post" (append (and group (list group))
                                                       '("--draft")))))
      (kremvax--compose (alist-get 'draft result) '("post")
                        (if group
                            (concat "New thread in " (kremvax--clean-line group))
                          "New thread")))))

(defun kremvax--headers-only (draft)
  "DRAFT with its headers and the blank line after them, but no body."
  (if (string-match "\n[ \t]*\n" draft)
      (substring draft 0 (match-end 0))
    draft))

(defun kremvax--reply (quote)
  "Start a reply to the post at point, quoting it if QUOTE."
  (let* ((post (or (kremvax--post-at-point) (user-error "No post here")))
         (id (alist-get 'id post))
         (draft (alist-get 'draft (kremvax--with-errors
                                    (kremvax--run "reply" id "--draft")))))
    (kremvax--compose (if quote draft (kremvax--headers-only draft))
                      (list "reply" id)
                      (concat "Reply to " (kremvax--person-name (alist-get 'author post)))
                      (and (not quote) id))))

(defun kremvax-reply ()
  "Reply to the post at point, in a buffer of its own.
The draft starts with the thread's subject and an empty body, as
Gnus's followup does; F or R quotes the post instead.  From a tree,
the post stays above the draft."
  (interactive nil kremvax-thread-mode)
  (kremvax--reply nil))

(defun kremvax-reply-with-quote ()
  "Reply to the post at point, quoting it, in a buffer of its own.
The draft starts with the thread's subject and the post quoted, and
point waits below the quote."
  (interactive nil kremvax-thread-mode)
  (kremvax--reply t))

(defun kremvax--close-draft ()
  "Kill this draft's buffer, and close its window as `quit-window' does."
  (let ((window (get-buffer-window (current-buffer)))
        (thread kremvax--draft-thread))
    (cond ((not window) (kill-buffer))
          ((and (buffer-live-p thread) (buffer-local-value 'kremvax--tree thread))
           (kremvax--tree-return thread))
          (t (quit-window t window)))))

(defun kremvax--line-with (property value)
  "The start of the first line whose PROPERTY is VALUE, or nil."
  (save-excursion
    (goto-char (point-min))
    (let ((match (text-property-search-forward property value t)))
      (and match (prop-match-beginning match)))))

(defun kremvax--show-posted (posted)
  "Put point on POSTED, from `kremvax post' or `kremvax reply', where it is drawn.
That is the post in its thread's buffer, and its thread in its group's
thread list, in the buffer and in each window showing it.  In a tree,
the post shows below."
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (let ((place (cond ((and (derived-mode-p 'kremvax-thread-mode)
                               (equal kremvax--thread-id (alist-get 'thread posted)))
                          (kremvax--line-with 'kremvax-post-start (alist-get 'id posted)))
                         ((and (derived-mode-p 'kremvax-threads-mode)
                               (equal kremvax--group (alist-get 'group posted)))
                          (kremvax--line-with 'kremvax-thread (alist-get 'thread posted))))))
        (when place
          (goto-char place)
          (dolist (window (get-buffer-window-list buffer nil t))
            (set-window-point window place))
          (when kremvax--tree
            (kremvax--tree-show (alist-get 'id posted))))))))

(defun kremvax--global-sync-key ()
  "The key for `kremvax-sync' in the Kremvax buffers, for messages."
  (substitute-command-keys "\\<kremvax-groups-mode-map>\\[kremvax-sync]"))

(defun kremvax--and-list (words)
  "WORDS as \"a\", \"a and b\" or \"a, b and c\"."
  (if (cdr words)
      (concat (string-join (butlast words) ", ") " and " (car (last words)))
    (or (car words) "")))

(defun kremvax--mentioning (posted)
  "Whom POSTED, from `kremvax post' or `kremvax reply', mentions, or \"\"."
  (let ((people (append (alist-get 'mentioned posted) nil)))
    (if people
        (concat ", mentioning " (kremvax--and-list (mapcar #'kremvax--name-in-text people)))
      "")))

(defun kremvax--unmatched-note (posted)
  "A note on the @words of POSTED that named nobody you trust, or nil."
  (let ((words (mapcar (lambda (word) (concat "@" (kremvax--clean-line word)))
                       (alist-get 'unmatched posted))))
    (when words
      (concat (kremvax--and-list words)
              (if (cdr words)
                  " aren't anyone you trust, so they stayed text: paste their npubs to mention them"
                " isn't anyone you trust, so it stayed text: paste their npub to mention them")))))

(defun kremvax--sent (what &optional note)
  "Say that WHAT was posted, then sync to send it, and say NOTE after that.
Without `kremvax-sync-after-post', say that it goes with the next
sync, and NOTE, in one message."
  (if kremvax-sync-after-post
      (progn
        (when note
          (setq kremvax--sync-notes (append kremvax--sync-notes (list note))))
        (kremvax-sync (concat what "; syncing to send it")))
    (message "%s; it goes to your relays with the next sync (%s)%s"
             what (kremvax--global-sync-key) (if note (concat ".  " note) ""))))

(defun kremvax-compose-send ()
  "Send this draft, close it, and redraw the Kremvax buffers.
The post is kept here and shows at once, and goes to your relays with
the next sync, which starts now if `kremvax-sync-after-post' is set.
If Kremvax can't post the draft, it says why, and the draft stays.

Say whom the post mentions, and once the sync ends, which @words named
nobody you trust and stayed text."
  (interactive nil kremvax-compose-mode)
  (let* ((text (buffer-substring-no-properties (point-min) (point-max)))
         (posted (condition-case err
                     (apply #'kremvax--run-with-input text
                            (append kremvax--draft-command '("--file" "-")))
                   (kremvax-error
                    (user-error "Not sent: %s"
                                (if (member (kremvax--error-kind err) '("draft" "error"))
                                    (kremvax--clean-line (cadr err))
                                  (kremvax--describe-error err))))))
         (subject (kremvax--clean-line (alist-get 'subject posted))))
    (kremvax--close-draft)
    (kremvax--refresh-all)
    (kremvax--show-posted posted)
    (kremvax--sent (concat (if (alist-get 'parent posted)
                               (format "Posted your reply in \"%s\"" subject)
                             (format "Posted \"%s\" in %s" subject
                                     (kremvax--clean-line (alist-get 'group posted))))
                           (kremvax--mentioning posted))
                   (kremvax--unmatched-note posted))))

(defun kremvax-compose-kill ()
  "Throw this draft away, asking first if you wrote anything in it."
  (interactive nil kremvax-compose-mode)
  (when (or (equal (buffer-substring-no-properties (point-min) (point-max))
                   kremvax--draft-start)
            (y-or-n-p "Throw this draft away? "))
    (kremvax--close-draft)
    (message "Draft thrown away; nothing was posted")))

(defun kremvax--post-words (post)
  "The start of POST's own words, to tell which post it is.
Quoted lines are left out, and so is a line such as \"Kaz Ito wrote:\"
before them.  A post that only quotes is told by its time instead."
  (let* ((lines (split-string (substring-no-properties
                               (kremvax--name-mentions (or (alist-get 'body post) "")
                                                       (alist-get 'mentions post)))
                              "\n"))
         (own (seq-remove #'string-blank-p
                          (seq-keep (lambda (pair)
                                      (let ((line (car pair)) (next (cadr pair)))
                                        (unless (or (string-prefix-p ">" line)
                                                    (and (string-suffix-p ":" line)
                                                         (string-prefix-p ">" (or next ""))))
                                          line)))
                                    (seq-mapn #'list lines (append (cdr lines) '(nil)))))))
    (if own
        (concat "\"" (truncate-string-to-width
                      (kremvax--clean-line (string-join own " ")) 50 nil nil "…")
                "\"")
      (format-time-string "of %Y-%m-%d %H:%M" (alist-get 'created_at post)))))

(defun kremvax-delete-post ()
  "Delete your own post at point, after asking.
Kremvax deletes it here, and asks your relays to delete it at the
next sync, which starts now if `kremvax-sync-after-post' is set.
Copies may survive on relays that don't honor the request."
  (interactive nil kremvax-thread-mode)
  (let* ((post (or (kremvax--post-at-point) (user-error "No post here")))
         (id (alist-get 'id post)))
    (unless (alist-get 'mine post)
      (user-error "That's %s's post: you can only delete your own"
                  (kremvax--person-name (alist-get 'author post))))
    (unless (alist-get 'body post)
      (user-error "That post is deleted already"))
    (when (y-or-n-p (format "Delete your post %s? "
                            (kremvax--post-words post)))
      (kremvax--with-errors
        (kremvax--run "delete" id "--yes"))
      (kremvax--refresh-all)
      (if kremvax-sync-after-post
          (kremvax-sync "Deleted your post; syncing to ask your relays to delete it")
        (message "Deleted your post here; your relays are asked to delete it at the next sync (%s)"
                 (kremvax--global-sync-key))))))

;;;; Likes

(defun kremvax--post-shown-at-point ()
  "The post at point, or an error if it is folded away or deleted."
  (let ((fold (get-text-property (line-beginning-position) 'kremvax-toggle))
        (post (kremvax--post-at-point)))
    (cond ((and fold
                (not (eq (car fold) 'older))
                (not (member fold kremvax--expanded)))
           (user-error "RET shows what is folded here first"))
          ((not post) (user-error "No post here"))
          ((not (alist-get 'body post)) (user-error "That post was deleted")))
    post))

(defun kremvax-who-likes ()
  "Say who likes the post at point: you, the people you trust, then the rest.
In Likes, that is your post on this line.
Say too how many likes don't count, because you muted the person or
the reading mode hides their posts."
  (interactive nil kremvax-thread-mode kremvax-likes-mode)
  (message "%s" (if (derived-mode-p 'kremvax-likes-mode)
                    (kremvax--your-likes-text (kremvax--liked-post-at-point))
                  (kremvax--likes-text (kremvax--post-shown-at-point)))))

(defun kremvax-like-post ()
  "Like the post at point, or take your like back.
Likes are public.  The like, or the request to delete it, goes to your
relays at the next sync, which starts now if `kremvax-sync-after-post'
is set."
  (interactive nil kremvax-thread-mode)
  (let* ((post (kremvax--post-shown-at-point))
         (whose (concat (kremvax--person-name (alist-get 'author post)) "'s post"))
         (liked (alist-get 'mine (alist-get 'likes post))))
    (when (alist-get 'mine post)
      (user-error "You can't like your own post"))
    (let ((result (kremvax--with-errors
                    (kremvax--run (if liked "unlike" "like") (alist-get 'id post)))))
      ;; Not `kremvax show', which would mark new posts read.
      (setf (alist-get 'likes post) (alist-get 'likes result))
      (kremvax--thread-render)
      (cond
       ((not (alist-get 'changed result))
        (message "%s" (if liked
                          (concat "You didn't like " whose ", so nothing changed")
                        (concat "You already like " whose))))
       ((not liked)
        (kremvax--sent (concat "You like " whose)))
       (kremvax-sync-after-post
        (kremvax-sync (concat "You no longer like " whose "; syncing to take that back")))
       (t
        (message "You no longer like %s; your relays are asked to delete the like at the next sync (%s)"
                 whose (kremvax--global-sync-key)))))))

;;;; Browse

(defvar kremvax--scanned-homes nil
  "The homes whose groups Browse has scanned for in this session.
Each is a name from `kremvax--home-name', which is nil for the usual
home.  Browse scans the first time it opens for a home.")

(defvar-local kremvax--browse nil
  "What `kremvax browse' printed, for the Browse buffer.")

(defvar-local kremvax--browse-open nil
  "The branches unfolded in Browse, by name.
The symbol `other' stands for the groups of other Nostr clients.")

(defvar-keymap kremvax-browse-mode-map
  :doc "Keys in Kremvax's Browse buffer."
  "RET" #'kremvax-browse-open
  "SPC" #'kremvax-browse-open
  "TAB" #'kremvax-browse-toggle
  "n" #'kremvax-browse-next
  "p" #'kremvax-browse-previous
  "u" #'kremvax-browse-toggle-subscription
  "S" #'kremvax-browse-scan
  "g" #'kremvax-sync
  "q" #'kremvax-browse-quit)

(define-derived-mode kremvax-browse-mode special-mode "Kremvax Browse"
  "Major mode for Kremvax's Browse buffer: every group seen on your relays.
Groups are a tree of names, such as comp, comp.lang and comp.lang.lisp.
A branch, marked ▸, or ▾ when it is unfolded, has groups under it, and
its counts include theirs.  Each line counts the threads and posts of
the last 30 days, then everyone who has posted there, and says how long
ago the last post was, and subscribed for the groups you follow.  The
groups with posts only from other Nostr clients are folded at the end.

\\<kremvax-browse-mode-map>\\[kremvax-browse-toggle] folds and unfolds the branch on this line.  RET looks into the
group on this line, its threads, without subscribing, and \\[kremvax-browse-toggle-subscription] subscribes
to it, or unsubscribes.

Browse shows what is stored here.  The first time it opens in a
session, it scans your relays for groups, in the background; reading
works meanwhile.  \\[kremvax-browse-scan] scans again, and with a prefix argument, \\[universal-argument] \\[kremvax-browse-scan], only
the branch or group on this line.

\\{kremvax-browse-mode-map}"
  :interactive nil
  (setq-local kremvax--refresh #'kremvax--browse-draw)
  (setq-local revert-buffer-function (lambda (&rest _) (kremvax--browse-draw)))
  (setq-local mode-line-process '(:eval (kremvax--mode-line)))
  (setq-local header-line-format '(:eval (kremvax--browse-header)))
  (setq truncate-lines t))

(defun kremvax--browse-header ()
  "The header line of Browse."
  (let ((days (alist-get 'recent_days kremvax--browse))
        (prefix (and (kremvax--scanning-p)
                     (process-get kremvax--scan-process 'kremvax-prefix))))
    (string-replace
     "%" "%%"
     (concat " "
             (string-join
              (delq nil
                    (list "Groups on your relays"
                          (and days (concat "last " (kremvax--count days "day")))
                          (cond (prefix
                                 (format "scanning %s..." (kremvax--clean-line prefix)))
                                ((kremvax--scanning-p) "scanning...")
                                (kremvax--scans-waiting "scan waiting for the sync")
                                (kremvax--scan-status)
                                (t "not scanned yet"))))
              " · ")))))

(defun kremvax--browse-compact (node)
  "NODE, or the name under it to show in its place.
A name that is only a branch, with one name under it, adds nothing:
rec, rec.music and rec.music.bach show as rec.music.bach alone, as
Kremvax shows them."
  (let ((children (alist-get 'children node)))
    (if (and (null (alist-get 'own node)) (= (length children) 1))
        (kremvax--browse-compact (elt children 0))
      node)))

(defun kremvax--browse-rows (nodes depth other &optional all)
  "The lines of Browse for NODES at DEPTH, each as (NODE DEPTH OTHER).
OTHER is non-nil for the groups of other Nostr clients.  The names
under a folded branch are left out, unless ALL."
  (seq-mapcat (lambda (node)
                (let ((node (kremvax--browse-compact node)))
                  (cons (list node depth other)
                        (and (or all (member (alist-get 'group node) kremvax--browse-open))
                             (kremvax--browse-rows (alist-get 'children node)
                                                   (1+ depth) other all)))))
              nodes))

(defun kremvax--people (n)
  "N people, or 1 person."
  (if (= n 1) "1 person" (format "%d people" n)))

(defun kremvax--browse-cells (node now)
  "The counts on NODE's line in Browse, as a list of strings.
They are its groups, if it is a branch, then its threads and posts in
the last days, its people, and its age, counted back from NOW."
  (let ((total (alist-get 'total node))
        (children (alist-get 'children node)))
    (list (if (seq-empty-p children) "" (kremvax--count (alist-get 'groups node) "group"))
          (kremvax--count (or (alist-get 'recent_threads total) 0) "thread")
          (kremvax--count (or (alist-get 'recent_posts total) 0) "post")
          (kremvax--people (or (alist-get 'people total) 0))
          (let ((last (alist-get 'last_post_at total)))
            (if last (kremvax--age last now) "")))))

(defun kremvax--browse-columns (name cells widths)
  "NAME, with its indent and mark, and CELLS, its counts, in columns.
WIDTHS are the widths of the columns, NAME's first.  Each cell is
lined up on the right of its column but the last, the age, and spaces
at the end go."
  (string-trim-right
   (concat (truncate-string-to-width name (car widths) nil ?\s "…")
           (mapconcat (lambda (cell)
                        (concat "  " (if (cdr cell)
                                         (string-pad (car cell) (cdr cell) nil t)
                                       (car cell))))
                      (seq-mapn #'cons cells (append (cdr widths) '(nil)))
                      ""))))

(defun kremvax--browse-line (row widths now)
  "The line for ROW in Browse, an item from `kremvax--browse-rows'.
WIDTHS are the widths of the columns, from `kremvax--browse-widths',
and NOW is the time to count ages back from."
  (pcase-let* ((`(,node ,depth ,other) row)
               (name (alist-get 'group node))
               (branch (not (seq-empty-p (alist-get 'children node))))
               (group (and (alist-get 'own node) name)))
    (propertize
     (concat " "
             (kremvax--browse-columns
              (concat (make-string (* 2 depth) ?\s)
                      (cond ((not branch) " ")
                            ((member name kremvax--browse-open) "▾")
                            (t "▸"))
                      " "
                      (kremvax--clean-line name))
              (kremvax--browse-cells node now)
              widths)
             (if (and group (seq-contains-p (alist-get 'subscribed kremvax--browse) group))
                 (propertize "  subscribed" 'face 'kremvax-subscribed)
               "")
             "\n")
     'kremvax-browse-line (if other (cons 'other name) name)
     'kremvax-browse-name name
     'kremvax-browse-branch (and branch name)
     'kremvax-group group)))

(defun kremvax--browse-widths (rows others now)
  "The widths of the columns of Browse, wide enough for every name.
ROWS are all the lines, from `kremvax--browse-rows', folded or not,
and OTHERS the count of the other clients' groups.  The widths are
those of the name, then of each count but the age.  NOW is the time
to count ages back from."
  (let ((cells (append (and (> others 0) (list (list (kremvax--count others "group") "" "" "")))
                       (mapcar (lambda (row) (butlast (kremvax--browse-cells (car row) now)))
                               rows))))
    (cons (min 44 (seq-reduce (lambda (width row)
                                (max width (+ (* 2 (nth 1 row)) 2
                                              (string-width (kremvax--clean-line
                                                             (alist-get 'group (car row)))))))
                              rows (if (> others 0) (length "▸ Other clients") 0)))
          (and cells
               (apply #'seq-mapn (lambda (&rest column)
                                   (apply #'max (mapcar #'string-width column)))
                      cells)))))

(defun kremvax--browse-render ()
  "Draw Browse again from what `kremvax browse' printed."
  (let* ((groups (alist-get 'groups kremvax--browse))
         (others (alist-get 'other_clients kremvax--browse))
         (count (seq-reduce (lambda (sum node) (+ sum (or (alist-get 'groups node) 0)))
                            others 0))
         (open (memq 'other kremvax--browse-open))
         (now (float-time))
         (widths (kremvax--browse-widths
                  (append (kremvax--browse-rows groups 0 nil t)
                          (kremvax--browse-rows others 1 t t))
                  count now)))
    (kremvax--redraw
     'kremvax-browse-line
     (lambda ()
       (if (and (seq-empty-p groups) (seq-empty-p others))
           (insert "\n"
                   (if (or (kremvax--scanning-p) kremvax--scans-waiting)
                       "Looking for groups on your relays..."
                     (substitute-command-keys
                      "No groups seen yet.  \\<kremvax-browse-mode-map>\\[kremvax-browse-scan] scans your relays for some."))
                   "\n")
         (dolist (row (kremvax--browse-rows groups 0 nil))
           (insert (kremvax--browse-line row widths now)))
         (when (> count 0)
           (insert (propertize
                    (concat " "
                            (kremvax--browse-columns
                             (concat (if open "▾" "▸") " Other clients")
                             (list (kremvax--count count "group"))
                             widths)
                            "\n")
                    'kremvax-browse-line 'other
                    'kremvax-browse-branch 'other
                    'help-echo "Groups with posts only from other Nostr clients"))
           (when open
             (insert (propertize "   Groups with posts only from other Nostr clients:\n"
                                 'face 'kremvax-hidden))
             (dolist (row (kremvax--browse-rows others 1 t))
               (insert (kremvax--browse-line row widths now))))))))))

(defun kremvax--browse-draw ()
  "Redraw Browse from the local store."
  (setq kremvax--browse (kremvax--run "browse"))
  (kremvax--browse-render))

;;;###autoload
(defun kremvax-browse ()
  "Browse every group seen on your relays, to look into them or subscribe.
Show what is stored here at once.  The first time in a session, also
scan your relays for groups, in the background, and redraw when the
scan ends."
  (interactive)
  (kremvax--with-errors
    (kremvax--check-version)
    (let* ((home (kremvax--home-name))
           (old (get-buffer "*kremvax browse*"))
           (buffer (get-buffer-create "*kremvax browse*")))
      (condition-case err
          (with-current-buffer buffer
            (unless (derived-mode-p 'kremvax-browse-mode)
              (kremvax-browse-mode))
            (kremvax--browse-draw)
            (unless old
              (goto-char (point-min))))
        (error
         (unless old
           (kill-buffer buffer))
         (signal (car err) (cdr err))))
      (pop-to-buffer-same-window buffer)
      (unless (member home kremvax--scanned-homes)
        (push home kremvax--scanned-homes)
        (kremvax--scan nil)
        (with-current-buffer buffer
          (kremvax--browse-render))))))

(defun kremvax-browse-toggle ()
  "Fold or unfold the branch on this line: the groups under it."
  (interactive nil kremvax-browse-mode)
  (let ((branch (get-text-property (line-beginning-position) 'kremvax-browse-branch))
        (name (get-text-property (line-beginning-position) 'kremvax-browse-name)))
    (cond
     (branch
      (setq kremvax--browse-open (if (member branch kremvax--browse-open)
                                     (remove branch kremvax--browse-open)
                                   (cons branch kremvax--browse-open)))
      (kremvax--browse-render))
     (name (user-error "No groups under %s" (kremvax--clean-line name)))
     (t (user-error "No group on this line")))))

(defun kremvax-browse-open ()
  "Look into the group on this line, without subscribing.
On a line that is only a branch, fold or unfold it."
  (interactive nil kremvax-browse-mode)
  (let ((group (kremvax--group-at-point)))
    (if group
        (kremvax-threads group)
      (kremvax-browse-toggle))))

(defun kremvax-browse-next ()
  "Go to the next line of Browse."
  (interactive nil kremvax-browse-mode)
  (unless (kremvax--next-line-where 'kremvax-browse-line 1)
    (message "No more groups")))

(defun kremvax-browse-previous ()
  "Go to the previous line of Browse."
  (interactive nil kremvax-browse-mode)
  (unless (kremvax--next-line-where 'kremvax-browse-line -1)
    (message "No earlier groups")))

(defun kremvax-browse-toggle-subscription ()
  "Subscribe to the group on this line, or unsubscribe from it.
Subscribing syncs to fetch the group's posts; unsubscribing asks first."
  (interactive nil kremvax-browse-mode)
  (let ((group (kremvax--group-at-point))
        (name (get-text-property (line-beginning-position) 'kremvax-browse-name)))
    (cond
     ((and group (member group (append (alist-get 'subscribed kremvax--browse) nil)))
      (kremvax-unsubscribe group))
     (group (kremvax-subscribe group))
     (name (user-error (substitute-command-keys
                        "%s is a branch, not a group: \\<kremvax-browse-mode-map>\\[kremvax-browse-toggle] shows the groups under it")
                       (kremvax--clean-line name)))
     (t (user-error "No group on this line")))))

(defun kremvax-browse-scan (&optional branch)
  "Scan your relays for groups and posts, in the background.
With a prefix argument, scan only BRANCH, the branch or group on this
line, and the groups under it.  Browse redraws when the scan ends, and
reading works meanwhile."
  (interactive (list (and current-prefix-arg
                          (or (get-text-property (line-beginning-position)
                                                 'kremvax-browse-name)
                              (user-error "No group or branch on this line to scan"))))
               kremvax-browse-mode)
  (kremvax--with-errors
    (kremvax--check-version)
    (kremvax--scan branch)
    (let ((browse (get-buffer "*kremvax browse*")))
      (when browse
        (with-current-buffer browse
          (kremvax--browse-render))))))

(defun kremvax-browse-quit ()
  "Put Browse away and go back."
  (interactive nil kremvax-browse-mode)
  (quit-window))

;;;; The People screen

(defvar-local kremvax--people nil
  "What People is drawn from: what `kremvax trusted' printed, and `kremvax muted'.
A cons of the two.")

(defvar-local kremvax--people-you nil
  "What People's You section is drawn from.
An alist of what `kremvax whoami', `kremvax profile' and `kremvax
relays' printed, under `whoami', `profile' and `relays'.")

(defvar-keymap kremvax-people-mode-map
  :doc "Keys in Kremvax's People buffer."
  "RET" #'kremvax-people-open
  "n" #'kremvax-people-next
  "p" #'kremvax-people-previous
  "t" #'kremvax-trust-author
  "x" #'kremvax-distrust-author
  "m" #'kremvax-mute-author
  "M" #'kremvax-mute-thread
  "T" #'kremvax-trust
  "+" #'kremvax-trust-deeper
  "-" #'kremvax-trust-shallower
  "W" #'kremvax-people-copy-npub
  "g" #'kremvax-sync)

(define-derived-mode kremvax-people-mode special-mode "Kremvax People"
  "Major mode for Kremvax's People buffer: whom you trust, and what you muted.
It starts with you: your name and npub, where your secret key and
config are, your relays, and the versions of Kremvax and kremvax.el
running.  Then it lists the people you trust, who are on your public
trust list; the people you trust through them, as far as the trust
depth goes, with whom each is trusted through; the people you don't
trust; and the people and threads you muted.  The last two are kept
on this machine.

\\<kremvax-people-mode-map>The keys for trust and mutes act on the person or the thread on this
line as they do on a post: \\[kremvax-trust-author] trusts them, or stops trusting them, \\[kremvax-distrust-author] marks
them as someone you don't trust, or undoes it, \\[kremvax-mute-author] unmutes a person, and
\\[kremvax-mute-thread] a thread.  \\[kremvax-trust] trusts someone by the npub they gave you, or by name.
\\[kremvax-trust-deeper] and \\[kremvax-trust-shallower] change the trust depth: how far your trust spreads through the
trust lists of the people you trust.  Every Kremvax buffer redraws
after each, and point stays on the same person.

\\[kremvax-people-open] on a thread you muted opens it, and \\[kremvax-people-copy-npub] copies the npub of the person on
this line, or yours on your Public key line.

\\{kremvax-people-mode-map}"
  :interactive nil
  (setq-local kremvax--refresh #'kremvax--people-draw)
  (setq-local revert-buffer-function (lambda (&rest _) (kremvax--people-draw)))
  (setq-local mode-line-process '(:eval (kremvax--mode-line)))
  (setq-local header-line-format '(:eval (kremvax--people-header)))
  (setq truncate-lines t))

(defun kremvax--people-header ()
  "The header line of People."
  (let ((depth (alist-get 'depth (car kremvax--people))))
    (string-replace
     "%" "%%"
     (concat " "
             (string-join
              (delq nil
                    (list "People"
                          (and depth
                               (format "trust depth %d: %s" depth
                                       (substitute-command-keys
                                        "\\<kremvax-people-mode-map>\\[kremvax-trust-deeper] and \\[kremvax-trust-shallower] change it")))
                          (if (kremvax--syncing-p) "syncing..." kremvax--sync-status)))
              " · ")))))

(defun kremvax--people-people (known)
  "Everyone in KNOWN, what People is drawn from, in the order drawn."
  (let ((trusted (car known)))
    (append (mapcar (lambda (entry) (alist-get 'person entry)) (alist-get 'trusted trusted))
            (alist-get 'through_others trusted)
            (mapcar (lambda (entry) (alist-get 'person entry)) (alist-get 'distrusted trusted))
            (mapcar (lambda (entry) (alist-get 'author entry)) (alist-get 'authors (cdr known))))))

(defun kremvax--known-person (known pubkey)
  "The person with PUBKEY in KNOWN, what People is drawn from, or nil."
  (seq-find (lambda (person) (equal (alist-get 'pubkey person) pubkey))
            (kremvax--people-people known)))

(defun kremvax--known-muted-p (known pubkey)
  "Whether you muted PUBKEY, from KNOWN, what People is drawn from."
  (and (seq-find (lambda (entry) (equal (alist-get 'pubkey (alist-get 'author entry)) pubkey))
                 (alist-get 'authors (cdr known)))
       t))

(defun kremvax--people-known ()
  "What People was last drawn from, or nil if it isn't open."
  (let ((buffer (get-buffer "*kremvax people*")))
    (and buffer (buffer-local-value 'kremvax--people buffer))))

(defun kremvax--person-notes (npubs)
  "What you know of each of NPUBS, as an alist from npub to a note, or nil.
It comes from what People was drawn from, or else from `kremvax
trusted' and `kremvax muted', and is nil if they fail."
  (let ((known (or (kremvax--people-known)
                   (ignore-errors
                     (cons (kremvax--run "trusted") (kremvax--run "muted"))))))
    (seq-keep
     (lambda (npub)
       (let* ((person (seq-find (lambda (person) (equal (alist-get 'npub person) npub))
                                (kremvax--people-people known)))
              (path (kremvax--trust-path person))
              (notes (delq nil
                           (list (cond ((alist-get 'distrusted person) "you don't trust them")
                                       (path (concat "you trust them through " path))
                                       ((alist-get 'trusted person) "you trust them"))
                                 (and person
                                      (kremvax--known-muted-p known (alist-get 'pubkey person))
                                      "you muted them")))))
         (and notes (cons npub (string-join notes ", ")))))
     npubs)))

(defun kremvax--people-name (person width)
  "PERSON's name, and ! if they have the name of someone you trust.
Cut or padded to WIDTH columns, the name first, so that ! stays."
  (let* ((namesake (alist-get 'shares_trusted_name person))
         (name (truncate-string-to-width (kremvax--person-name person)
                                         (if namesake (- width 2) width) nil nil "…")))
    (truncate-string-to-width
     (if namesake
         (concat name " " (propertize "!" 'face 'kremvax-namesake
                                      'help-echo (concat "Not the " (kremvax--person-name person)
                                                         " you trust: the same name, another key")))
       name)
     width nil ?\s)))

(defun kremvax--people-person-line (section person width &optional detail)
  "The line for PERSON in SECTION of People, with their name in WIDTH columns.
SECTION is `trusted', `through', `distrusted' or `muted'.  DETAIL, if
any, goes after their npub."
  (let ((pubkey (alist-get 'pubkey person)))
    (propertize
     (concat "   " (kremvax--people-name person width)
             "  " (propertize (kremvax--short-npub (or (alist-get 'npub person) ""))
                              'face 'kremvax-hidden)
             (if (and detail (not (string-empty-p detail))) (concat "  " detail) "")
             "\n")
     'kremvax-people-line (cons section pubkey)
     'kremvax-people-key pubkey
     'kremvax-people-item person)))

(defun kremvax--people-thread-line (thread)
  "The line for THREAD, a thread you muted, in People."
  (let ((id (alist-get 'id thread))
        (group (alist-get 'group thread)))
    (propertize
     (concat "   "
             (if group
                 (concat "\"" (or (kremvax--clean-line (alist-get 'subject thread)) "") "\""
                         (propertize (concat " in " (kremvax--clean-line group))
                                     'face 'kremvax-hidden))
               (propertize (format "A thread not stored here (%s)" (substring id 0 8))
                           'face 'kremvax-hidden))
             "\n")
     'kremvax-people-line (cons 'thread id)
     'kremvax-people-key id
     'kremvax-people-item thread)))

(defun kremvax--people-hint (text)
  "Insert TEXT, a hint for an empty part of People, with its keys.
TEXT is given to `substitute-command-keys', so it writes \\=\\=' for '."
  (insert (propertize (concat "   " (substitute-command-keys
                                    (concat "\\<kremvax-people-mode-map>" text)))
                      'face 'kremvax-hidden)
          "\n"))

(defun kremvax--people-render ()
  "Draw People again from what `kremvax trusted' and `kremvax muted' printed."
  (let* ((trusted (car kremvax--people))
         (depth (or (alist-get 'depth trusted) 1))
         (direct (mapcar (lambda (entry) (alist-get 'person entry))
                         (alist-get 'trusted trusted)))
         (others (append (alist-get 'through_others trusted) nil))
         (distrusted (mapcar (lambda (entry) (alist-get 'person entry))
                             (alist-get 'distrusted trusted)))
         (muted-people (mapcar (lambda (entry) (alist-get 'author entry))
                               (alist-get 'authors (cdr kremvax--people))))
         (threads (append (alist-get 'threads (cdr kremvax--people)) nil))
         (width (min 30 (seq-reduce (lambda (width person)
                                      (max width (+ (string-width (kremvax--person-name person))
                                                    (if (alist-get 'shares_trusted_name person) 2 0))))
                                    (kremvax--people-people kremvax--people)
                                    10)))
         (heading (lambda (text)
                    (insert (propertize text 'face 'kremvax-header) "\n"))))
    (kremvax--redraw
     '(kremvax-people-line kremvax-people-key)
     (lambda ()
       (when kremvax--people-you
         (funcall heading "You")
         (kremvax--people-you-insert)
         (insert "\n"))
       (funcall heading "People you trust (✓), on your public trust list")
       (if direct
           (dolist (person direct)
             (insert (kremvax--people-person-line 'trusted person width)))
         (kremvax--people-hint "Nobody yet.  \\[kremvax-trust-author] on a post trusts its author, and \\[kremvax-trust] here trusts someone by the npub they gave you."))
       (insert "\n")
       (funcall heading (format "Trusted through them, at trust depth %d (✓ via)" depth))
       (cond (others
              (dolist (person others)
                (insert (kremvax--people-person-line
                         'through person width
                         (concat "via " (mapconcat #'kremvax--person-name
                                                   (alist-get 'via person) " → "))))))
             ((= depth 1)
              (kremvax--people-hint "Nobody at trust depth 1.  \\[kremvax-trust-deeper] spreads your trust to the people they trust."))
             ((null direct) (kremvax--people-hint "Nobody."))
             (t (kremvax--people-hint "Nobody yet: their trust lists come with each sync (\\[kremvax-sync]).")))
       (insert "\n")
       (funcall heading "People you don't trust (✗), kept on this machine")
       (if distrusted
           (dolist (person distrusted)
             (insert (kremvax--people-person-line 'distrusted person width)))
         (kremvax--people-hint "Nobody.  \\[kremvax-distrust-author] on someone here or on a post marks them as someone you don\\='t trust."))
       (insert "\n")
       (funcall heading "Muted, kept on this machine")
       (dolist (person muted-people)
         (insert (kremvax--people-person-line
                  'muted person width
                  ;; Their trust mark; the ! is beside their name.
                  (kremvax--person-marks (cons '(shares_trusted_name) person)))))
       (dolist (thread threads)
         (insert (kremvax--people-thread-line thread)))
       (unless (or muted-people threads)
         (kremvax--people-hint "Nothing.  \\[kremvax-mute-author] on a post mutes its author, and \\[kremvax-mute-thread] its thread."))))))

(defun kremvax--people-you-insert ()
  "Insert the lines of People's You section, from `kremvax--people-you'."
  (let* ((me (alist-get 'whoami kremvax--people-you))
         (name (kremvax--clean-line (alist-get 'name (alist-get 'profile kremvax--people-you))))
         (relays (append (alist-get 'relays (alist-get 'relays kremvax--people-you)) nil))
         (field (lambda (label value &rest properties)
                  (insert (apply #'propertize (format "   %-11s  %s" label value) properties)
                          "\n"))))
    (funcall field "Name" (if (seq-empty-p name) "none yet" name))
    (funcall field "Public key" (alist-get 'npub me)
             'kremvax-people-item me 'kremvax-people-you t)
    (funcall field "Secret key" (concat (abbreviate-file-name (alist-get 'secret_key_file me))
                                        ": keep a backup, and never share it"))
    (funcall field "Config" (abbreviate-file-name (alist-get 'config_file me)))
    (funcall field "Relays" (if relays
                                (mapconcat #'kremvax--clean-line relays ", ")
                              "none yet: `kremvax relay add URL' in a terminal adds one"))
    (funcall field "Kremvax" (kremvax--program-version))
    (funcall field "kremvax.el" (or kremvax-version "unknown"))))

(defun kremvax--people-draw ()
  "Redraw People from the local store."
  (setq kremvax--people (cons (kremvax--run "trusted") (kremvax--run "muted")))
  (setq kremvax--people-you (list (cons 'whoami (kremvax--run "whoami"))
                                  (cons 'profile (kremvax--run "profile"))
                                  (cons 'relays (kremvax--run "relays"))))
  (kremvax--people-render))

;;;###autoload
(defun kremvax-people ()
  "Show whom you trust, and the people and threads you muted.
Above them is you: your name and npub, where your secret key and
config are, your relays, and the versions of Kremvax and kremvax.el.
The people you trust are on your public trust list.  Through their
trust lists you trust more people, as far as the trust depth goes.
The people you don't trust, and your mutes, are kept on this machine."
  (interactive)
  (kremvax--with-errors
    (kremvax--check-version)
    (let* ((old (get-buffer "*kremvax people*"))
           (buffer (get-buffer-create "*kremvax people*")))
      (condition-case err
          (with-current-buffer buffer
            (unless (derived-mode-p 'kremvax-people-mode)
              (kremvax-people-mode))
            (kremvax--people-draw)
            (unless old
              (goto-char (point-min))
              (kremvax--next-line-where 'kremvax-people-line 1)))
        (error
         (unless old
           (kill-buffer buffer))
         (signal (car err) (cdr err))))
      (pop-to-buffer-same-window buffer))))

(defun kremvax--people-target (thread)
  "What the keys for trust and mutes act on in People, for `kremvax--target'.
That is the person on this line, or with THREAD, the thread."
  (let ((line (get-text-property (line-beginning-position) 'kremvax-people-line))
        (item (get-text-property (line-beginning-position) 'kremvax-people-item)))
    (cond
     ((and thread (eq (car line) 'thread))
      (list :thread (cdr line)
            :subject (alist-get 'subject item)
            :thread-muted t))
     (thread (user-error "No thread on this line"))
     ((eq (car line) 'thread)
      (user-error (substitute-command-keys
                   "That's a thread you muted: \\<kremvax-people-mode-map>\\[kremvax-mute-thread] unmutes it")))
     (line
      (list :person (alist-get 'npub item)
            :author item
            :author-muted (kremvax--known-muted-p kremvax--people (cdr line))))
     (t (user-error "No one on this line")))))

(defun kremvax--read-person (prompt)
  "Read someone's npub or name with PROMPT."
  (let ((who (string-trim (read-string prompt))))
    (when (string-empty-p who)
      (user-error "No one given"))
    who))

(defun kremvax-trust (who)
  "Trust WHO, by the npub they gave you, or by name.
A name is looked for in the profiles stored here.  Anyone can copy a
name, so when several people use it, ask which key they gave you.
Your trust list is public: the change goes to your relays at the next
sync.  If you also trust someone else by the same name, say so.  In
People, point goes to them."
  (interactive (list (kremvax--read-person "Trust (the npub they gave you, or a name): ")))
  (let ((result (kremvax--trust (list :person who :known (kremvax--people-known))))
        (buffer (get-buffer "*kremvax people*")))
    (when (and result buffer)
      (with-current-buffer buffer
        (let ((place (kremvax--line-with
                      'kremvax-people-line
                      (cons 'trusted (alist-get 'pubkey (alist-get 'person result))))))
          (when place
            (goto-char place)
            (dolist (window (get-buffer-window-list buffer nil t))
              (set-window-point window place))))))))

(defun kremvax--depth-words (depth)
  "Whom you trust at trust DEPTH, in the words of Kremvax."
  (pcase depth
    (1 "only the people on your trust list")
    (2 "the people on your trust list, and the people they trust")
    (3 "the people on your trust list, the people they trust, and the people those trust")
    (_ (format "the people on your trust list, and the people %d steps beyond them"
               (1- depth)))))

(defun kremvax--change-depth (step)
  "Change the trust depth by STEP, 1 or -1, within the bounds of Kremvax."
  (let* ((now (kremvax--with-errors (kremvax--run "trust-depth")))
         (depth (alist-get 'depth now))
         (most (alist-get 'max now))
         (wanted (+ depth step)))
    (cond
     ((> wanted most)
      (message "The trust depth is already %d, the most it goes: you trust %s"
               depth (kremvax--depth-words depth)))
     ((< wanted 1)
      (message "The trust depth is already 1, the least: you trust %s"
               (kremvax--depth-words depth)))
     (t
      (let ((result (kremvax--change "trust-depth" (number-to-string wanted))))
        (when result
          (let ((depth (alist-get 'depth result)))
            (message "Trust depth %d: you trust %s%s"
                     depth (kremvax--depth-words depth)
                     (if (> step 0)
                         (format "; trust lists not fetched yet come with the next sync (%s)"
                                 (kremvax--sync-key))
                       "")))))))))

(defun kremvax-trust-deeper ()
  "Spread your trust one step further: to the people trusted by those you trust.
The trust depth goes up by one, as far as Kremvax allows.  It is kept
on this machine.  The trust lists it needs that aren't here yet come
with the next sync."
  (interactive)
  (kremvax--change-depth 1))

(defun kremvax-trust-shallower ()
  "Spread your trust one step less far.
The trust depth goes down by one, to 1 at the least, which is only the
people on your trust list.  It is kept on this machine."
  (interactive)
  (kremvax--change-depth -1))

(defun kremvax-people-open ()
  "Open the thread you muted on this line, to read it."
  (interactive nil kremvax-people-mode)
  (let ((line (get-text-property (line-beginning-position) 'kremvax-people-line)))
    (if (eq (car line) 'thread)
        (kremvax-thread-show (cdr line))
      (user-error "Only a thread you muted opens"))))

(defun kremvax-people-next ()
  "Go to the next person or thread in People."
  (interactive nil kremvax-people-mode)
  (unless (kremvax--next-line-where 'kremvax-people-line 1)
    (message "No more people or threads")))

(defun kremvax-people-previous ()
  "Go to the previous person or thread in People."
  (interactive nil kremvax-people-mode)
  (unless (kremvax--next-line-where 'kremvax-people-line -1)
    (message "No earlier people or threads")))

(defun kremvax-people-copy-npub ()
  "Copy the npub of the person on this line, or yours on your Public key line."
  (interactive nil kremvax-people-mode)
  (let* ((person (get-text-property (line-beginning-position) 'kremvax-people-item))
         (npub (or (alist-get 'npub person) (user-error "No one on this line"))))
    (kill-new npub)
    (message "Copied %s npub, %s"
             (if (get-text-property (line-beginning-position) 'kremvax-people-you)
                 "your"
               (concat (kremvax--person-name person) "'s"))
             npub)))

(provide 'kremvax)
;;; kremvax.el ends here
