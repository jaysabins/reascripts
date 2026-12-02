-- @description Scale MIDI (keep live MIDI notes in a key and scale)
-- @author Jay Sabins
-- @version 1.0.0
-- @changelog
--   First release. Pick a root note and a scale, and every note you play on a MIDI keyboard
--   comes out in that key: notes outside the scale move to the nearest note in it (or always
--   down, always up, or are muted). Transpose and Fold. Click keys on the keyboard picture to
--   make your own scale. Adds a small JSFX to the selected tracks (Input FX or Track FX), keeps
--   every track in the same key, and shows the last note you played and where it went.
--   Same style as Wwise Tool and Color Palette, with its own Appearance settings.
-- @about
--   # Scale MIDI
--
--   Keeps the notes you play in key, like a "scale" MIDI effect in other DAWs. Pick a root note
--   and a scale, then play: any note outside the scale is moved to a note in it.
--
--   A Lua script can't change MIDI while you play, so this window works with a small JSFX
--   ("Scale MIDI (key lock)") that does the remapping on the track. The script writes the JSFX
--   into REAPER's Effects folder (Effects\jsabins) the first time it runs, adds it to the
--   tracks you pick, and keeps every track's key and scale in step with the window.
--
--   - Input FX: the notes are fixed on the way in, so what gets recorded is already in key.
--   - Track FX: the item records exactly what you played, and you hear it in key (on playback
--     too, so you can change the key later).
--
--   Out-of-scale notes: Nearest (a tie goes down), Down, Up or Mute. Transpose shifts what you
--   play before it's fitted to the scale, so the result always stays in the scale. Fold keeps
--   every note within 6 semitones of the key you pressed.
--
--   Click a key on the keyboard picture to add it to the scale or take it out (that makes a
--   Custom scale). The key and scale are saved with the project (inside the JSFX).
--
--   Requires ReaImGui (ReaPack > ReaTeam Extensions). Same look as Wwise Tool.
--
--   Guide: https://github.com/jaysabins/reascripts/blob/main/MIDI/jsabins_Scale_MIDI_README.md

local r = reaper
local NAME = "Scale MIDI"
if not r.ImGui_GetBuiltinPath then
  r.ShowMessageBox("This script needs ReaImGui.\nInstall it from Extensions > ReaPack > Browse packages (search \"ReaImGui\"), then restart REAPER.",
    NAME, 0)
  return
end
package.path = r.ImGui_GetBuiltinPath() .. "/?.lua"
local ImGui = require "imgui" "0.9"

local ctx = ImGui.CreateContext(NAME)
local EXT = "jsabins_ScaleMIDI"
local VERSION = "1.0.0"
local JSFX_DIR = "jsabins"                       -- folder inside REAPER's Effects folder
local JSFX_FILE = "jsabins_Scale MIDI.jsfx"
local JSFX_DESC = "Scale MIDI (key lock)"        -- the name REAPER shows in the FX list
local GMEM = "jsabins_ScaleMIDI"                 -- shared memory the JSFX reports played notes in
local OWN_KEY = "P_EXT:jsabins_ScaleMIDI_own"    -- track flag: "1" = keeps its own key

------------------------------------------------------------------------------------------------
-- SCALES (the JSFX's list is written from this one, so they always match)
------------------------------------------------------------------------------------------------

local NOTE_NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }

local SCALES = {
  { "Major", { 0, 2, 4, 5, 7, 9, 11 } },
  { "Natural Minor", { 0, 2, 3, 5, 7, 8, 10 } },
  { "Harmonic Minor", { 0, 2, 3, 5, 7, 8, 11 } },
  { "Melodic Minor", { 0, 2, 3, 5, 7, 9, 11 } },
  { "Dorian", { 0, 2, 3, 5, 7, 9, 10 } },
  { "Phrygian", { 0, 1, 3, 5, 7, 8, 10 } },
  { "Lydian", { 0, 2, 4, 6, 7, 9, 11 } },
  { "Mixolydian", { 0, 2, 4, 5, 7, 9, 10 } },
  { "Locrian", { 0, 1, 3, 5, 6, 8, 10 } },
  { "Major Pentatonic", { 0, 2, 4, 7, 9 } },
  { "Minor Pentatonic", { 0, 3, 5, 7, 10 } },
  { "Blues", { 0, 3, 5, 6, 7, 10 } },
  { "Whole Tone", { 0, 2, 4, 6, 8, 10 } },
  { "Diminished (Half-Whole)", { 0, 1, 3, 4, 6, 7, 9, 10 } },
  { "Diminished (Whole-Half)", { 0, 2, 3, 5, 6, 8, 9, 11 } },
  { "Phrygian Dominant", { 0, 1, 4, 5, 7, 8, 10 } },
  { "Hungarian Minor", { 0, 2, 3, 6, 7, 8, 11 } },
  { "Hirajoshi", { 0, 2, 3, 7, 8 } },
  { "In Sen", { 0, 1, 5, 7, 10 } },
  { "Custom", nil },
}
local CUSTOM = #SCALES
for _, s in ipairs(SCALES) do
  local m = 0
  for _, st in ipairs(s[2] or {}) do m = m | (1 << st) end
  s.mask = m
end

local MODES = {
  { "nearest", "Nearest", "Move to the closest note in the scale (when two are equally close, the lower one)." },
  { "down", "Down", "Move down to the next note in the scale." },
  { "up", "Up", "Move up to the next note in the scale." },
  { "mute", "Mute", "Don't play notes that are outside the scale." },
}
local MODE_INDEX = { nearest = 0, down = 1, up = 2, mute = 3 }

------------------------------------------------------------------------------------------------
-- SAVED OPTIONS
------------------------------------------------------------------------------------------------

local function ext_get(key, default)
  local v = r.GetExtState(EXT, key)
  if v == nil or v == "" then return default end
  return v
end

local O_DEFAULTS = {
  root = 0,              -- 0 = C ... 11 = B
  scale = 1,             -- index into SCALES
  custom = SCALES[1].mask, -- Custom scale: bit n = n semitones above the root
  mode = "nearest",      -- nearest, down, up, mute
  transpose = 0,         -- semitones, before fitting to the scale
  fold = false,
  channel = 0,           -- 0 = every channel, else only this channel is changed
  place = "input",       -- input (Input FX) or track (Track FX)
  arm_on_add = true,     -- adding also arms the track, turns monitoring on and sets a MIDI input
  auto_armed = false,    -- add to tracks as they're armed, while the window is open
  -- Appearance (this script's own; defaults match Wwise Tool's look)
  look_font = "Verdana",
  look_size = 12,
  look_head = 14,
  look_win_round = 14,
  look_frame_round = 8,
  look_title = 0xFFFFFF,
  look_text = 0xFFFFFF,
  look_dim = 0x9A9A9A,
  look_bg = 0x191919,
  look_outline = 0x505050,
  accent = 0,            -- 0 = default accent
}
local O = {}
for k, d in pairs(O_DEFAULTS) do
  local v = ext_get("o_" .. k, nil)
  if v == nil then O[k] = d
  elseif type(d) == "boolean" then O[k] = v == "1"
  elseif type(d) == "number" then O[k] = tonumber(v) or d
  else O[k] = v end
end
if not SCALES[O.scale] then O.scale = 1 end
if not MODE_INDEX[O.mode] then O.mode = "nearest" end
local function save_opt(k)
  local v = O[k]
  if type(v) == "boolean" then v = v and "1" or "0" end
  r.SetExtState(EXT, "o_" .. k, tostring(v), true)
end
local function set_opt(k, v) O[k] = v; save_opt(k) end

------------------------------------------------------------------------------------------------
-- NOTE MATH (the same rules as the JSFX, used for the keyboard picture)
------------------------------------------------------------------------------------------------

local K = {}

-- The scale in use as a 12-bit mask (bit n = n semitones above the root).
K.mask = function()
  if O.scale == CUSTOM then return math.floor(O.custom) & 4095 end
  return SCALES[O.scale].mask
end

K.note_name = function(n)
  if not n or n < 0 then return "muted" end
  return NOTE_NAMES[n % 12 + 1] .. tostring(n // 12 - 1) -- middle C (60) = C4, as in REAPER
end

K.key_name = function()
  return NOTE_NAMES[O.root + 1] .. " " .. SCALES[O.scale][1]
end

-- Where note n goes; nil when it's muted or falls outside 0-127.
K.quantize = function(n, s)
  s = s or { root = O.root, mask = K.mask(), mode = MODE_INDEX[O.mode], transpose = O.transpose, fold = O.fold }
  local t = n + s.transpose
  local o = t
  if s.mask ~= 0 then
    local rel = (t - s.root) % 12
    if s.mask & (1 << rel) == 0 then
      o = nil
      if s.mode ~= 3 then
        for d = 1, 11 do
          if s.mode ~= 2 and s.mask & (1 << ((rel - d) % 12)) ~= 0 then o = t - d; break end
          if s.mode ~= 1 and s.mask & (1 << ((rel + d) % 12)) ~= 0 then o = t + d; break end
        end
      end
    end
  end
  if o and s.fold then
    local sh = o - n
    while sh > 6 do sh = sh - 12 end
    while sh < -6 do sh = sh + 12 end
    o = n + sh
  end
  if not o or o < 0 or o > 127 then return nil end
  return o
end

------------------------------------------------------------------------------------------------
-- THE JSFX (written into REAPER's Effects folder; it does the live remapping)
------------------------------------------------------------------------------------------------

local FX = { path = nil, ok = false, msg = nil }

-- Parameter numbers (slider order in the JSFX).
FX.P_ROOT, FX.P_SCALE, FX.P_MODE, FX.P_TRANSPOSE, FX.P_FOLD, FX.P_CHANNEL, FX.P_CUSTOM = 0, 1, 2, 3, 4, 5, 6

FX.source = function()
  local names, masks = {}, {}
  for i, s in ipairs(SCALES) do
    names[i] = s[1]
    if i < CUSTOM then masks[#masks + 1] = string.format("masks[%d] = %d;", i - 1, s.mask) end
  end
  local chans = { "All" }
  for c = 1, 16 do chans[#chans + 1] = tostring(c) end
  local L = {
    "desc:" .. JSFX_DESC,
    "//author: Jay Sabins",
    "//version: " .. VERSION,
    "//about: Written by the Scale MIDI script (jsabins_Scale MIDI.lua). Moves MIDI notes that are",
    "//  outside the chosen scale to notes in it. The script keeps this file up to date, so edits here",
    "//  are replaced the next time the script runs.",
    "//tags: MIDI processing scale key quantize",
    "options:gmem=" .. GMEM,
    "",
    "slider1:root=0<0,11,1{" .. table.concat(NOTE_NAMES, ",") .. "}>Root note",
    string.format("slider2:scale=0<0,%d,1{%s}>Scale", CUSTOM - 1, table.concat(names, ",")),
    "slider3:mode=0<0,3,1{Nearest,Down,Up,Mute}>Out-of-scale notes",
    "slider4:transpose=0<-24,24,1>Transpose (semitones)",
    "slider5:fold=0<0,1,1{Off,On}>Fold",
    "slider6:chan=0<0,16,1{" .. table.concat(chans, ",") .. "}>Channel",
    string.format("slider7:custom=%d<0,4095,1>-Custom scale notes", SCALES[1].mask),
    "",
    "in_pin:none",
    "out_pin:none",
    "",
    "@init",
    "map = 0;     // per channel*128 + played note: the note sent + 1 (0 = nothing sounding)",
    "cnt = 2048;  // per channel*128 + sent note: how many played notes are holding it",
    "masks = 4096;",
    "memset(0, 0, 4096);",
    table.concat(masks, " "),
    "mask = masks[0];",
    "",
    "function quantize(n) local(t, rel, d, o, f, sh) (",
    "  t = n + transpose;",
    "  o = t;",
    "  mask != 0 ? (",
    "    rel = (t - root + 1200) % 12;",
    "    (mask & (1 << rel)) == 0 ? (",
    "      f = 0;",
    "      d = 1;",
    "      mode == 3 ? (f = -1;);",
    "      while (f == 0 && d < 12) (",
    "        (mode != 2 && (mask & (1 << ((rel - d + 12) % 12))) != 0) ? (",
    "          o = t - d; f = 1;",
    "        ) : (mode != 1 && (mask & (1 << ((rel + d) % 12))) != 0) ? (",
    "          o = t + d; f = 1;",
    "        );",
    "        d += 1;",
    "      );",
    "      f != 1 ? (o = -1000;);",
    "    );",
    "  );",
    "  (o > -1000 && fold >= 0.5) ? (",
    "    sh = o - n;",
    "    while (sh > 6) ( sh -= 12; );",
    "    while (sh < -6) ( sh += 12; );",
    "    o = n + sh;",
    "  );",
    "  (o < 0 || o > 127) ? -1 : o;",
    ");",
    "",
    "function release(c, i, s, v) local(o, k) (",
    "  o = map[i] - 1;",
    "  map[i] = 0;",
    "  k = c * 128 + o;",
    "  cnt[k] -= 1;",
    "  cnt[k] <= 0 ? (",
    "    cnt[k] = 0;",
    "    midisend(ofs, s, o, v);",
    "  );",
    ");",
    "",
    "@slider",
    "mask = (scale >= " .. (CUSTOM - 1) .. " ? (custom | 0) : masks[scale | 0]);",
    "mask = mask & 4095;",
    "",
    "@block",
    "while (midirecv(ofs, m1, m2, m3)) (",
    "  st = m1 & 0xF0;",
    "  ch = m1 & 0x0F;",
    "  (chan >= 1 && ch != (chan | 0) - 1) ? (",
    "    midisend(ofs, m1, m2, m3);",
    "  ) : (st == 0x90 && m3 > 0) ? (",
    "    i = ch * 128 + m2;",
    "    map[i] > 0 ? release(ch, i, 0x80 | ch, 0);",
    "    o = quantize(m2);",
    "    o >= 0 ? (",
    "      k = ch * 128 + o;",
    "      cnt[k] > 0 ? midisend(ofs, 0x80 | ch, o, 0);",
    "      cnt[k] += 1;",
    "      midisend(ofs, m1, o, m3);",
    "      map[i] = o + 1;",
    "    );",
    "    gmem[1] = m2;",
    "    gmem[2] = o;",
    "    gmem[3] = ch;",
    "    gmem[0] += 1;",
    "  ) : (st == 0x80 || st == 0x90) ? (",
    "    i = ch * 128 + m2;",
    "    map[i] > 0 ? (",
    "      release(ch, i, 0x80 | ch, m3);",
    "    ) : (",
    "      cnt[ch * 128 + m2] <= 0 ? midisend(ofs, m1, m2, m3);",
    "    );",
    "  ) : (st == 0xA0) ? (",
    "    i = ch * 128 + m2;",
    "    map[i] > 0 ? midisend(ofs, m1, map[i] - 1, m3);",
    "  ) : (st == 0xB0 && (m2 == 120 || m2 == 123)) ? (",
    "    memset(map + ch * 128, 0, 128);",
    "    memset(cnt + ch * 128, 0, 128);",
    "    midisend(ofs, m1, m2, m3);",
    "  ) : (",
    "    midisend(ofs, m1, m2, m3);",
    "  );",
    ");",
    "",
  }
  return table.concat(L, "\n")
end

-- Writes the JSFX if it's missing or out of date. Returns true when it's ready.
FX.ensure = function()
  local dir = r.GetResourcePath() .. "/Effects/" .. JSFX_DIR
  FX.path = dir .. "/" .. JSFX_FILE
  local src = FX.source()
  local f = io.open(FX.path, "rb")
  local cur = f and f:read("a") or nil
  if f then f:close() end
  if cur == src then FX.ok = true; return true end
  r.RecursiveCreateDirectory(dir, 0)
  local w = io.open(FX.path, "wb")
  if not w then
    FX.ok = false
    FX.msg = "Couldn't write the JSFX to " .. FX.path
    return false
  end
  w:write(src)
  w:close()
  FX.ok = true
  return true
end

-- Is fx (on track tr) our JSFX?
FX.is_ours = function(tr, fx)
  if r.TrackFX_GetNamedConfigParm then
    local ok, ident = r.TrackFX_GetNamedConfigParm(tr, fx, "fx_ident")
    if ok and ident and ident:find(JSFX_FILE, 1, true) then return true end
  end
  local ok, nm = r.TrackFX_GetFXName(tr, fx, "")
  return ok and nm and nm:find(JSFX_DESC, 1, true) ~= nil
end

-- Every copy of the JSFX on track tr: { { fx = index, rec = true/false }, ... }
FX.on_track = function(tr)
  local out = {}
  for i = 0, r.TrackFX_GetRecCount(tr) - 1 do
    local fx = 0x1000000 + i
    if FX.is_ours(tr, fx) then out[#out + 1] = { fx = fx, rec = true } end
  end
  for i = 0, r.TrackFX_GetCount(tr) - 1 do
    if FX.is_ours(tr, i) then out[#out + 1] = { fx = i, rec = false } end
  end
  return out
end

-- The window's settings as JSFX parameter values.
FX.wanted = function()
  return {
    [FX.P_ROOT] = O.root, [FX.P_SCALE] = O.scale - 1, [FX.P_MODE] = MODE_INDEX[O.mode],
    [FX.P_TRANSPOSE] = O.transpose, [FX.P_FOLD] = O.fold and 1 or 0, [FX.P_CHANNEL] = O.channel,
    [FX.P_CUSTOM] = math.floor(O.custom) & 4095,
  }
end

FX.read = function(tr, fx)
  local v = {}
  for p = 0, 6 do v[p] = math.floor(r.TrackFX_GetParam(tr, fx, p) + 0.5) end
  return v
end

FX.same = function(a, b)
  for p = 0, 6 do
    -- The Custom notes only matter when the scale is Custom.
    if a[p] ~= b[p] and not (p == FX.P_CUSTOM and a[FX.P_SCALE] ~= CUSTOM - 1 and b[FX.P_SCALE] ~= CUSTOM - 1) then
      return false
    end
  end
  return true
end

FX.write = function(tr, fx, v)
  local cur = FX.read(tr, fx)
  for p = 0, 6 do
    if cur[p] ~= v[p] then r.TrackFX_SetParam(tr, fx, p, v[p]) end
  end
end

-- Copies a JSFX's settings into the window.
FX.adopt = function(v)
  O.root = math.max(0, math.min(11, v[FX.P_ROOT]))
  O.scale = SCALES[v[FX.P_SCALE] + 1] and v[FX.P_SCALE] + 1 or 1
  O.mode = MODES[v[FX.P_MODE] + 1] and MODES[v[FX.P_MODE] + 1][1] or "nearest"
  O.transpose = math.max(-24, math.min(24, v[FX.P_TRANSPOSE]))
  O.fold = v[FX.P_FOLD] >= 1
  O.channel = math.max(0, math.min(16, v[FX.P_CHANNEL]))
  O.custom = v[FX.P_CUSTOM] & 4095
  for _, k in ipairs({ "root", "scale", "mode", "transpose", "fold", "channel", "custom" }) do save_opt(k) end
end

FX.key_text = function(v)
  local sc = SCALES[v[FX.P_SCALE] + 1]
  return NOTE_NAMES[(v[FX.P_ROOT] % 12) + 1] .. " " .. (sc and sc[1] or "?")
end

------------------------------------------------------------------------------------------------
-- TRACKS (which tracks have the JSFX, kept in step with the window)
------------------------------------------------------------------------------------------------

local T = { list = {}, msg = nil, msg_ok = true, proj = nil, sig = nil, known = {}, frame = 0,
  state = -1, auto_skip = {}, last = nil }

T.set_msg = function(text, ok) T.msg = text; T.msg_ok = ok ~= false end

T.own = function(tr)
  local _, v = r.GetSetMediaTrackInfo_String(tr, OWN_KEY, "", false)
  return v == "1"
end

T.name = function(tr)
  local _, nm = r.GetTrackName(tr)
  local n = math.floor(r.GetMediaTrackInfo_Value(tr, "IP_TRACKNUMBER"))
  return string.format("%d  %s", n, nm)
end

-- Is the track ready to hear the keyboard? Returns a short status and whether it's fine.
T.ready = function(tr)
  local input = math.floor(r.GetMediaTrackInfo_Value(tr, "I_RECINPUT"))
  if r.GetMediaTrackInfo_Value(tr, "I_RECARM") < 0.5 then return "Not armed", false end
  if r.GetMediaTrackInfo_Value(tr, "I_RECMON") < 0.5 then return "Monitoring off", false end
  if input < 4096 then return "Input isn't MIDI", false end
  return "Ready", true
end

-- Arms the track, turns monitoring on and picks "All MIDI inputs" if the input isn't MIDI.
T.make_ready = function(tr)
  r.SetMediaTrackInfo_Value(tr, "I_RECARM", 1)
  if r.GetMediaTrackInfo_Value(tr, "I_RECMON") < 0.5 then r.SetMediaTrackInfo_Value(tr, "I_RECMON", 1) end
  if r.GetMediaTrackInfo_Value(tr, "I_RECINPUT") < 4096 then
    r.SetMediaTrackInfo_Value(tr, "I_RECINPUT", 4096 | (63 << 5)) -- all MIDI inputs, all channels
  end
end

T.sig_of = function(v)
  local t = {}
  for p = 0, 6 do t[#t + 1] = tostring(v[p]) end
  return table.concat(t, ",")
end

-- Looks at every track. Keeps following copies of the JSFX in step with the window, both ways:
-- a change in the window goes to every track; a change made in one JSFX's own window comes
-- back to the window (and from there to the other tracks).
T.scan = function(force_push)
  local proj = r.EnumProjects(-1)
  local proj_key = tostring(proj) .. "|" .. (select(2, r.EnumProjects(-1)) or "")
  local new_proj = proj_key ~= T.proj
  if new_proj then T.proj = proj_key; T.known = {}; T.sig = nil; T.auto_skip = {} end

  local list, known = {}, {}
  for i = 0, r.CountTracks(0) - 1 do
    local tr = r.GetTrack(0, i)
    local fxs = FX.on_track(tr)
    if #fxs > 0 then
      local own = T.own(tr)
      for _, f in ipairs(fxs) do
        f.guid = r.TrackFX_GetFXGUID(tr, f.fx) or (tostring(tr) .. f.fx)
        f.v = FX.read(tr, f.fx)
        f.known = T.known[f.guid] == true
        known[f.guid] = true
      end
      list[#list + 1] = { tr = tr, fxs = fxs, own = own, guid = r.GetTrackGUID(tr) }
    end
  end

  local want = FX.wanted()
  local cur_sig = T.sig_of(want)
  if not force_push then
    if T.sig == nil then
      -- Opened, or a different project: take the key from the project's tracks if they have one.
      for _, row in ipairs(list) do
        if not row.own then FX.adopt(row.fxs[1].v); break end
      end
    elseif T.sig == cur_sig then
      -- The window didn't change: did someone change a JSFX we already knew about?
      for _, row in ipairs(list) do
        if not row.own then
          for _, f in ipairs(row.fxs) do
            if f.known and not FX.same(f.v, want) then FX.adopt(f.v); break end
          end
        end
      end
    end
  end
  want = FX.wanted()
  T.sig = T.sig_of(want)
  for _, row in ipairs(list) do
    if not row.own then
      for _, f in ipairs(row.fxs) do
        if not FX.same(f.v, want) then FX.write(row.tr, f.fx, want); f.v = FX.read(row.tr, f.fx) end
      end
    end
  end
  T.known = known
  T.list = list
end

-- Adds the JSFX to a track (where = "input" or "track"). Returns true if it was added.
T.add_to = function(tr, where)
  local rec = where == "input"
  for _, f in ipairs(FX.on_track(tr)) do
    if f.rec == rec then return false end -- already there
  end
  local before = rec and r.TrackFX_GetRecCount(tr) or r.TrackFX_GetCount(tr)
  local names = { "JS:" .. JSFX_DIR .. "/" .. JSFX_FILE, JSFX_DIR .. "/" .. JSFX_FILE, "JS:" .. JSFX_DESC }
  local idx = -1
  for _, nm in ipairs(names) do
    -- Put it first in the chain so the notes are fixed before any instrument hears them.
    idx = r.TrackFX_AddByName(tr, nm, rec, -1000)
    if idx >= 0 then break end
  end
  local after = rec and r.TrackFX_GetRecCount(tr) or r.TrackFX_GetCount(tr)
  if idx < 0 or after <= before then return false end
  local fx = (rec and 0x1000000 or 0) + 0
  if not FX.is_ours(tr, fx) then
    -- Not where we expected: find it.
    for _, f in ipairs(FX.on_track(tr)) do if f.rec == rec then fx = f.fx end end
  end
  FX.write(tr, fx, FX.wanted())
  if rec then r.TrackFX_Show(tr, fx, 2) end -- keep the input FX window closed
  r.GetSetMediaTrackInfo_String(tr, OWN_KEY, "", true)
  if O.arm_on_add then T.make_ready(tr) end
  return true
end

T.add_selected = function()
  local n = r.CountSelectedTracks(0)
  if n == 0 then T.set_msg("Select the tracks to add Scale MIDI to.", false); return end
  if not FX.ensure() then T.set_msg(FX.msg, false); return end
  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  local added, failed = 0, 0
  for i = 0, n - 1 do
    local tr = r.GetSelectedTrack(0, i)
    local ok = T.add_to(tr, O.place)
    if ok then added = added + 1
    elseif #FX.on_track(tr) == 0 then failed = failed + 1 end
  end
  r.PreventUIRefresh(-1)
  r.Undo_EndBlock("Add Scale MIDI to selected tracks", -1)
  if failed > 0 then
    T.set_msg("REAPER couldn't load the JSFX. Try Options > Preferences > Plug-ins > JS > Rescan, or restart REAPER.", false)
  elseif added == 0 then
    T.set_msg("Those tracks already have Scale MIDI in the " .. (O.place == "input" and "Input FX." or "Track FX."), true)
  else
    T.set_msg(string.format("Added to %d track%s (%s).", added, added == 1 and "" or "s",
      O.place == "input" and "Input FX" or "Track FX"), true)
  end
  T.scan(true)
end

T.remove_from = function(tr)
  local fxs = FX.on_track(tr)
  for k = #fxs, 1, -1 do r.TrackFX_Delete(tr, fxs[k].fx) end
  r.GetSetMediaTrackInfo_String(tr, OWN_KEY, "", true)
  T.auto_skip[r.GetTrackGUID(tr)] = true
  return #fxs > 0
end

T.remove_selected = function()
  local n = r.CountSelectedTracks(0)
  if n == 0 then T.set_msg("Select the tracks to take Scale MIDI off.", false); return end
  r.Undo_BeginBlock()
  local removed = 0
  for i = 0, n - 1 do
    if T.remove_from(r.GetSelectedTrack(0, i)) then removed = removed + 1 end
  end
  r.Undo_EndBlock("Remove Scale MIDI from selected tracks", -1)
  T.set_msg(removed == 0 and "None of the selected tracks had Scale MIDI." or
    string.format("Removed from %d track%s.", removed, removed == 1 and "" or "s"), removed > 0)
  T.scan()
end

-- While the window is open, armed tracks with a MIDI input get Scale MIDI (once each).
T.auto_add = function()
  if not FX.ok then return end
  local any = false
  for i = 0, r.CountTracks(0) - 1 do
    local tr = r.GetTrack(0, i)
    local guid = r.GetTrackGUID(tr)
    local armed = r.GetMediaTrackInfo_Value(tr, "I_RECARM") >= 0.5
    if not armed then
      T.auto_skip[guid] = nil -- arming it again is a fresh start
    elseif not T.auto_skip[guid] and r.GetMediaTrackInfo_Value(tr, "I_RECINPUT") >= 4096 then
      T.auto_skip[guid] = true
      if #FX.on_track(tr) == 0 then
        if not any then r.Undo_BeginBlock(); any = true end
        T.add_to(tr, O.place)
      end
    end
  end
  if any then
    r.Undo_EndBlock("Add Scale MIDI to armed tracks", -1)
    T.scan(true)
  end
end

-- The last note played (reported by the JSFX through shared memory).
T.read_played = function()
  local count = r.gmem_read(0)
  if T.played_count == nil then T.played_count = count; return end
  if count ~= T.played_count then
    T.played_count = count
    local out = r.gmem_read(2)
    T.last = { inn = math.floor(r.gmem_read(1)), out = out >= 0 and math.floor(out) or nil, time = r.time_precise() }
  end
end

T.update = function()
  T.frame = T.frame + 1
  local st = r.GetProjectStateChangeCount(0)
  local proj = r.EnumProjects(-1)
  if st ~= T.state or T.frame % 15 == 0 or tostring(proj) .. "|" .. (select(2, r.EnumProjects(-1)) or "") ~= T.proj then
    T.state = st
    if O.auto_armed then T.auto_add() end
    T.scan()
  end
  T.read_played()
end

-- Called after a window control changes the key: push it to the tracks right away.
local function changed()
  T.scan(true)
end

------------------------------------------------------------------------------------------------
-- COLORS AND LOOK
------------------------------------------------------------------------------------------------

local C = {}
C.split = function(c) return (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF end
C.join = function(R, G, B)
  local function b(v) return math.max(0, math.min(255, math.floor(v + 0.5))) end
  return (b(R) << 16) | (b(G) << 8) | b(B)
end
C.rgba = function(c, a) return ((c & 0xFFFFFF) << 8) | (a or 0xFF) end
C.luma = function(c)
  local R, G, B = C.split(c)
  return (0.299 * R + 0.587 * G + 0.114 * B) / 255
end
C.mix = function(a, b, t)
  local ar, ag, ab = C.split(a)
  local br, bg, bb = C.split(b)
  return C.join(ar + (br - ar) * t, ag + (bg - ag) * t, ab + (bb - ab) * t)
end

-- The look (same defaults as Wwise Tool): Verdana, a dark #191919 window with 14px rounded
-- window corners, 8px corners on buttons/fields/panels, a thin #505050 outline. Settings >
-- Appearance changes them for this script only.

local UI = {}
UI.FONT_CHOICES = { "Verdana", "Tahoma", "Segoe UI", "Arial", "Calibri", "Consolas" }
UI.COLOR_OK, UI.COLOR_BAD, UI.COLOR_WARN = 0x6BCB77FF, 0xFF6B6BFF, 0xF0A845FF
UI.ACCENT_DEFAULT = 0x3A7BD5
UI.FOOT_H = 34 -- action button height (same as Wwise Tool's Transfer button)
UI.GUIDE_URL = "https://github.com/jaysabins/reascripts/blob/main/MIDI/jsabins_Scale_MIDI_README.md"
UI.LOOK_KEYS = { "look_font", "look_size", "look_head", "look_win_round", "look_frame_round",
  "look_title", "look_text", "look_dim", "look_bg", "look_outline", "accent" }

UI.sync_look = function()
  local font = UI.FONT_CHOICES[1]
  for _, f in ipairs(UI.FONT_CHOICES) do if f == O.look_font then font = f end end
  UI.look = {
    font = font,
    size = math.max(9, math.min(18, math.floor(O.look_size))),
    head = math.max(10, math.min(24, math.floor(O.look_head))),
    title = C.rgba(O.look_title), text = C.rgba(O.look_text), dim = C.rgba(O.look_dim),
    bg = C.rgba(O.look_bg), outline = C.rgba(O.look_outline),
  }
  UI.WINDOW_ROUNDING = math.max(0, math.min(20, O.look_win_round))
  UI.FRAME_ROUNDING = math.max(0, math.min(12, O.look_frame_round))
end
UI.sync_look()
UI.bg_rgb = function() return UI.look.bg >> 8 end
UI.dim_col = function() return UI.look.dim end

UI.make_font = function(size, bold)
  local flags = 0
  if bold then
    local okb, b = pcall(function() return ImGui.FontFlags_Bold end)
    if okb and type(b) == "number" then flags = b end
  end
  local ok, f = pcall(ImGui.CreateFont, UI.look.font, size, flags)
  if not (ok and f) then ok, f = pcall(ImGui.CreateFont, UI.look.font, size) end
  if ok and f and pcall(ImGui.Attach, ctx, f) then return f end
end
UI.main_font = UI.make_font(UI.look.size)
UI.section_font = UI.make_font(UI.look.head, true)
UI.title_font = UI.make_font(UI.look.head + 1, true)

UI.const = function(...)
  for _, name in ipairs({ ... }) do
    local ok, v = pcall(function() return ImGui[name] end)
    if ok and type(v) == "number" then return v end
  end
end

UI.GREY_THEME = {
  { { "Col_WindowBg" }, 0x191919FF },
  { { "Col_Border" }, 0x2E2E2EFF },
  { { "Col_Button" }, 0x3A3A3AFF },
  { { "Col_ButtonHovered" }, 0x4C4C4CFF },
  { { "Col_ButtonActive" }, 0x5E5E5EFF },
  { { "Col_FrameBg" }, 0x2A2A2AFF },
  { { "Col_FrameBgHovered" }, 0x383838FF },
  { { "Col_FrameBgActive" }, 0x464646FF },
  { { "Col_Header" }, 0x3A3A3AFF },
  { { "Col_HeaderHovered" }, 0x4A4A4AFF },
  { { "Col_HeaderActive" }, 0x585858FF },
  { { "Col_CheckMark" }, 0xD8D8D8FF },
  { { "Col_SliderGrab" }, 0x8A8A8AFF },
  { { "Col_SliderGrabActive" }, 0xB4B4B4FF },
  { { "Col_SeparatorHovered" }, 0x707070C8 },
  { { "Col_SeparatorActive" }, 0x909090FF },
  { { "Col_ResizeGrip" }, 0x5A5A5A40 },
  { { "Col_ResizeGripHovered" }, 0x7A7A7AAA },
  { { "Col_ResizeGripActive" }, 0x9A9A9AF2 },
  { { "Col_TableRowBgAlt" }, 0xFFFFFF08 },
  { { "Col_TextSelectedBg" }, 0x6A6A6A80 },
  { { "Col_NavCursor", "Col_NavHighlight" }, 0x9A9A9AFF },
  { { "Col_DockingPreview" }, 0x8A8A8AB3 },
}
for _, t in ipairs(UI.GREY_THEME) do t[1] = UI.const(table.unpack(t[1])) end

UI.push_theme = function()
  local n = 0
  for _, t in ipairs(UI.GREY_THEME) do
    if t[1] then
      ImGui.PushStyleColor(ctx, t[1], t[1] == ImGui.Col_WindowBg and ((UI.bg_rgb() << 8) | 0xFF) or t[2]); n = n + 1
    end
  end
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, UI.look.text)
  ImGui.PushStyleColor(ctx, ImGui.Col_TextDisabled, UI.look.dim)
  n = n + 2
  return n
end

UI.ROUNDING_VARS = { "StyleVar_FrameRounding", "StyleVar_GrabRounding", "StyleVar_PopupRounding",
  "StyleVar_ChildRounding", "StyleVar_TabRounding", "StyleVar_ScrollbarRounding" }
UI.push_rounding = function()
  local n = 0
  for _, k in ipairs(UI.ROUNDING_VARS) do
    local ok, v = pcall(function() return ImGui[k] end)
    if ok and type(v) == "number" then ImGui.PushStyleVar(ctx, v, UI.FRAME_ROUNDING); n = n + 1 end
  end
  return n
end

UI.accent = function() return (O.accent and O.accent > 0) and O.accent or UI.ACCENT_DEFAULT end
UI.shade = function(c, f)
  local R, G, B = C.split(c)
  local function ch(v) return f >= 0 and (v + (255 - v) * f) or (v * (1 + f)) end
  return C.join(ch(R), ch(G), ch(B))
end

UI.push_accent = function()
  local a = UI.accent()
  ImGui.PushStyleColor(ctx, ImGui.Col_CheckMark, C.rgba(UI.shade(a, 0.35)))
  ImGui.PushStyleColor(ctx, ImGui.Col_SliderGrab, C.rgba(UI.shade(a, 0.1)))
  ImGui.PushStyleColor(ctx, ImGui.Col_SliderGrabActive, C.rgba(UI.shade(a, 0.3)))
  return 3
end

UI.push_accent_button = function()
  local a = UI.accent()
  ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.rgba(a))
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.rgba(UI.shade(a, 0.15)))
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonActive, C.rgba(UI.shade(a, -0.2)))
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.luma(a) > 0.62 and 0x111111FF or 0xFFFFFFFF)
  return 4
end

------------------------------------------------------------------------------------------------
-- GUI HELPERS
------------------------------------------------------------------------------------------------

local function tip(text)
  if ImGui.IsItemHovered(ctx, ImGui.HoveredFlags_AllowWhenDisabled) then ImGui.SetTooltip(ctx, text) end
end
local function dim(text) ImGui.TextColored(ctx, UI.dim_col(), text) end

local function section_title(text)
  local big = UI.section_font and pcall(ImGui.PushFont, ctx, UI.section_font)
  ImGui.SeparatorText(ctx, text)
  if big then ImGui.PopFont(ctx) end
  ImGui.Dummy(ctx, 0, 0)
end

local function label(text, x)
  ImGui.AlignTextToFramePadding(ctx)
  ImGui.Text(ctx, text)
  ImGui.SameLine(ctx, x)
end

UI.draw_title = function(dl, x, y, col, text)
  ImGui.DrawList_AddText(dl, x, y, col, text)
  ImGui.DrawList_AddText(dl, x + 1, y, col, text)
end

UI.open_url = function(url)
  if r.CF_ShellExecute then r.CF_ShellExecute(url); return end
  local os_name = r.GetOS()
  if os_name:match("^Win") then
    r.ExecProcess('explorer.exe "' .. url .. '"', -2)
  elseif os_name:match("^OSX") or os_name:match("^macOS") then
    r.ExecProcess('/usr/bin/open "' .. url .. '"', -2)
  else
    r.ExecProcess('xdg-open "' .. url .. '"', -2)
  end
end

UI.close_size = function() return math.floor(ImGui.GetFontSize(ctx) * 2 + 0.5) end
UI.close_margin = function() return math.floor(ImGui.GetFontSize(ctx) * 0.5 + 0.5) end
UI.title_bar_size = function() return UI.close_size() + UI.close_margin() + math.max(2, math.floor(UI.close_margin() * 0.4)) end

UI.close_button = function(id, size)
  local pressed = ImGui.InvisibleButton(ctx, id, size, size)
  local hovered, held = ImGui.IsItemHovered(ctx), ImGui.IsItemActive(ctx)
  local x1, y1 = ImGui.GetItemRectMin(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)
  local fg = hovered and 0xFFFFFFFF or ImGui.GetColor(ctx, ImGui.Col_Text)
  if hovered or held then
    ImGui.DrawList_AddRectFilled(dl, x1, y1, x1 + size, y1 + size, held and 0xB8323AFF or 0xE04048FF, size * 0.22)
  end
  local m, th = size * 0.30, math.max(2, size * 0.08)
  local a, b = m - 0.5, size - m - 0.5
  ImGui.DrawList_AddLine(dl, x1 + a, y1 + a, x1 + b, y1 + b, fg, th)
  ImGui.DrawList_AddLine(dl, x1 + b, y1 + a, x1 + a, y1 + b, fg, th)
  return pressed
end

UI.icon_button = function(id, size, draw)
  local pressed = ImGui.InvisibleButton(ctx, id, size, size)
  local hovered, held = ImGui.IsItemHovered(ctx), ImGui.IsItemActive(ctx)
  local x1, y1 = ImGui.GetItemRectMin(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)
  local fg = hovered and 0xFFFFFFFF or ImGui.GetColor(ctx, ImGui.Col_Text)
  if hovered or held then
    ImGui.DrawList_AddRectFilled(dl, x1, y1, x1 + size, y1 + size, held and 0x5E5E5EFF or 0x4C4C4CFF, size * 0.22)
  end
  draw(dl, x1, y1, size, fg)
  return pressed
end

UI.draw_question = function(dl, x1, y1, size, fg)
  local big = UI.section_font and pcall(ImGui.PushFont, ctx, UI.section_font)
  local tw, th = ImGui.CalcTextSize(ctx, "?")
  ImGui.DrawList_AddText(dl, x1 + (size - tw) / 2, y1 + (size - th) / 2, fg, "?")
  if big then ImGui.PopFont(ctx) end
end

UI.draw_gear = function(dl, x1, y1, size, col)
  local cx, cy = x1 + size / 2, y1 + size / 2
  local ro, ri = size * 0.34, size * 0.255
  local th = math.max(1.2, size * 0.065)
  for i = 0, 7 do
    local a = i * math.pi / 4 - math.pi / 2
    for _, pt in ipairs({ { ri, a - 0.27 }, { ro, a - 0.17 }, { ro, a + 0.17 }, { ri, a + 0.27 } }) do
      ImGui.DrawList_PathLineTo(dl, cx + math.cos(pt[2]) * pt[1], cy + math.sin(pt[2]) * pt[1])
    end
  end
  ImGui.DrawList_PathStroke(dl, col, ImGui.DrawFlags_Closed, th)
  ImGui.DrawList_AddCircle(dl, cx, cy, size * 0.115, col, 0, th)
end

UI.draw_cross = function(dl, x1, y1, size, fg)
  local m, th = size * 0.32, math.max(1.5, size * 0.08)
  ImGui.DrawList_AddLine(dl, x1 + m, y1 + m, x1 + size - m, y1 + size - m, fg, th)
  ImGui.DrawList_AddLine(dl, x1 + size - m, y1 + m, x1 + m, y1 + size - m, fg, th)
end

-- Segmented choice (a row of buttons, the chosen one in the accent). Returns the new value.
UI.segmented = function(id, value, choices, w, h)
  local sp = 2
  local avail = w or ImGui.GetContentRegionAvail(ctx)
  local bw = math.floor((avail - sp * (#choices - 1)) / #choices)
  local out = value
  for i, ch in ipairs(choices) do
    if i > 1 then ImGui.SameLine(ctx, 0, sp) end
    local on = ch[1] == value -- decided once for the push/pop pair
    local pushed = on and UI.push_accent_button() or 0
    if ImGui.Button(ctx, ch[2] .. "##" .. id .. i, bw, h or 0) then out = ch[1] end
    if pushed > 0 then ImGui.PopStyleColor(ctx, pushed) end
    if ch[3] then tip(ch[3]) end
  end
  return out
end

------------------------------------------------------------------------------------------------
-- KEYBOARD PICTURE (one octave; click a key to add it to the scale or take it out)
------------------------------------------------------------------------------------------------

local KB = {}
KB.WHITE = { 0, 2, 4, 5, 7, 9, 11 }
KB.BLACK = { [1] = 0, [3] = 1, [6] = 3, [8] = 4, [10] = 5 } -- black key -> white key it sits after (0-based)
KB.FLASH = 1.2 -- seconds the last played note stays lit

-- Rectangles of each key: KB.rects[pc] = { x1, y1, x2, y2, black }
KB.layout = function(x, y, w, h)
  local ww = w / 7
  local rects = {}
  for i, pc in ipairs(KB.WHITE) do
    rects[pc] = { x + (i - 1) * ww, y, x + i * ww, y + h, false }
  end
  local bw, bh = ww * 0.6, h * 0.58
  for pc, after in pairs(KB.BLACK) do
    local cx = x + (after + 1) * ww
    rects[pc] = { cx - bw / 2, y, cx + bw / 2, y + bh, true }
  end
  return rects
end

KB.hit = function(rects, mx, my)
  for pc, rc in pairs(rects) do
    if rc[5] and mx >= rc[1] and mx < rc[3] and my >= rc[2] and my < rc[4] then return pc end
  end
  for pc, rc in pairs(rects) do
    if not rc[5] and mx >= rc[1] and mx < rc[3] and my >= rc[2] and my < rc[4] then return pc end
  end
end

KB.in_scale = function(pc, mask)
  return mask & (1 << ((pc - O.root) % 12)) ~= 0
end

KB.toggle = function(pc)
  local mask = K.mask() ~ (1 << ((pc - O.root) % 12))
  set_opt("custom", mask)
  set_opt("scale", CUSTOM)
  changed()
end

KB.draw = function()
  local aw = ImGui.GetContentRegionAvail(ctx)
  local w = math.floor(math.min(aw, 560))
  local fs = ImGui.GetFontSize(ctx)
  local h = math.floor(fs * 7.5)
  local lab_h = math.floor(fs * 2.7) -- room under the keys for "to D" (two lines)
  local x, y = ImGui.GetCursorScreenPos(ctx)
  ImGui.InvisibleButton(ctx, "##keyboard", w, h + lab_h)
  local hovered = ImGui.IsItemHovered(ctx)
  local clicked = ImGui.IsItemClicked(ctx, ImGui.MouseButton_Left)
  local dl = ImGui.GetWindowDrawList(ctx)
  local rects = KB.layout(x, y, w, h)
  local mx, my = ImGui.GetMousePos(ctx)
  local hover_pc = hovered and KB.hit(rects, mx, my) or nil
  local mask = K.mask()
  local acc = UI.accent()
  local now = r.time_precise()
  local last = T.last and (now - T.last.time) < KB.FLASH and T.last or nil
  local fade = last and (1 - (now - last.time) / KB.FLASH) or 0
  local round = math.min(6, UI.FRAME_ROUNDING)

  local function key_fill(pc, black)
    local on = KB.in_scale(pc, mask)
    local c
    if black then c = on and UI.shade(acc, -0.35) or 0x161616
    else c = on and UI.shade(acc, 0.55) or 0x5A5A5A end
    if last and last.out and last.out % 12 == pc then c = C.mix(c, 0xFFFFFF, 0.55 * fade) end
    if hover_pc == pc then c = C.mix(c, black and 0x808080 or 0xFFFFFF, 0.18) end
    return C.rgba(c)
  end

  local function key_label(pc, rc, black)
    local on = KB.in_scale(pc, mask)
    local nm = NOTE_NAMES[pc + 1]
    local text_col = black and 0xFFFFFFFF or (on and 0x1A1A1AFF or 0xD0D0D0FF)
    local tw = ImGui.CalcTextSize(ctx, nm)
    local ty = rc[4] - fs - (black and 6 or 8)
    ImGui.DrawList_AddText(dl, (rc[1] + rc[3] - tw) / 2, ty, text_col, nm)
    if pc == O.root then
      local cx = (rc[1] + rc[3]) / 2
      ImGui.DrawList_AddCircleFilled(dl, cx, ty - fs * 0.6, math.max(2.5, fs * 0.22), black and 0xFFFFFFFF or 0x1A1A1AFF)
    end
  end

  -- White keys, then black keys on top.
  for _, pc in ipairs(KB.WHITE) do
    local rc = rects[pc]
    ImGui.DrawList_AddRectFilled(dl, rc[1] + 1, rc[2], rc[3] - 1, rc[4], key_fill(pc, false), round, ImGui.DrawFlags_RoundCornersBottom)
    key_label(pc, rc, false)
  end
  for pc in pairs(KB.BLACK) do
    local rc = rects[pc]
    ImGui.DrawList_AddRectFilled(dl, rc[1], rc[2], rc[3], rc[4], key_fill(pc, true), round * 0.6, ImGui.DrawFlags_RoundCornersBottom)
    ImGui.DrawList_AddRect(dl, rc[1], rc[2], rc[3], rc[4], 0x000000FF, round * 0.6, ImGui.DrawFlags_RoundCornersBottom, 1)
    key_label(pc, rc, true)
  end
  -- The key last played gets an orange outline (it lights up where it went).
  if last then
    local rc = rects[last.inn % 12]
    local col = (math.floor(0xF0 * fade) & 0xFF) | 0xF0A84500
    ImGui.DrawList_AddRect(dl, rc[1] + 1, rc[2] + 1, rc[3] - 1, rc[4] - 1, col, round, 0, 2.5)
  end

  -- Under each key: where it goes when it isn't kept as is.
  local s = { root = O.root, mask = mask, mode = MODE_INDEX[O.mode], transpose = O.transpose, fold = O.fold }
  for pc = 0, 11 do
    local rc = rects[pc]
    local out = K.quantize(60 + pc, s)
    local txt
    if not out then txt = "mute"
    elseif out ~= 60 + pc then txt = "to " .. NOTE_NAMES[out % 12 + 1] end
    if txt then
      local tw = ImGui.CalcTextSize(ctx, txt)
      local cx = (rc[1] + rc[3]) / 2
      local row = KB.BLACK[pc] and 0 or 1 -- black keys' notes on the upper line, white keys' on the lower
      local ty = y + h + 3 + row * math.floor(fs * 1.25)
      ImGui.DrawList_AddText(dl, cx - tw / 2, ty, out and C.rgba(UI.shade(acc, 0.35)) or UI.COLOR_BAD, txt)
    end
  end

  if hover_pc then
    local nm = NOTE_NAMES[hover_pc + 1]
    if KB.in_scale(hover_pc, mask) then
      ImGui.SetTooltip(ctx, "Click to take " .. nm .. " out of the scale (makes a Custom scale).")
    else
      ImGui.SetTooltip(ctx, "Click to add " .. nm .. " to the scale (makes a Custom scale).")
    end
  end
  if clicked and hover_pc then KB.toggle(hover_pc) end
end

------------------------------------------------------------------------------------------------
-- MAIN PANEL
------------------------------------------------------------------------------------------------

local MP = {}
MP.LABEL_X = 150

MP.key_section = function()
  section_title("Key")
  label("Root note", MP.LABEL_X)
  local roots = {}
  for i, nm in ipairs(NOTE_NAMES) do roots[i] = { i - 1, nm } end
  local nr = UI.segmented("root", O.root, roots, math.min(560, ImGui.GetContentRegionAvail(ctx)))
  if nr ~= O.root then set_opt("root", nr); changed() end

  label("Scale", MP.LABEL_X)
  ImGui.SetNextItemWidth(ctx, 260)
  if ImGui.BeginCombo(ctx, "##scale", SCALES[O.scale][1]) then
    for i, s in ipairs(SCALES) do
      if ImGui.Selectable(ctx, s[1] .. "##sc" .. i, O.scale == i) then
        if i == CUSTOM and O.scale ~= CUSTOM then set_opt("custom", K.mask()) end -- start from what's showing
        set_opt("scale", i)
        changed()
      end
    end
    ImGui.EndCombo(ctx)
  end
  if O.scale == CUSTOM and K.mask() == 0 then
    ImGui.SameLine(ctx)
    ImGui.TextColored(ctx, UI.COLOR_WARN, "No notes picked: everything plays as is.")
  end
  ImGui.Dummy(ctx, 0, 2)
  KB.draw()
  if T.last then
    local txt = "Last played: " .. K.note_name(T.last.inn) .. "  to  " .. K.note_name(T.last.out)
    if T.last.out == T.last.inn then txt = "Last played: " .. K.note_name(T.last.inn) .. " (in the scale)" end
    dim(txt)
  else
    dim("Click a key to add it to the scale or take it out. Play your keyboard to see where notes go.")
  end
end

MP.notes_section = function()
  section_title("Notes outside the scale")
  label("Move them", MP.LABEL_X)
  local nm = UI.segmented("mode", O.mode, MODES, math.min(420, ImGui.GetContentRegionAvail(ctx)))
  if nm ~= O.mode then set_opt("mode", nm); changed() end

  label("Transpose", MP.LABEL_X)
  ImGui.SetNextItemWidth(ctx, 260)
  local ch, v = ImGui.SliderInt(ctx, "##transpose", math.floor(O.transpose), -24, 24,
    O.transpose == 0 and "0 semitones" or "%+d semitones")
  if ch then O.transpose = v; changed() end
  if ImGui.IsItemDeactivatedAfterEdit(ctx) then save_opt("transpose") end
  if ImGui.IsItemHovered(ctx) and ImGui.IsMouseDoubleClicked(ctx, ImGui.MouseButton_Left) then
    set_opt("transpose", 0); changed()
  end
  tip("Shifts what you play before it's fitted to the scale, so it always stays in key.\nDouble-click to go back to 0. Ctrl+click to type a value.")
  ImGui.SameLine(ctx, 0, 16)
  local fc, fv = ImGui.Checkbox(ctx, "Fold", O.fold)
  if fc then set_opt("fold", fv); changed() end
  tip("Keeps every note within 6 semitones of the key you pressed:\na move further than that jumps an octave the other way.")
end

-- One row per track that has the JSFX.
MP.track_row = function(row, i)
  local tr = row.tr
  if not r.ValidatePtr(tr, "MediaTrack*") then return end
  ImGui.TableNextRow(ctx)
  ImGui.PushID(ctx, i)
  -- On/off
  ImGui.TableNextColumn(ctx)
  local first = row.fxs[1]
  local enabled = r.TrackFX_GetEnabled(tr, first.fx)
  local ec, ev = ImGui.Checkbox(ctx, "##on", enabled)
  if ec then for _, f in ipairs(row.fxs) do r.TrackFX_SetEnabled(tr, f.fx, ev) end end
  tip(enabled and "On. Click to bypass Scale MIDI on this track." or "Bypassed. Click to turn it back on.")
  -- Track name (click selects the track)
  ImGui.TableNextColumn(ctx)
  local sel = r.IsTrackSelected(tr)
  if ImGui.Selectable(ctx, T.name(tr) .. "##name", sel) then
    r.SetOnlyTrackSelected(tr)
    r.SetMixerScroll(tr)
  end
  tip("Click to select this track.")
  -- Where
  ImGui.TableNextColumn(ctx)
  local has_in, has_tr = false, false
  for _, f in ipairs(row.fxs) do if f.rec then has_in = true else has_tr = true end end
  ImGui.AlignTextToFramePadding(ctx)
  ImGui.Text(ctx, has_in and has_tr and "Input FX + Track FX" or (has_in and "Input FX" or "Track FX"))
  -- Key
  ImGui.TableNextColumn(ctx)
  ImGui.AlignTextToFramePadding(ctx)
  if row.own then ImGui.Text(ctx, FX.key_text(first.v)) else dim(K.key_name()) end
  -- Status (with a Fix button when it can't hear the keyboard)
  ImGui.TableNextColumn(ctx)
  local status, ok = T.ready(tr)
  ImGui.AlignTextToFramePadding(ctx)
  ImGui.TextColored(ctx, ok and UI.COLOR_OK or UI.COLOR_WARN, status)
  if not ok then
    tip(status == "Not armed" and "Arm the track for recording so it hears your keyboard." or
      status == "Monitoring off" and "Turn on record monitoring to hear what you play." or
      "The track's input is audio. Fix sets it to All MIDI inputs.")
    ImGui.SameLine(ctx)
    if ImGui.SmallButton(ctx, "Fix") then T.make_ready(tr) end
    tip("Arm the track, turn monitoring on, and use All MIDI inputs if the input isn't MIDI.")
  end
  -- Follow the window
  ImGui.TableNextColumn(ctx)
  local fc, fv = ImGui.Checkbox(ctx, "##follow", not row.own)
  if fc then
    r.GetSetMediaTrackInfo_String(tr, OWN_KEY, fv and "" or "1", true)
    if fv then T.scan(true) else T.scan() end
  end
  tip(row.own and "This track keeps its own key. Tick to make it follow this window." or
    "Follows this window's key. Untick to keep this track's key as it is.")
  -- Remove
  ImGui.TableNextColumn(ctx)
  if UI.icon_button("##remove", ImGui.GetFrameHeight(ctx), UI.draw_cross) then
    r.Undo_BeginBlock()
    T.remove_from(tr)
    r.Undo_EndBlock("Remove Scale MIDI from track", -1)
    T.set_msg("Removed from " .. select(2, r.GetTrackName(tr)) .. ".", true)
    T.scan()
  end
  tip("Take Scale MIDI off this track.")
  ImGui.PopID(ctx)
end

MP.tracks_section = function(height)
  section_title("Tracks")
  if ImGui.BeginChild(ctx, "##tracks", 0, height, ImGui.ChildFlags_Border) then
    if #T.list == 0 then
      ImGui.Dummy(ctx, 0, 4)
      dim("No tracks have Scale MIDI yet. Select tracks and click Add to selected tracks.")
    else
      local flags = ImGui.TableFlags_RowBg | ImGui.TableFlags_SizingFixedFit | ImGui.TableFlags_PadOuterX
      if ImGui.BeginTable(ctx, "##tracktable", 7, flags) then
        ImGui.TableSetupColumn(ctx, "On", ImGui.TableColumnFlags_WidthFixed)
        ImGui.TableSetupColumn(ctx, "Track", ImGui.TableColumnFlags_WidthStretch)
        ImGui.TableSetupColumn(ctx, "Where", ImGui.TableColumnFlags_WidthFixed)
        ImGui.TableSetupColumn(ctx, "Key", ImGui.TableColumnFlags_WidthFixed)
        ImGui.TableSetupColumn(ctx, "Status", ImGui.TableColumnFlags_WidthFixed)
        ImGui.TableSetupColumn(ctx, "Follow", ImGui.TableColumnFlags_WidthFixed)
        ImGui.TableSetupColumn(ctx, "", ImGui.TableColumnFlags_WidthFixed)
        ImGui.TableHeadersRow(ctx)
        for i, row in ipairs(T.list) do MP.track_row(row, i) end
        ImGui.EndTable(ctx)
      end
    end
    ImGui.EndChild(ctx)
  end
end

MP.PLACES = {
  { "input", "Input FX", "Fixes the notes on the way in: what gets recorded is already in key." },
  { "track", "Track FX", "Records exactly what you play; you hear it in key (on playback too)." },
}

MP.footer = function()
  -- "Put it in" label, centred on the tall footer buttons.
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local tw, th = ImGui.CalcTextSize(ctx, "Put it in")
  ImGui.Dummy(ctx, tw, UI.FOOT_H)
  ImGui.DrawList_AddText(ImGui.GetWindowDrawList(ctx), x, y + (UI.FOOT_H - th) / 2, UI.look.text, "Put it in")
  ImGui.SameLine(ctx)
  local np = UI.segmented("place", O.place, MP.PLACES, 200, UI.FOOT_H)
  if np ~= O.place then set_opt("place", np) end
  ImGui.SameLine(ctx, 0, 16)
  local an = UI.push_accent_button()
  local add = ImGui.Button(ctx, "Add to selected tracks", 0, UI.FOOT_H)
  ImGui.PopStyleColor(ctx, an)
  tip("Adds Scale MIDI to the selected tracks, first in the chain." ..
    (O.arm_on_add and "\nAlso arms them and turns monitoring on (Settings > Tracks)." or ""))
  ImGui.SameLine(ctx)
  local rem = ImGui.Button(ctx, "Remove from selected tracks", 0, UI.FOOT_H)
  if add then T.add_selected() end
  if rem then T.remove_selected() end
end

------------------------------------------------------------------------------------------------
-- SETTINGS WINDOW (own window, page list on the left, like Wwise Tool's)
------------------------------------------------------------------------------------------------

local ST = { open = false, request = false, page = 1, docked = false }

local function checkbox(text, key, help, on_change)
  local ch, v = ImGui.Checkbox(ctx, text, O[key])
  if ch then set_opt(key, v); if on_change then on_change() end end
  if help then tip(help) end
end

ST.page_tracks = function()
  section_title("Adding")
  checkbox("Arm the track and turn monitoring on", "arm_on_add",
    "When Scale MIDI is added, the track is armed and record monitoring is turned on,\nand if its input is audio it's set to All MIDI inputs, so you can play right away.")
  checkbox("Add to tracks as they're armed", "auto_armed",
    "While this window is open, any track you arm that has a MIDI input gets Scale MIDI\n(in the Input FX or Track FX, whichever is picked at the bottom of the window).\nTake it off a track and it stays off until that track is armed again.")
  ImGui.Dummy(ctx, 0, 4)
  section_title("Input FX or Track FX")
  ImGui.TextWrapped(ctx, "Input FX: the notes are fixed on the way in, so the recorded MIDI is already in key.")
  ImGui.TextWrapped(ctx, "Track FX: the item records exactly what you played and you hear it in key, on playback too, so you can change the key later.")
  ImGui.Dummy(ctx, 0, 4)
  dim("The key and scale are saved with the project (inside the Scale MIDI JSFX).")
end

ST.page_midi = function()
  section_title("Channel")
  label("Change notes on", 140)
  ImGui.SetNextItemWidth(ctx, 180)
  local cur = O.channel == 0 and "Every channel" or ("Channel " .. O.channel)
  if ImGui.BeginCombo(ctx, "##channel", cur) then
    if ImGui.Selectable(ctx, "Every channel", O.channel == 0) then set_opt("channel", 0); changed() end
    for c = 1, 16 do
      if ImGui.Selectable(ctx, "Channel " .. c, O.channel == c) then set_opt("channel", c); changed() end
    end
    ImGui.EndCombo(ctx)
  end
  tip("Notes on other channels pass through as they are (handy for drums on channel 10).")
  ImGui.Dummy(ctx, 0, 4)
  section_title("JSFX")
  ImGui.TextWrapped(ctx, "The remapping is done by a small JSFX, \"" .. JSFX_DESC ..
    "\", which this script keeps up to date in:")
  dim(FX.path or "")
  if FX.msg then ImGui.TextColored(ctx, UI.COLOR_BAD, FX.msg) end
  if ImGui.Button(ctx, "Write the JSFX again") then
    if FX.ensure() then T.set_msg("The JSFX is up to date.", true) else T.set_msg(FX.msg, false) end
  end
  tip("Only needed if the file was deleted or changed.")
end

ST.page_appearance = function()
  local function slider(text, key, lo, hi, fmt, help)
    label(text, 120)
    ImGui.SetNextItemWidth(ctx, 200)
    local ch, v = ImGui.SliderInt(ctx, "##" .. key, math.floor(O[key]), lo, hi, fmt)
    if ch then O[key] = v end
    if ImGui.IsItemDeactivatedAfterEdit(ctx) then save_opt(key) end
    tip(help)
  end
  section_title("Accent")
  label("Accent color", 120)
  local ch, nc = ImGui.ColorEdit3(ctx, "##accent", UI.accent(), ImGui.ColorEditFlags_NoInputs | ImGui.ColorEditFlags_NoAlpha)
  if ch then O.accent = nc end
  if ImGui.IsItemDeactivated(ctx) then save_opt("accent") end
  tip("Scale keys, the chosen buttons, Add, checkmarks and sliders.")
  ImGui.SameLine(ctx)
  local is_default = not (O.accent and O.accent > 0) -- decided once
  if is_default then ImGui.BeginDisabled(ctx) end
  local reset = ImGui.Button(ctx, "Reset##accent")
  if is_default then ImGui.EndDisabled(ctx) end
  if reset and not is_default then set_opt("accent", 0) end
  ImGui.Dummy(ctx, 0, 4)
  section_title("Colors")
  local function color_row(text, key, help)
    label(text, 120)
    local cc, cv = ImGui.ColorEdit3(ctx, "##" .. key, O[key], ImGui.ColorEditFlags_NoInputs | ImGui.ColorEditFlags_NoAlpha)
    if cc then O[key] = cv end
    if ImGui.IsItemDeactivated(ctx) then save_opt(key) end
    tip(help)
  end
  color_row("Title", "look_title", "The big title at the top of the window.")
  color_row("Text", "look_text", "All normal text.")
  color_row("Dim text", "look_dim", "Hints and labels.")
  color_row("Background", "look_bg", "The window background.")
  color_row("Outline", "look_outline", "The thin line around the window.")
  ImGui.Dummy(ctx, 0, 4)
  section_title("Corners")
  slider("Window", "look_win_round", 0, 20, "%d px", "How rounded the window's corners are.")
  slider("Buttons", "look_frame_round", 0, 12, "%d px", "How rounded buttons, fields and panels are.")
  ImGui.Dummy(ctx, 0, 4)
  section_title("Font")
  label("Font", 120)
  ImGui.SetNextItemWidth(ctx, 200)
  if ImGui.BeginCombo(ctx, "##look_font", O.look_font) then
    for _, f in ipairs(UI.FONT_CHOICES) do
      if ImGui.Selectable(ctx, f, O.look_font == f) then set_opt("look_font", f) end
    end
    ImGui.EndCombo(ctx)
  end
  slider("Text size", "look_size", 9, 18, "%d px", "Size of normal text.")
  slider("Heading size", "look_head", 10, 24, "%d px", "Size of section headings (the title is 1px bigger).")
  dim("Font changes show the next time the window opens.")
  ImGui.Dummy(ctx, 0, 4)
  if ImGui.Button(ctx, "Reset appearance") then
    for _, k in ipairs(UI.LOOK_KEYS) do set_opt(k, O_DEFAULTS[k]) end
  end
  tip("Back to the standard look (same as Wwise Tool's defaults).")
end

ST.PAGES = {
  { "Tracks", ST.page_tracks },
  { "MIDI", ST.page_midi },
  { "Appearance", ST.page_appearance },
}

ST.window = function()
  if ST.request then
    ST.request = false
    ST.open = true
    ImGui.SetNextWindowFocus(ctx)
  end
  if not ST.open then return end
  ImGui.SetNextWindowSize(ctx, 600, 400, ImGui.Cond_FirstUseEver)
  ImGui.SetNextWindowSizeConstraints(ctx, 460, 300, 3000, 3000)
  local own_bg = not ST.docked
  ImGui.SetNextWindowBgAlpha(ctx, own_bg and 0 or 1)
  local bg_rgba = (UI.bg_rgb() << 8) | 0xFF
  local title_bg = own_bg and (bg_rgba & 0xFFFFFF00) or bg_rgba
  ImGui.PushStyleColor(ctx, ImGui.Col_WindowBg, bg_rgba)
  ImGui.PushStyleColor(ctx, ImGui.Col_TitleBg, title_bg)
  ImGui.PushStyleColor(ctx, ImGui.Col_TitleBgActive, title_bg)
  ImGui.PushStyleColor(ctx, ImGui.Col_TitleBgCollapsed, title_bg)
  local col_n = 4
  if own_bg then ImGui.PushStyleColor(ctx, ImGui.Col_Text, 0x00000000); col_n = 5 end -- title drawn by us
  local fp_x, fp_y = ImGui.GetStyleVar(ctx, ImGui.StyleVar_FramePadding)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, fp_x, math.max(fp_y, (UI.title_bar_size() - ImGui.GetFontSize(ctx)) / 2))
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowRounding, UI.WINDOW_ROUNDING)
  local visible, open = ImGui.Begin(ctx, "Scale MIDI Settings###sm_settings", (not own_bg) and true or nil, ImGui.WindowFlags_NoCollapse)
  ImGui.PopStyleVar(ctx, 2)
  ImGui.PopStyleColor(ctx, col_n)
  if open == false then ST.open = false end
  if not visible then return end
  ST.docked = ImGui.IsWindowDocked(ctx)
  local wx, wy = ImGui.GetWindowPos(ctx)
  local ww, wh = ImGui.GetWindowSize(ctx)
  if own_bg then
    local dl = ImGui.GetWindowDrawList(ctx)
    ImGui.PushClipRect(ctx, wx, wy, wx + ww, wy + wh, false)
    ImGui.DrawList_AddRectFilled(dl, wx, wy, wx + ww, wy + wh, bg_rgba, UI.WINDOW_ROUNDING)
    ImGui.DrawList_AddRect(dl, wx + 0.5, wy + 0.5, wx + ww - 0.5, wy + wh - 0.5, UI.look.outline, UI.WINDOW_ROUNDING, 0, 1)
    ImGui.PopClipRect(ctx)
  end
  local round_n = UI.push_rounding()

  local footer_h = ImGui.GetFrameHeightWithSpacing(ctx) + 8
  local pad_x = ImGui.GetStyleVar(ctx, ImGui.StyleVar_WindowPadding)
  local side_w = 0
  for _, t in ipairs(ST.PAGES) do side_w = math.max(side_w, (ImGui.CalcTextSize(ctx, t[1]))) end
  side_w = math.floor(side_w + pad_x * 2 + 16)
  if ImGui.BeginChild(ctx, "##settings_nav", side_w, -footer_h, ImGui.ChildFlags_Border) then
    for i, t in ipairs(ST.PAGES) do
      if ImGui.Selectable(ctx, t[1] .. "##sp" .. i, ST.page == i) then ST.page = i end
    end
    ImGui.EndChild(ctx)
  end
  ImGui.SameLine(ctx)
  local page = ST.PAGES[ST.page] or ST.PAGES[1]
  if ImGui.BeginChild(ctx, "##settings_" .. page[1], 0, -footer_h) then
    page[2]()
    ImGui.EndChild(ctx)
  end

  ImGui.Separator(ctx)
  ImGui.TextDisabled(ctx, NAME .. " " .. VERSION)
  ImGui.SameLine(ctx)
  local w = 80
  local avail = ImGui.GetContentRegionAvail(ctx)
  if avail > w then ImGui.SetCursorPosX(ctx, ImGui.GetCursorPosX(ctx) + avail - w) end
  local esc = ImGui.IsWindowFocused(ctx, ImGui.FocusedFlags_RootAndChildWindows)
    and not ImGui.IsAnyItemActive(ctx) and ImGui.IsKeyPressed(ctx, ImGui.Key_Escape)
  if ImGui.Button(ctx, "Close", w) or esc then ST.open = false end
  if own_bg then
    local size, m = UI.close_size(), UI.close_margin()
    local gap = math.floor(m * 0.6 + 0.5)
    ImGui.PushClipRect(ctx, wx, wy, wx + ww, wy + UI.title_bar_size(), false)
    ImGui.SetCursorScreenPos(ctx, wx + ww - size - m - gap, wy + m)
    if UI.close_button("##closesettings", size) then ST.open = false end
    if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, "Close Settings") end
    local big = UI.title_font and pcall(ImGui.PushFont, ctx, UI.title_font)
    local _, th = ImGui.CalcTextSize(ctx, "Settings")
    UI.draw_title(ImGui.GetWindowDrawList(ctx), wx + m + 12, wy + m + (size - th) / 2 + 3,
      UI.look.title, "Settings")
    if big then ImGui.PopFont(ctx) end
    ImGui.PopClipRect(ctx)
  end
  if round_n > 0 then ImGui.PopStyleVar(ctx, round_n) end
  ImGui.End(ctx)
end

------------------------------------------------------------------------------------------------
-- MAIN WINDOW
------------------------------------------------------------------------------------------------

local W = { close = false, docked = false }

W.status_items = function()
  local follow = 0
  for _, row in ipairs(T.list) do if not row.own then follow = follow + 1 end end
  if not FX.ok then
    return { { "JSFX missing", UI.COLOR_BAD, FX.msg or "The JSFX couldn't be written." } }, UI.COLOR_BAD
  end
  if #T.list == 0 then
    return { { K.key_name(), nil, "The key and scale in this window." },
      { "on no tracks yet", UI.dim_col(), "Select tracks and click Add to selected tracks." } }, UI.dim_col()
  end
  return { { K.key_name(), nil, "The key and scale in this window." },
    { string.format("on %d track%s", follow, follow == 1 and "" or "s"), UI.dim_col(),
      "Tracks with Scale MIDI that follow this window." } }, UI.COLOR_OK
end

W.title_status = function(right_x, top, h)
  local items, dot_col = W.status_items()
  local sp = ImGui.GetStyleVar(ctx, ImGui.StyleVar_ItemSpacing)
  local dot = 8
  local w = dot + sp
  for i, it in ipairs(items) do w = w + ImGui.CalcTextSize(ctx, it[1]) + (i > 1 and sp or 0) end
  local th = ImGui.GetTextLineHeight(ctx)
  local x, y = right_x - w, top + (h - th) / 2
  ImGui.DrawList_AddCircleFilled(ImGui.GetWindowDrawList(ctx), x + dot / 2, top + h / 2, dot / 2, dot_col)
  x = x + dot + sp
  for _, it in ipairs(items) do
    ImGui.SetCursorScreenPos(ctx, x, y)
    if it[2] then ImGui.TextColored(ctx, it[2], it[1]) else ImGui.Text(ctx, it[1]) end
    if it[3] and ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, it[3]) end
    x = x + ImGui.CalcTextSize(ctx, it[1]) + sp
  end
end

W.title_bar = function()
  local size, m = UI.close_size(), UI.close_margin()
  local wx, wy = ImGui.GetWindowPos(ctx)
  local ww = ImGui.GetWindowSize(ctx)
  ImGui.PushClipRect(ctx, wx, wy, wx + ww, wy + UI.title_bar_size(), false)
  local gap = math.floor(m * 0.6 + 0.5)
  local x = wx + ww - size - m - gap
  ImGui.SetCursorScreenPos(ctx, x, wy + m)
  if UI.close_button("##closewin", size) then W.close = true end
  if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, "Close " .. NAME) end
  x = x - gap - size
  ImGui.SetCursorScreenPos(ctx, x, wy + m)
  if UI.icon_button("##guide_t", size, UI.draw_question) then UI.open_url(UI.GUIDE_URL) end
  if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, "Open the Scale MIDI guide on GitHub") end
  x = x - gap - size
  ImGui.SetCursorScreenPos(ctx, x, wy + m)
  if UI.icon_button("##settings_t", size, UI.draw_gear) then ST.request = true end
  if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, "Settings") end
  W.title_status(x - gap * 2, wy + m, size)
  local big = UI.title_font and pcall(ImGui.PushFont, ctx, UI.title_font)
  local _, th = ImGui.CalcTextSize(ctx, NAME)
  UI.draw_title(ImGui.GetWindowDrawList(ctx), wx + m + 12, wy + m + (size - th) / 2 + 3,
    UI.look.title, NAME)
  if big then ImGui.PopFont(ctx) end
  ImGui.PopClipRect(ctx)
end

W.docked_header = function()
  local size = ImGui.GetFrameHeight(ctx)
  local x0, y0 = ImGui.GetCursorScreenPos(ctx)
  local aw = ImGui.GetContentRegionAvail(ctx)
  local gap = 6
  W.title_status(x0 + aw - 2 * size - gap * 3, y0, size)
  ImGui.SetCursorScreenPos(ctx, x0 + aw - 2 * size - gap, y0)
  if UI.icon_button("##settings_d", size, UI.draw_gear) then ST.request = true end
  if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, "Settings") end
  ImGui.SetCursorScreenPos(ctx, x0 + aw - size, y0)
  if UI.icon_button("##guide_d", size, UI.draw_question) then UI.open_url(UI.GUIDE_URL) end
  if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, "Open the Scale MIDI guide on GitHub") end
  ImGui.SetCursorScreenPos(ctx, x0, y0 + size + 4)
end

W.body = function()
  MP.key_section()
  ImGui.Dummy(ctx, 0, 4)
  MP.notes_section()
  ImGui.Dummy(ctx, 0, 4)
  local _, sp_y = ImGui.GetStyleVar(ctx, ImGui.StyleVar_ItemSpacing)
  local msg_h = ImGui.GetTextLineHeightWithSpacing(ctx)
  local footer_h = UI.FOOT_H + sp_y * 2 + msg_h
  local head_h = ImGui.GetTextLineHeightWithSpacing(ctx) + sp_y * 2 + 4 -- the "Tracks" heading
  local _, avail_h = ImGui.GetContentRegionAvail(ctx)
  MP.tracks_section(math.max(60, avail_h - footer_h - head_h))
  if T.msg then
    ImGui.TextColored(ctx, T.msg_ok and UI.COLOR_OK or UI.COLOR_BAD, T.msg)
  else
    dim("Select tracks, pick Input FX or Track FX, and click Add. Then play.")
  end
  MP.footer()
end

W.frame = function()
  UI.sync_look()
  ImGui.SetNextWindowSize(ctx, 760, 720, ImGui.Cond_FirstUseEver)
  ImGui.SetNextWindowSizeConstraints(ctx, 700, 620, 4000, 4000)
  local main_font = UI.main_font and pcall(ImGui.PushFont, ctx, UI.main_font)
  ImGui.SetNextWindowCollapsed(ctx, false, ImGui.Cond_Always)
  local own_bg = not W.docked
  local bg_col = (UI.bg_rgb() << 8) | 0xFF
  ImGui.SetNextWindowBgAlpha(ctx, own_bg and 0 or 1)
  ImGui.PushStyleColor(ctx, ImGui.Col_PopupBg, 0x202020FF) -- solid popups and tooltips
  local title_bg = own_bg and (UI.bg_rgb() << 8) or bg_col
  ImGui.PushStyleColor(ctx, ImGui.Col_TitleBg, title_bg)
  ImGui.PushStyleColor(ctx, ImGui.Col_TitleBgActive, title_bg)
  ImGui.PushStyleColor(ctx, ImGui.Col_TitleBgCollapsed, title_bg)
  local theme_n = UI.push_theme()
  local accent_n = UI.push_accent()
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FrameRounding, UI.FRAME_ROUNDING)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_GrabRounding, UI.FRAME_ROUNDING)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_PopupRounding, UI.FRAME_ROUNDING)
  local pad_x, pad_y = ImGui.GetStyleVar(ctx, ImGui.StyleVar_FramePadding)
  local title_pad = (UI.title_bar_size() - ImGui.GetFontSize(ctx)) / 2
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, pad_x, math.max(pad_y, title_pad))
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowRounding, UI.WINDOW_ROUNDING)
  local hide_title = not W.docked -- decided once for the push/pop pair
  if hide_title then ImGui.PushStyleColor(ctx, ImGui.Col_Text, 0x00000000) end
  local visible, open = ImGui.Begin(ctx, NAME, W.docked and true or nil,
    ImGui.WindowFlags_NoCollapse | ImGui.WindowFlags_NoScrollbar | ImGui.WindowFlags_NoScrollWithMouse)
  if hide_title then ImGui.PopStyleColor(ctx) end
  ImGui.PopStyleVar(ctx, 2)
  if open == nil then open = true end
  if visible then
    local round_n = UI.push_rounding()
    ImGui.PushStyleVar(ctx, ImGui.StyleVar_GrabMinSize, 14)
    if own_bg then
      local wx, wy = ImGui.GetWindowPos(ctx)
      local ww, wh = ImGui.GetWindowSize(ctx)
      local dl = ImGui.GetWindowDrawList(ctx)
      ImGui.PushClipRect(ctx, wx, wy, wx + ww, wy + wh, false)
      ImGui.DrawList_AddRectFilled(dl, wx, wy, wx + ww, wy + wh, bg_col, UI.WINDOW_ROUNDING)
      ImGui.DrawList_AddRect(dl, wx + 0.5, wy + 0.5, wx + ww - 0.5, wy + wh - 0.5,
        UI.look.outline, UI.WINDOW_ROUNDING, 0, 1)
      ImGui.PopClipRect(ctx)
    end
    W.docked = ImGui.IsWindowDocked(ctx)
    if W.docked then W.docked_header() end

    W.body()

    if not W.docked then W.title_bar() end
    ImGui.PopStyleVar(ctx, 1)
    if round_n > 0 then ImGui.PopStyleVar(ctx, round_n) end
    ImGui.End(ctx)
  end
  ST.window()
  ImGui.PopStyleVar(ctx, 3)
  ImGui.PopStyleColor(ctx, 4 + theme_n + accent_n)
  if main_font then ImGui.PopFont(ctx) end
  if W.close then open = false end
  return open
end

------------------------------------------------------------------------------------------------
-- DEFER LOOP
------------------------------------------------------------------------------------------------

local function loop()
  T.update()
  local open = W.frame()
  if open then r.defer(loop) end
end

if not FX.ensure() then T.set_msg(FX.msg, false) end
r.gmem_attach(GMEM)
r.defer(loop)
