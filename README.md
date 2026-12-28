# Morse Runner for Mac

A contest simulator for practising CW: call CQ and work the pile-up. This is a native Mac version of
[Morse Runner Community Edition](https://github.com/w7sst/MorseRunner), rewritten in Swift. The callers, their
habits, the band noise and the receiver follow the original closely; the window is a Mac one.

It has three contests so far: **CQ WPX**, **CWops CWT** and **K1USN SST**. The Community Edition's other ten are still
to come.

Needs macOS 14 or later.

## Using it

1. Choose a contest and a mode, enter your call, and check the exchange.
   - **Pile-Up**: call CQ and see who answers.
   - **Single Calls**: one caller at a time, with no need to call CQ.
   - **WPX Competition**: an hour with everything switched on. The score is kept.
2. Press **Run** (⌘R), then Enter to call CQ.
3. Type the call you hear and press Enter. Type the exchange and press Enter again to send TU and log the contact.

Enter always sends what the contact needs next. If you only caught part of a call, type that much, with `?` for the
rest if you like, and press Enter: the station it fits best will answer.

| Key | Does |
| --- | --- |
| Enter | Sends whatever comes next |
| F1–F8, or ⌘1–⌘8 | CQ, exchange, TU, my call, their call, B4, ?, NIL |
| F12, or ⌘9 | NR? |
| `;` | Their call and the exchange |
| `.` `,` `+` `[` | TU, and save |
| Shift, Control or Option + Enter | Save without sending |
| Space | Next field, passing over the RST |
| Esc | Stop sending |
| F11, Control-W or Option-W | Clear the fields |
| Up, Down | RIT |
| Option + Up, Down | Bandwidth |
| Page Up, Page Down, or ⌘] ⌘[ | Speed |

On most Mac keyboards F1–F8 need the fn key, unless you change that in System Settings; ⌘1–⌘8 always work.

The log marks mistakes in red and shows what was really sent. `NIL` means the other station doesn't have the contact,
and `DUP` that you had worked them already. **Raw** is the score as you logged it, **Verified** without the mistakes.

Settings (⌘,) has the callers' speeds and habits, serial numbers from later in a contest, Farnsworth spacing for the
SST, and recording. Recordings go to `~/Music/Morse Runner Recordings`.

## Building

```bash
./scripts/build-app.sh --install
```

This makes `build/Morse Runner.app` and copies it to `~/Applications`. The app is signed for this Mac only: it is not
notarised.

```bash
./scripts/test.sh
```

- `RunnerCore`: the simulator, with no user interface. `Session` is the way in.
- `MorseRunnerApp`: the sound output and the window.
- `runnersim`: an automatic operator that works a whole contest without a window, for checking changes:
  `swift run -c release runnersim cwt pileup 10 1 contest.wav`

It has its own keyer rather than [CWKit](https://github.com/welly/cw-kit)'s, because the original's timing and edges are
part of how it behaves, such as correcting a call while it is being sent.

## Differences from the original

- Scores are worked out from the whole log each time. The original can miss a point when a contact is saved after the
  other station has already gone.
- In the SST, each country counts as a multiplier when you log `DX`.
- A range of serial numbers includes its last number.
- Your own speed is from 10 to 100 WPM.
- There is no HST contest, no score submission to the web, and no custom F8 message.
- Control with the arrow keys belongs to Mission Control on a Mac, so bandwidth is on Option.

## Licence

[Mozilla Public License 2.0](LICENSE.md), as the original.

- Morse Runner is by Alex Shovkoplyas, VE3NEA (2004–2016).
- The Community Edition is led by W7SST, with its contributors (2022–2026).
- Call histories and data in `Resources/Data` come from the Community Edition: Super Check Partial, the CWops and K1USN
  SST call history files, and the DXCC list.
- Mac version by G3AJM, 2026.
