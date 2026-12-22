# The pilot's demos: make demo-help lists them, demo/README.md tells what
# each shows. Everything runs in containers (demo/compose.yaml): the machine
# needs only Docker.

# FRAMEWORK: a directory with the framework's checkouts side by side
# (reasonr-compiler, reasonr-engine, …) to build the tools from; by default
# the pilot's siblings when they are there, otherwise the released versions
# of demo/reasonrd.yaml.
FRAMEWORK ?= $(if $(wildcard ../reasonr-engine/go.mod),$(abspath ..))
export FRAMEWORK

DC := docker compose -f demo/compose.yaml
RUN := $(DC) run --rm -T tools
STEP := $(RUN) bash demo/steps.sh
PSQL := $(DC) exec -T postgres psql -U reasonr -At
CH := $(DC) exec -T clickhouse clickhouse-client --user reasonr --password reasonr -q
# $(call demo_data,tenant): the demo data loaded into a tenant.
demo_data = reasonrd demo load "Fareline in Austin" --tenant $(1) --url http://engine:8080 src

# $(call engine,config): the engine on :8080 with a configuration of demo/config
# (recreated when it changes); $(call engine2,config[,flags]) the second process.
engine = CONFIG=demo/config/$(1).yaml $(DC) --profile engine up -d --wait postgres engine
engine2 = CONFIG2=demo/config/$(1).yaml ROLES2="$(2)" $(DC) --profile engine2 up -d --wait engine2
# $(call fresh,db…): the databases made empty, the engine's processes stopped
# first (the next $(call engine,…) starts them on the new ones).
fresh = $(DC) stop engine engine2 >/dev/null 2>&1; $(DC) up -d --wait postgres && for d in $(1); do \
	$(PSQL) -d postgres -c "drop database if exists $$d with (force)" -c "create database $$d" >/dev/null; done
# The base demo: engine.yaml on fareline with the demo data (make demo-up once).
base = $(call engine,engine) && $(STEP) ensure
say = @printf '\n\033[1m== %s\033[0m\n'

.PHONY: demo-help demo-tools demo-up demo-down demo-clean demo-shell demo-logs demo-all

demo-help: ## this list
	@grep -E '^demo-[a-z0-9-]+:.*## ' $(MAKEFILE_LIST) | sed 's/^[^:]*://; s/:.*## /\t/' | expand -t 24

demo-tools: ## build reasonr and reasonrd in a container (once, and after a framework change)
	$(RUN) bash demo/build.sh

demo-up: ## PostgreSQL and the engine with the demo data, the apps at http://localhost:8080/ui/
	$(call fresh,fareline)
	CONFIG=demo/config/engine.yaml $(DC) --profile engine up -d --wait --force-recreate engine
	$(RUN) $(call demo_data,demo)
	@echo "The apps: http://localhost:8080/ui/ — choose the tenant demo, an app and a person"

demo-down: ## stop the demos and remove their data (the tools stay)
	$(DC) --profile '*' down --remove-orphans
	docker volume rm -f fareline-demo_pg >/dev/null

demo-clean: demo-down ## remove the tools and the Go caches too
	docker volume rm -f fareline-demo_bin fareline-demo_go fareline-demo_cache >/dev/null

demo-shell: ## a shell with reasonr and reasonrd beside the running demos
	$(DC) run --rm tools bash

demo-logs: ## the engine's log
	$(DC) logs -f engine

# Plan 0048: observability.
.PHONY: demo-metrics demo-slo demo-switches demo-traces demo-monitoring demo-outage

demo-metrics: ## 0048 O1: the metrics' catalog and the engine's /metrics
	$(base)
	$(STEP) metrics

demo-slo: ## 0048 O5: calls without an @slo, the booking's objective in the alert rules
	$(STEP) slo

demo-switches: ## 0048 O2–O3: info logs switched on for one tenant's context in two processes at once
	$(base)
	$(call engine2,engine2)
	$(STEP) switches
	@sleep 1
	$(say) "The info lines of both processes (no restart): process, method, outcome"
	@$(DC) logs --since 20s engine engine2 2>/dev/null | grep '"level":"info","msg":"command".*Booking' | \
		sed 's/"time":"[^"]*",//; s/,"duration".*//' | cut -c1-160
	$(STEP) switches-off

demo-traces: ## 0048 O4: a booking's trace in Jaeger, traces switched on at run time
	$(base)
	$(DC) --profile jaeger up -d jaeger
	@sleep 2
	$(STEP) traces
	@echo "Jaeger: http://localhost:16686 (service reasonrd)"

demo-monitoring: ## 0048 O5–O6: Prometheus with the generated rules, Grafana with the generated dashboards
	$(base)
	$(STEP) rules
	$(DC) --profile monitoring up -d --force-recreate prometheus grafana
	$(STEP) load 20
	@echo "Grafana: http://localhost:3000 (dashboards ReasonR · …); Prometheus: http://localhost:9090/alerts"

demo-outage: demo-monitoring ## 0048 O5: the database stopped under load fires ReasonrDependencyFailing (about 3 minutes)
	$(say) "PostgreSQL stopped; bookings go on for 170 s"
	$(DC) stop postgres
	-$(STEP) load 170
	$(say) "The alerts in Prometheus"
	@curl -fsS http://localhost:9090/api/v1/alerts | grep -o '"alertname":"[^"]*"\|"state":"[^"]*"' | paste - - | sort -u
	$(DC) start postgres

# Plan 0049: the language's tails.
.PHONY: demo-search demo-history demo-files demo-scopes demo-counters demo-live demo-gateway demo-coverage

demo-search: ## 0049 T1: one text index over two fields
	$(base)
	$(STEP) search

demo-history: ## 0049 T2: a ride's history names who made each step
	$(base)
	$(STEP) history

demo-files: ## 0049 T2: file limits (@file kind and size) at the upload
	$(base)
	$(STEP) files

demo-scopes: ## 0049 T3: a test step as an actor with a role besides its own (.as(e, role:))
	$(STEP) scopes

demo-counters: ## 0049 T3: today's rides on @sharded counters, 40 bookings at once
	$(base)
	$(STEP) counters

demo-live: ## 0049 T4: a live query sending row patches (?diffs=rows)
	$(base)
	$(STEP) live

demo-gateway: ## 0049 T4: a gateway process apart, the notification hub on Kafka
	$(DC) --profile kafka up -d --wait kafka
	$(call engine,hub) && $(STEP) ensure
	$(call engine2,gateway,--roles gateway)
	$(STEP) gateway

demo-coverage: ## 0049 T5: the model's branch arms no test took
	$(STEP) coverage

# Plan 0050: bounded contexts as services.
.PHONY: demo-context-store demo-context-bus demo-context-split demo-owner demo-context-move demo-extract

demo-context-store: ## 0050 C1: Billing in a database of its own
	$(call fresh,apart billing tests billing_tests)
	$(call engine,context-store)
	$(RUN) $(call demo_data,demo)
	$(STEP) context-store
	$(say) "Where the rows are: Billing's in billing, none in the main database"
	@for d in apart billing; do echo "$$d: $$($(PSQL) -d $$d -c "select count(*) from e_billing__entry") ledger lines, $$($(PSQL) -d $$d -c "select count(*) from e_billing__cash_desk") desks, $$($(PSQL) -d $$d -c "select count(*) from e_booking__ride") rides"; done

demo-context-bus: ## 0050 C2: Billing in its own process and database, its events over Kafka
	$(DC) --profile kafka up -d --wait kafka
	$(call fresh,apart billing)
	$(call engine,bus-main)
	$(call engine2,bus-billing)
	$(STEP) context-bus
	@for d in apart billing; do echo "$$d: $$($(PSQL) -d $$d -c "select count(*) from e_billing__cash_desk") Billing desks"; done

demo-context-split: ## 0050 C3: the acceptance tests on split processes
	$(call fresh,split)
	$(call engine2,split-billing)
	$(STEP) context-split

demo-owner: ## 0050 C4: an actor by a unique field (actor Owner = Auth.User by account)
	$(STEP) owner

demo-context-move: ## 0050 C5: Billing moved to its own store under load, no action failed
	$(call fresh,moving moving_billing)
	$(call engine,move)
	$(RUN) $(call demo_data,demo)
	@docker rm -f fareline-demo-move >/dev/null 2>&1 || true
	$(DC) run -T -d --name fareline-demo-move -e CONFIG=demo/config/move.yaml tools bash demo/steps.sh move 8 >/dev/null
	$(STEP) move-load 45
	@for i in $$(seq 180); do [ "$$(docker inspect -f '{{.State.Running}}' fareline-demo-move)" = false ] && break; sleep 1; done
	@docker logs fareline-demo-move 2>&1 | tail -8; docker rm -f fareline-demo-move >/dev/null 2>&1 || true
	$(DC) run --rm -T -e CONFIG=demo/config/move.yaml tools bash demo/steps.sh move-drop
	@for d in moving moving_billing; do echo "$$d: $$($(PSQL) -d $$d -c "select count(*) from e_billing__entry") ledger lines"; done

demo-extract: ## 0050 C5: what moving Billing apart takes (reasonr extract)
	$(STEP) extract

# Plan 0051: debugging.
.PHONY: demo-journal demo-replay demo-correct demo-operator demo-map demo-usage demo-scenarios

demo-journal: ## 0051 G1: the call journal, the personal arguments sealed
	$(base)
	$(STEP) journal
	@echo "units of work: $$($(PSQL) -d fareline -c "select count(distinct position) from ev_events where tenant='demo'"), calls journaled: $$($(PSQL) -d fareline -c "select count(*) from ev_calls where tenant='demo'")"
	@echo "a rider's sign-up, its phone sealed apart:"
	@$(PSQL) -d fareline -c "select method || ' ' || args::text || ' sealed: ' || left(sealed::text, 60) || '…' from ev_calls where tenant='demo' and method='SignUp' limit 1"

demo-replay: ## 0051 G2: a ride's completion replayed exactly; without the keys, stopped at a personal value
	$(base)
	$(STEP) replay

demo-correct: ## 0051 G3: an operator corrects a ride, the audit event kept; @nocorrect refused
	$(base)
	$(STEP) correct
	@echo "the event kept: $$($(PSQL) -d fareline -c "select name || ' ' || args::text || ' by ' || by from ev_events where tenant='demo' and name='_corrected' order by position desc limit 1")"

demo-operator: ## 0051 G3: an operator's query and commands from the terminal
	$(base)
	$(STEP) operator

demo-map: ## 0051 G4: the model's map for agents and the editor's tools over MCP
	$(STEP) map

demo-usage: ## 0051 G6: what production never ran (a month simulated)
	$(base)
	$(DC) restart engine >/dev/null
	$(say) "A month simulated: an empty usage day 29 days ago, so today's units are not too young to judge"
	@$(PSQL) -d fareline -c "insert into rt_usage select program, current_date - 29, false, decode(repeat('00', length(bits)), 'hex') from rt_usage where day = current_date and not month on conflict do nothing" >/dev/null
	$(STEP) usage

demo-scenarios: ## 0051 G7: the booking tests as a readable document in German
	$(STEP) scenarios

# Plan 0052: performance at scale.
.PHONY: demo-program demo-stress demo-bench demo-clickhouse

demo-program: ## 0052 P1: the engine started from a built program against from the sources
	$(STEP) program

demo-stress: ## 0052 P4: a stress run, the report naming what broke first (about a minute)
	$(STEP) stress

demo-bench: ## 0052 P5: microbenchmarks of the tests' steps
	$(STEP) bench

demo-clickhouse: ## 0052 P6: the analytics in ClickHouse, the columns' codecs by kind at zstd
	$(DC) --profile clickhouse up -d --wait clickhouse
	$(call fresh,reports)
	$(CH) "drop database if exists an_demo sync"
	$(call engine,clickhouse)
	$(RUN) $(call demo_data,demo)
	@sleep 3
	$(STEP) clickhouse
	$(say) "The columns' codecs by their type"
	@$(CH) "select type, compression_codec, count() from system.columns where database = 'an_demo' and compression_codec != '' group by 1, 2 order by 3 desc limit 8 format PrettyCompact"
	$(say) "On disk"
	@$(CH) "select formatReadableSize(sum(data_compressed_bytes)) compressed, formatReadableSize(sum(data_uncompressed_bytes)) raw from system.parts where database = 'an_demo' and active format PrettyCompact"

# Plan 0053: the apps.
.PHONY: demo-plurals demo-texts demo-themes demo-push

demo-plurals: ## 0053 U1: plurals in texts (ICU)
	$(STEP) plurals

demo-texts: ## 0053 U2: a language's missing texts exported, checked
	$(STEP) texts

demo-themes: ## 0053 U3: two tenants in two brands, the apps' language
	$(call fresh,brands)
	$(call engine,themes)
	$(STEP) themes

demo-push: ## 0053 U4: the Rider as a web app of its own, the Web Push key
	$(call fresh,brands)
	$(call engine,themes)
	$(STEP) push

# Plan 0054: the egress guard.
.PHONY: demo-egress demo-suggest

demo-egress: ## 0054 K1–K3: what an external model gets, masked by Presidio's analyzer; then blocked
	$(DC) --profile presidio up -d --wait presidio
	$(call engine,egress) && $(STEP) ensure
	$(STEP) egress
	@$(DC) logs --since 15s engine 2>/dev/null | grep '"msg":"egress"' | sed 's/.*"via"/  the record: "via"/' | tail -1
	$(call engine,egress-block)
	$(STEP) egress-block
	@$(DC) logs --since 15s engine 2>/dev/null | grep '"msg":"egress"' | sed 's/.*"via"/  the record: "via"/' | tail -1

demo-suggest: ## 0054 K4: demo values that look personal but are not marked
	$(DC) --profile presidio up -d --wait presidio
	$(STEP) suggest

# Plan 0055: compiling to Go (measured, stopped at G0).
.PHONY: demo-profile

demo-profile: ## 0055 G0: a CPU profile of the tests, the interpreter's share
	$(STEP) profile

# Plan 0059: tours and hints.
.PHONY: demo-tours

demo-tours: ## 0059 R1–R7: the apps' tours, one drafted from a lesson, a training tenant for a tour that acts
	$(base)
	$(STEP) tours

# Plan 0056: the framework's flags.
.PHONY: demo-flags demo-flag-move demo-build-flags demo-api-diff

demo-flags: ## 0056 F1: the run-time flags
	$(STEP) flags

demo-flag-move: ## 0056 F1: a tenant's move with port.loadRows off, then on
	$(call fresh,moved)
	$(call engine,move-tenant)
	$(RUN) $(call demo_data,flagoff)
	$(RUN) $(call demo_data,flagon)
	$(STEP) flag-move flagoff
	$(DC) run --rm -T -e REASONR_FLAGS=port.loadRows tools bash demo/steps.sh flag-move flagon

demo-build-flags: ## 0056 F2: a build-time flag: a new bytecode instruction in its build only
	$(RUN) sh -c 'command -v reasonrd-brnone >/dev/null' || $(DC) run --rm -T -e FLAGS=brnone tools bash demo/build.sh
	$(STEP) build-flags

demo-api-diff: ## 0056 F3: the engine's API against its last release (needs FRAMEWORK)
	$(STEP) api-diff

# Every demo in turn.
DEMOS := demo-up demo-metrics demo-slo demo-switches demo-traces demo-monitoring \
	demo-search demo-history demo-files demo-scopes demo-counters demo-live demo-gateway demo-coverage \
	demo-context-store demo-context-bus demo-context-split demo-owner demo-context-move demo-extract \
	demo-journal demo-replay demo-correct demo-operator demo-map demo-usage demo-scenarios \
	demo-program demo-stress demo-bench demo-clickhouse \
	demo-plurals demo-texts demo-themes demo-push \
	demo-egress demo-suggest demo-profile demo-tours \
	demo-flags demo-flag-move demo-build-flags demo-api-diff

demo-all: $(DEMOS) ## every demo in turn (about 20 minutes; demo-outage apart)
