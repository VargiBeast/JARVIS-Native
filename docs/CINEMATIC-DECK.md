# Cinematic launch and command deck

## Design and scope

The launch is a 4.2-second, skippable visual introduction; it is not a gate for
runtime initialization, and it does not claim that pending or disabled services
are online. The design uses original procedural rings, a short center glow,
and a rotating particle field in JARVIS's cyan/midnight palette with amber
highlights. No downloaded imagery, videos, sound effects, new dependencies,
external services or voice permissions are required.

The deck is the default home view. Chat, composer, attached camera/screen,
workspace, model selector, history, and settings remain in the same window.
Submitting a request, opening an embedded workspace, or receiving an approval
automatically reveals the conversation. The deck does not issue automatic
mail/calendar requests. Its shortcuts invoke the existing assistant pipeline.

## Mac acceptance checklist

- Quit the process completely; launch a fresh build. The intro should reveal
  a point of light, instrument rings, actual status rows and a particle core,
  then crossfade to the deck in about 4.2 seconds.
- Verify Skip intro and Escape, the menu's Replay startup action, disabling
  Cinematic startup, and macOS Reduce Motion. Closing/reopening the main
  window must not replay a completed intro.
- Disconnect Ollama and/or disable phone sharing; confirm the intro and deck
  don't report a successful connection. Restore the service and inspect the
  existing model selector. CPU/network may require two samples.
- Remain on the active deck for several five-second sample intervals; compare
  values and traces with Activity Monitor. Switch to Chat and back, and ensure
  no historical data is invented. Hide/deactivate the window and confirm the
  deck animation and its polling pause.
- Verify listening, transcribing, processing, speaking, and error states.
  The particle amplitude must react only to actual listening/playing levels.
- With an enrolled iPhone, verify the reported time, charging state and battery
  percentage, then wait for the 45-second freshness window to pass. The deck
  must distinguish stale reports. Disabling sharing must hide values.
- Submit text and speech requests from the deck, open inbox/calendar, attach
  camera/screen, switch conversations, and inspect a computer action approval.
  Verify chat, emergency stop, and existing permissions continue to work.
- Try 760x620 and 1100x710 window sizes, native Liquid Glass and earlier
  material fallback. Check for clipped labels and test keyboard navigation.

This checklist requires a Mac; the existing Native macOS checks workflow
builds and tests pull requests targeting main but cannot replace UI testing.
