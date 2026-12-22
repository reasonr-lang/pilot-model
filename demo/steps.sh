#!/usr/bin/env bash
# The demos' steps that run in the tools container (demo/compose.yaml) beside
# the engine: bash demo/steps.sh <step>. The Makefile's demo-* targets start
# what a step needs and call it; README.md tells what each shows.
set -eu
cd /pilot

E=http://engine:8080
E2=http://engine2:8081
CONFIG=${CONFIG:-demo/config/engine.yaml}
AUTH='Authorization: Test role=admin tenant=demo'

say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
run() { local c="$*"; printf '\033[2m+ %s\033[0m\n' "${c#command }"; "$@"; }
get() { curl -fsS -H "$AUTH" "${2:-$E}$1"; echo; }
post() { curl -sS -H "$AUTH" -H 'Content-Type: application/json' -X POST "${3:-$E}$1" -d "$2"; echo; }
field() { grep -o "\"$1\":\"[^\"]*\"" | head -1 | cut -d'"' -f4; }
mcp() {
	curl -sS -H "$AUTH" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' "$E/mcp" \
		-d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"$1\",\"arguments\":$2}}"
	echo
}
book() {
	post /api/Booking.Ride/Book "{\"riderName\":\"Ana Demo\",\"riderPhone\":\"+1512555$(printf %04d $((RANDOM % 10000)))\",
		\"pickupAddress\":\"Zilker Park, 2100 Barton Springs Rd, Austin, TX\",
		\"dropoffAddress\":\"Texas State Capitol, 1100 Congress Ave, Austin, TX\",
		\"vehicleClass\":\"economy\",\"note\":\"${1:-}\"}" "${2:-$E}"
}
completed() { get '/api/Booking.Ride/Rides?withStatus=completed&size=1' | field rideId; }
reasonrd() { command reasonrd "$@" --model src --config "$CONFIG"; }

case "${1:?a step}" in

ensure)
	# The tenant demo has the demo data (make demo-up loads them).
	if ! get '/api/Booking.Ride/Rides?size=1' | grep -q rideId; then
		command reasonrd demo load "Fareline in Austin" --tenant demo --url "$E" src
	fi
	;;

# Plan 0048: observability.
metrics)
	say "The metrics' catalog: every metric with what reads it (an alert, a runbook, a dashboard)"
	run command reasonrd telemetry metrics | head -14
	say "The engine's /metrics after the demo data: commands by method and outcome"
	curl -fsS http://engine:9100/metrics | grep -E '^reasonr_commands_total' | sort -t' ' -k2 -nr | head -12
	;;
slo)
	say "The calls without an objective of their own (@slo): they take engine.yaml's slo"
	printf '\033[2m+ reasonr check --slo src\033[0m\n'
	reasonr check --slo src 2>/dev/null | head -8 || true
	say "The booking's own objective, @slo(p99: 50ms), in the generated alert rules"
	command reasonrd telemetry rules --model src --config "$CONFIG" | grep -A7 'alert: ReasonrCommandSlow' | head -16
	;;
switches)
	say "Two processes on one store; info logs switched on for the tenant demo's Booking for 5 minutes"
	run reasonrd telemetry set logs.level=info --tenant demo --context Booking --for 5m
	sleep 3
	run reasonrd telemetry show
	say "A booking on each process: both log it at info now, with no restart"
	book "" >/dev/null
	book "" "$E2" >/dev/null
	;;
switches-off)
	run reasonrd telemetry reset --tenant demo --context Booking
	say "The journal: who changed what, when"
	run reasonrd telemetry log
	;;
traces)
	say "Traces switched on for the tenant demo for 10 minutes (they are off by default)"
	run reasonrd telemetry set traces.sample=100% --tenant demo --for 10m
	sleep 3
	say "A ride booked with the caller's traceparent, as the apps send it"
	tp="00-$(head -c16 /dev/urandom | od -An -tx1 | tr -d ' \n')-$(head -c8 /dev/urandom | od -An -tx1 | tr -d ' \n')-01"
	curl -sS -H "$AUTH" -H "traceparent: $tp" -H 'Content-Type: application/json' -X POST "$E/api/Booking.Ride/Book" \
		-d '{"riderName":"Ana Demo","riderPhone":"+15125550199","pickupAddress":"Zilker Park, 2100 Barton Springs Rd, Austin, TX","dropoffAddress":"Texas State Capitol, 1100 Congress Ave, Austin, TX","vehicleClass":"economy"}'
	echo
	echo "The trace: http://localhost:16686/trace/$(echo "$tp" | cut -d- -f2)"
	;;
rules)
	mkdir -p demo/.out/monitoring
	command reasonrd telemetry rules --model src --config "$CONFIG" > demo/.out/monitoring/rules.yaml
	rm -rf demo/.out/monitoring/dashboards
	command reasonrd telemetry dashboards --model src --config "$CONFIG" --out demo/.out/monitoring/dashboards >/dev/null
	echo "$(grep -c 'alert:' demo/.out/monitoring/rules.yaml) alerts, $(grep -c 'record:' demo/.out/monitoring/rules.yaml) recording rules, $(ls demo/.out/monitoring/dashboards | wc -l) dashboards"
	;;
load)
	say "Bookings for ${2:-60}s, a few a second"
	end=$((SECONDS + ${2:-60}))
	n=0
	while [ $SECONDS -lt $end ]; do book "" >/dev/null; n=$((n + 1)); sleep 0.2; done
	echo "$n bookings"
	;;

# Plan 0049: the language's tails.
search)
	say "One text index over the vehicle's plate and name (@text index byWords(plate, name)): words in any order, a word's start"
	run get '/api/Drivers.Driver/Vehicles?text=white%20camry' | cut -c1-300
	run get '/api/Drivers.Driver/Vehicles?text=FRL10' | cut -c1-300
	;;
history)
	id=$(completed)
	say "A ride's history names who made each step (by)"
	get "/api/Booking.Ride/History?rideId=$id" | sed 's/^{"items":\[//; s/},{"name"/}\n{"name"/g' |
		sed -n 's/^.\{0,2\}"name":"\([^"]*\)","text":"\([^"]*\)".*"by":"\([^"]*\)".*/  \1: \2 — by \3/p' | head -8
	;;
files)
	say "A licence photo over its @file(kind: image, max: 10MB) is refused at the upload"
	head -c 11000000 /dev/zero > /tmp/big.jpg
	run curl -sS -H "$AUTH" -H 'Content-Type: image/jpeg' --data-binary @/tmp/big.jpg \
		"$E/api/files?name=licence.jpg&for=Drivers.Driver.SubmitLicense.licensePhoto"
	echo
	say "A PDF is not an image"
	printf '%%PDF-1.7 demo' > /tmp/doc.pdf
	run curl -sS -H "$AUTH" -H 'Content-Type: application/pdf' --data-binary @/tmp/doc.pdf \
		"$E/api/files?name=licence.pdf&for=Drivers.Driver.SubmitLicense.licensePhoto"
	echo
	;;
scopes)
	say "A test step as an actor with a role besides its own: an employee who is also an admin"
	run command reasonrd test -v src/contexts/Drivers/tests/standing.test.rr:458 2>&1 | grep -E 'RUN|as |PASS|FAIL|error' | head -12
	;;
counters)
	say "Today's rides, counted by @sharded(8) counters every booking adds to without conflicts"
	run get /api/Reporting.DayCount/Today
	say "40 bookings at once: each adds 1 to today's booked, none lost to a conflict"
	for i in $(seq 1 40); do book "" >/dev/null & done
	wait
	sleep 2
	run get /api/Reporting.DayCount/Today
	;;
live)
	say "A live query with row diffs: the first result whole, then patches as rides are booked"
	(sleep 2; book "" >/dev/null; sleep 1; book "" >/dev/null) &
	timeout 6 curl -sN -H "$AUTH" -H 'Accept: text/event-stream' "$E/api/Booking.Ride/Rides?withStatus=booked&size=3&diffs=rows" | cut -c1-240 || true
	wait
	;;
gateway)
	say "A gateway process (:8081) serves the reads and the live queries, forwards the writes to the api process (:8080)"
	run get '/api/Reporting.DayCount/Today' "$E2"
	post /api/Booking.Ride/Book '{"riderName":"Ana Demo","riderPhone":"+15125550199","pickupAddress":"Zilker Park, 2100 Barton Springs Rd, Austin, TX","dropoffAddress":"Texas State Capitol, 1100 Congress Ave, Austin, TX","vehicleClass":"economy"}' "$E2"
	say "A live query on the gateway sees a booking made on the api process, told by Kafka's notification hub"
	(sleep 2; book "" >/dev/null) &
	timeout 5 curl -sN -H "$AUTH" -H 'Accept: text/event-stream' "$E2/api/Booking.Ride/Rides?withStatus=booked&size=2&diffs=rows" | cut -c1-240 || true
	wait
	;;

# Plan 0050: contexts as services.
context-store)
	say "Billing's records in a database of their own (contexts: {Billing: {main: billing}}), the rest in the main one"
	echo "Billing's cash desks, read through the engine: $(get /api/Billing.CashDesk/Desks | grep -o '"deskId"' | wc -l)"
	say "Billing's acceptance tests through the API on that layout"
	run command reasonrd test --driver api --config demo/config/billing-store.yaml $(ls src/contexts/Billing/tests/*.test.rr | grep -v fixtures) 2>&1 | grep '^ok\|FAIL' | sort | uniq -c
	;;
context-bus)
	say "Billing in its own process and database (:8081); the others in theirs (:8080); only Kafka between them"
	r=$(post /api/Geo.Region/Add '{"regionName":"Central Texas","regionCountry":"US","regionZone":"America/Chicago"}' | field id)
	post /api/Geo.City/Add "{\"cityCode\":\"austin\",\"cityName\":\"Austin\",\"inRegion\":\"$r\",\"cityCenter\":{\"lat\":30.2672,\"lon\":-97.7431}}" >/dev/null
	say "A base opened in Organization (:8080)…"
	run post /api/Organization.Base/Open '{"baseName":"North Lamar","baseCity":"austin","baseAddress":"8500 N Lamar Blvd","basePoint":{"lat":30.35,"lon":-97.71}}'
	sleep 3
	say "…is a cash desk in Billing's process (:8081), its event delivered over the bus"
	run get /api/Billing.CashDesk/Desks "$E2"
	;;
context-split)
	say "The test runner's process serves every context but Billing; Billing's calls go to its process (:8081)"
	run command reasonrd test --driver api --config demo/config/split-tests.yaml \
		$(ls src/contexts/Billing/tests/*.test.rr src/contexts/Payments/tests/*.test.rr | grep -v fixtures) 2>&1 | grep '^ok\|FAIL' | sort | uniq -c
	;;
owner)
	say "An actor by a field: a partner signed in is the owner whose account they are"
	grep -n 'actor Owner' src/contexts/Fleet/acl/auth.acl.rr
	run command reasonrd test -v src/contexts/Fleet/tests/owner.test.rr:24 2>&1 | sed -n '1,/--- PASS/p' | grep -v '^          \[' | head -24
	;;
move-load)
	say "Billing's and Fleet's commands for ${2:-30}s (about a thousand a second) while the context moves"
	run go run demo/load/main.go -url "$E" -dur "${2:-30}s" -pace 5ms
	;;
move)
	sleep "${2:-8}"
	say "Billing moves from the main store to billing under the load"
	run command reasonrd context move --context Billing --main billing --model src --config "$CONFIG"
	;;
move-drop)
	say "The old copy dropped from the main store"
	run command reasonrd context move --context Billing --drop-old main --model src --config "$CONFIG"
	;;
extract)
	say "What moving Billing apart takes: its reactions across the border, the units it would split"
	run reasonr extract Billing src 2>/dev/null | head -40
	;;

# Plan 0051: debugging.
journal)
	say "Every unit of work's call is journaled: the method, the caller, the arguments (the personal ones sealed)"
	;;
replay)
	id=$(completed)
	say "The unit of work that completed a ride, replayed on the current program"
	run reasonrd replay --tenant demo --entity "Booking.Ride:$id" --event rideCompleted | head -8
	rider=$(get '/api/Riders.Rider/Riders?size=1' | field riderId)
	say "A rider's sign-up replayed with the keys, then as a package without them: it stops at the first personal value"
	run reasonrd replay --tenant demo --entity "Riders.Rider:$rider" --event signedUp | head -3
	run reasonrd replay --tenant demo --entity "Riders.Rider:$rider" --event signedUp --no-keys | head -4 || true
	;;
correct)
	id=$(get '/api/Booking.Ride/Rides?withStatus=booked&size=1' | field rideId)
	say "An operator corrects a booked ride's fare; the history keeps who, when and why"
	run command reasonrd entity correct --model src --config "$CONFIG" --tenant demo --operator demo-operator \
		--set fare='"31.50"' --reason "the fare was quoted by phone" Booking.Ride "$id"
	echo "the fare now: $(get "/api/Booking.Ride/Details?rideId=$id" | grep -o '"fare":"[^"]*"')"
	say "A ledger line is never corrected (@nocorrect): it is put right by another line"
	run command reasonrd entity correct --model src --config "$CONFIG" --tenant demo --operator demo-operator \
		--set entryNote='"x"' --reason test Billing.Entry 00000000-0000-4000-8000-000000000001 || true
	;;
operator)
	op=(--model src --config "$CONFIG" --tenant demo --operator demo-operator)
	say "An operator reads records from the terminal: the booked rides"
	run command reasonrd query "${op[@]}" '[Booking.Ride].where(status == booked).sort(-bookedAt).limit(2)' | cut -c1-200
	id=$(get '/api/Booking.Ride/Rides?withStatus=booked&size=1' | field rideId)
	say "…and runs a dispatcher's command and query, logged with the operator's name"
	run command reasonrd call "${op[@]}" --role admin "Booking.Ride:$id.Cancel" '{"cancelReason":"the rider called"}'
	run command reasonrd call "${op[@]}" --role admin Reporting.DayCount.Today '{}'
	;;
map)
	say "The model's map for agents: the contexts, their sizes and what links them (vs the sources' size)"
	run reasonr map src 2>/dev/null | head -30
	echo "map: $(reasonr map src 2>/dev/null | wc -c) bytes; sources: $(cat $(find src -name '*.rr') | wc -c) bytes"
	say "Where the model speaks of completing (find)"
	run reasonr map --find Complete src 2>/dev/null | head -6
	say "An agent asks the editor's tools over MCP (reasonr mcp --dev): who calls Booking.Ride.complete, which tests reach Dispatch.Job.Complete"
	{
		echo '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"demo","version":"1"}}}'
		echo '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"callers","arguments":{"command":"Booking.Ride.complete"}}}'
		echo '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"tests_of","arguments":{"name":"Dispatch.Job.Complete"}}}'
	} | reasonr mcp --dev src 2>/dev/null | tail -2 | sed 's/.*"text":"//; s/","type".*//; s/\\n/\n/g' | head -12
	;;
usage)
	say "Units production never ran in the window (the usage bits the engine flushes hourly and at its stop)"
	run reasonrd usage report --tenant demo --window 30d > /tmp/usage.txt
	grep '^Never' /tmp/usage.txt
	echo "  e.g.: $(grep -c 'Fleet.Owner' /tmp/usage.txt) units of Fleet.Owner (no partner claimed an owner in the demo)"
	grep 'Fleet.Owner.Claim\|Fleet.Owner.Add' /tmp/usage.txt | head -2
	echo "  the booking ran, so it is not listed: $(grep -c 'command Booking.Ride.Book$' /tmp/usage.txt) lines"
	grep -A2 '^Rarely\|rarely' /tmp/usage.txt | head -3
	;;
scenarios)
	say "The booking tests as a readable document, in German"
	run reasonr scenarios --context Booking --lang de src 2>/dev/null | head -40
	;;
coverage)
	say "The arms of the model's ifs, matches and loops no test took"
	run command reasonrd test --coverage branches src 2>&1 | grep -E 'not covered|^ok|^    src/' | head -14
	;;

# Plan 0052: performance at scale.
program)
	say "The model built once into a program; the engine starts from it without compiling"
	run reasonr build --test -o /tmp/pilot.rrm src 2>/dev/null | tail -1
	ls -l /tmp/pilot.rrm
	started() {
		local s=$(date +%s%N)
		command reasonrd serve --test --model "$1" --listen "127.0.0.1:$2" >/dev/null 2>&1 &
		for _ in $(seq 1 600); do curl -fsS "http://127.0.0.1:$2/readyz" >/dev/null 2>&1 && break; sleep 0.05; done
		echo "started from $1 in $(( ($(date +%s%N) - s) / 1000000 )) ms"
		kill $!
	}
	started /tmp/pilot.rrm 18100
	started src 18101
	;;
stress)
	say "A stress run: the rate grows until something breaks, the report names what broke first"
	run command reasonrd perf stress --rate 1000/s --duration 10s --run positions src | tail -25
	;;
bench)
	say "Microbenchmarks of the tests' when steps (ns/op, allocs/op)"
	run command reasonrd test --bench --bench-time 200ms --run 'books a ride|completes' src | head -20
	;;
clickhouse)
	say "The analytics served from ClickHouse: rides and revenue by day and class"
	run get /api/Reporting.RideLine/Days | cut -c1-300
	;;

# Plan 0059: tours and hints.
tours)
	say "The apps' tours as the model declares them: a first visit's, a flag's, one whose step acts"
	grep -h -A1 '^tour ' src/apps/*/tours.rr | grep -v '^--'
	say "A tour drafted from a lesson (reasonr tour draft): a step for each step the lesson's person takes"
	printf '\033[2m+ reasonr tour draft --from "Your first shift" src\033[0m\n'
	reasonr tour draft --from "Your first shift" src 2>/dev/null
	say "The office's first look books a ride: it plays in a training tenant of its own, filled by the demo"
	t=$(curl -sS -X POST -H 'Authorization: Test tenant=demo role=admin' -H 'Content-Type: application/json' "$E/app/Office/_training" -d '{"tour":"FirstLook"}' | field tenant)
	echo "  the training tenant: $t"
	curl -fsS -H "Authorization: Test tenant=$t role=admin" "$E/api/Booking.Ride/Rides?size=3" | grep -o '"riderName":"[^"]*"' | head -3
	say "In the browser: http://localhost:8080/ui/Office — an employee's first visit starts the first look; the ? menu lists the tours and shows the hints"
	;;

# Plan 0053: the apps.
plurals)
	say "Plurals in texts (ICU): the driver's offer counts its seconds, the unit's going off duty its minutes"
	grep -h 'offerArrived\|wentOffline' src/contexts/Dispatch/model/unit.rr src/contexts/Dispatch/i18n/texts.de.rr | grep plural
	say "The notification the test sees; the apps fill the text in the person's language"
	command reasonrd test -v --run 'offers the job to a unit for 31 seconds' src 2>&1 | grep -m1 'notification offerArrived'
	;;
texts)
	say "The texts French misses in the Rider app, for a translator or an agent"
	run reasonr texts export --lang fr --app Rider -o /tmp/fr.json src
	head -c 600 /tmp/fr.json; echo
	say "Spanish is complete for the Rider; German is not"
	run reasonr texts check --lang es --app Rider src && echo "es: complete"
	run reasonr texts check --lang de --app Rider src 2>&1 | tail -3 || true
	;;
themes)
	say "Two tenants, two brands: the Rider's web manifest of each (before sign-in)"
	for t in demo lonestar; do echo "$t: $(curl -fsS "$E/ui/Rider/manifest.webmanifest?tenant=$t" | grep -o '"background_color":"[^"]*"\|"theme_color":"[^"]*"' | tr '\n' ' ')"; done
	say "The apps' manifest carries the tenant's brand and the language asked for"
	for t in demo lonestar; do
		echo "$t: $(curl -fsS -H "Authorization: Test role=admin tenant=$t" -H 'Accept-Language: de' "$E/app/Office" | grep -o '"lang":"[^"]*"\|"title":"[^"]*"\|"theme":{"name":"[^"]*","tokens":{[^}]*}' | head -3 | tr '\n' ' ')"
	done
	echo "In the browser: http://localhost:8080/ui/ — choose the tenant demo or lonestar, then an app and a person"
	;;
push)
	say "Keys for Web Push (VAPID): the public one is ui.push_key, the private one the push integration's"
	command reasonrd push keys | sed 's/^private: .*/private: (for the push integration; not shown)/'
	say "The apps' manifest gives the browsers the key to subscribe with; the Rider installs as a web app of its own"
	curl -fsS -H "Authorization: Test role=admin tenant=demo" "$E/app/Office" | grep -o '"pushKey":"[^"]*"'
	curl -fsS "$E/ui/Rider/manifest.webmanifest?tenant=demo" | grep -o '"name":"[^"]*"\|"start_url":"[^"]*"\|"display":"[^"]*"' | tr '\n' ' '; echo
	;;

# Plan 0054: the egress guard.
egress)
	say "A ride booked with a phone and a card number in its free-text note"
	id=$(book "Call me at +1 512 555 0134, I pay with card 4111 1111 1111 1111" | field id)
	say "What an external model gets over MCP: the rider's phone (@sensitive) and the note's findings (Presidio) as placeholders"
	mcp Booking.Ride.Details "{\"rideId\":\"$id\"}" > /tmp/answer.json
	grep -o '"structuredContent":.*' /tmp/answer.json | grep -o '"riderName":"[^"]*"\|"riderPhone":"[^"]*"\|"note":"[^"]*"'
	echo "(the name is not masked: the pilot does not mark riderName @sensitive — reasonr check --suggest-sensitive lists it)"
	;;
egress-block)
	say "mode: block — a call that would send a sensitive value or a card number is refused, and the refusal recorded"
	id=$(book "Call me at +1 512 555 0134, I pay with card 4111 1111 1111 1111" | field id)
	mcp Booking.Ride.Details "{\"rideId\":\"$id\"}" | cut -c1-300
	;;
suggest)
	say "Fields and parameters whose demo values look personal but are not @sensitive"
	printf '\033[2m+ reasonr check --suggest-sensitive --presidio http://presidio:3000 src\033[0m\n'
	reasonr check --suggest-sensitive --presidio http://presidio:3000 src 2>&1 | grep -E 'look personal|— mark it' | head -12
	;;

# Plan 0055: compiling to Go (measured, stopped).
profile)
	say "A CPU profile of the pilot's acceptance tests (reasonrd test --cpuprofile)"
	run command reasonrd test --cpuprofile /tmp/cpu.out src | tail -2
	go tool pprof -top -nodecount=12 /tmp/cpu.out 2>/dev/null | sed -n '6,20p'
	say "The interpreter's share with what it calls (cum): high in memory, where nothing waits on a database"
	go tool pprof -top -focus=runtime/vm /tmp/cpu.out 2>/dev/null | grep '^Showing nodes'
	echo "Under load on PostgreSQL the interpreter's own time was 1.9 % of the CPU (plan 0055 §7): compiling to Go would save 1–3 %, so the plan stopped at G0."
	;;

# Plan 0056: the framework's flags.
flags)
	say "The framework's run-time flags: name, default, owner, since"
	run command reasonrd flags
	say "What turns each the other way (the tests run once with each)"
	run command reasonrd flags --flipped
	;;
flag-move)
	t=${2:-demo}
	if [ -n "${REASONR_FLAGS:-}" ]; then on="on (REASONR_FLAGS=$REASONR_FLAGS)"; else on=off; fi
	say "The tenant $t moved to the store moved, port.loadRows $on"
	echo "+ reasonrd tenant move --tenant $t --main moved"
	s=$(date +%s%N)
	command reasonrd tenant move --tenant "$t" --main moved --model src --config demo/config/move-tenant.yaml 2>&1 | grep -v 'name it in'
	echo "took $(( ($(date +%s%N) - s) / 1000000 )) ms"
	;;
api-diff)
	say "The engine's API against its last release (the same check runs in each repository's CI)"
	rm -rf /tmp/engine && git clone -q /framework/reasonr-engine /tmp/engine
	git -C /tmp/engine checkout -q "$(git -C /framework/reasonr-engine rev-parse HEAD)"
	command -v apidiff >/dev/null || GOFLAGS= go install golang.org/x/exp/cmd/apidiff@latest
	printf 'go 1.27.4\n\nuse (\n\t/tmp/engine\n\t/tmp/engine/port\n\t/framework/reasonr-compiler\n)\n' > /tmp/go.work
	cd /tmp/engine && GOWORK=/tmp/go.work bash ci/api-diff.sh > /tmp/api.txt 2>&1 || true
	grep -v '^go: ' /tmp/api.txt | grep -B1 -A8 -i 'incompatible changes' | head -24
	grep -c ': added$' /tmp/api.txt | sed 's/$/ compatible additions/'
	tail -1 /tmp/api.txt
	;;
build-flags)
	say "A build-time flag (make demo-tools FLAGS=brnone): the new bytecode instruction br.none/br.some in its build only"
	for r in reasonr reasonr-brnone; do echo "$r build --dump-bytecode: $($r build --dump-bytecode src 2>/dev/null | grep -c 'br\.none\|br\.some') fused branches"; done
	say "The pilot's tests on the engine built with it: the same results"
	run reasonrd-brnone test src
	;;

*)
	echo "steps.sh: no step $1" >&2
	exit 2
	;;
esac
