# Performance evidence

## Historical Linux measurement

The development host reported Linux x86_64, AMD EPYC 9V74, Python 3.12.14 and SQLite 3.53.1. No Swift, macOS, target GPU, voice device or live model measurements were available.

Run python3 scripts/check_sqlite.py. The in-memory fixture inserts 500 synthetic messages across 20 preexisting threads. Each variant executes the same shipping message upsert. The old pattern reads all conversations and messages before every insert. The new pattern queries the per-thread maximum position once and caches the next position. Both verify the final positions. Fresh databases were used for each of five runs.

| SQL access pattern | Trial times in ms | Median |
|---|---|---|
| Full reads | 216.71, 191.93, 186.66, 183.3, 184.33 | 186.66 ms |
| Cached positions | 1.55, 1.32, 1.67, 1.63, 3.14 | 1.63 ms |

This measures Python and SQLite query work on synthetic data. It excludes Swift object decoding, disk I/O, legacy parsing, FTS synchronization and model activity. Do not extrapolate the ratio to the full importer or the Mac. The observed bottleneck was repeated reads growing with prior history.

## Native instrumentation

- Conversation elapsed time starts on submission, samples about every 100 ms and resamples ContinuousClock at completion, failure or cancellation. TTFT starts at submission and ends at first nonempty fragment. Throughput uses eval_count divided by eval_duration in seconds. Load duration comes from the final Ollama counters. Missing fields stay absent.
- Voice settings show transcription, first compressed audio buffer where supported and playback service elapsed time. No system audio onset measurement is inferred.
- Computer reports perception and planning milliseconds. AutonomyMetrics includes first action dispatch and total duration on execution paths. Reviewed execution starts a new timing interval after approval. A timed-out action includes the verification wait.
- History is limited to the latest 40 messages before budget trimming. Vision runs on changed sampled hashes, foreground desktop entities are replaced, activity is bounded and scene updates skip unchanged tint. These are engineering changes without measured Mac speedups.

## Reproducible Mac protocol

Use the build checklist first. Record chip, memory, OS, Swift, app revision, power mode, display size, other workloads, Ollama version, model tag and quantization. Compare baseline and branch in separate worktrees and disposable user data. Do not open the migrated database with the old build.

~~~bash
sw_vers
sysctl -n machdep.cpu.brand_string hw.memsize
ollama --version
ollama list
ollama ps
python3 scripts/benchmark_ollama.py qwen3.5:9b
ollama ps
xcrun xctrace list templates
ps -o pid,%cpu,rss,etime,comm -p "$(pgrep -x JARVIS | head -1)"
~~~

Substitute an installed local model. The harness only talks to 127.0.0.1 port 11434. It uses the Turbo options, a fixed synthetic prompt, six streams, a 24-hour keep-alive and outputs first run plus subsequent medians. The first run may already be warm. Check residency before labeling a run cold. Run the app separately with the same prompt and fresh conversations. The app can prewarm the selected model. Compare TTFT, total, tokens/s, load and response quality. The Python parser has four synthetic tests. No live inference was run here.

Repeat at least ten representative interactions per scenario. Use Instruments Time Profiler, Allocations, Hangs and Metal System Trace when available. Sample idle unified chat with motion on/off, active chat, Live View with a stable and changing window, and a long conversation. Record CPU, GPU, peak resident memory, UI hitches and time to cancel. Use fixed microphone clips, measure end of speech to text, generation and physical first audio separately, and compare system speech with already provisioned local engines. Time activation, already-frontmost and delayed AX outcomes. Keep raw traces local. Native before/after values remain pending. Also compare idle CPU and memory with ambient wake off/on, foreground companion heartbeat, panel-generation latency and browser/semantic-planner dispatch.
