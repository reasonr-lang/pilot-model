# The model is checked with the released framework tools: reasonr (the
# compiler) and reasonrd (the engine with the pilot's native modules) from
# PATH; make tools installs them into $(go env GOPATH)/bin.
# reasonr from reasonr-compiler at COMPILER; reasonrd built by reasonr-build
# (reasonr-engine at REASONR) from reasonrd.yaml.
COMPILER ?= v0.7.11
REASONR ?= v0.7.11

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
	reasonr-build -f reasonrd.yaml -o "$$(go env GOPATH)/bin/reasonrd"

include demo/demo.mk
