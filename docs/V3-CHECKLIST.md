# JARVIS v3 checklist

A tick means the code is written on the `v3` branch. Nothing here is proven until the final bug test on a real Mac.

## Step 1: Understanding and the Observer

- [x] Meaning first: the main AI reads a request before command lists
- [x] Remembers the conversation and what JARVIS just did
- [x] Works step by step and checks the result
- [x] Draws on its own canvas
- [x] Asks before risky steps, also halfway through a task
- [x] Reads the text in the active window
- [x] Observer with a selectable local model
- [x] Observer light and one-tap pause in the menu bar
- [x] Blocked apps, and chats only when allowed
- [x] Fixed 3-second waits removed
- [ ] Speed comparison with 2.0.1 (v3 records its times; 2.0.1 has no timer and must be timed by hand)

## Step 2: Missions and Ghost Mode

- [x] Missions that survive a restart
- [x] Mission list with progress and stop
- [x] Reading the web (public pages, no sign-in)
- [x] Ghost Mode preview

## Step 3: True listening and voice

- [x] Real sound to the main AI (Gemini with permission, or a local listening model such as gemma4:e2b)
- [x] Always-on light listener
- [x] Sound from the Mac
- [x] Interrupt mid-sentence (Live mic)
- [ ] First word in about 1 second (faster turn-taking and sentence-by-sentence speech are written, the time is not measured)

## Step 4: Memory

- [x] Rewind (text only, encrypted, off by default, deleted after 7 days unless changed)
- [x] Habits, with routines that open the same apps
- [x] Night sorting, with memories the user keeps or discards
- [x] Focus Guardian (other apps' notifications need the user's own macOS Focus shortcuts)

## Step 5: New look

- [x] 3D space that continues from the intro (same core, rings, angles and speed), with missions you fly into
- [x] Hand gestures (off until turned on, never approve anything)

## Step 6: iPhone and Watch

- [x] Missions and approvals on iPhone (Face ID before every yes, off by default)
- [x] Apple Watch app (goes through the iPhone)
- [x] Access away from home through Tailscale

## Step 7: Optimize the UI

- [x] Six cores to fly to in the space: Today, Memory, Devices, Missions, Mind and Voice, each with its own settings
- [x] Settings in seven groups named after the cores, ⌘K for everything, one set of colors, Allow buttons
- [ ] Verify on the real Mac

## Step 8: Finish

- [x] Council
- [x] Tool Forge (text in, text out, in a closed-off process)
- [ ] Final bug test on the Mac
- [ ] 5× speed measured (Settings → Performance shows v3 times; type in your 2.0.1 times to compare)
- [x] Release: 3.0.0, published 2026-12-24
- [x] Graphics: ray-traced space, presets and sliders (3.1.0)
- [x] Steered in code: request briefs, checked results, illustrator, Gemini 3.5 and 3.8 (3.2.0)
- [x] Updating rebuilt, with an end-to-end test (3.3.0)
- [x] Everyday speech, reminders, weather for any place and a steadier Gemini (3.4.0)

## Final bug test: step 1

- [ ] "Open chrome and draw a dog" ends with a drawn dog
- [ ] "What did I just do" gives the right answer
- [ ] Private windows in Safari, Chrome and a password manager turn the eye to its private symbol
- [ ] Pressing Send or Delete always asks first
- [ ] The emergency stop halts a running task

## Final bug test: step 2

- [ ] Start a mission, quit JARVIS, open it again and confirm the mission continues
- [ ] The emergency stop ends running missions
- [ ] Web search results load (the search site may refuse automated reading)
- [ ] Ghost Mode outlines the right button, also on a second display

## Final bug test: step 3

- [ ] JARVIS does not interrupt itself, on speakers and with headphones
- [ ] "What was that?" works for a doorbell and a song, with no words spoken
- [ ] The ear light shows, pauses on click, and Stop pauses all listening
- [ ] Talking over a reply stops it for good, and it does not start over
- [ ] Mac sound works while a video plays, and JARVIS's own voice is left out
- [ ] A thinking pause ("open the, um…") does not end the request early
- [ ] Time from the end of speech to the first word

## Final bug test: step 4

- [ ] Find a page from the day before by asking about it
- [ ] Private windows, password managers and banks never show up in Rewind
- [ ] Pausing the eye stops Rewind too
- [ ] Deleting a moment, a day and everything really removes the files
- [ ] History survives an app update (the Keychain key is still readable)
- [ ] The day summary shows up the next morning
- [ ] A habit is offered after four days, and the routine opens the apps
- [ ] A focus session holds notices, reminds once on YouTube, and reports at the end
- [ ] The Mac stays fast with Rewind on

## Final bug test: step 5

- [ ] You cannot see where the intro ends and the interface begins, also in full screen and when skipping
- [ ] Dragging and pinching turn and zoom the space, and never start the microphone
- [ ] Clicking a core flies to it, Back and Esc return, and Allow works in Missions
- [ ] Turning off 3D space and Reduce Motion both still give a usable deck
- [ ] Pinch, drag, two-hand zoom and palm work in normal room light
- [ ] The camera light goes off when gestures stop, Stop is pressed or JARVIS is not in front
- [ ] The Mac stays cool and quiet with the space open

## Final bug test: step 6

- [ ] The iPhone app and Watch app install, and the old pairing still works
- [ ] Approving asks for Face ID, runs exactly the step shown, and an old step is refused
- [ ] Missions work on mobile data with Tailscale on, and stop working with it off
- [ ] Stop everything works from the iPhone and the Watch

## Final bug test: step 7

- [ ] Settings is never cut off, also in a small window
- [ ] ⌘1, ⌘2, ⌘K and ⌘, work, and typing inside a core shows the answer
- [ ] Text is easy to read everywhere in the new colors

## Final bug test: step 8

- [ ] "Ask the council" with two local models gives one answer, and Stop ends it
- [ ] A forged tool passes its tests, can be kept, used, turned off and deleted
- [ ] A tool with an endless loop is ended after a few seconds
