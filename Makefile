# The model is checked with the released framework tools: reasonr (the
# compiler) and reasonrd (the engine with the pilot's native modules) from
# PATH; make tools installs them into $(go env GOPATH)/bin.
# reasonr from reasonr-compiler at COMPILER; reasonrd built by reasonr-build
# (reasonr-engine at REASONR) from reasonrd.yaml.
COMPILER ?= v0.8.1
REASONR ?= v0.8.1

.PHONY: check modules tools

# TEST_ARGS: the pipeline's, e.g. --affected --base origin/main in a pull
# request (reasonr-deploy's ci/model.sh).
check: modules
	reasonr fmt --check src
	reasonr check
	reasonrd test $(TEST_ARGS) src

# The modules of reasonr.yaml (auth, pilot-geo) into the module cache.
modules:
	reasonr mod download

tools:
	go install github.com/reasonr-lang/reasonr-compiler/cmd/reasonr@$(COMPILER)
	go install github.com/reasonr-lang/reasonr-engine/cmd/reasonr-build@$(REASONR)
	reasonr-build -f reasonrd.yaml -o "$${GOBIN:-$$(go env GOPATH)/bin}/reasonrd"

include demo/demo.mk

# The stages of continuous delivery (reasonr-release): commit — the fast
# checks, no service, run before every commit by .githooks/pre-commit
# (git config core.hooksPath .githooks) and first in a release, every
# repository at once; acceptance — the slower checks, against the
# services (REASONR_TEST_*), after it.
.PHONY: commit acceptance
commit: modules
	reasonr fmt --check src
	reasonr check
	reasonrd test --driver memory $(TEST_ARGS) src
acceptance: modules
	reasonrd test --driver api $(TEST_ARGS) src
