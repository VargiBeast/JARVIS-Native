# Soundscape masters

Sound generation for startup, ambient loop and all interface cues is now handled entirely by `scripts/render-soundscape.py`. The script produces 48 kHz 24-bit stereo WAVs with a cinematic orchestral startup that is precisely synced to the orb particle explosion (big bassful impact at 2.82 s).

The previous checked-in gzip masters are no longer used by the packaging pipeline. Run the render script (or a full package/build) to generate the current sound pack.
