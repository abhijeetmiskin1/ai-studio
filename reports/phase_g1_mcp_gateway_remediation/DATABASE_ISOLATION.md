# Phase G.1 — Database Isolation & Canonical DB Preservation

- **Isolation Mechanism (`scripts/run_phase_e_regression.py`)**:
  - Every one of the 16 regression suites runs with a dedicated temporary SQLite file injected via both `STUDIO_REGISTRY_DB` and `AI_STUDIO_DB`.
  - `integrations/core/schema.py::resolve_db_path()` honors `STUDIO_REGISTRY_DB` -> `AI_STUDIO_DB` -> default.
- **Verified Pre- & Post-Run SHA-256 Checksums**:
  - `registry/studio.db`:
    - Before: `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca`
    - After:  `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca`
  - `candidate/registry/studio.db`:
    - Before: `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e`
    - After:  `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e`
  - `DB_PRESERVED`: **`True`**
