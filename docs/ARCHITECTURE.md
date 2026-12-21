# Running architecture

SwiftPM builds the JARVISCore contracts, JARVISServices actors and adapters, the JARVIS SwiftUI executable and JARVISCoreTests. SQLite3 and Apple frameworks are system dependencies. No third-party Swift packages are fetched.

## Request lifecycle

ApplicationCore on MainActor owns the visible conversation, provider status, generation identity, running clock, memory selections and bounded event timeline. The dashboard, HUD, Computer and voice transcript path share this instance. Each submission appends one user and one assistant message. A generation counter and CancellationID reject late fragments. Ordered immutable snapshots cross into the SQLite actor. Final success, failure and cancellation write the terminal message and timing. Availability checks have a separate revision.

IntentClassifier recognizes explicit commands before inference. Exact app names and labels constrain the action path. Unrecognized conversational input goes through ChatContext, the chosen local ModelProvider and the Ollama NDJSON decoder. Only successful turn pairs enter bounded history. The current prompt is always included. The optional short model is selected only in Turbo or Fast for short single-line prompts without selected complexity terms. This is a heuristic. ModelManager remains an inventory/role-selection utility tested separately. It does not silently choose embeddings or vision models for the running chat.

The dedicated Computer suggestion request uses a JSON schema. Its output can populate a preview field only. The executable action path reclassifies the command. No model response or saved note is executed. See [desktop execution](M5.md).

## Observations and simulation

LiveViewService samples a selected source through ScreenCaptureKit. A changed frame triggers Apple Vision text-region detection. The preview reports counts on the left and right of the image. It does not read the text or invoke a VLM. Accessibility snapshots provide roles, enabled state, labels, bounds and focused window. Each source replaces its own entities in a shared InMemoryWorldModel with a bounded history of 50 snapshots. DesktopPrediction uses copies and explicit postconditions. The planning service retains a separate M4 simulation pipeline for candidate ranking and synthetic comparison tests. A simulated goal is never evidence that a Mac action ran.

## UI and concurrency review

The previous ConversationsView line numbers corresponded to a lazy message list and derived display values. The panel and glass container now declare MainActor content closures. The list captures value snapshots. Pure formatter functions and immutable message-role checks are nonisolated. No concurrency diagnostics were disabled. The original compiler warning text and an Apple SDK were unavailable. Verify the warnings in the strict build.

The SceneKit Earth uses the bundled 8192×4096 texture. Reduce Motion pauses the scene and repeated redraws skip identical material updates. Activity uses session events, Skills links to actual capabilities, and the floating window shares the current conversation. The older design and migration documents are historical context.

The reference-style Home uses bundled Projection and Twilight artwork. The idle mountain image is a source picker, never a captured frame. Settings can switch Home to the rotating SceneKit Earth. Native rendering remains unverified.

### Dashboard motion verification on macOS

Run from the repository root on the development branch.

```sh
swift --version
swift build
swift test
swift run JARVIS
```

Check that Earth rotates behind the stationary title and the orbital trails pass behind the globe. Hover over the quick actions and verify the input buttons remain clickable. Start listening and vary speech volume to check the mint highlights. Check processing and playback, then return to idle. Switch apps and back to verify rotation resumes. Enable Reduce Motion under System Settings → Accessibility → Display and confirm the static projection replaces the rotating Earth and the control arcs stop. Resize the window and check globe alignment at both sizes.

## Camera Vision

[Camera engineering report and acceptance protocol](CAMERA.md)

CameraView → CameraStudio → CameraSource (MacCamera), SceneAnalyzing (OllamaProvider), TextReading (CameraOCR) and ImaginationEngine → ImageDrawing (LocalDiffusion). Each service boundary accepts a substitute for testing. CameraStudio owns one session and one cancellable inference job. CameraPreview isolates frame updates from conversation rendering. Session and job IDs reject late callbacks. The capture queue serializes AVFoundation ownership and throttles preview conversion. Vision and HTTP work execute off the main actor.

ApplicationCore supplies the selected model configuration and accepts only manually approved text through createMemory. The shared chat stream, desktop perception history, tool dispatch and automatic conversation persistence are bypassed. VoiceCoordinator uses a dedicated instance with transcript broadcasts disabled. Its local transcription follows the user's speech settings and playback uses the system voice.
