# Sound synth (dreamengine in Playtime)

status: reference

Playtime uses the synth from the user's own engine, dreamengine (`git@github.com:NikkiKoole/dreamengine-studio.git`), unchanged. It's called from LuaJIT through FFI. The synth plays the impact plonks, the box drums, the snap clicks and the background music.

Ideas for the music: [MUSIC-IDEAS.md](MUSIC-IDEAS.md). The Mipo voices, Puppetmaker 2's band and the voice lab (the sound-effects side): [PUPPETMAKER-SOUND.md](PUPPETMAKER-SOUND.md).

## Setting up on a new machine
1. Clone dreamengine-studio to `~/Projects/dreamengine-studio` (an older clone at `~/Projects/dreamengine` is found too), or anywhere else and set `DREAMENGINE=/path`.
2. Run `native/desound/build.sh` to make `native/desound/libdesound.dylib`. The dylib is gitignored, so every machine builds its own. Rebuild after pulling dreamengine. It was last built against dreamengine `cb82042a` (2026-11-02: dreamengine-studio#47's booked slides, accent, group bus and stereo width, plus `instrument_mono`; see the gotcha below).
3. Without the dylib the app still runs. Every synth call does nothing, and `[synth] missing ...` is printed once.
4. On iOS (`./playtime.sh device`, 2026-10-31) there's no dylib: `native/desound/build-ios.sh` makes a static library that `native/ios/device.sh` links into the app, with `-u` for every function in synth.lua's `CDEF` (the linker strips what nothing in C calls). `synth.lua` and the render thread then use `ffi.C`. Phones queue 4 × 1024 frames (~93 ms): the desktop's 3 × 512 ran dry ~26 times a second on an iPhone SE 2.

## How it fits together
| File | What it does |
|---|---|
| `native/desound/desound.c` | A small C wrapper around dreamengine's `sound.h`, built with `-DDE_NO_RAYLIB` |
| `native/desound/synth-thread.lua` | A `love.thread` that renders audio into a QueueableSource (44.1 kHz stereo, 3 × 512 frames) |
| `src/synth.lua` | The FFI wrapper (cdef, patches, API) |
| `src/mipo-voice.lua` | Impacts: plonks, the ball (upright pizz), boxes (conga/djembe/tabla per box). Starts the synth lazily. |
| `src/snap-sound.lua` | A tiny click when a snap joint forms |
| `src/music.lua` | Generative background music, planned like dreamengine's lofi.c: a live set of styles (bossa, guaraldi, island, dumont, supermarket, herbs, lofi, puppetmaker, strum; `lib.set`), or one style. The styles are listed in [MUSIC-IDEAS.md](MUSIC-IDEAS.md) |
| `claudetools/render-music.lua` | Renders the real `music.lua` + `synth.lua` offline to a WAV, no app needed |

The main thread calls the dreamengine API, which drops commands into a lock-free queue. The render thread calls `de_lua_render_s16`. This is still safe on iOS with the JIT off, because FFI keeps working there (link statically and use `ffi.C`).

## synth.lua API
- `start()`, `stop()`, and `update(dt, camera)` (moves the listener for stereo placement).
- `hit(patch, midi, vol, durMs, x, y)` plays a one-shot note at a world position.
- `noteOn(patch, midi, vol, x, y)` returns a handle; then `noteSet(handle, ...)` and `noteOff(handle)`.
- `audioTime()` and `scheduleAt(patch, t, midi, vol, durMs, opts)` book sample-accurate notes. The music uses these. `opts` (optional): `{ glide = ms }` slides from the patch's note still sounding (legato), `{ accent = 0..1 }`, `{ harmonics/timbre/morph = -1..1 }` this note's macro offsets.
- **Humanized playing** (dreamengine's booked-note engine, bound 2026-11-04; dreamengine
  `docs/guides/humanizing-sounds.md`): `scheduleAt`'s opts also take `cents`, `cutoff` (octaves), `damp` 0..1,
  `release` (ms), `regionStart/End`, `vib = { cents, rate, delay, fade, wander }`, `shapes` (up to 3
  `{ id, target = 'pitch'/'gain'/'harmonics'/'timbre'/'morph'/'cutoff', scale, stretch }`), `origin` and `gain`
  (0..1, times the music volume), and it returns the booking id. `noteEvent(id, t, 'reartic'/'damp'/'release',
  amount)` acts inside a booked note (a slurred note takes over the id: send events to the newest one).
  `defineShape(id, times, values, interp)` once at setup, never per frame. `laneAt(patch, t, 'damper'/'cutoff'/
  'level'/'vib', value, rampMs)` is a curve on the patch's whole slot. A patch can set `vibrato` (0 = off, its
  notes carry their own), `analog` (0..2) and `releaseShape` ('linear'/'exp'/'damper'); a shared slot's lanes go
  back to rest on every define. **NoteOpts must match the engine's**: the engine reads the whole struct, so
  synth.lua declares it as dreamengine's `runtime/studio.h` does (112 bytes since 409701fd) and checks it against the
  library's own size (`de_note_opts_size`, native/desound/desound.c) at the first booked note. When the
  engine's struct grows, copy the new declaration (field order and all) into synth.lua and the web
  processor (`webtest/desound-processor.js`). Rebuild the library to a temp file and move it into place: a
  running game has it loaded.
- Patches are named in `lib.patches`. Each has a slot, an instrument id (`lib.INSTR`), adsr, three macros (harmonics/timbre/morph), and optionally level, reverb, filter, tape, autopan and phaser.

## Music, in short
- Chords: lofi.c's method, ported: the voicing that moves least, no minor ninth inside. Each style has its own chord vocabulary (`lib.qualities`): rootless jazz, plain sevenths, triads, or a stacked quartal shape.
- The chords are "played": the notes drift in one by one, and the Rhodes' left hand plays the bass.
- `music.bump()` on each impact raises a play level. When it gets high the drums join (where the song's form lets them), and they leave again when play calms down.
- `music.chordNotes(lo, hi)` gives sound effects notes from the chord sounding right now, so impacts are in key.
- `music.onNote(name, fn)` hears every booked note, `fn(part, patch, midi, vol, durMs, t, step)`. `t` is the audio time, ~0.3 s ahead. Puppetmaker's parts are 'perc', 'chord' and 'sample'; a 'sample' is a recording for the listener to play (ba, bi, biep2, biep3, pi, po3; midi 60 = its own pitch), and the synth plays nothing. `nowPlaying().stepTime / stepLen` give the latest bar's grid. The Mipos' band reactions (`src/mipo-band.lua`) use them.
- A picked style starts at the next bar, at its first A, with the tune and the band in (`audition`).
- The settings are at the top of `src/music.lua`: style ('set' or one style), set, rhythmSection, upright, melody, melodyPatch, and more. `music.nowPlaying()` says which style, key and section is playing.

## The Steinway hybrid (2026-11-12)

The music panel's **steinway piano** (sound fold) puts dreamengine's hybrid grand on every piano sound (wave
PIANO: `piano`, `pianoLead`, `feltKeys`, `hPiano`; guaraldi, bossa, dusk, parlour, the scores): a real Steinway
D's first 2.6 s of each note, then a 0.5 s fade into the Steinway-matched model. Off: the classic modelled grand.
Saved with the music settings (`steinway`), applied live (`synth.setSteinway`).
- **C side**: `native/desound/desound.c` `de_steinway_load / use / detach`, including dreamengine's
  `runtime/steinway.h` (896 KB of ADPCM recordings). Rebuild the library after changing it. The web build leaves it
  out (`-DDESOUND_NO_STEINWAY` in build-web.sh). The iOS build has it.
- **Sample slots**: the engine has 16; the voice lab uses 7 and the voicebox 12-15, so 11 of the 13 recordings load
  (F#1..F#6 into slots 0-6 and 8-11). C1 and C7 stay out; those notes play from the nearest recording. A new
  `sample_load` user must pick a slot outside 0-11, or the Steinway's notes go wrong.
- **Brightness**: each style's lowpass was voiced on the model, and the recording through it sounded duller
  (Nikki: "it sounds duller indeed"). With the Steinway on, the piano's filter is off (`synth.STEINWAY_OPEN`,
  false = off, or a factor on the cutoff). Spectral centroid, the patch alone on its style: classic model
  2000-3000 Hz, Steinway through the filter ~750, filter off ~1060-1110. A real Steinway is that much warmer than
  the model; a +10 dB treble EQ moved it only ~110 Hz, so there's no EQ.
- **Levels**: the recordings are louder than the model, so `synth.STEINWAY_DB` turns each piano down by what it
  measured with the filter off (piano -8.6, pianoLead -5.2, feltKeys -8.8, hPiano -8.3 dB). With it on, each piano
  is at its classic level.
- **Credit** (CC BY 4.0): `CREDITS.md` and `synth.STEINWAY_CREDIT`; the panel shows it while it's on.

## The megadrive style's patches (2026-11-18)

`megadrive` (`src/music-megadrive.lua`) plays a Mega Drive patch set from dreamengine's `mdstudies` / `dreamchip`
carts, every sound picked there by blind listening tests:
- **FM4 on its alt mapping** (`lib.INSTR.FM4` = 32, `synth.fm4(alg, r0, r1, r2, r3)`): harmonics = the algorithm
  ((alg + 0.5) / 8), modes 1-4 the operator ratios as table indices ((i + 0.5) / 13 into 0.5 1 1.414 1.5 1.618 2
  2.414 3 3.5 4 5 7 14), mode 6 = 1 (MODE_FM4_MAP: the alt route), timbre = modulation index, morph = feedback.
  `env = { a, d, amount, dest = 4 }` is ENV_TIMBRE, the bright-to-dark pluck. `mdBassFM` (legato lines, mono,
  slides), `mdEpiano` (1:1 + 14:1 tine), `mdPad` (analog 0.5).
- **`mdBassGrit`**: the patch matcher's fit to a real YM2612 bass (INSTR_PIPE through a 42 Hz band-pass, an
  ENV_CUTOFF_OCT sweep, asymmetric drive, tape, tremolo, EQ). Tremolo and EQ are inserts, new patch fields
  (`tremolo = { rate, depth, shape }`, `eq = { low, mid, high dB }`, bound through CDEF_OPTIONAL), so it is
  `fx = true` (an effect slot). The effects slider scales the tremolo, not the EQ (the EQ is the fit's tone).
  A slot that had either gets them switched off before its next patch (`pedalsOff`); other patches' calls are
  as before. Levels: rendered as loud as mdBassFM (SOLO stems, both -30.8 dB on the same notes).
- **The DAC drums** (`src/dac-drums.lua`, the cart's `make_drum` ported): kick, clap, closed and open hat as
  8-bit values held at 8191 Hz, built once on the first note (~45k samples, kept on `state.synth.banks`),
  loaded end to end into ONE sample slot (`synth.sampleBanks`), each INSTR_SAMPLE patch bound to its region
  (`patch.sample = { bank, name }`). That slot is 7, **shared with the voice lab**: whoever plays next loads
  theirs again when the slot holds the other's (`state.synth.sampleOwner`). The web build has no float arrays
  to hand over, so the drums are silent there.
- **`lazy = true`** on a slot patch: defined on its first note (`slotOf`), never in the startup batches, so the
  other patches' define order and the queue load at startup are what they were. All the md patches but the
  grit bass (an effect slot) are lazy.
- Not ported from the carts: the per-slot bitcrush (10-bit) every FM voice there has, and the pans (both
  inserts / not bound); the drums' 8 kHz grit comes from the samples themselves.
- click-check (dreamengine `tools/click-check.js`, on SOLO stems, 2026-11-18) flags onsets in every part, as it
  does on any percussive material: the DAC drums' held steps, the e-piano's and the grit bass's attacks (all on
  the 16th grid), the FM bass's onset and the sharp edge once a cycle in its first ~40 ms (the feedback FM's
  saw-like edge while the pluck is bright, decaying with it), the pad at 4.2x (barely over the line) where its
  chords let go. None looked like a splice.

## Gotchas
- **128 instrument slots since dreamengine 9f2b18dd (2026-11-04)**; Playtime's fixed slots now run past 47
  (48-61 the 808, 62 jamPad, 63-76 the 909, 77-80 the funk guitar's strings, 81-87 the megadrive patches,
  120-123 the voicebox; the rest free). A library built
  from an older dreamengine has 48: it ignores those slots, so they play nothing (no error). The desktop
  dylib is rebuilt; the iPhone (`./playtime.sh device`) and web (`webtest/build-web.sh`) builds take
  dreamengine as it is when they build, so rebuild them before listening to the jam or acid there.
  NoteOpts is 112 bytes (its `filter` field) from 409701fd on: same rule.
- **The engine's request queue holds 511 calls and DROPS the rest** (`[sound] WARNING: request queue
  overflow`, on stderr: in `.playtime.log`, not the bridge console). A dropped define leaves its slot the
  engine's default, a FLAT SQUARE WAVE: an organ "tooter" in whatever plays there, a different patch each
  run (pairs order), so renders stopped repeating. Hit 2026-11-04 when the 808 and jamPad took a full
  define from ~400 calls to ~600. Since then `definePatches` spreads them (8 patches a batch, the next
  only once the audio clock has moved, so the render thread is draining), a note for a patch still
  waiting defines it first (`slotOf`). Adding patches is free again; any OTHER burst of engine calls in
  one frame (hundreds of shapes, samples) needs the same care. When a sound is odd, grep the log for
  `overflow` first.
- **A PIANO patch always sets `harmonics`**: on the PIANO engine it picks the voicing (0.08 = the grand; the
  engine's default 0.5 = the harpsichord, dreamengine-a2 2026-11-04). definePatch sends `patch.harmonics or 0`,
  so a piano patch without it gets 0, not the grand.
- **Booked slides and accents (dreamengine-studio#47, engine `b06a2a93`, 2026-11-02).** `scheduleAt`'s `opts` go to `schedule_note_at`. A patch with `legatoGlide = ms` (flute, clarinet, violin, viola, cello, tb303) SLIDES into a note that continues a legato line, today the score styles with `style.legato` (`bookScoreBar` passes `slide`); a line with two notes starting together doesn't slide (one slot slides one voice). The engine slides only if the previous note's key is still down at the new note, so a score's real breaths (gaps over a beat) still re-tongue. A patch with `downbeatAccent` (tb303) accents each bar's first note: louder and a harder filter kick. Measured offline (render-music, gymnopedie on the flute, stem): re-attacks inside the phrase 7 -> 3, a single voice at each join (peak 0.151 -> 0.106); the 303 on bossa's bass gets louder from each bar line (runs every 2.01 s).
  - **The 303 is MONO** (`mono = true` → dreamengine's `instrument_mono`, `cb82042a`): a new note cuts the one sounding, as on the real one (before, bossa's bass played root + fifth at once on it). Of two notes booked within 15 ms (a bass line's root + fifth, humanized apart) only the first plays (`scheduleAt`). `mono` and `accentCutoff` (an accent opens the filter that many octaves further, ACC_CUTOFF) are set on EVERY define, so a shared slot is polyphonic and plain again for the next patch.
  - **The `acid` style** (`loop = 'acid'`): `planAcid` rolls two 16-step 303 patterns per song (note / accent / slide / tie per step, B answers A's second half), `bookAcidBar` plays them the way a 303 sequences: a note lasts through its tie steps, its gate falls 60% into its last step, a note the next step slides into is held 30 ms past it so the slide finds its key down; the cutoff breathes over 16 bars (`slotFilter`); bapKick four on the floor, clap + shaker with the band. Offline, seed 2: 5 slides and 3 held notes in its first 16 notes. ⚠ click-check flags the open 303 (`~100%` steps): that is the saw's own flyback with the filter wide open, not a splice (the samples ramp, then drop, mid-note).
  - The #47 functions are in **`CDEF_OPTIONAL`, not `CDEF`**: a library without them still starts and plays plain notes. Not on iOS (native/ios/device.sh `-u`-links CDEF's functions only, and `-u` fails to link against an older dreamengine) or the web (synth-web.lua has no struct bridge). To get them there: move the lines into CDEF once every build machine has dreamengine `b06a2a93`+, and give synth-web.lua a `schedule_note_at`.
  - Bound, **not used yet**: `instrument_group(slot, lead)` (a slot through the lead's FX bus), `reverb_bus_into(tank, lead)` (a reverb tank through the group), `instrument_fx_filter` (filter() on a slot's bus), `stereo_width` / `instrument_stereo_width`. For the 78 / Caretaker style. The catch: a grouped slot uses the LEAD's bus, so a pedalled patch (lib.fxSlots) loses its own pedals inside a group, and a group's lead takes one of the 7 FX buses for good. dreamengine's `seventyeight` cart is the worked example.
- **Keep the render thread outside `src/`.** Lurker would hot-swap it into the main thread, where `ffi.load` breaks.
- **A new FFI function must go in synth.lua's `CDEF`.** It's declared once at module load, so the next hot reload picks it up. Redeclaring an identical function is fine.
- **Module state goes on `state.synth` / `state.music` / `state.snapSound`.** A hot reload would wipe module-local state. Settings too: a hot reload (lume.hotswap) copies the new functions onto the old module table, but they keep reading the new chunk's own table. So a plain field the settings panel sets on the module is never seen, and a reload resets it. Music's switches (`style`, `enabled`, ...) live on `state.musicSettings` behind the module's metatable for that reason (2026-10-29: picking a style did nothing until the song ended).
- **Only 7 slots can have inserts (tape, autopan, phaser, chorus, echo, ...).** Each slot with one takes an aux FX bus (`SOUND_FX_BUSES` 8 = master + 7), never freed. 4 are used (rhodes, rhodesLead, piano, pianoLead); the celesta's and the whistle's went with them on 2026-10-30. Past that the effect is silently absent and `sound_tick` prints a warning. Until 2026-10-28 that warning **segfaulted the app**: `printh` was unresolved in libdesound (NULL under `-undefined dynamic_lookup`). desound.c now defines it (stderr). Rebuild with `native/desound/build.sh` while the app is stopped.
- **Effect slots (2026-10-30).** The engine can't give a bus back (`fx_bus_for` only counts up; only a full `sound_reset_state` frees them, and that wipes every voice). So the patches with pedals are `fx = true` and share `synth.fxSlots` (13, 19, 22, 26, 47: the slots that already held buses), the way pool patches share `synth.poolSlots`. A patch takes an effect slot on its first note, from one that went quiet. Loading it switches every pedal on that bus off (chorus, flanger and phaser mix 0, auto-pan depth 0, tape 0 with warble 0, drive 0), puts the engine modes back to the bank defaults (0, 0, 0.5, 0.5, 0.5, 0.5, 0: setting mode 2 to 0 changed the piano's decay), then puts on its own. Any number of styles can have pedals, as long as no more than five such patches sound at once. Pedal changes while playing go to the slot a patch holds now (`synth.slotTape`, `synth.slotFlanger`). Why it can't crash the engine: every call queues a request for the audio thread (`sound_push_ctrl`, a 512-deep queue that drops when full), and every engine path that asks for a bus checks for -1. Tested live with the slots cut to two, styles swapping every 1 to 3 s. A pedal's own LFO now starts at its patch's first note, not at startup, so wobble phases differ from before; the levels are the same.
- **The effects slider (2026-10-30).** Settings → music has `effects` (0 dry, 1 as designed, 2 extreme) under the volume, and under it every playing instrument's pedals as they sound now. The synth keeps each patch's live pedal values (`state.synth.pedals`: the patch's own on load, then what `slotTape`/`slotFlanger` turned) and sends them scaled by the amount (`synth.setEffectAmount`, at once on whatever holds a slot); rates and modes don't scale, the flanger's feedback stops at 0.95. At 1 the calls are byte-for-byte the old ones. `synth.pedalsOf(name)` gives the amounts for the panel; `EFFECTS=2` in `render-music.lua` renders with the slider set.
- **Recorded takes in the engine (bound in synth.lua, not used yet, 2026-10-29).** dreamengine `7cc1a532` and `d1ae370d` (build against d1ae370d or later) add `sample_formant(slot, semis)` (the voice's size, pitch kept) and `INSTR_SING` (38: one syllable sung at any note by the same speaker; timbre = size, morph = speed, harmonics = inflection, where 0 is sung flat and 0.5 is the take's own melody). Per note: `note_timbre` / `note_harmonics`. Neither takes an FX bus. `synth.lua` declares them: `lib.INSTR.SING`, sample_load/shift/formant, instrument_sample*, note_timbre/harmonics. Gotchas from dreamengine:
  - `sample_load` wants **44.1 kHz mono floats**; a 48 kHz ogg plays ~1.5 semitones flat. Resample first. `assets/voices/puppetmaker/*.ogg` are 48 kHz; theo, nikki and fx are already 44.1 kHz.
  - Takes clamp to 8 s, and there are 8 sample slots. Several SING instrument slots can share one sample slot, each with its own size.
  - Call `instrument()` **before** `instrument_sample()`, because instrument() clears the binding. Binding analyses the take on the calling thread (~0.1 s per second of audio), so do it at load time, not mid-song.
- **Crunchy or dropping sound with several apps or tests running (seen 2026-10-29, left for now).** Most likely the render thread misses its deadline: `synth-thread.lua` keeps only ~35 ms queued (3 × 512 frames). Each app renders its own synth, and offline renders and tests compete for the CPU. If it comes back, try 4 × 1024 (~93 ms; impacts land ~60 ms later, the music is booked 0.3 s ahead and doesn't care). Several apps playing loud at once can also clip in the system mixer.
  - **Seeing it (2026-10-30):** `./playtime.sh audio` (or `synth.audioReport()` over the bridge) lists the dropouts: how long the render thread was away, whether the sound stopped, the window in front or not, the game's frame time, and the busiest processes then. Each one is also a `[synth] dropout` line in the console. The offline render of the music has no clicks, so pops are dropouts. Measured: other programs (another project's test scripts at ~95% CPU each, the browser) made gaps of 25-120 ms while the game's frames stayed at 11 ms. The queue is rarely full, so a gap of only 17 ms already stopped the sound.
- **Who uses which slot (2026-10-29).** Instrument slots 5–44 are `lib.patches` in synth.lua (35–39 lofi, 40–44 puppetmaker). Slots 45 (INSTR_SAMPLE) and 46 (INSTR_SING) belong to the voice lab (`src/voice-lab.lua`, the sound-effects side), and 47 is free. Sample slots: 7 is the voice lab's, 0–6 are free. Check here before taking one.
  (2026-11-18: none are free any more: the Steinway 0-6 and 8-11, the voicebox 12-15, and 7 SHARED by the voice
  lab and the megadrive style's DAC drums, see below.)
- **An LFO is not an insert.** A patch's `lfo = { { dest, rate, depth } }` (tremolo, pan, pitch wow) takes no FX bus, so that's the way to add motion while the buses are full. `synth.slotFilter(patch, cutoff)` rides a patch's lowpass live; the lofi style's tone automation uses it.
- **Measure loudness before choosing levels.** Render offline and compare peaks. One instrument (MODAL) came out 10× louder than the rest.
- **The user's taste so far:** likes the Rhodes, the drums, the membrane boxes and the click. Disliked the celesta and the slide whistle. The upright: loved, just not on everything.
