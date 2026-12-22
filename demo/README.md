# Demos

Each stage of the framework's plans has a demo on the pilot here: a `make` target that starts what it needs and shows the feature working. The machine needs only Docker: the tools are built in a Go container, and the stores, the brokers and the monitoring run in containers too (`compose.yaml`).

```sh
make demo-tools      # once: reasonr and reasonrd built in a container (a few minutes the first time)
make demo-up         # PostgreSQL, the engine and the demo data: the apps at http://localhost:8080/ui/
make demo-help       # every demo, one line each
make demo-search     # one demo
make demo-all        # every demo in turn (about 20 minutes)
make demo-down       # stop everything, drop the data (make demo-clean drops the tools too)
```

The tools come from the framework's checkouts beside the pilot (`../reasonr-engine` and the rest, whatever branch each has out) when they are there, otherwise from the released versions of `reasonrd.yaml` here; `FRAMEWORK=dir` names another directory of checkouts. A framework change needs `make demo-tools` again. `make demo-shell` opens a shell with `reasonr` and `reasonrd` beside the running demos, for commands of your own.

The apps in the browser: `http://localhost:8080/ui/`, then the tenant (`demo` has the demo data), an app and a person — the engine runs in test mode, so signing in is choosing someone. The pilot's own primitives (the rider's map, the card form, the softphone) are pilot-ui's; here the automatic interface draws them.

The ports on the machine: the engine `8080` (and `8081` for a second process), Jaeger `16686`, Grafana `3000`, Prometheus `9090`, PostgreSQL `55440` (`reasonr`/`reasonr`).

## Observability (plan 0048)

| Target | Stage | What it shows |
|---|---|---|
| `demo-metrics` | O1 | The catalog of metrics, each with what reads it (an alert, a runbook, a dashboard); the engine's `/metrics` after the demo data |
| `demo-switches` | O2, O3 | Two processes on one store; `reasonrd telemetry set logs.level=info --tenant demo --context Booking --for 5m`; a booking on each logs at `info` with no restart; the switch, its expiry and its journal |
| `demo-traces` | O4 | Traces switched on for the tenant at run time; a booking sent with a `traceparent` as the apps send it; its trace in Jaeger: the command, `prepare`, `run`, `commit`, the effect stream's deliveries |
| `demo-slo` | O5 | `reasonr check --slo`: the calls without an objective; the booking's `@slo(p99: 50ms)` as its own alert rule |
| `demo-monitoring` | O5, O6 | Prometheus with the rules and Grafana with the dashboards `reasonrd telemetry rules` and `dashboards` make from the model, under a light load |
| `demo-outage` | O5 | PostgreSQL stopped under load: `ReasonrDependencyFailing` fires in Prometheus (about 3 minutes) |

The memory of the engine kind that keeps the state in memory (O7) is that kind's, not in these demos.

## The language's tails (plan 0049)

| Target | Stage | What it shows |
|---|---|---|
| `demo-search` | T1 | `@text index byWords(plate, name)`: the vehicle picker finds "white camry" and a plate's start |
| `demo-history` | T2 | A ride's history names who made each step: a driver, the admin role |
| `demo-files` | T2 | An upload over `@file(kind: image, max: 10MB)`, and a PDF for an image, refused |
| `demo-scopes` | T3 | A test step as an actor with a role besides its own, `.as(e, role: admin)` |
| `demo-counters` | T3 | Today's rides on `@sharded(8)` counters: 40 bookings at once add 40 |
| `demo-live` | T4 | A live query with `?diffs=rows`: the first result, then a patch per booking |
| `demo-gateway` | T4 | A gateway process apart (`--roles gateway`) serves the reads and the live queries, forwards the writes; it hears of changes over Kafka |
| `demo-coverage` | T5 | `reasonrd test --coverage branches`: the model's arms no test took |

## Bounded contexts as services (plan 0050)

| Target | Stage | What it shows |
|---|---|---|
| `demo-context-store` | C1 | Billing in a database of its own, one process: its rows in `billing`, none in the main one; Billing's tests through the API on that layout |
| `demo-context-bus` | C2 | Billing in its own process and database, the other contexts in theirs, only Kafka between: a base opened in Organization is a cash desk in Billing's process |
| `demo-context-split` | C3 | The tests on split processes: Billing's calls go to its process, the runner waits for the reactions to cross |
| `demo-owner` | C4 | An actor by a unique field: a partner who claimed an owner's code signs in as that owner and sees their vehicles |
| `demo-context-move` | C5 | `reasonrd context move` of Billing to its own store under load: no command failed, the hold in milliseconds; then `--drop-old` |
| `demo-extract` | C5 | `reasonr extract Billing`: the reactions that cross the border, the errors that no longer cancel a command |

`acl` to external systems (C4) is not built.

## Debugging (plan 0051)

| Target | Stage | What it shows |
|---|---|---|
| `demo-journal` | G1 | Every unit of work's call journaled; a rider's sign-up with the phone sealed apart |
| `demo-replay` | G2 | A ride's completion replayed to the same 13 events; a sign-up replayed without the keys stops at the phone |
| `demo-correct` | G3 | `reasonrd entity correct` of a ride's fare, its audit event; a ledger line (`@nocorrect`) refused |
| `demo-operator` | G3 | `reasonrd query` and `reasonrd call` as an operator |
| `demo-map` | G4 | `reasonr map` (17 KB against 1.3 MB of sources), `--find`, and the editor's tools over MCP (`reasonr mcp --dev`): callers, tests of a command |
| `demo-usage` | G6 | `reasonrd usage report`: what production never ran, a month simulated by an empty day 29 days ago; `@rarely` apart |
| `demo-scenarios` | G7 | The booking tests as a document in German (`reasonr scenarios --lang de`) |

Tests in VS Code and the debugger (G4, G5) are the editor's: the extension's Test Explorer, and its Debug profile over `reasonrd debug`.

## Performance at scale (plan 0052)

| Target | Stage | What it shows |
|---|---|---|
| `demo-program` | P1 | The engine started from a built program (`reasonr build --test -o`) against from the sources |
| `demo-stress` | P4 | `reasonrd perf stress`: the rate grows until a check breaks, the report names what broke first |
| `demo-bench` | P5 | `reasonrd test --bench`: ns/op and allocs/op of the tests' steps |
| `demo-clickhouse` | P6 | The analytics in ClickHouse with `compression: zstd(3)`: each column's codec by its kind, the disk |

The measurements at ten million lines (P2, P3) need a machine of 32 GB; their numbers are in the plan.

## The apps (plan 0053)

| Target | Stage | What it shows |
|---|---|---|
| `demo-plurals` | U1 | ICU plurals in the texts; the apps fill them in the person's language |
| `demo-texts` | U2 | `reasonr texts export` of what French misses in the Rider; `texts check`: Spanish complete, German not |
| `demo-themes` | U3 | Two tenants in two brands: the manifests' colours, the apps' theme and language |
| `demo-push` | U4 | `reasonrd push keys`, the key in the apps' manifest, the Rider's own web app manifest |

In the browser after `demo-themes`: the tenants `demo` and `lonestar` side by side. The desktop app (U5) runs on macOS (`reasonr-web/desktop`), the phone apps on an emulator: neither is a container's.

## The egress guard (plan 0054)

| Target | Stage | What it shows |
|---|---|---|
| `demo-egress` | K1–K3 | Presidio's analyzer beside the engine; a ride's note with a phone and a card number: over MCP an external model gets `⟨phone#2⟩`, `⟨card#3⟩` and the rider's sensitive phone as a placeholder, the record names the kinds; then `mode: block` refuses the call |
| `demo-suggest` | K4 | `reasonr check --suggest-sensitive`: the parameters whose demo values look personal but are not marked |

With `ANTHROPIC_API_KEY` set, the apps' assistant (`ingress[].assistant`) talks to Claude through the same guard.

## Compiling to Go (plan 0055)

| Target | Stage | What it shows |
|---|---|---|
| `demo-profile` | G0 | `reasonrd test --cpuprofile`: the tests' profile and the interpreter's share; under load on PostgreSQL it was 1.9 %, so the plan stopped at G0 |

## Tours and hints (plan 0059)

| Target | Stage | What it shows |
|---|---|---|
| `demo-tours` | R1–R7 | The apps' tours as the model declares them (a first visit's, a flag's, one whose step acts); `reasonr tour draft` of the driver's first shift from its lesson; the office's first look, which books a ride, given a training tenant filled by the demo; then the app in the browser: the tour starts on a first visit, the *?* menu lists the tours and shows the hints |

## The framework's flags (plan 0056)

| Target | Stage | What it shows |
|---|---|---|
| `demo-flags` | F1 | `reasonrd flags`: the run-time flags, `--flipped` for the tests' second run |
| `demo-flag-move` | F1 | The same tenant's move with `port.loadRows` off, then on (`REASONR_FLAGS`) |
| `demo-build-flags` | F2 | Tools built with `FLAGS=brnone`: the fused branch instructions in the bytecode, the same test results |
| `demo-api-diff` | F3 | The engine's API against its last release: the additions and the incompatible changes CI stops on |
