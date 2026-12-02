# Jay Sabins Scripts

REAPER scripts for game audio and voice-over workflows by Jay Sabins.

## Install with ReaPack

1. Install [ReaPack](https://reapack.com/) if you don't have it.
2. In REAPER, go to **Extensions → ReaPack → Import repositories...**
3. Paste this URL and click OK:

```
https://github.com/jaysabins/reascripts/raw/main/index.xml
```

4. Go to **Extensions → ReaPack → Browse packages**, search for "Jay Sabins", right-click the scripts you want and choose **Install**, then click **Apply**.
5. The scripts appear in the **Actions** list (search for their name). Assign shortcuts or toolbar buttons from there.

### Updates and new scripts

- **Updates** to scripts you already have arrive whenever ReaPack synchronizes (**Extensions → ReaPack → Synchronize packages**).
- **New scripts** are not installed automatically. Synchronizing only updates packages you already installed, so each new script has to be installed once through **Browse packages** (step 4). After that it updates like the rest.
- Some scripts need other extensions (SWS, ReaImGui, js_ReaScriptAPI). All of them can be installed from ReaPack's **Browse packages** too; restart REAPER after installing an extension.

## Scripts

**Batch Tools**
- **Folder Batch Processor**: batch-renders multi-language VO from a structured project folder (`_Raw` to `_Processed`), with per-language overrides and CSV logging. One screen with render settings on the left and the languages on the right (each with its file count, whether its track was found, and whether it has its own settings), and the same look as Wwise Tool (dark rounded window, Verdana, bold title, flat ? and X buttons; it follows Wwise Tool's Appearance settings too). Requires SWS and ReaImGui. Written with Daniel Petras. Guide: [Folder Batch README](Batch%20Tools/jsabins_Folder_Batch_README.md).

**Color**
- **Color Palette**: a palette window for coloring tracks, items, and markers and regions. Click a swatch to color the selection; the target follows where you last clicked (track list or items), or pick Tracks, Items or Markers. A Build palette section makes sets of colors (spectrum, gradient, shades, color harmony or random) to save as your own palettes: add the current color or the selection's colors, edit swatches, drag to reorder or copy between palettes, sort by hue, and import or export palette files (.txt or GIMP .gpl). A Recent row keeps your last colors, and swatches already used by the selection get an outline. Actions: Spread a palette across the selection, Random, Gradient from the first selected to the last, Random gradient, Shade a folder's children, Lighter, Darker, Default. Options to color new tracks automatically while it's open, have folder children follow their parent, and close after coloring. Same style as Wwise Tool, with its own Appearance settings. Requires ReaImGui. Guide: [Color Palette README](Color/jsabins_Color_Palette_README.md).

**FX**
- **Screenshot track FX chain to Docs folder**: saves a PNG of every plugin on the selected track, numbered in chain order, into `Docs\<Track name>` in the project folder. Requires js_ReaScriptAPI.

**Items**
- **Build layer variations**: builds aligned layer variations (gunshots, impacts, etc.) from one track per layer. A ReaImGui window shows the selected layers live; choose side-by-side variations or every combination, align by item start or first transient, and optionally add a region per variation for rendering. Requires ReaImGui.
- **GunKit: Make 3P from 1P**: makes third-person versions of first-person gun shots. Select the 1P shot's folder items and run: everything later in the project moves right to make room (items, regions, markers, automation), and the shot is copied into that space 1 second after it (or its region) ends, with every layer's timing kept. The copies go on a 3P track group below the 1P one, made the first time and reused after: Body and Thump inside one folder named like Body (their own FX kept), Mech as is, no Pre, `1P` changed to `3P` in track names and ` - 3p` added to the top folder. Every 3P take plays its left channel only (mono, non-destructive). If the shot sits in a region, a matching region is added with 1P changed to 3P in its name. The 1P items are never touched, and it's one undo step. No extensions required.
- **GunKit RPM**: respaces the selected folder items (shots) so they fire at a set rounds per minute. Drag the RPM slider (or type a value) and the shots move live on the timeline, even while it plays; each folder item takes its child items along and the first shot stays put. Apply keeps it with one undo point; Revert or closing the window puts everything back. Burst fire groups the shots into bursts of 2 or more with a gap you set between them. Optional "Trim so shots don't overlap" cuts each shot where the next one starts, with a short fade on the cut, and Sculpt shapes the volume across the shots (Start, End, Curve and Random, with a bar graph of each shot's level) and can accent the first shot of the run or of every burst. Preset tabs keep sets of settings, and the accent color is yours to pick. Same look as Wwise Tool. Requires ReaImGui. Guide: [GunKit RPM README](Items/jsabins_GunKit_RPM_README.md).
- **Measure timing between selected layers**: lists every selected layer sorted by position with its offset from the first layer and from the previous one, in ms and seconds, ready to type into Wwise's Initial Delay. Copies the result to the clipboard when SWS is installed. Based on a script by bfieser.

**Loudness**
- **Loudness Analyzer (language folders)**: measures LUFS and RMS across the project's `_Raw` language folders and writes a CSV. Requires SWS. Based on a script by Daniel Petras.
- **Loudness Analyzer (selected items)**: measures LUFS, true peak and RMS of selected items without touching the project. Requires SWS. Based on a script by Daniel Petras.

**MIDI**
- **Scale MIDI**: keeps the notes you play on a MIDI keyboard in a key. Pick a root note and a scale (Major, the minors, the modes, pentatonics, Blues and more, or click keys on the keyboard picture to make your own), and every note outside the scale comes out as the nearest note in it (or always down, always up, or muted), with Transpose and Fold. A small JSFX does the live remapping; the script writes it into REAPER's Effects folder for you, adds it to the selected tracks as Input FX (what's recorded is already in key) or Track FX (records what you played, you hear it in key), and keeps every track in the same key. Shows the last note you played and where it went, and each track's status (armed, monitoring, MIDI input) with a Fix button. The key is saved with the project. Same look as Wwise Tool, with its own Appearance settings. Requires ReaImGui. Guide: [Scale MIDI README](MIDI/jsabins_Scale_MIDI_README.md).

**Rename**
- **Name items by track and number them per region**: renames items to their track name plus a counter (`Footsteps_01`, `Footsteps_02`...), restarting at 01 in each region and counting each track separately. Works on folder/empty items too.
- **Name folder items by track and number them per region**: the same naming, but for folder items only. Renames the folder items and leaves their child items alone even when they're selected too, so NVK Folder Items' auto-select can stay on (same folder-item rule as Wwise Tool's Folder items source).
- **Name folder items and nested folder items by track and number them per region**: like the folder-items version, but nested folder items under a selected folder item are renamed too, each with its own folder track's name. Regular child items are still left alone.
- **Rename and number items with region name**: renames selected items to their region name plus a counter (`Region_01`, `Region_02`...). Made with acendan.

**Utility**
- **List installed plugins**: writes a text list of every plugin REAPER knows about, grouped by format.
- **Remove missing scripts from action list**: finds every script in the Action List (all sections) whose file no longer exists on disk, lets you tick which ones to remove, backs up `reaper-kb.ini`, then unregisters them. Uses ReaImGui for the pick list; without it, asks once and removes them all.

**Wwise**
- **Wwise Tool** (formerly Wwise Transfer): sends audio from REAPER straight into Wwise over WAAPI, in the spirit of ReaWwise but built with Lua and ReaImGui. Source is the selected items, just the selected folder items (a Folder items mode that ignores their child items, so NVK Folder Items' auto-select can stay on), or your render settings. It builds the Wwise hierarchy above each Sound from wildcards like `$region` and `$track`, with property templates, conflict handling, and one Wwise undo per transfer. Tabs along the top each hold a whole setup (structure and settings), so you can flick between setups with one click; add, rename, color, duplicate, drag to reorder and close them. The first tab, Default, is each project's own setup (saved with the project); every other tab is a shared preset, the same in every project, so editing a tab like Weapons in one project updates it everywhere. Each project reopens on the tab it was showing. The Destination path and Originals location are saved with the REAPER project rather than in the tabs, so every tab uses that project's own and switching projects brings them back; a project with no destination yet says so in orange instead of reusing the last project's. Presets come in two kinds: structure presets (just the Wwise structure) and settings presets (everything else except the project's Destination and Originals location), so loading one leaves the other alone. Settings > Configuration exports the complete setup (all tabs, all presets and the window's look) to a file and imports it again, for backups or moving to another computer. The Destination field keeps the end of a long path in view (hover to scroll it), and a clock button next to it lists recent destinations to pick from. Previewing never adds steps to REAPER's undo history. Can set Initial Delay from the timing between selected layers, and re-sending only some layers of a shot (just the Tail, say) keeps its delay right: it's measured from the shot's other layers on the timeline, or kept from Wwise when they aren't there. Works out mono or stereo on its own (a Sound whose left and right match, folder items included, is imported as mono), and you can force Mono or Stereo per Sound or per container from the preview's Channels column, one row at a time or many at once (drag, Shift+click or Ctrl+click to pick rows). Streaming works the same way from the preview's Stream column, with optional Auto streaming for every Sound longer than a length you pick (plus Zero latency / Non-cachable if you want them). A Loop column sets Sounds to loop forever the same way. Structure levels are added with **+ Add level** under the rows, removed with a small x on the hovered row and reordered by dragging; the wildcard ($) and property template (clipboard) buttons sit inside each name field, and each row shows its full type name in the color of the preview's tags (the row's buttons stay faint until you hover it) (the preview's top row shows what the destination is in Wwise, like `[WU]` for a Work Unit or `[RND]` for a Random Container), with your own colors settable in Settings. Settings opens in its own window, so the main window stays usable (no greying out), with its pages listed down the left side (Connection, Rendering, Channels, Transfer, Stream & loop, Interface, Appearance, Configuration, Diagnostics). Settings > Appearance sets the title, text and background colors, how rounded the corners are, and the font and its sizes. The preview shows each object's status, where its audio comes from (the original WAV as is, or a render), Originals file name (orange when it replaces a file already in Originals, green when it's a new file) and Initial Delay (in seconds or milliseconds, your choice), and you right-click a column header to choose columns or drag one to reorder them. The Originals location picker reaches both `Originals\SFX` and `Originals\Voices\<language>`, and picking a Voices folder imports the Sounds as voice in that language. You can keep item renders in a folder of your choice (a default in Settings, with a per-tab Renders location override under Destination; wildcards allowed), and Settings also has the window's opacity. The window uses Verdana, and buttons, dropdowns and highlights use a dark grey look with softly rounded corners instead of ImGui's default blue, and **Transfer to Wwise** sits at the bottom left. A refresh button at the top right (or F5) reconnects and picks up changes made in Wwise, and the left panel's width can be dragged. Transfers are quick: the window keeps drawing and the Transfer button shows each step as it runs, the calls to Wwise are grouped into a few curl runs, a repeat send skips asking Wwise what already exists, and the mono check reads the rendered files in big chunks. Installs a second action, **Wwise Tool - Quick send**, that transfers with the last settings without opening the window. If the REAPER project has never been saved, it says so up front instead of failing the render. Requires ReaImGui and Wwise with WAAPI enabled. Full guide (also one click away from the **?** button in the window): [Wwise Tool README](Wwise/jsabins_Wwise%20Tool_README.md).

Scripts with more to explain have their own README in their folder.

## Feedback

Found a bug or have an idea? Open an [issue](https://github.com/jaysabins/reascripts/issues).

## License

[MIT](LICENSE). Free to use, change and share.

## Trademarks

Wwise, ReaWwise and Audiokinetic are trademarks of Audiokinetic Inc. REAPER is a trademark of Cockos Incorporated. These scripts are independent and aren't affiliated with or endorsed by either company. Wwise Tool contains no code from ReaWwise or the Wwise SDK.
