# Complete Product Acceptance — 15 Broken & Missing Features

## Broken (executed, failed) — product defects
1. **CAP-404 cluster** — `list_unified_models`, `list_providers`, `list_devices`, `list_requests`, `model_detail`, `route_model` (+ `unload_model` same class, unexecuted): all API `/api/v1/*` 404 from running API process. Root causes: (a) API PID 1166 (Dec 8) predates v1 router (Dec 10 files) — skew; (b) permanent path bug `/api/v1/providers` vs handler `/api/v1/models/providers`. Evidence 04 + `phaseC6_cap404_rerun.txt`.
2. **DuckDuckGo MCP protocol negotiation** — server 2026-07-28-only vs hub 2025-11-25: sync never succeeds, 0 tools. Evidence 03/04, Phase I.
3. **Swift UI audit bypass (L6-SEC-001)** — UI tool calls execute direct-to-server with in-memory-only audit; gateway guarantees (durable audit/rate-limit/approval tokens) do not cover the primary UI path. Evidence 10/13.
4. **Exposure gap for web research in-app (L6-EXP-001)** — the UI agent's exposed set (17 local + natives, no Parallel) cannot answer the cricket query; Parallel (the working search) is catalogue-only, not installed in product registry, and needs an approval act. Evidence 08/11-B.

## Registered but not executable / connected but failing
- brave-search-official: orphan registry row (approved=0/enabled=0), absent from catalogue, install impossible ("not found in catalogue") — dead row, harmless but dishonest inventory.
- colab-mcp: syncs (1 tool), execution times out 30s (no pairing) — BLOCKED — ENVIRONMENT.
- shuttrr: 20 tools discover live; every execution honestly refused (daemon :8484 down) — BLOCKED — ENVIRONMENT.
- local-studio writes (compute_submit/compute_cancel): scoped out by token scopes (correct) — not defects.

## Missing (not implemented / not present)
- Native browser engine behind in-app `browser_navigate` (honestly unwired; Playwright MCP is the working route).
- Image/TTS/STT/music model weights in this environment (capabilities coded, weights absent) — deploy-time missing, not code-missing.
- Durable audit persistence on the Swift path (see defect 3).
- Recordings/UI-tour evidence cannot exist while screen locked — audit-environment missing, owner-unlock resolves.

## Stale claims (docs/catalogue vs live truth)
- "36 tools" for local-ai-studio (defined 36, exposed 17 by scope filter) — G2-MCP-001 persists in docs; catalogue capability list for local-ai-studio itself lists only 7. Live truth: 17.
- G.1 suite now passes under runner, but its historical 36-assert design is the same stale claim (12).
