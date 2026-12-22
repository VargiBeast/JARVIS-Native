# Verification record

## 1.0.2 — 22 December 2026

The review began at commit 1d993c2 with 201 tracked files. All 197 text blobs were retrieved and checked against the tree sizes. The four image assets are checked by the release workflow using sips. The local review covered relative Markdown links, workflow and companion YAML, plist and entitlements, shell syntax, Python parsing, source/installer versions, calling routes, release packaging and documentation. Four Python benchmark tests passed, as did the SQLite schema, FTS, rollback, reopen, cascade and integrity checks.

[Release workflow](https://github.com/VargiBeast/JARVIS-Native/actions/workflows/release-mac.yml) runs the portable contracts, Swift tests, Apple Silicon cross-build and installer checks. [Apple SDK verification](https://github.com/VargiBeast/JARVIS-Native/actions/workflows/m7-apple-verification.yml) separately exercises simulator compilation, native Apple Silicon and Kokoro. Check the commit and individual results before inferring coverage. An Apple Silicon cross-build on Intel does not execute the release binary.

The [phone tests](../Tests/JARVISCoreTests/PhoneCallingTests.swift) exercise SIP identity and credential validation. The SIP loopback workflow builds PJSIP and tests real local SIP MESSAGE, call setup and RTP audio without a provider account. Python policy tests cover PIN, owner validation, rate limits and local-only Ollama. A real Linphone account, iPhone push ringing, SRTP interoperability, Keychain prompts, microphone behavior and end-to-end relaunch still require testing on devices. Follow the [phone guide](PHONE-CALLING.md) and [Mac checklist](../BUILD.md).

## M7.4 — 22 December 2026

The [M7.4 guide](M74.md) describes the new tests and acceptance procedure. Local Linux checks: four Python benchmark tests passed; SQLite migration, reopen, timing columns, FTS, rollback, cascade and integrity passed; plist/YAML parsing, shell syntax and Git whitespace checks passed. Apple SDK builds, Swift suites, local Kokoro generation and installer creation must be confirmed from [current main Actions runs](https://github.com/VargiBeast/JARVIS-Native/actions). No physical Mac or iPhone was available in the implementation environment.

## M7.3 baseline — 22 December 2026

Tested GitHub main commit [`b678fbe`](https://github.com/VargiBeast/JARVIS-Native/commit/b678fbeb518e712098659aad3a4a3d43b1aebc06). [Apple SDK verification run 51042875525](https://github.com/VargiBeast/JARVIS-Native/actions/runs/51042875525) completed successfully. The macOS runner used Apple Swift 6.1.2.

| Check | Observed result |
|---|---|
| Portable core runner (`scripts/test-ambient.sh`) | 60 passed, 0 failed |
| Full macOS XCTest suite | 41 executed, 0 failures |
| Full macOS Swift Testing suite | 91 passed |
| Swift app debug build | Passed |
| macOS packaging plist lint | Passed |
| Companion XcodeGen generation and unsigned iOS simulator SDK build | Passed |

This run establishes compilation and automated checks for the tested commit. It does not establish Liquid Glass appearance on macOS 26, physical hardware, provider credentials, live voice, camera, arbitrary web interactions, real phone battery reports or production release readiness. See the [current Actions runs](https://github.com/VargiBeast/JARVIS-Native/actions) for newer commits. The [Mac acceptance checklist](../BUILD.md) and [iPhone setup](IPHONE-SETUP.md) remain required.

## Historical development record

The following record describes an older development pass, not current main or current test totals.

Baseline main was 0fbaef4de6aee0c90eb563ecb04af3acc80488ee. Development used codex/development. The selected computer was Linux x86_64. Swift, xcodebuild and Ollama were absent. No Mac, microphone, Apple SDK, live model or remote build was used.

## Reported regressions

The supplied Mac results contained two failures. Source inspection found that finishGeneration marked any error-free stream complete, even if it had no text. It also set the assistant error state on a failed stream without invalidating backend health. The production change rejects empty and whitespace-only streams, keeps error details separate from content, preserves partial answers and disconnects transport failures while invalidating older availability probes. The original assertions are intact. Reproduction and confirmation on macOS are pending.

## Executed on Linux

| Check | Result |
|---|---|
| Branch and source inspection | Cloned the native repository, verified baseline and remote refs, inspected manifest, UI, services, tests, assets and milestone docs |
| Git comparison of every original test file with main | Each original file is a byte-for-byte prefix of its current version. No original assertion was edited or removed |
| Static test inventory | Original 55 Swift Testing plus 28 XCTest. Development 80 Swift Testing plus 28 XCTest. 25 new declarations. Discovery and execution pending |
| Tree-sitter 0.27.0 with tree-sitter-swift 0.7.4 | Parsed 95 Swift files including Package.swift. Zero syntax error or missing nodes. No Swift type checking |
| python3 -B scripts/test_benchmark.py -v | 4 passed, 0 failed using synthetic timing, empty, error and truncated streams |
| python3 scripts/check_sqlite.py | Shipping SQL fixture passed migration, reopen, metrics, FTS, savepoint rollback, cascade and quick_check. Five trials per query pattern in [performance](PERFORMANCE.md) |
| Python AST checks | Parsed the three verification scripts and the embedded Kokoro program. Speech models were not invoked |
| bash -n on each shell script, Python plistlib | Syntax and usage keys passed. Signing and launching pending |
| git diff --check and git fsck --full | Passed |
| Tracked paths and credential-pattern review | No matching build cache, database, private-key path, common token pattern or hardcoded credential assignment. This is a bounded scan |

The 95 files include the manifest. The static test counts need not match the earlier handoff total because the checkout and counted declarations are the source of this inventory. No Swift test passed or failed on this computer because **zero Swift tests executed**.

## Earlier required Mac checks (historical)

Use [the Mac runbook](../BUILD.md) for exact commands and expected observations. In particular, verify both original failures, the complete debug and release suites, sanitizer output, actor diagnostics, the packaged texture and permission prompts, real voice and desktop behavior, SQLite restart and actual performance. Mocks do not establish physical input, speech quality or UI fidelity.
