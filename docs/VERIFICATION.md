# Verification record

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

## Required on Mac

Use [the Mac runbook](../BUILD.md) for exact commands and expected observations. In particular, verify both original failures, the complete debug and release suites, sanitizer output, actor diagnostics, the packaged texture and permission prompts, real voice and desktop behavior, SQLite restart and actual performance. Mocks do not establish physical input, speech quality or UI fidelity.
