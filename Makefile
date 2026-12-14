# The model is checked with the released framework tools: reasonr (the
# compiler) and reasonrd (the engine with the pilot's native modules) from
# PATH; make tools installs them into $(go env GOPATH)/bin.
# reasonr from reasonr-compiler at COMPILER; reasonrd built by reasonr-build
# (reasonr-engine at REASONR) from reasonrd.yaml.
COMPILER ?= v0.7.6
REASONR ?= v0.7.6

.PHONY: check modules tools

check: modules
	reasonr fmt --check src
	reasonr check
	reasonrd test src

# The modules of reasonr.yaml (auth, pilot-geo) into the module cache.
modules:
	reasonr mod download

tools:
	go install github.com/tycheg/reasonr-compiler/cmd/reasonr@$(COMPILER)
	go install github.com/tycheg/reasonr-engine/cmd/reasonr-build@$(REASONR)
	reasonr-build -f reasonrd.yaml -o "$$(go env GOPATH)/bin/reasonrd"
