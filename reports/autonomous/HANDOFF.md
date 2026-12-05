# Handoff

Final candidate: SHA-256 e0afdc531d4c001d9b8d282aba10ee91577ceca3f0f5a383c2d075c75912f115.
Compute lifecycle now managed by `ai-studio-candidate start|stop` with health at 127.0.0.1:17810/healthz and pid file candidate/logs/run/compute.pid; stop/start recovery verified.
Notebook upload archive: remote/AI_STUDIO_NOTEBOOK_PACKAGE.zip.

External blockers remain: owner ModelScope token absent (adapter test rc=1), CPU notebook not started, GPU authorization absent, production install approval absent.
Do not restart from beginning after compaction.