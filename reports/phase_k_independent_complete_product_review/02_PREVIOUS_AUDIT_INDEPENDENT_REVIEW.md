# Phase K — 02 Previous-Audit Independent Review (§5 Phase B)

**Scope:** Layer-6 package `reports/ai_studio_complete_product_acceptance/` (files 00–19 + raw + screenshots) and `reports/phase_g3_security_remediation/` (files 00–13). Every prior claim treated as hypothesis; independently reproduced or corrected below. Raw Phase K checks: `raw/prior_sha_verify.txt`, `raw/phaseB_reconciliations.txt`, `raw/proofs_pk_final.txt`.

## Package integrity (fresh)

- `shasum -a 256 -c SHA256SUMS.txt` → **76/76 OK** (paths prefixed `./`; a first-pass `comm` diff falsely listed all 76 as unchecksummed due to the `./` prefix — corrected by direct verification). Package files: **77** (76 checksummed + manifest itself).
- GUI screenshots: `screenshots/gui_pass/` contains **35 PNGs** (00–29 + `15a_developer` + 30–33), not the "00–33 / 32–33" phrasing in file 00 (`screenshots/gui_pass 00–33`). Plus `screenshots/app/000_…png` = **36 PNGs total**. Recordings: **0 files — honestly claimed as 0**. Verdict: counts reconcile once the prose range is read as names, not a count.

## Claim-by-claim adjudication

| Prior claim | Phase K verdict |
|---|---|
| 78 tools / 13 servers (20 native + 58 MCP), 0 duplicates (`phaseC_discovery_run.txt`) | **CORROBORATED with scope note.** Decomposition checks: 58 MCP = colab 1 + local-studio 17 + shuttrr 20 + browser 4 + terminal 1 + filesystem 3 + github 5 + sqlite 3 + web-fetch 2 + web-search 2 = 58; +20 native = 78, unique 78, dup 0. The "13 servers" is an *inventory-row* count (catalogue/registry incl. parallel-search, duckduckgo, shuttrr, colab); only **10** were synced in the isolated discovery run. Scope difference, not contradiction. |
| "38-tool" figure (later) | **UNVERIFIABLE — no textual source.** Literal searches (`"38 tool"`, `38[ -]?tools?`, `38-tool`) across Layer-6 + G.2 + G.3 packages: **zero hits**. Treated as an unverifiable premise; not cited either way. Likely refers to a different registry/subset (e.g. Swift `toolSpecs()` surface) never written down. Flagged, not invented. |
| Native 15 PASS + 2 probe-artifact + 2 Brave blocks (`native20_run.txt`) | **CORROBORATED as written; counting explained.** Raw file has 21 result lines for "native-20": terminal `rm_rf` honest-reject line + `browser_open_session` LIVE FAIL (probe failed to extract `sid` from a present session JSON → navigate/close NOT RUN) are probe artifacts. Layer 6's "15 PASS incl. 2 resolved" is consistent with the raw counters (PASS 15 / FAIL 2 / NOT RUN 2 / BLOCKED 2 = 21 lines). Not re-executed in Phase K (§3 anti-rerun rule) — accepted as documented backend evidence, honestly scoped. |
| Local reads 7 PASS / CAP-404 6 FAIL (`phaseC6_cap404_confirm.txt`) | **Prior probe had artifacts; claim independently REPRODUCED by Phase K.** Prior probe used a len-32 scoped token (whoami: `candidate-compute`, master=false) and crashed with `KeyError 'MCP server not found'` (name-vs-id confusion: seed id `mcp-local-studio`, name `local-ai-studio`) → 5 EXEC UNKNOWN_SERVER. Phase K reproduced directly: authenticated `:17802` legacy 200 / all v1 404 `unknown path` (file 10/19). Conclusion stands; prior raw evidence was weaker than its conclusion. |
| Parallel search/fetch real; India–Pakistan ICC fixture (10 Oct 2027, Johannesburg, ODI) | **Accepted as documented** (Layer-6 file 08: ICC official page + Business Standard corroboration, publication dates cited). Phase K did not re-run external search (no mutating external call needed; §3). Not independently reproduced this phase — recorded as prior-evidence, honestly scoped. |
| Playwright navigated real site (2/25 tools) | Accepted as documented (file 04/08). 23 tools remain untested — PARTIALLY WORKING stands. |
| Approval + replay PASS | **CORROBORATED fresh:** G.3 suite re-run 11/11 rc0 (`raw/suite_g3_fresh.txt`); hub token code re-read (file 08). |
| G.3 "9 tests", runner 415/0 | **RECONCILED — suite grew.** G.3-era report claims a dedicated 9-test suite and 415/0 total (`phase_g3_security_remediation/00`, `09_REGRESSION_RESULTS.md`). Current suite file has **11 checks** (9 original: QA-G2-001/002/003 (5+3+1) + `g2_sec_001_custom_handler_fail_closed_and_catalogue_counts` + `parallel_and_duckduckgo_web_search_mcp_support`). 415 + 2 = 417 total; fresh run 416 pass / 1 fail (P4-10, below). Suite-growth, not discrepancy. |
| Regression 416/1 (Colab env assumption) | **CORROBORATED fresh:** runner re-run 416 passed / 1 failed, `DB_PRESERVED: True`, RC=1 (`raw/regression_runner_pk.txt`). P4-10 root-caused again with isolated sync proof (file 14/19). |
| 1.7.0 Swift 42/42 | **CORROBORATED fresh on the running binary:** `raw/swift170_fresh.txt` 42/42 rc0 (incl. SWIFT-11 use-after-move). Note SWIFT-7 asserts "32 sidebar destinations" — source of the 31-vs-32 conflation (below). |
| GUI 31 destinations + Settings captured | **CORROBORATED + superseded by fresh Phase K tour** (file 11, 41 captures PID 14997). |
| Calculator `17*23+9` → 400 via UI | **Prior evidence accepted** (Layer-7 GUI pass screenshot 31). Phase K §2 forbids the Compute click; fresh screen-presence only (`pk_31`), prefilled `17*23+9` observed, **not** re-executed. |
| Chat LM-off honest empty response | **CORROBORATED by observation:** `pk_04_chat.png` shows the pre-existing failed conversation ("Failed — empty assistant response", lfm3-1.7b). Phase K did **not** send (§2). |
| 0 recordings | **CONFIRMED:** no `.mov`/`.mp4` in prior package; none claimed. |
| LM off; inference unverified | **CONFIRMED fresh:** `lms status` OFF, no `:1234` listener, `lms ls` shows no loaded marker (file 10). |

## Reconciliations (§5 specific list)

- **G.3 9 vs 11:** suite grew by 2 checks after the G.3 report (fail-closed catalogue counts + parallel/duckduckgo support). Explained.
- **415/0 vs 416/1:** 415 + 2 new checks = 417; the 1 failure is the P4-10 environment inversion that only triggers on this unrestricted host (in the G.3-era sandbox, Colab sync failed → BLOCKED → PASS). Explained; test defect, not product regression.
- **17-suite runner actual list:** G.3, G1, E1, E, D, ABC, Phase3, Phase4, connectivity, central, nextgen, Phase2, recovery, QA-remediation, Kaggle, calc, F.2-Swift = 17 (file 14). Exit code RC=1 solely from P4-10.
- **New 1.7.0 42/42 vs frozen F.2 binary:** runner's Swift row deliberately runs the frozen F.2 binary (`NATIVE_CANDIDATE_BIN`, G2-REG-002); Phase K separately ran the *running* 1.7.0 binary `--unit-tests` → 42/42. Two different binaries, both honest; neither substitutes for the other.
- **78-tool vs "38-tool":** 78 decomposed above; "38" has no textual source (zero-hit search) — unverifiable premise, flagged.
- **13 servers inventory vs 10 live:** inventory rows vs synced servers (scope difference, above).
- **31 vs 32 destinations:** **RESOLVED.** Source truth: 13 + 12 + 6 = **31 sidebar destinations** (`ContentView.swift` workspaces); `.help` is a 32nd routable case *not* in any sidebar group (footer Help button); `Workspace.allCases` = 32 (SWIFT-7 label conflates allCases with sidebar count). Phase K fresh Overview capture's architecture card also claims "32 Workspaces" (UI's own claim) while the sidebar shows 31 + Help — both cited in file 11/15 (PK-UI-005). Prior "32 sidebar destinations" = miscount by conflation.
- **19 / 16 / 12 models:** three different registries — Model Library/UI "19" (GGUF+MLX+creative weights incl. mflux/acestep), Evaluation "16" (`MODEL_REGISTRY.json` single source), `lms ls` "12" (LM Studio-servable LLM/VLM+embedding). Fourth surface: Downloads "11 cached" (HF cache snapshot). None is "the" count; file 10/15 (PK-UI-004).
- **32/33 screenshots vs actual:** gui_pass = 35 PNGs (names 00–33 + 15a); + app/000 = 36. Prose ranges were names, not counts.
- **76 checksummed vs "40 checksums / 19 files":** 40/19 was the main-audit-time manifest; GUI pass regenerated to 76 entries / 77 files. Current verified state: 76/76 OK. Explained by package growth between phases.

## False-success / false-failure audit

- No false successes found in prior package: blocked legs (Brave, shuttrr, colab, LM-off inference) were labelled blocked, recordings honestly 0, cleanup deletion honestly reported as denied (nothing deleted).
- One false-failure artifact: `browser_open_session` LIVE FAIL was a probe extraction bug (sid present in JSON), correctly reclassified by Layer 6.
- One weak-evidence conclusion: CAP-404 prior probe (len-32 token + KeyError artifact) — conclusion true, evidence weak; Phase K supplied direct HTTP proof.
- Skipped suites: none hidden — runner table lists all 17 with per-suite counts; totals 416+1=417 consistent.

**Phase B verdict:** prior audit is substantially trustworthy; its numbers reconcile once scope differences are named. Corrections owed by Layer 6 prose: "32 sidebar destinations", gui_pass count phrasing, and the CAP-404 probe quality. No prior PASS was found to be fabricated.
