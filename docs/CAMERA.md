# Camera Vision engineering report

**Status** — Integrated into main. Automated Mac builds/tests passed on the M7.3 baseline; camera hardware, real provider execution and visual quality still need acceptance.

## Behavior and boundaries

Attach Camera from the chat composer and select a built-in or connected device. Only Start camera or Resume opens the device. macOS may ask for permission. Use the packaged app because an unbundled Swift executable lacks the privacy description. If macOS interrupts startup for permission, return to the app and press Resume. Refresh rescans devices while stopped. Disconnects or stalled previews should report an error within about five seconds after the frame stream stops.

A live question, Read text, Draw or Capture still selects the latest preview frame. The still is timestamped and subsequent requests reuse it. The small LIVE inset indicates that the camera continues running. Choose Live to ask about a new frame. Capture replaces the previous still, drawing and turns. Pause releases the device and leaves the still available for questions. Stop & clear cancels local work and releases session content. Changing conversations or leaving Camera stops the session. Minimizing or deactivating pauses capture. Entering Camera pauses the desktop observer. Resume that observer manually afterward.

Speak starts the configured speech recognizer. Silence or Finish submits the transcript. Read aloud uses the system voice. Camera requests do not execute desktop commands. The application keeps up to 20 turns in memory and includes the last six for visual follow-ups. Remember answer requires confirmation and saves only the displayed answer. Export requires choosing a PNG destination. The capture service has no recording output. Existing voice helpers may use temporary audio files.

Apple Vision OCR works without Ollama. Open-ended questions require an Ollama model that advertises vision through /api/show. The service submits one still via /api/chat. It asks the model to describe visible evidence and qualify uncertainty. A still cannot establish motion over time, and identification and OCR can be wrong. The default route accepts loopback services and rejects declared cloud models. External vision requires a trusted HTTPS Ollama-compatible host in Settings and a session toggle. The server receives the full selected image, request and recent context, including previous OCR if present. Changing the model configuration resets consent. Redirects are blocked.

Drawing needs both vision and a local AUTOMATIC1111-compatible Stable Diffusion WebUI with an installed image checkpoint. The Imagination Engine combines the request, a model description and earlier art direction. The img2img endpoint receives image pixels, starting from the previous generated drawing for revisions. Object isolation uses Apple Vision before and after generation. All detected foreground objects may remain. Style fidelity and subject similarity depend on the checkpoint. A technical drawing is illustrative and has no guaranteed scale. When generation fails, the previous successful result stays visible with an error.

Requests use ephemeral HTTP sessions and ask WebUI to disable sample and grid saving. Only use trusted services. Local extensions, proxy configuration and remote servers can independently log or retain content. Cancel discards late results and cancels client tasks. A server may finish work already submitted. Synchronous Vision work may finish before cancellation takes effect.

## Mac verification

From a clean checkout with Xcode 16 or newer on macOS 14 or later, run the following. The final script includes strict concurrency checks, debug and release tests, signing and package verification.

~~~sh
git switch main
git pull --ff-only origin main
swift --version
xcodebuild -version
swift build -Xswiftc -strict-concurrency=complete
swift test --filter camera
bash scripts/verify-mac.sh
app="$(ls -td .build/preview.*/JARVIS.app | head -1)"
plutil -extract NSCameraUsageDescription raw "$app/Contents/Info.plist"
open "$app"
~~~

For model testing, start Ollama locally and select an installed vision model in J.A.R.V.I.S. Settings. The example pull downloads weights. Start your trusted WebUI from its own installation directory with ./webui.sh --api and a compatible checkpoint. Keep it bound to loopback. From the native repository run the following. The opt-in test sends a synthetic APPLE 123 label, never a camera frame.

~~~sh
ollama list
ollama pull gemma3:4b
curl -fsS http://127.0.0.1:11434/api/show -d '{"model":"gemma3:4b"}'
curl -fsS http://127.0.0.1:7860/sdapi/v1/sd-models
JARVIS_CAMERA_PROVIDERS=1 JARVIS_CAMERA_MODEL=gemma3:4b swift test --filter cameraLocalProviders
~~~

### Manual acceptance checks

1. Check the camera indicator stays off on launch and navigation. Deny camera access, confirm the error, grant in System Settings → Privacy & Security → Camera, then relaunch. Test both built-in and external cameras. Disconnect a USB camera, refresh and recover.
2. Capture an apple, replace it with another object, ask “What is this?” and “What kind?” Verify the old still remains selected, uncertainty is clear and Live switches the evidence. Compare objects in one frame. Read a printed label with Ollama stopped.
3. Ask by voice, verify read-aloud, then check that private requests did not enter Conversations. Cancel during transcription and generation. Pause, minimize, switch away and stop while watching the hardware indicator. Verify no automatic restart.
4. Draw the apple, try all seven styles, remove the background and request a revision. Inspect the rendered pixels and export to PNG. Stop each provider, verify honest errors and retry after restarting. Check WebUI output folders for unwanted images.
5. Decline a note, inspect Memory and check that no note appeared. Confirm a different answer and verify only its text was saved. Stop & clear, return to Camera and verify that no still, drawing or history reappears. Use only synthetic subjects when testing remote consent.

## Historical Linux results

At the time of that earlier Linux review, Swift and Xcode were absent. No camera device or local Ollama or WebUI listener was available. Tree-sitter syntax parsing, plist validation, whitespace checks, shell syntax checks, the four Python benchmark tests and the SQLite fixture checks passed. These checks do not type-check Swift or establish native functionality. The new Swift tests include controlled device and inference fixtures, real Apple OCR on a generated label and the opt-in provider test above.
