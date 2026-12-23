# Running architecture

SwiftPM builds JARVISCore contracts, JARVISServices actors/adapters, the JARVIS SwiftUI executable and JARVISCoreTests. Apple frameworks and SQLite are system dependencies. There are no external Swift packages. The separate XcodeGen iPhone target shares device contracts and cryptography.

## Unified runtime and conversation

`JARVISApp` owns `AmbientRuntime` at application scope, independent of the primary window. It manages voice, wake listening, login/sleep/session lifecycle, attached camera and screen, private contextual requests, generated windows and the companion link. `ContentView` composes the chronological conversation with an audio-reactive core, input composer, tool turns and reviewed actions. Settings, memory, activity, camera attachment and conversation history open from that same window.

Ordinary chat goes through `ApplicationCore`, `ChatContext` and the selected `ModelProvider` (Ollama or Gemini). Completed, failed and cancelled chat turns are persisted locally; generation IDs and cancellation reject late results. Local approved notes are bounded and recalled only when enabled. Contextual tool turns, device facts, attached images and generated documents are bounded session data merged into the visible transcript by `UnifiedTranscript`; they are not silently appended to persistent or cloud chat history.

## Understanding and acting

`IntentClassifier` and `AmbientRuntime` route explicit and contextual tasks. Exact app activations and uniquely identified button presses use `AutonomyOrchestrator`, Accessibility perception, prediction, planning, reviewed authorization and verification. `DesktopGoalPlanner` uses the selected configured model for more ambiguous desktop goals, with `DesktopGoalPlan` validating bounded app activations, website navigation, Google/YouTube searches and local browser drawing geometry. Simple searches have a direct validated route. Model output never runs arbitrary code, shell commands, keystrokes or unrestricted GUI input. Browser dispatch is not page-content verification. See [desktop safety](M5.md).

Live View uses ScreenCaptureKit and Apple Vision for selected-source layout counts. Accessibility snapshots include labels, roles, window identity and bounds but exclude field values. World-model snapshots and simulation support planning; predicted states never count as real observations.

## Connected context and native panels

Read-only adapters in `NativeWorkspace` and `AmbientData` retrieve authorized Gmail/Apple Mail, EventKit events, system metrics, configured weather, Apple Music status and iPhone reports. `DynamicHUDDesigner` composes a bounded recursive component tree using the selected model for general knowledge, and local Ollama for connected data. Source-bound values are referenced by ID, not generated as measurements. `DynamicHUDView` renders validated SwiftUI layouts inline and in independent glass windows; refresh retrieves actual source data. Invalid designs receive a repair attempt or a labeled source-only fallback. No executable HTML or Swift is accepted by this renderer.

## Device and voice layers

`BatteryLink` and the companion use Bonjour/TCP, fresh challenges, AES-GCM authenticated reports and independent per-device keys backed by Keychain. Only recent authenticated reports are current. iOS foreground sharing is deliberate; the app cannot guarantee background execution.

`VoiceCoordinator` manages capture, recognition, synthesis, cancellation and provider fallback. `WakeListener` performs optional local audio analysis; cloud speech for connected personal information requires its own opt-in. `CameraStudio` owns a cancellable camera session, Apple Vision OCR, selected vision-model requests and local Stable Diffusion image generation. Camera and screen attachments require explicit selection and permissions.

Interface audio is independent of speech. `scripts/render-soundscape.py` generates the nine packaged WAV files listed by `InterfaceSoundAssets`.

See [M7](M7.md), [camera](CAMERA.md), [voice](VOICE.md), [privacy](SECURITY.md) and [verification](VERIFICATION.md). The original M4 and migration design notes are historical.
