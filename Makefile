EMACS ?= emacs

.PHONY: all compile checkdoc test clean

all: compile checkdoc test

compile:
	$(EMACS) -Q --batch -L . --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile kremvax.el

checkdoc:
	$(EMACS) -Q --batch --eval '(checkdoc-file "kremvax.el")'

test:
	$(EMACS) -Q --batch -L . -L test --eval '(setq load-prefer-newer t)' \
	  -l test/kremvax-test.el -f ert-run-tests-batch-and-exit

clean:
	rm -f *.elc test/*.elc
