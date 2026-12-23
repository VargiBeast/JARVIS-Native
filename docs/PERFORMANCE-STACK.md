# Language and runtime choices for Apple Silicon

JARVIS targets a Mac Studio M2 Max. Each layer uses the API that is already fastest on that machine and that CI can build.

| Part | Choice | Why |
|---|---|---|
| App, updater, agent | Swift 6 | Native macOS APIs, actors, and the existing codebase. |
| Particle ignition | Metal | Already GPU-bound; a CPU rewrite would be slower. |
| Microphone RMS / VAD | Accelerate `vDSP_rmsqv` | Vectorized energy on every audio buffer. Measurable versus a scalar loop at 48 kHz. |
| Interface audio | AVAudioPlayer | Decode once, reuse players. |
| Local chat | Ollama on Apple Silicon | Uses the Mac GPU/ANE through the installed runtime. No second inference stack. |
| Speech recognition | Existing Whisper / MLX Whisper paths | Already Apple Silicon aware when the owner installed them. |
| UI observation | Accessibility | Semantic labels beat screenshot matching for Teach Mode replay. |

C/C++ was not added. Nothing in 1.3.0 needed a custom native library beyond Apple frameworks.
