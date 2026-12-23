# JARVIS Native 2.0.0 hardware test plan

CI can compile, run rule tests and package the app. These checks need the Mac Studio, the iPhone and, if used, Watch or AirPods.

## Install and updates

- [ ] Install 1.2.1, choose **Check for Updates** and update to 2.0.0.
- [ ] After a signed update, confirm Accessibility, Screen Recording, Microphone and Camera stay granted.
- [ ] Confirm Gatekeeper does not ask again after an in-place update.

## Awareness

- [ ] With a meeting 10 minutes away, JARVIS offers a brief, and yes prepares it.
- [ ] During the meeting, JARVIS screen sharing and quiet hours, JARVIS stays quiet.
- [ ] Say **yes**, **no**, and **ikke nå**. Yes runs the action; not now snoozes.
- [ ] Open Awareness and confirm each row says why JARVIS spoke or stayed quiet.
- [ ] Reset learning and confirm scores return to defaults.
- [ ] Leave Awareness on for 30 minutes and confirm idle CPU stays low.

## Speed

- [ ] Measure end of speech to first spoken word with a local model. Target under 1 second on the M2 Max. Record the number.
- [ ] Confirm partial transcripts do not submit early.

## Memory

- [ ] Save two notes and ask a related question. The matching note is used without a per-note approval.
- [ ] Turn automatic memory off and confirm recall stops unless a note is allowed.
- [ ] Edit and delete notes in the memory view.

## Agent

- [ ] Press the emergency stop, ask JARVIS to open an app, and confirm it refuses until you press Reset stop.
- [ ] Sleep and wake the Mac, then confirm JARVIS can open an app without a reset.
- [ ] Rename a test file by voice, say **undo that**, and confirm the old name returns.
- [ ] Trash a test file by voice, confirm it asks first, then say **undo that**.

- [ ] Run a two-step task, force the second step to fail, and confirm JARVIS reports the failure and undoes the reversible first step.
- [ ] Open an arbitrary https page and click a labeled control.

## Everywhere

- [ ] Pair the iPhone, enable Everywhere, send a request on the local network, and confirm the iPhone shows the real answer, not only “Working on that”.
- [ ] Revoke pairing and confirm the Mac rejects the next request.
- [ ] If using Watch or AirPods, dictate through the iPhone and confirm the Mac still answers.
- [ ] On a Tailscale or other overlay network, confirm the documented remote path or record that Bonjour did not cross it.
