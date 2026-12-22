# Cinematic launch and command deck

## Design and scope

The launch is a 4.2-second, skippable visual introduction; it is not a gate for
runtime initialization, and it does not claim that pending or disabled services
are online. The revised design uses a precision dial, perimeter ignition, localized white-hot bloom,
and a 480-node volumetric particle field in a charcoal, champagne and warm gold palette. No downloaded imagery, videos, sound effects, new dependencies,
external services or voice permissions are required.

The deck is the default home view. Chat, composer, attached camera/screen,
workspace, model selector, history, and settings remain in the same window.
Submitting a request, opening an embedded workspace, or receiving an approval
automatically reveals the conversation. The deck does not issue automatic
mail/calendar requests. Its shortcuts invoke the existing assistant pipeline.

## Animation performance

The animation timeline no longer sets a 12–30 FPS minimum interval. SwiftUI
chooses display cadence (aim for 60 FPS or higher on compatible hardware).
Rendering is isolated to an asynchronous Canvas. The sphere's connection
topology is generated once, primed in a utility task, and drawing uses batched
paths. Audio changes are smoothed against monotonic uptime. The clock and
diagnostic labels update independently of rendering. The deck's core is not
rendered while the startup core is on top. Actual frame rate depends on the
Mac, display and OS; measure on hardware before asserting sustained FPS.

## Mac acceptance checklist

- Quit the process completely; launch a fresh build. The intro should reveal
  a stabilized instrument dial around a small light, sequential diagnostics,
  a moving perimeter spark, a localized ignition bloom into the volumetric
  core, then crossfade to the charcoal/gold deck in about 4.2 seconds.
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
- Measure frame pacing in Instruments (Core Animation) on the Mac, checking both the intro and idle/speaking deck. Verify the particle field does not jump when voice phases change.
- Try 760x620 and 1100x710 window sizes, native Liquid Glass and earlier
  material fallback. Check for clipped labels and test keyboard navigation.

This checklist requires a Mac; the existing Native macOS checks workflow
builds and tests pull requests targeting main but cannot replace UI testing.
