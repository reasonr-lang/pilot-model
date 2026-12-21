#!/usr/bin/env bash
# Builds the demos' tools into /opt/reasonr, a Docker volume: reasonr (the
# compiler) and reasonrd (demo/reasonrd.yaml's engine). It runs in the Go
# container of compose.yaml (make demo-tools), so the machine needs only
# Docker. With the framework's checkouts mounted at /framework, from their
# working trees, whatever branch each has out; otherwise the versions of
# reasonrd.yaml. FLAGS: the framework's build-time flags, e.g. brnone.
set -euo pipefail
out=/opt/reasonr
manifest=demo/reasonrd.yaml
version=$(sed -n 's/^engine: [^ ]* //p' "$manifest")
export GOWORK=off GOFLAGS=-buildvcs=false

# With FLAGS the tools are built beside the others, named after them
# (reasonr-brnone, reasonrd-brnone): the framework's build tags reasonr_<flag>.
suffix= tags=
if [ -n "${FLAGS:-}" ]; then
	cp "$manifest" /tmp/reasonrd.yaml
	echo "flags: [${FLAGS}]" >> /tmp/reasonrd.yaml
	manifest=/tmp/reasonrd.yaml
	suffix="-${FLAGS//,/-}"
	tags="reasonr_${FLAGS//,/,reasonr_}"
fi

replace=()
if [ -f /framework/reasonr-engine/go.mod ]; then
	echo "From the framework's checkouts:"
	for r in reasonr-compiler reasonr-engine reasonr-stateless reasonr-postgres reasonr-mongodb reasonr-clickhouse reasonr-kafka reasonr-web pilot-geo; do
		printf '  %-20s %s\n' "$r" "$(git -C /framework/$r rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
	done
	(cd /framework/reasonr-compiler && go build -tags "$tags" -o "$out/reasonr$suffix" ./cmd/reasonr)
	(cd /framework/reasonr-engine && go build -o "$out/reasonr-build" ./cmd/reasonr-build)
	for m in reasonr-compiler reasonr-engine reasonr-engine/port reasonr-stateless reasonr-postgres \
		reasonr-mongodb reasonr-clickhouse reasonr-kafka reasonr-web/bundle pilot-geo; do
		replace+=(--replace "github.com/reasonr-lang/$m=/framework/$m")
	done
else
	echo "The released framework $version"
	GOBIN=/tmp/bin go install -tags "$tags" "github.com/reasonr-lang/reasonr-compiler/cmd/reasonr@$version"
	mv /tmp/bin/reasonr "$out/reasonr$suffix"
	GOBIN=$out go install "github.com/reasonr-lang/reasonr-engine/cmd/reasonr-build@$version"
fi
"$out/reasonr-build" -f "$manifest" -o "$out/reasonrd$suffix" "${replace[@]}"
cd /pilot && "$out/reasonr$suffix" mod download >/dev/null
echo "Built into the volume: $(ls "$out" | tr '\n' ' ')"
