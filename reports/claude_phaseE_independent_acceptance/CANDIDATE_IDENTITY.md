# Candidate Identity & Binary Provenance Audit

**Inspected Bundle:** `native/AIStudio/build/AI Studio 1.7.0-phaseE-mcp-verified.app`  
**Comparison Bundle:** `native/AIStudio/build/AI Studio 1.7.0-phaseD-fix1.app`  
**Classification:** `VERIFIED` (bundle valid & signed) with **Identity Finding `QA-E-003` (Byte-Identical Re-Packaging)**

## 1. Bundle Metadata & Code Signature (Independently Verified)
- `CFBundleIdentifier`: `com.abhijeet.aistudio.native`
- `CFBundleShortVersionString` / `CFBundleVersion`: `1.7.0` / `1.7.0`
- Executable: `Contents/MacOS/AIStudio` (`20,985,952` bytes), `Mach-O 64-bit executable arm64`
- Executable SHA-256: `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538`
- Signature: Ad-hoc (`flags=0x2(adhoc)`), `CandidateCDHash sha256=687004f1235a66b7859079b6987fc43ae4ec963f`
- `codesign --verify --deep --strict --verbose=2`: **`rc=0` (`valid on disk`, `satisfies its Designated Requirement`)**
- Entitlements: None embedded (standard ad-hoc unsigned entitlements).
- Linked Frameworks (`otool -L`): `SwiftUI`, `AppKit`, `Security`, `CryptoKit`, `Charts`, `CFNetwork`, `AVFAudio`, `Foundation`, `Combine`, `CoreGraphics`.
- Native `--unit-tests`: **`24/24` passed** (including `SWIFT-11 PD-QA-009` 200 KB pipe-drain fix).

## 2. File-by-File Comparison: `phaseD-fix1.app` vs `phaseE-mcp-verified.app`

| Relative Path | `phaseD-fix1.app` SHA-256 (prefix) | `phaseE-mcp-verified.app` SHA-256 (prefix) | Comparison |
|---|---|---|---|
| `Contents/Info.plist` | `b784a0235720c7e7` | `b784a0235720c7e7` | **IDENTICAL** |
| `Contents/MacOS/AIStudio` | `ed6c2ce9193759b4` | `ed6c2ce9193759b4` | **IDENTICAL** |
| `Contents/PkgInfo` | `82502191c9484b04` | `82502191c9484b04` | **IDENTICAL** |
| `Contents/Resources/AppIcon.icns` | `58243ceed7190507` | `58243ceed7190507` | **IDENTICAL** |
| `Contents/_CodeSignature/CodeResources` | `474517c84ef47e84` | `474517c84ef47e84` | **IDENTICAL** |

## 3. Conclusion (`QA-E-003`)
`AI Studio 1.7.0-phaseE-mcp-verified.app` is **100% byte-for-byte identical** across all 5 files to `AI Studio 1.7.0-phaseD-fix1.app`. Phase E made **zero Swift source or bundle metadata changes**; all Phase E code changes reside exclusively in the Python integration layer (`integrations/agent/`, `integrations/mcp/servers/browser_mcp.py`, `integrations/plugins/catalogue.json`), which the native app invokes externally from the repository at runtime. `PHASE_E_CANDIDATE_MANIFEST.txt` transparently discloses this basis, though release notes must never describe the `.app` binary itself as newly compiled in Phase E.
