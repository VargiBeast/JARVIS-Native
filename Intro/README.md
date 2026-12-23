# Aurora

The app plays Sources/JARVIS/Resources/Aurora.mp4 at its native 120 fps via AVPlayerLayer. The bundled copy uses a lower bitrate than the archive master and does not require Git LFS. Aurora.mp3 supplies the matching Settings preview. Escape skips playback. Reduce Motion bypasses the intro. Turn off Aurora in Appearance for the original live particle sequence.

The standalone renders here require Git LFS. All use the same 120 Hz simulation, including the portrait and ultrawide camera framing. The movie itself contains no screenshot of the app. SwiftUI fades the overlay out over the live window starting at 13.65 seconds. The final chord is audible through the end. A bright flash occurs at 5.78 seconds.

## Render

Use Python 3 with NumPy and Pillow, C++17 and FFmpeg with libx264. Run one render at a time from this directory.

    bash Renderer/render.sh 3840 2160 120
    bash Renderer/render.sh 1080 1920 120
    bash Renderer/render.sh 2520 1080 120

The CPU fragment shader in Renderer/fly.cpp bakes shell caustics, light shafts and the chromatic shock front into the frames. The native app never compiles a shader on launch. Renderer/prepare.py derives the three animation envelopes from the music. Adjust the camera and cues in fly.cpp if changing the score.

## Mac playback checks

Test replay, resizing, Escape and Reduce Motion. Check the final dissolve on a 120 Hz display with Low Power Mode off. Verify that disabling the startup score silences the movie and that microphone activity interrupts playback. Screen refresh and decoder throughput limit displayed frame rate.
