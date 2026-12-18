EMACS ?= emacs

.PHONY: all compile checkdoc test lint clean

all: compile checkdoc test

compile:
	$(EMACS) -Q --batch -L . -L test --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile kremvax.el test/kremvax-test.el

# checkdoc only prints its warnings in batch, so this counts them and
# fails if there were any.
CHECKDOC = (let ((failed nil) (report checkdoc-create-error-function)) \
  (setq checkdoc-create-error-function \
        (lambda (&rest args) (setq failed t) (apply report args))) \
  (dolist (file command-line-args-left) (checkdoc-file file)) \
  (kill-emacs (if failed 1 0)))

checkdoc:
	$(EMACS) -Q --batch -l checkdoc --eval '$(CHECKDOC)' \
	  kremvax.el test/kremvax-test.el

test:
	$(EMACS) -Q --batch -L . -L test --eval '(setq load-prefer-newer t)' \
	  -l test/kremvax-test.el -f ert-run-tests-batch-and-exit

# package-lint isn't built into Emacs: this fetches it from MELPA into
# .lint/ the first time, so it needs the network, and `make all' doesn't.
lint:
	$(EMACS) -Q --batch \
	  --eval '(setq package-user-dir (expand-file-name ".lint"))' \
	  --eval '(require (quote package))' \
	  --eval '(add-to-list (quote package-archives) (quote ("melpa" . "https://melpa.org/packages/")) t)' \
	  --eval '(package-initialize)' \
	  --eval '(unless (package-installed-p (quote package-lint)) (package-refresh-contents) (package-install (quote package-lint)))' \
	  --eval '(require (quote package-lint))' \
	  -f package-lint-batch-and-exit kremvax.el

# Also what package-vc-install-from-checkout writes here.
clean:
	rm -f *.elc test/*.elc kremvax-autoloads.el kremvax-pkg.el
