# Master Goal

Complete AI Studio Compute Fabric as a secure, independently verified native platform for local, hosted, CPU-notebook, GPU-notebook and authorized remote AI workloads.

Production 1.2.1 build 6 remains protected until live acceptance and explicit installation approval.

# Current Baseline

- Candidate: 1.3.0 build 1, SHA-256 `f3b2d577f2e2718c2f1315605dfc267d6a9dffc7f1313369a7d0c68cfc40a324`
- Candidate API 17802, calculator 17809, compute 17810
- Production: 1.2.1 build 6, SHA-256 `c79a30bdfd3bba26c9f4acc0bae1a6867641db2da2b5b4d54beffa42324783f4`
- Production API 17801, DB `registry/studio.db`, 249 jobs
- Candidate DB `candidate/registry/studio.db`, 0 jobs
- Native self-test 21/21

# Stop Condition

Continue until every independently executable task is complete and only genuine external blockers remain. External blockers: ModelScope token, CPU/GPU instance start, GPU authorization, production install approval.