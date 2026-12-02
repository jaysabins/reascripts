# Scale MIDI

Keeps the notes you play on a MIDI keyboard in a key. Pick a root note and a scale, and any note you play that's outside the scale comes out as a note in it, like a "scale" MIDI effect in other DAWs. Same style as Wwise Tool and Color Palette, with its own **Settings > Appearance** (it doesn't depend on any other script's settings).

Requires ReaImGui (Extensions > ReaPack > Browse packages, search "ReaImGui").

## How it works

A Lua script can't change MIDI while you play it, so the actual remapping is done by a small JSFX called **Scale MIDI (key lock)**. You don't need to install it: the script writes it into REAPER's Effects folder (`Effects\jsabins\jsabins_Scale MIDI.jsfx`) the first time it runs, and keeps it up to date after that.

The window is the remote control. It adds the JSFX to your tracks and keeps every track's key and scale in step with what you pick. The key and scale are saved inside the JSFX, so they're saved with the project: reopen the project and the window picks them up again.

## Getting started

1. Select the track with your instrument.
2. At the bottom, choose **Input FX** or **Track FX** (see below), then click **Add to selected tracks**.
3. Pick a **Root note** and a **Scale**. Play.

When it's added, the track is also armed, record monitoring is turned on, and if its input was audio it's set to **All MIDI inputs**, so you can play right away. (Turn this off in **Settings > Tracks**.)

### Input FX or Track FX

- **Input FX**: the notes are fixed on the way in, so what gets recorded is already in key.
- **Track FX**: the item records exactly what you played, and you hear it in key, on playback too. Handy if you want to change the key later.

Either way the JSFX goes first in the chain, before your instrument.

## Key

- **Root note**: C to B.
- **Scale**: Major, Natural Minor, Harmonic Minor, Melodic Minor, Dorian, Phrygian, Lydian, Mixolydian, Locrian, Major Pentatonic, Minor Pentatonic, Blues, Whole Tone, Diminished (Half-Whole), Diminished (Whole-Half), Phrygian Dominant, Hungarian Minor, Hirajoshi, In Sen, or Custom.
- **Keyboard picture**: keys in the scale are lit in the accent color, and the root has a dot. Under each key that gets moved it says where it goes ("to D"), or "mute". **Click a key** to add it to the scale or take it out; that makes a Custom scale (starting from the scale that was showing).
- The last note you played lights up: an orange outline on the key you pressed, and the key it went to flashes. The line under the keyboard says it too ("Last played: C#4 to D4").

## Notes outside the scale

- **Nearest**: moves to the closest note in the scale. When two are equally close, the lower one.
- **Down**: moves down to the next note in the scale.
- **Up**: moves up to the next note in the scale.
- **Mute**: doesn't play it.
- **Transpose**: shifts what you play by up to 24 semitones either way before it's fitted to the scale, so the result always stays in key. Double-click the slider to go back to 0.
- **Fold**: keeps every note within 6 semitones of the key you pressed; a bigger move jumps an octave the other way.

Notes held while you change the key still stop properly when you let go.

## Tracks

The list shows every track that has Scale MIDI:

- **On**: bypass it on that track without removing it.
- **Track**: click to select the track.
- **Where**: Input FX, Track FX or both.
- **Key**: the key it's using.
- **Status**: **Ready** when the track is armed, monitoring and has a MIDI input. Otherwise it says what's missing, with a **Fix** button.
- **Follow**: ticked, the track follows the window. Untick it to keep that track's own key (for example a bass track in a different mode).
- **x**: take Scale MIDI off that track.

**Remove from selected tracks** takes it off every selected track.

You can also open the JSFX on a track and change its sliders there: the window (and every other following track) picks the change up.

## Settings

The gear in the title bar opens Settings:

- **Tracks**: arm the track and turn monitoring on when adding (on by default); add to tracks automatically as you arm them while the window is open (a track you take it off stays off until you arm it again).
- **MIDI**: change notes on every channel, or only one (notes on other channels pass through, handy for drums on channel 10). Where the JSFX lives, and a button to write it again.
- **Appearance**: accent color, text and background colors, corners, font and sizes.
