# P0 Native Compute Repair — Consolidated Report

Date: 2026-12-02

## Root Cause

The backend payload was correct. The Swift client applied
`JSONDecoder.keyDecodingStrategy = .convertFromSnakeCase` while also declaring
explicit CodingKeys such as `displayName = "display_name"`. The decoder converted
`display_name` to `displayName`, then looked for the literal `display_name`, so
`providers[0]` failed with `keyNotFound`.

## Fix

- Removed the double key transformation in `ComputeClient.decode`.
- Added a real-payload `compute_provider_contract` self-test.
- Actual candidate self-test: **22/22**, including decoded providers from the live service.
- Unknown memory headroom now displays **“Headroom unknown”**, not 0%.

## Actual Native GUI Evidence

- [Compute workspace](/Users/abhijeetmiskin/AppData/Ai%20studio/reports/screenshots/compute-workspace-final.png)
- [ModelScope connection wizard](/Users/abhijeetmiskin/AppData/Ai%20studio/reports/screenshots/modelscope-connection-wizard.png)
- [Add Provider wizard](/Users/abhijeetmiskin/AppData/Ai%20studio/reports/screenshots/add-provider-wizard.png)

Observed in the actual application:

- 7 providers rendered (6 built-in + 1 persisted Add Provider fixture)
- 5 nodes rendered
- Local Mac connected
- ModelScope Hosted Inference visible with `Configure`
- ModelScope GPU and CPU notebook providers visible
- Add Provider button opens the wizard
- Headroom unknown is displayed honestly

## Provider Contract

- Provider identity, display name, kind, connection method, verification state,
  credential reference, base URL and notes.
- Node identity, parent provider, display name, environment, optional hardware,
  capabilities, status, verification and last heartbeat.
- Dynamic owner-added providers persist in candidate SQLite and survive service
  restart.
- No new parallel registry.

## Universal Provider Coverage

Implemented/validated contracts for local Mac, ModelScope hosted, ModelScope CPU
notebook, ModelScope GPU notebook, generic SSH, generic OpenAI-compatible
endpoint, private worker and manual exchange.

Generic SSH and generic hosted endpoint remain unverified against a real
authorized external fixture. No live connection is claimed.

## Service Lifecycle

- Managed `ai-studio-candidate start|stop`
- `compute start|stop` command
- Health: `http://127.0.0.1:17810/healthz`
- PID: `candidate/logs/run/compute.pid`
- Stop/start recovery verified after unexpected shutdown

## Real vs Fixture

- Actual native UI: verified with screenshots and OCR.
- Actual provider payload decode: verified.
- Actual Add Provider persistence: verified across restart.
- Hosted ModelScope live inference: blocked — no token.
- CPU notebook live workload: blocked — no started instance.
- GPU workload: not run — no authorization.
- SSH/hosted external fixture: not available.

## Candidate

- 1.3.0 build 1
- SHA-256: `a460b6b693014ce7dd2fe70884f1927829955fdcfc914a97ad4c7e61c198303d`
- Rollback: `backups/candidate-1.3.0-a460b6b6.tar.gz`, restore verified

## Production

- 1.2.1 build 6
- SHA-256: `c79a30bdfd3bba26c9f4acc0bae1a6867641db2da2b5b4d54beffa42324783f4`
- Unchanged

## Remaining Blockers

1. ModelScope token absent.
2. CPU notebook not started.
3. GPU authorization absent.
4. Authorized SSH/hosted fixture absent.
5. Production installation approval absent.

## Owner Action

Use the candidate’s **Compute → ModelScope Hosted Inference → Configure** flow.
The provider registry and Add Provider wizard now work before any token is entered.