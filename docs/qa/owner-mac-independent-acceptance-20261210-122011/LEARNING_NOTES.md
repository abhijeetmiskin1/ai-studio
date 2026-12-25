# Learning Notes (additions from independent acceptance)

Verified lessons added to `docs/learning/PRODUCTION_API_RECOVERY_PLI.md`
(extended, not duplicated):

1. **Admission windows move.** A job system that admits by current free
   memory will behave differently before/after large models load. Chat
   completed in ~5s at 06:52Z (admission 15,114MB) and starved at 07:00Z
   (admission ~2,600MB) with zero code change. Acceptance must test under
   both cold and warm memory states, and clients need a queued-state story.
2. **`lsof` free ≠ bindable.** `TIME_WAIT` orphan sockets from a just-stopped
   server block a fresh bind without `SO_REUSEADDR` even though no listener
   exists. Diagnosis: `netstat -anv -p tcp | grep <port>`. Servers that set
   reuse (like `studio_api.py`) restart instantly; naive probes don't.
3. **Poll the shape the client reads.** `GET /api/jobs/{id}` nests state
   under `job.*`. QA's first poller read top-level `state` and hallucinated
   a server hang. Always print one raw terminal response before looping.
4. **Budget clamps are product decisions.** Vantage clamps every interop
   exchange to 60s (`_base.py:190`). Correct honesty semantics, wrong fit
   for queued local inference — surface job ids for resumption instead of
   dead-end timeouts.
5. **Protocol negotiation beats string matching.** Falling back to the
   native API only on `"HTTP 404"` missed the server's real 403 refusal.
   Negotiate once (`discover()`), then pin — don't grep error text.
6. **76/76 automated ≠ production-accepted.** The suite passed in-process
   while `:17801` had been down for five days. Live lifecycle (duplicate
   start, stale PID, port conflict, restart) is where launcher defects hide.
