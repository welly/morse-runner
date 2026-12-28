# Morse Runner for Mac

A contest simulator for practising CW: call CQ and work the pile-up. This is a native Mac version of
[Morse Runner Community Edition](https://github.com/w7sst/MorseRunner), rewritten in Swift. The callers, their
habits, the band noise and the receiver follow the original closely; the window is a Mac one.

It has all thirteen of the Community Edition's contests:

| Contest | You copy | Calls you |
| --- | --- | --- |
| CQ WPX | RST and serial number | the world |
| CQ WW | RST and CQ zone | the world |
| CWops CWT | name and number, state or country | CWops members and others |
| K1USN SST | name and state, province or DX | the world |
| ARRL DX | RST and state, or power if you are in the USA or Canada | the other side |
| ARRL 10 Metre | RST and state, serial number, or ITU region from a ship | the world |
| ARRL Field Day | class and section | the USA and Canada |
| ARRL Sweepstakes | number, precedence, check and section | the USA and Canada |
| NCJ NAQP | name and state; outside North America, only a name | North America; the world if you are in it |
| IARU HF | RST and ITU zone or society | the world |
| JARL ALL JA | RST, prefecture and power | Japan |
| JARL ACAG | RST, city or district and power | Japan |
| HST | RST and serial number | the world |

Needs macOS 14 or later.

## Using it

1. Choose a contest and a mode, enter your call, and check the exchange. It starts with the usual one for where you are.
   - **Pile-Up**: call CQ and see who answers.
   - **Single Calls**: one caller at a time, with no need to call CQ.
   - **WPX Competition**: an hour with everything switched on. The score is kept.
   - **HST Competition**: the High Speed Test. Four callers at a time, all at your speed, on a quiet band with nothing cut.
     Longer calls score more, and the score is kept.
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

### Sweepstakes

The whole exchange goes in one field, in any order and with or without spaces: `123 A 72 CT`, or `72CT 123A`. What it has
made of it is shown above the field. Type a part again to correct it (`123 A 72 CT 73` changes the check), or type the call
again to correct that. Half the time the check and section are filled in for you, as a logging program would; they are not
always right. That can be switched off in Settings.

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
- The usual exchange follows your callsign: your own zone, and a power or serial number where a station outside the USA
  sends one.
- With LIDs on, a wrong report is really sent. The original marks some of them in the log without sending them.
- There is no score submission to the web, and no custom F8 message.
- Control with the arrow keys belongs to Mission Control on a Mac, so bandwidth is on Option.

## Licence

[Mozilla Public License 2.0](LICENSE.md), as the original.

- Morse Runner is by Alex Shovkoplyas, VE3NEA (2004–2016).
- The Community Edition is led by W7SST, with its contributors (2022–2026).
- Call histories and data in `Resources/Data` come from the Community Edition: Super Check Partial, the call history file
  for each contest, the ARRL 10 Metre scores for 2025, and the DXCC list.
- Mac version by G3AJM, 2026.
