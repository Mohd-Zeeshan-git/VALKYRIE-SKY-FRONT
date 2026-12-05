# VALKYRIE SKY-FRONT

A single-package, offline 3D action game built with **Godot 4**. Four activities share one
squad, one economy and one save file:

| Activity | Pillar | What you do |
|---|---|---|
| **Open-Sky Archipelago** | exploration | Glide, grapple and sprint across 9 procedurally placed floating islands, linked by energy rails. Collect sky-crystals, fight rift raiders, and destroy 3 guarded **Rift Anchors**. Attacking an anchor raises a collapsing storm ring you must stay inside. |
| **Tactical hero combat** | hero shooter | 4 swappable heroes (Ice Mage, Heavy Gunner, Shadow Duelist, Plasma Sniper) with distinct weapons and signature abilities. Six elemental reactions: Shatter, Superconduct, Overload, Crush, Collapse, Singularity. Instant **pocket-building**: energy wall, ramp, bounce pad. |
| **Sky-Citadel** | base + card defense | A 12×12 building grid between missions (extractor, turret, laser tower) and a 5-wave pirate raid where you defend the Sky-Core by deploying Drone / Mech / Orbital Strike summon cards with regenerating energy. Bases export as a short shareable `VSKY-…` code. |
| **Rift Run & Rune Vault** | mini-games | A 3-lane high-speed escape run (jump, slide, swipe) and a 32-second 6×6 crystal match-3 vault that buffs weapon damage up to ×3 for 90 seconds. |

No servers, no accounts, no network calls. All geometry, materials and combat sound effects are
generated in code; the only stored assets are the icon and 19 generated voice clips.

## Zero-cost by construction

Nothing here calls a paid service, needs an account, or expires on a free tier. There are no SDKs to
replace and no keys to rotate, because there is no backend at all.

| Need | What is used | Cost |
|---|---|---|
| Engine and renderer | Godot 4.7, MIT licensed | free, no royalties, no revenue share |
| 3D models, materials, VFX | generated at runtime by `MeshKit` | no asset packs or licences |
| Combat SFX and music | synthesised into WAV buffers in `Audio.gd` | no SFX or music library |
| Hero and announcer voices | Piper TTS run offline once, WAVs checked in | no voice actor, no TTS API |
| Accounts / cloud saves | none — one `user://skyfront.save` file | no auth provider |
| Base sharing | `VSKY-…` codes the player copies by hand | no relay or matchmaking |
| Analytics, ads, IAP | none | none |

Distribution that stays free at any volume:

- **GitHub Releases** — attach the exported APK to a tag; public downloads are unlimited.
- **F-Droid** — free listing for FLOSS apps. It wants the full source, a libre licence, and a
  reproducible build recipe (this repo already builds from one scene plus code).
- **itch.io** — free hosting, including a pay-what-you-want page, with no per-download fee.

If a later feature ever wants hosting, the free-tier route would be something like Cloudflare
Workers/Pages or a Supabase free project — but today the game would gain nothing from either, and an
APK that never opens a socket keeps working when every free tier changes its terms.

## Run it

Requires **Godot 4.7** (only **4.7.2** was verified here; the project file targets 4.7).

```bash
godot --path .            # run the game
godot --editor project.godot   # open in the editor
```

## Controls

**Desktop** — the cursor stays free so the HUD is clickable; click the world once to capture it for aiming.

| Action | Key |
|---|---|
| Move / sprint | `WASD` / `Shift` |
| Jump — **hold in the air to glide** | `Space` |
| Aim / fire | mouse / left click |
| Swap hero mid-combo | `1` `2` `3` `4` |
| Signature ability | `Q` |
| Grapple to any surface | `F` |
| Pocket-build wall / ramp / bounce pad | `B` / `V` / `C` |
| Interact (portals, vault) | `E` |
| Modes | `Y` archipelago · `R` Rift Run · `Z` Rune Vault · `T` Sky-Citadel |
| Help overlay / release cursor | `H` / `Esc` |
| Audio mixer | `M` |

**Touch** — left thumbstick, swipe the right side to look, and buttons for fire, jump (hold = glide),
grapple, ability, builds, hero swaps and modes. Citadel uses tap-to-place; Rift Run accepts swipes.

## Audio

- **Combat SFX are synthesised at runtime** into `AudioStreamWAV` buffers: ice shots are FM pings,
  the heavy gunner is filtered noise, gravity is a sub-bass sweep, reactions are layered booms,
  and the vault, citadel and runner each have their own cues. No effect files, no SFX library.
- **Footsteps** — each step is two synthesised cues rather than one repeated tick: a dull 165→62 Hz
  heel plant under a short scuff of grit, then a drier toe-off push with a small rising tick about a
  fifth of a second later. The rig signals both stance edges (heel strike and toe-off) from its
  stride phase, so the sounds land when the boot does; volume and pitch follow speed, so a walk is
  barely audible and a sprint is loud, and a 50 ms shared cooldown stops the two boots from stacking
  into one clipped hit.
- **Wounded heartbeat** — below 30% health a synthesised lub-dub (a 92→40 Hz body thump and a
  softer second tap) plays on the SFX bus: one beat every 1.15 s at the threshold, tightening to
  0.46 s near zero health. Each beat momentarily ducks the score (0.10–0.36 depth, 0.22 s hold), so
  the pulse reads through the music instead of on top of it, and healing past 30% stops it on the
  next frame.
- **Hero voice lines** are pre-generated offline with Piper (`en_US-libritts_r-medium`, LibriTTS-R,
  904 speakers). Each hero gets a distinct speaker, plus mission-control lines for anchor kills,
  squad wipes, raids, vaults, citadel results and completed runs, and each hero speaks their own
  one-shot critical-health warning the first time health falls below 30%, re-arming once healed
  past it. That line outranks ordinary barks: it preempts one still inside its cooldown, holds the
  voice bus for the length of its own clip so it cannot be cut off, and ducks the score for 1.4 s.
  The same priority carries a mission-control "shields down" call when a hit empties the hero's
  shield, and a killing blow stays quiet so it cannot swallow the squad-down line.
- **Shield-break pulse** — that same hit pulses the shield bar itself: the trough behind the fill
  flares from near-black to crimson in three quick blinks over 0.6 s, each blink opening with a short
  synthesised tick a step higher and 4 dB louder than the last, so the warning builds to a peak and
  still reads with voice muted or buried while pointing at the stat that just emptied.
  It is a colour change only — the bar keeps its size and position — and the blink never touches the
  cyan fill, so the run that shows how much shield is left stays readable through the whole warning
  instead of being washed out by the flare. The trough returns to its base colour when the pulse ends.
  Past the pulse it carries the recovery: it stays dark while the shield is still held on its
  regeneration delay, then warms toward a dim cyan in step with the refill, so a bar coming back
  reads as recovering rather than merely empty. The hit that empties the shield also drops the
  trough a shade below its usual base, so the delay before refilling reads as distinctly held.
- **Music** is one 9.6-second / 24-beat loop at 150 BPM split into four synchronized stems: pads
  (A minor progression, wind bed, plucks), groove (kick, hats, bass ostinato), lead (snare and a
  16th-note arpeggio) and top (high arpeggio, shimmer). All four start together on the same loop
  length, so they stay sample-aligned.
- **Layering** — a continuous 0–2 level fades the stems in rather than switching loops: pads alone
  when exploring, groove joining at level 1, lead and top fading in at level 2. Each layer rides a
  smoothstep across a 0.5-level window and the level glides at ~1.8 s per tier, so intensity changes
  are instrumental, never a cut.
- **Tier selection** — any raider within 24 m of the active hero raises the level to 1 and it drops
  back when the area clears; Rift Run and the Rune Vault request level 2 for their duration;
  citadel raids hold level 1 until the raid ends.
- **Mixer** — `Master → SFX / Voice / Music` buses with linear volumes saved in the save file. Open
  it with `M` or the `AUDIO [M]` button; every channel has a slider, a percentage readout and a
  test button (music has no test button; it is always audible while exploring).
- Voice lines also print a caption above the toast area, so callouts stay readable with voice muted.

Voice provenance and regeneration steps live in [`assets/voice/README.md`](assets/voice/README.md).

## Project layout

```
project.godot            GL Compatibility, landscape, 1280x720, Game autoload
src/Main.tscn            single root; the game is built in code
src/core/Game.gd         autoload: economy, save file, input map, base share codes, signal bus
src/core/Main.gd         sky environment, HUD, activity router, pause handling
src/core/MeshKit.gd      procedural kitbash primitives (mesh + material cache, beams, bursts)
src/core/HeroDefs.gd     hero roster, colours, elemental reaction table
src/core/Audio.gd        procedural SFX synthesis, voice playback, Master/SFX/Voice buses
src/actors/Player.gd     third-person controller: movement, glide, grapple, hitscan, abilities, building
src/actors/Enemy.gd      flying raider AI, elemental statuses, reactions, leashed aggro
src/world/               Archipelago, rift anchors, crystal pickups, interactable portals
src/combat/BurnWall.gd   Plasma Wall ability entity
src/modes/               SkyCitadel, RiftRun, RuneMatch (+ its drawn board)
src/citadel/             Sky-Core objective, summon-card units
src/ui/                  HUD, virtual stick, look pad, audio mixer panel
assets/voice/            19 generated hero/announcer lines + provenance notes
tools/Smoke.gd           headless smoke harness (inactive unless VSKY_SMOKE is set)
tools/generate_voice.py  offline Piper TTS script that regenerates the voice clips
tools/build_apk.sh       unattended release build (the recipe F-Droid/CI can run)
export_presets.cfg       Android preset: arm64-v8a + armeabi-v7a, no INTERNET permission
fastlane/metadata/       F-Droid store listing (title, descriptions, changelog)
LICENSE                  MIT
```

Scenes and materials are generated at runtime, which keeps the package small and makes kit pieces
reusable across islands, arenas and the citadel. All meshes use one shared material cache.

Sources: ~9,186 lines of GDScript across 27 scripts; the only binary assets are 19 generated
voice WAVs (881 KB total) and the SVG icon.

## Presentation

Everything is still built from primitives at runtime, but the characters are now rigged and animated
in code instead of posed by hand:

- **Hero avatar** — 73 armour primitives: tapered torso with chest vents, layered belt and a three-plate hip
  skirt per side, a collar gorget, helmet with emissive visor, crest and swept fins, pauldrons with
  shoulder blades, two-segment arms with bracers, legs with knee cops and shin ridges, boots with an
  ankle ring and steel toe cap, a hinged two-part cape and a jetpack with twin thrusters, back fins
  and a glow seam. Hero swaps retint the whole body through one palette call.
- **Draw budget** — those 73 primitives are baked per joint into **21 meshes / 21 surfaces / 2,052
  vertices** at build time: `SurfaceTool` merges each joint's still plates into one indexed mesh
  per material, so the hero costs 21 submits (plus its shadow pass) instead of 73. Only the four
  parts that animate by themselves stay separate — the flash-tinted torso, the accent plate and the
  two flared thrusters — and the silhouette layers are merged the same way when a hero is swapped.
- **Four silhouettes** — each hero adds its own layer on top of the shared body, so a swap is
  readable from shape alone: KAIDA's six-panel robe, shoulder fins and floating focus shard; VULCAN's
  ammo drums, slab greaves and blast chest; NYX's trailing scarf and crossed blade sheaths; ECHO's
  long antenna, side optic and targeting vane. Every style part joins the same palette, so all four
  wear matching armour colours.
- **Jointed rig** — 9 articulated joints instead of hinged blocks: hips, spine, neck, shoulders,
  elbows, and hip/knee/ankle for each leg. The spine carries torso, head and arms so it twists
  against the hips, and the neck cancels most of that twist so the hero keeps facing where the
  player aims.
- **Layered motion stack** — a locomotion base blended by damped state weights (idle / run / air /
  glide), spring-driven squash and stretch, anticipation and landing follow-through, damped-spring
  cape overlap, and additive recoil, flinch and head aim. Each layer writes its own joints, so they
  combine instead of one pose lerp overwriting another.
- **Run cycle** — the hip swings with the stride, the knee bends through the passing pose and is
  straight at contact (always folding backwards, because a knee that hyperextends reads as broken),
  and the ankle cancels most of the leg's pitch so the boot stays with the ground through each step.
- **Foot planting** — every grounded frame each boot raycasts the surface under it (two rays cast
  from the rig, excluding the hero's own body, accepting only islands and structures). The pelvis
  drops to whichever boot is lower, then each planted leg is solved with analytic two-bone IK onto
  its own ground height: the ankle target keeps the stride's forward placement and takes the sampled
  height, and a knee pole — forward along the hips, splayed outward, tilted by the surface normal —
  decides the bend direction, so the joint folds away from a slope instead of into it and never
  hyperextends. Each sole then turns onto that normal in pitch and roll. Contact weighting leaves a
  swinging foot's lift alone, and a plant weight ramps in on the ground and out in the air, so glide
  and jump poses are untouched. On level ground the target is exactly the animated ankle, so the
  solve reproduces the pose it was given rather than replacing it.
- **Footfall roll** — each step is a three-phase roll instead of the sole being rotated rigidly onto
  the surface. The stride phase gives each boot a stance progress (0 at touch-down, 0.5 flat under
  the hips, 1 at toe-off), and that drives a sole pitch with a matching ankle lift: the toes come up
  and the boot rocks down onto its **heel**, the sole lies **flat** through mid-stance, then the heel
  peels away and the boot rolls up over its **ball** to push off. The lift is the height the ankle
  has to gain to keep the contacted point — heel first, then ball — on the deck while the sole turns
  about it, so the pivot stays put and the knee folds to absorb the difference rather than the boot
  driving through the floor. Both ends are eased, the roll blends with the run and plant weights so
  standing and gliding return to a level sole, and it is taken out of the ankle-levelling check so
  that chain still measures only the leg's own pitch.
- **Footfall effects** — the rig emits a `toe_off` event (the ball's world position and a strength
  from the hero's speed) the frame a boot leaves its stance, and the world layer turns it into a dust
  puff of soft unshaded motes that expand, drift with the hero's motion and fade — nothing is
  painted on the ground permanently. Hard landings scrape the deck instead: two flat smears that
  skate along the surface plus a low spray of grit, sized by arrival speed and speed-gated so a hop
  just settles. Both are built per call rather than from the shared material cache, so fading one
  cannot tint the world, and each transient group is capped (24 motes, 8 scuff marks) so a long run
  can't accumulate geometry. The dust is tinted by what it came off: every island deck and solid
  surface carries the colour it was built with, and each puff lifts that toward white, so a sand
  island, a cyan pocket wall and a citadel plate throw visibly different debris instead of one
  neutral grey. The other half of the step is audible: the rig signals the heel strike as well as
  the toe-off, and the world layer answers with a heavier plant cue and a drier push cue, both
  scaled in volume and pitch by speed.
- **Weight** — take-off stretches the rig and landing squashes it through a spring that overshoots
  and settles; x/z scale by the inverse square root of y so the hero compresses instead of
  inflating. The landing crouch folds both knees and dips the hips, scaled by arrival speed.
- **Secondary motion** — the cape's two segments are damped springs, not sine sway: they lift when
  the hero drops, trail with speed, sway into turns, and the tip lags the root so the cloth overlaps
  the body instead of pivoting with it.
- **Camera feel** — trauma-squared shake (a small hit is a tremor, a big one rattles) with a little
  roll so it is not a flat 2D wobble, a spring dip under the camera on landing, a lens that opens
  with speed and kicks on every shot and ability, and a rig-only hit-stop that sells impact without
  delaying input.
- **Raiders** — layered carapace with four stepped ridge plates, swept shoulder blades, glowing
  exhaust ports, a hinged jaw lined with teeth, fin pivots and a thruster tail, two
  counter-rotating element motes so their affinity reads before they hit, a spring that rolls them
  into lateral drift, a nose that pitches into dives and climbs, and a hit squash that keeps its
  volume. Every strike is telegraphed: the jaw snaps open and the fins flare, fast out and then
  settling, for a third of a second before the blow lands — enemies are allowed a longer
  anticipation than the player because for them it is a warning, not input lag. A kill leaves the
  wreck tumbling and shrinking out of the sky instead of the model vanishing.
  Below 30% health the core breathes (duplicated material, 0.9–2.7 energy at 1.3 Hz), and the tell
  colour is chosen opposite the element — cyan on a fire raider, orange on ice, magenta on lightning,
  green on physical. A flat ring also appears 1.4 m below a wounded raider and breathes 1.0–1.35 in
  scale and 0.25–0.7 alpha, so the warning reads by shape as well as hue and can't be mistaken for an
  element — all without a health bar. That ring is raycast onto the island or structure below it each
  frame (stepping past rails and props), so it lies on the surface rather than hovering at a fixed drop;
  with no ground beneath, the ring fades out over ~0.3 s instead of hanging at its last height.
  A raider has no feet to plant, so the deck reacts to its wake instead: while it skims a surface
  above 4 m/s it drags a low wash of dust off it every 0.24 s, sized by speed and tinted by the
  surface, on its own 12-mote budget so a full raid cannot evict the hero's footsteps. A wreck that
  comes down onto a deck leaves a speed-sized scuff in the surface's colour; over open sky both are
  skipped.
- **Wounded hero** — the same idea turned on the player, so low health is visible without looking at
  the HUD: below 30% health a red ring breathes on the ground under the hero's boots (1.0–1.22 scale,
  0.22–0.62 alpha at 0.86 Hz), raycast onto the deck or island beneath and fading over ~0.3 s when a
  glide takes the hero out over open sky. It fades in when health crosses the threshold and vanishes
  the moment the hero heals past it or dies. The same threshold starts a heartbeat on the SFX bus
  that quickens from 1.15 s to 0.46 s between beats as health falls, each thump ducking the score,
  and speaks the active hero's own one-shot warning the first time health crosses the threshold,
  which preempts other barks and pulls the score back for its length.
- **Islands** — a sand shoreline lip, half-buried rim boulders, glowing aether falls, hanging vines,
  layered conifers (some with glowing tips), bushes, grass tufts, underside rock spurs with crystal
  veins, and rock chunks that drift and turn just off the rim. Layout is seeded per island, so every
  island is dressed the same way on each load.
- **Wind** — every canopy, grass blade and vine hangs from a pivot at its base, and one wind manager
  per island bends all 273 of them across nine islands in a single pass. A travelling gust front
  sweeps the archipelago at 26 m/s on a 70 m wavelength, so a crest reaches the islands in sequence
  and leans the foliage downwind as it passes.
- **Storm weather** — when a rift anchor raises a storm, the front ramps to 42 m/s and its crest grows
  from 1.1 to 1.9, while fog, ambient light, background and sun dim over 2.5 s. Both ease back when the
  anchor falls or the activity is left. Lightning fires as each crest sweeps the storm (2.2 s cooldown):
  a flickering omni light, a jagged bolt and a synthesised thunder crack on the SFX bus. Strikes sample
  inside the storm ring (uniform by area) then raycast down onto the island below — resampling over
  open sky and ignoring the anchor body — so bolts and impact bursts end on real ground rather than a
  fixed altitude. Ground is any island or anything built on it: pocket walls, ramps and pads plus the
  citadel deck and blocks carry a `structures` group, matched on the body or an ancestor node. The thunder is ranged against the hero: −4 dB and a 0.6 duck up close, −18 dB and
  0.12 at 55 m, with a little pitch sag over distance. Each strike leaves a fading scorch ring (capped
  at eight; it removes the oldest from the group before freeing it so the cap holds within a single
  frame) and arcs 22 lightning damage through any raider within 5.5 m of the impact. The same blast
  chips pocket builds within 4.5 m and shatters one on its third hit, so a wall is cover, not immunity;
  each hit duplicates the build's materials and darkens them toward ember red while dropping its
  emission, and leans every panel off its stored base transform (7° and −10% height at full damage);
  at one hit point the build switches to a warm ember glow that breathes between 0.7 and 4.5 energy,
  so failing cover reads structurally before it goes. Destruction throws five tumbling chunks with
  their own gravity, spin and a 1.6 s fade, plus a synthesised crack-and-crumble on the SFX bus; a hit
  that only damages a build plays a shorter chip whose pitch climbs as its HP drops, so a third strike
  sounds imminent rather than identical to the first.
  Each ring is
  oriented to the surface normal the grounding ray reports: flat on islands, and tilted with the deck
  when a bolt lands on a pocket-build ramp.
- **Storm rain** — one `GPUParticles3D` layer of 900 streaks rides 14 m above the hero in world space,
  so it follows without re-emitting per island. Its `amount_ratio` runs from a quarter in the calm to
  full under the crest, and the fall direction slants downwind with the front.
- **Mix ducking** — while a storm is up the four music stems sit at ~0.81 gain, and every thunder
  crack ducks them with an 80 ms attack, holds and recovers — to ~0.67 for a close strike, barely at all
  for a far one — so weather lands as weight, not volume.
- **Splashes and ambience** — a second 260-particle emitter lays expanding rings on the ground beneath
  the hero while they stand on something, and a 6-second filtered-noise storm bed is generated on first
  use and looped on the Music bus, surging with the crest and obeying the Music slider.
- **Combat feedback** — camera shake on shots, damage, abilities, landings and respawn that decays
  back to the default offset, directional shard impacts on hits, and expanding ground rings for frost
  novas, deaths and landings.
- **Pooled effects** — dust puffs, landing and wreck scuffs, impact flashes and shards, ground rings,
  beams and floating combat text all come from fixed ring buffers (24 hero dust, 12 raider wash, 8
  scuff marks, 32 bursts/flashes, 48 shards, 16 rings, 24 beams, 12 labels) that reuse the node,
  material and motion slot instead of allocating and freeing one per effect. The caps are the
  buffers, so a busy fight cannot grow the scene past them. One ticker advances every live effect;
  no `Tween` is created per effect, because a finished tween is invalid and reusing one still
  allocates. After the first second of a fight the pool creates **zero** new nodes, which the harness
  measures for every family — a second volley of bursts, rings, beams and combat text adds nothing.

## Verification

The game was validated headlessly (no display available), driving every activity through the real
game loop:

```bash
VSKY_SMOKE=1 godot --headless --path .
# -> [SMOKE] RESULT 200 checks, 0 failures   (exit code 0)

VSKY_AUTOQUIT=2 godot --headless --path .
# boots, builds music, saves and quits with no warnings or leaked objects
```

Closing the window (or pressing back on Android) goes through a graceful shutdown that writes the
save file and releases audio first, so playback objects are not reported as leaks at exit.
`VSKY_SMOKE` and `VSKY_AUTOQUIT` are the only test hooks in shipped code; both are environment
guards, and neither changes behaviour when unset.

Covered: audio bus creation, synthesis of 30 SFX ids with non-silent waveform data, loading all 14
voice clips, voice captions, the wounded heartbeat's synthesis, tempo and score duck, the one-shot critical-health callout firing once per wound in the active hero's own voice, preempting other barks with a score duck and re-arming on heal, a shield break calling out exactly once and pulsing the shield bar's trough with a rising, louder tick per blink before it settles back to normal while the cyan fill that carries the remaining shield stays untouched throughout, the trough dipping darker on the break, holding there through the regeneration delay and then warming as the shield refills, master-volume/mute behaviour, the four stems sharing one loop and
staying sample-aligned, pads-only at rest, groove engaging at level 1 without lead, lead and top
engaging at level 2, Music-bus mute, the level rising to 1.0 and 2.0 and releasing to 0.0, and
Rift Run / Rune Vault requesting and releasing their tier, plus the hero avatar's part count and
layered armour detail (2,052 vertices), each of the four hero silhouettes adding its own parts with
no two resolving to the same count, the merged rig staying inside a 26-mesh / 30-surface draw budget
while keeping every vertex of its unmerged geometry, pooled dust, scuffs, flashes, shards, rings,
beams and combat labels animating from re-used slots, a second volley of 40 bursts adding 0 meshes
and staying inside the buffer cap, rings, beams and labels staying inside their own caps while a
second volley of each adds 0 nodes, a pooled beam spanning its endpoints then snapping shut, combat
text repainting, rising and fading, and finished puffs and rings leaving their group,
run-cycle leg swing, knee bend that only folds backwards, ankle keeping the boot level through the
step, spring landing squash and rebound with preserved volume, the cape tip trailing the body, boots
staying level under the legs on the flats and turning onto a sloped deck under them, the plant weight
engaging on real ground, the sole rolling heel-up at strike, flat at mid-stance and heel-off over the
ball at push-off with the ankle lifting to keep each pivot on the deck and the roll reaching a running
rig over a full cycle, the stance phase spanning touch-down to toe-off while skipping the swing, the
toe-off firing as each boot leaves its stance and dust actually reaching the world from it, the
heel-strike signal that drives the plant cue with the two footstep sounds short enough to sit between
strides, dust tinted by the deck it came off and reading the real surface underfoot, a landing scuff
sized by arrival speed and appearing on a real fall through the player's own landing path, a raider
washing dust off the deck it skims and a downed raider scuffing it, the
two-bone solve landing on its target to the millimetre and the knee pole
leaning with the terrain without ever flipping back, turn bank, camera-shake arm and decay, raider rig and orbit animation, its jaw-and-fin wind-up landing the
strike only after the tell, impact shard spawning, dressed islands with shoreline falls and drifting debris, foliage pivots swaying under the wind manager, and a
gust crest travelling across the archipelago, and a rift storm speeding the wind, darkening the sky,
striking lightning that flashes and decays, a rain layer following the hero and thickening on the
crest, ground splashes, a storm ambience bed on the Music bus, all subsiding; player spawn and island/portal/anchor generation, crystal spending,
hero swap, ability cooldown, damage, anchor destruction, the four energy rails (including actually
walking a hero across one), citadel placement + base-code round-trip + raid spawning + card
deployment, refusal of garbage, oversized, wrong-version and unknown-kind base codes with
out-of-bounds cells dropped, agreement between the core's grid/kind constants and the citadel's own,
an atomic save that leaves both a live file and a backup, recovery of a truncated save from that
backup, and the rewritten file carrying its format version, Rift Run lane/jump/slide/scrolling, Rune Vault board generation, match detection,
scoring, weapon buff and unpausing. The run is deterministic: the harness resets the save file first.

**Not verified:** rendering, lighting, HUD layout, touch responsiveness and audible playback on a
real device. The container has no display and no sound device (Godot ran with the dummy audio
driver), so visuals were never seen and the mix was never heard — open the project in the Godot
editor (or install an APK) to check the look, the balance of the mix and voice intelligibility.

## Building the APK / F-Droid package

The export preset is committed, so the package builds without opening the editor:

```bash
# once: install Godot 4.7 export templates, an Android SDK and a JDK
export GODOT_BIN=/path/to/godot           # or put godot on PATH
./tools/build_apk.sh                      # -> build/VALKYRIE-SKY-FRONT.apk
```

What the preset already fixes, so a build is reproducible and store-legal:

- package `org.valkyrieskyfront.game`, label `VALKYRIE SKY-FRONT`, version `1.0.0` (code 1),
- **arm64-v8a + armeabi-v7a**, no x86 slices,
- **no INTERNET permission** and no network-state permission — the offline claim is enforceable at
  install time, not just in prose,
- GL Compatibility renderer, immersive landscape, no wake lock, no data backup,
- `LICENSE` (MIT) and a complete `fastlane/metadata/android/en-US/` listing are in the tree.

Signing is read from the environment so nothing secret enters the repo (`.gitignore` also excludes
`*.keystore`, `*.jks`, `*.apk`):

```bash
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=/path/to/release.keystore
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=your-alias
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=...
```

F-Droid builds and signs the APK from source itself and accepts a plain APK from this tree for
Releases; it needs nothing beyond the script, the licence and the metadata folder. The committed
preset is recognised by the exporter (verified here); the APK itself was **not** produced in this
container, which has no Android SDK or export templates.

If you need a smaller package for low-end phones, turn off `DirectionalLight3D.shadow_enabled` in
`src/core/Main.gd`; the project already uses the GL Compatibility renderer and low-poly meshes.

## Current gaps (next layers)

- **Audio** — no 3D positional mixing (all SFX and music are 2D/stereo-less) and the voice set is
  19 barks rather than full dialogue; battle chatter is missing, and the two footstep cues are not
  surface-specific (a rail, a sand island and a citadel plate sound alike). The two music beds
  are built on the first frame (~0.7 s of startup work) rather than streamed or pre-baked.
- **Art** — no AI-generated portraits/card art; heroes and cards are procedural geometry + UI.
- **Animation limits** — motion is procedural and jointed, but there are no authored skeletal clips,
  no skinned mesh with bone weights (every part is a primitive parented to a joint), no facial rig,
  no ragdoll and no motion capture. The leg solve is planar — two bones and a knee pole in the
  sagittal plane, with the pelvis dropping for reach — so it has no lateral knee splay; the foot roll
  turns the whole boot about its heel or ball rather than bending a separate forefoot joint (there is
  no ball joint, so the sole stays a rigid plank), and it is driven by the stride phase rather than by
  contact events, so it does not know when the foot actually landed. A ledge or overhang leaves that
  boot unsampled, returning it to the stride pose. Footfall effects are untextured procedural motes
  and flat smears — no particle textures, no soft particles or lighting response. Surface dust is a
  single colour hint per body, so a body with several materials (a dressed island) throws one tint
  for all of them, and raiders have no feet at all: their "footfall" is a low slipstream wash and a
  wreck scuff, not a stride. Enemies articulate their jaw and fins but have no limbs to animate.
- **Tactical arena** — the storm/cover/loot loop lives inside the archipelago anchors rather than a
  separate breach map, and there is no weapon looting system.
- **Meta** — one save file (atomic, versioned and backed up, but no multiple slots), no persistent
  upgrades beyond crystals/anchors/citadel layout, no PvP (by design: "Shadow Raid" base codes
  replace live servers).
- **Device coverage** — the safe-area inset is a no-op on desktop and headless, so a notch or a
  rounded corner was never seen: check the HUD on a device with a cutout. The Android preset is
  recognised by the exporter, but no APK was produced here (no Android SDK or export templates in
  this container), so install-time behaviour, signing and the F-Droid listing are unverified.
- **Silhouettes** — the four heroes differ by added geometry and colour, not by bone proportions;
  their poses and motion are still the shared rig's.
- **Pool limits** — the pooled families interpolate linearly, so they have no per-effect easing
  curves; all beams of a world share one 24-slot buffer, so a lightning storm can evict a raider's
  shot; and labelling is one `Label3D` per slot, so a longer string is measured by the font at draw
  time rather than budgeted; the buffers rebuild once after an activity switch frees the scene their
  nodes were parented to.
- **Batching limits** — the merge is per joint and per material, which is the finest it can go
  without skinning: each joint still costs up to two submits (armour + accent emissive), and a
  vertex-colour material was not used because the accent surfaces need their own emission. There is
  no instancing, LOD or mesh sharing between heroes.
- **Balance and content** — one archipelago seed, 3 anchors, 5 citadel waves, one runner and one
  puzzle type; these are the extension points for more content.

## Credits

- Engine: Godot 4.7.2.
- Voice: Piper TTS with the `en_US-libritts_r-medium` voice (LibriTTS-R dataset, CC BY 4.0),
  generated offline — attribution details in [`assets/voice/README.md`](assets/voice/README.md).
- Code, procedural meshes and all synthesised effects were written for this project.
- Licence: MIT (see [`LICENSE`](LICENSE)); the engine remains Godot's MIT-licensed runtime.
