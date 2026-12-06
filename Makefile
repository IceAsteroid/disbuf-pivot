# Run the checks for disbuf-pivot.

EMACS ?= emacs
ELPA ?= $(HOME)/.emacs.d/elpa

LOAD_PATH = -L .

# Locate the consult package directory under ELPA without splitting on spaces
# or matching non-directory files (such as GNU ELPA .signed files) or sibling
# consult-* extension packages.
define FIND_CONSULT
consult_dir=""; \
for d in "$(ELPA)"/consult-[0-9]*/; do \
	if [ -d "$$d" ]; then consult_dir="$${d%/}"; break; fi; \
done; \
test -n "$$consult_dir" || { \
	printf '%s\n' "missing consult under $(ELPA)"; exit 1; \
}
endef

# The optional consult library is checked by `check-consult', not by
# `check', so the required checks do not need consult.
FILES = $(wildcard *.el)
CONSULT_FILES = disbuf-pivot-tab-bar-consult.el
CHECK_FILES = $(filter-out $(CONSULT_FILES),$(FILES))

.PHONY: all check check-consult check-deps-consult \
        compile compile-consult checkdoc checkdoc-consult test test-consult

all: check

check: compile test

check-consult: check-deps-consult compile-consult checkdoc-consult test-consult

check-deps-consult:
	@$(FIND_CONSULT)

compile:
	@tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	cp $(CHECK_FILES) "$$tmp"/; \
	$(EMACS) -Q --batch -L "$$tmp" \
		-f batch-byte-compile "$$tmp"/*.el

compile-consult: check-deps-consult
	@$(FIND_CONSULT); \
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	cp $(CHECK_FILES) $(CONSULT_FILES) "$$tmp"/; \
	$(EMACS) -Q --batch -L "$$tmp" \
		-L "$$consult_dir" -f batch-byte-compile \
		"$$tmp"/$(CONSULT_FILES)

checkdoc:
	@for file in $(CHECK_FILES); do \
		printf '== %s\n' "$$file"; \
		$(EMACS) -Q --batch $(LOAD_PATH) \
			--eval "(progn (require 'checkdoc) (checkdoc-file \"$$file\"))"; \
	done

checkdoc-consult: check-deps-consult
	@$(FIND_CONSULT); \
	for file in $(CONSULT_FILES); do \
		printf '== %s\n' "$$file"; \
		$(EMACS) -Q --batch $(LOAD_PATH) -L "$$consult_dir" \
			--eval "(progn (require 'checkdoc) (checkdoc-file \"$$file\"))"; \
	done

test:
	eldev test

test-consult: check-deps-consult
	@$(FIND_CONSULT); \
	CONSULT_DIR="$$consult_dir" DISBUF_PIVOT_TEST_CONSULT=1 eldev \
		--setup '(add-to-list (quote load-path) (expand-file-name (getenv "CONSULT_DIR")))' \
		test -X 5 -f tab-frame-test.el "consult tab reader"
