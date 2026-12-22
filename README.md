<img src="assets/icon.svg" width="64" height="64" alt="">

# Don't Get Wet

A game by **Peter Wells**.

It never stops raining in this city, and you aren't dressed for it. You walk forward on your own, and
your job is to reach shelter as dry as you can.

Open the umbrella under rain, close it under cover to get your breath back, hurry across the gaps,
tilt into the wind, and watch out for passing cars.

> **Alpha v0.5.0** — an early version. Expect rough edges, and tell us what you think!
> Use **Send feedback** on the title screen, or [fill in the feedback form](../../issues/new?template=feedback.yml)
> (which streets you played, how you played, what felt good and what didn't).

![Main Street](docs/screenshots/main_street.jpg)

<table>
  <tr>
    <td><img src="docs/screenshots/arcade_lane.jpg" alt="Arcade Lane"></td>
    <td><img src="docs/screenshots/canal_row.jpg" alt="Canal Row"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/mill_road.jpg" alt="Mill Road"></td>
    <td><img src="docs/screenshots/neon_junction.jpg" alt="Neon Junction"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/title.jpg" alt="Title screen"></td>
    <td><img src="docs/screenshots/city_map.jpg" alt="City map and umbrella shop"></td>
  </tr>
</table>

## Download and play

Get the latest version from the [**Releases**](../../releases) page. Download the correct file
for your computer.

**Windows**: download the file ending in **`-windows.exe`** and double-click it.
If Windows says it protected your PC, click **More info → Run anyway** (the game isn't signed).

**Linux / Steam Deck**: download the file ending in **`-linux.x86_64`**. The first time, right-click
it → **Properties → Permissions** → tick **Is executable** (or "Allow executing file as program"),
then double-click it. On Steam Deck, do this in Desktop Mode; you can also add it to Steam with
**Add a Non-Steam Game** to play it in Game Mode.

A gamepad is recommended, but keyboard and mouse work too.

On first launch the game times your graphics card on the title screen, and turns on **Low graphics**
if it would struggle. You can switch it back in **Settings**. If a street still runs below 60 fps, the
game draws it at a lower resolution until it catches up.

Story cards play through an old telephone by default. You can turn off **Card narration** in Settings.
The voice-over plays offline and follows the Sound effects slider.

## How to play

- **Rain soaks you wherever the sky is open.** Fill the wetness meter and it's game over.
- **Checkpoints.** The marks on the progress bar are checkpoints, each under cover. Get soaked after
  passing one and you can carry on from it, as tired as you were when you got there and as wet (but
  never more than 80% wet). Each restart from a checkpoint costs 5% of that street's score.
- **The umbrella takes a moment to open**, and holding it up tires you out.
- **Close it under cover** (awnings, balconies) — stamina only comes back while it's closed.
- **Watch for gutters, wind and cars.** Keep the umbrella upright under overflowing gutters, tilt it
  into slanting rain, and tilt it forward when headlights come — cars splash! Puddles only splash
  your shoes, so walk straight through. If a car overtakes you, tilt back to catch its splash.
- **Trains overhead shed sheets of water.** Wait for one to pass under an awning, or keep the
  umbrella upright as it goes over.
- **On later streets, the umbrella stores water.** Catch car splashes, train or helicopter wash,
  and incoming shots to top it up. A close shot can give back a quarter of a shot.
- **Hold Stop to stand still.** Catch your breath under cover, or wait for a gap in the traffic. You walk on when you let go, and you can keep the umbrella up while you wait.
- **Sunny breaks and warm vents dry you off**, fast when you're soaked and barely at all when you're not.
  They can rescue a bad start, but don't linger.
- **Time counts most.** Your score is mostly how fast you reach shelter, then how dry you stayed.
  Beat your best score on a street to earn tokens for umbrella upgrades.
- **Achievements** are listed on the title screen. Resetting your progress doesn't clear them.

## Controls

| Action | Gamepad | Keyboard / mouse |
|---|---|---|
| Open umbrella (hold — press lightly to half-open) | RT | Right mouse button or Space |
| Hurry (press fully to run) | LT | Shift (W for a brisk walk) |
| Hold to stand still (catch your breath, or wait for the coast to clear) | LB | S |
| Tilt the umbrella | Either stick | Move the mouse left / right, or Q / E |
| Pause | Start | Esc |
| Restart the street | Back | R |

Touch screens get on-screen controls.

## Local deathmatch

**Local deathmatch** appears on the title screen once a run in either direction has unlocked the
umbrella's water gun. Each player joins with their own device: A on a
gamepad, Space on the left keys or Enter on the right keys. Move left or right to pick Player 1 or
Player 2, then pick any built street. You start well apart, each in your own half of the screen,
under cover where the street has any, and about 30 seconds' walk from meeting. Come together to
share one view, and walk apart to split it again. If you cross, the leftmost player
gets the left half when the screen splits again.

**Best of five.** The first to 100% wet loses the round, and the first to win three rounds wins the
match. Lose a round and you pick an upgrade to keep for the rest of the match.

**The water gun.** Both umbrellas have a water gun, and a clean hit is worth 40%. Aim with
the umbrella closed and fire at close range. Hold it open in the rain to refill, or stand under a
gutter for a faster refill. Blocking a shot or catching a train’s spray also tops it up, but a blocked
shot knocks the umbrella back for a moment and a quick second one can get through. Sturdy resists it.
Rain and passing trains can soak either player. Traffic and scripted encounters
sit this one out.

**Parcels.** Both players start with the basic umbrella. Walk over a parcel to take the upgrade marked
on it, up to three tiers of each: sturdy (tires you less), wide (covers more), light (opens faster),
barrel (longer range) or pressure (harder hits). Three lie between you at the start, and a new one
lands in the rain every 15 seconds or so, nearer whoever is wetter. The strip at the top of the
screen shows where they are, and the cards before and after each round list your upgrades. Upgrades
from parcels last for one round, and matches leave your runs alone.

**Stamina and drying.** Holding the umbrella up tires you even when you stand still, so you can't wait
under it for long. Running costs much less than it does on a run. Standing under cover dries you slowly.

**The storm.** Two minutes into a round a storm rises. The rain gets heavier, clouds cover the sun, rain
drives in under cover and nothing dries you any more. Finish it before the weather does.

| Action | Gamepad | Left keys | Right keys |
|---|---|---|---|
| Walk left or right | Left stick | A / D | ← / → |
| Aim or tilt | Right stick | Q / E | J / L |
| Open umbrella | RT | Space | I |
| Hurry while moving | LT | Shift | K |
| Fire | RB | F | O |

Use Start or Esc to pause, restart the match, change streets, or leave the match.

## Credits

Characters, sounds, fonts and other assets are listed in [`assets/CREDITS.md`](assets/CREDITS.md).

---

## Developers

Built with **Godot 4.7** (GDScript, Forward+ renderer). Design notes: [`docs/DESIGN.md`](docs/DESIGN.md).
Content interfaces: [`docs/CONTRACTS.md`](docs/CONTRACTS.md).

### Running from source

You need Godot 4.7 on your `PATH` as `godot`. Run these from the project folder:

```sh
godot --headless --path . --import            # import assets and register script classes
godot --path .                                # play (opens the main menu)
godot --path . -- --level=main_street         # jump straight into a street (debug args go after --)
godot --path . --editor                       # open in the editor
```

Run the import after a fresh clone and after every pull. `godot --path .` does not import, and
`.godot/` (the import cache) is not in git, so new scripts or assets fail to load. The game then
shows a blank screen, and the terminal reports parse errors such as `Identifier "ConfirmDialog" not
declared`. Opening the editor also imports.

Builds (export templates for 4.7 must be installed):

```sh
mkdir -p build/linux build/windows
godot --headless --path . --export-release "Linux" build/linux/DontGetWet.x86_64
godot --headless --path . --export-release "Windows Desktop" build/windows/DontGetWet.exe
```

### Tools

```sh
python3 tools/level_gen.py                   # regenerate first-draft level layouts into levels/*.json
tools/playtest.sh [--human] [level ...]      # autopilot bot plays levels headless, prints score & wetness sources
python3 tools/streets/LEVEL_ID.py            # rewrite levels/LEVEL_ID.json from its plan (see docs/LEVEL_AUTHORING.md)
tools/preview.sh LEVEL_ID [OUT_DIR]          # perfect + --human bots with traces, then PNG + design report (exit 1 if a rule fails)
python3 tools/level_preview.py LEVEL_ID_OR_JSON [--trace a.jsonl ...] -o OUT.png [--report]   # renderer/checker alone
tools/test.sh                                # the headless tests, in parallel processes at fixed fps (~30 s)
tools/shots.sh OUT_DIR "1,3,5" res://src/level/level.tscn --autopilot --level=main_street --start-x=40
tools/shots.sh OUT_DIR "3.5" res://src/ui/main_menu.tscn --save=/tmp/dgw/save.json   # menu against a test save
python3 tools/grid.py sheet.png OUT_DIR/shot_*.png      # contact sheet of screenshots
tools/checkpoint_check.sh [level ...]        # each checkpoint in game, umbrella shut: fails if he gets wet in the next 4 m
tools/posture_sheet.sh OUT.png               # walker posture contact sheet
GPU_PROFILE=1 RES=3440x1440 tools/profile.sh OUT_DIR main_street "base ssr msaa,fxaa"   # GPU/CPU frame time per config (--perf-off)
python3 tools/gpu_passes.py OUT_DIR main_street base ssr msaa,fxaa   # per-pass GPU ms table from those runs (needs GPU_PROFILE=1)
tools/ab_shot.sh OUT_DIR main_street "ssr msaa" -- --start-x=70     # paused frame with/without each config: image diff vs noise floor
```

Debug game args (after `--`): `--level=ID`, `--deathmatch` (with `--level=ID`), `--autopilot`, `--human`, `--lazy` (never opens the
umbrella), `--run` (holds Hurry right down), `--start-x=M`, `--wet=N`, `--fps-log`, `--shots=t1,t2 --shot-dir=DIR`, `--save=ABS_PATH`
(read and write this save file instead of the player's own), `--auto-continue` (the score screen
presses Continue), `--trace=PATH` (autopilot writes a JSON-lines run trace), `--resume-checkpoint=N` (start the
street resumed from its checkpoint N), `--profile=OUT.json [--perf-off=a,b] [--perf-secs=N] [--perf-ab=DIR]`
(frame-time probe, `src/core/perf_probe.gd`; with no `--level` it times the title screen), `--fake-gpu-ms=N`
(the first-launch graphics check uses N instead of its measurement; pair with a fresh `--save=`),
`--small-screen` (the larger text a Steam Deck-sized screen gets; pair with `--resolution 1280x800`).

Gameplay numbers live in [`data/tunables.json`](data/tunables.json).

### Layout

```
src/core     autoloads: Tun (tunables), Inputs, Game (progression, save, scene flow)
src/player   walker controller, umbrella, placeholder character
src/level    level runner, street builder, features, traffic
src/hazards  side-street cars
src/fx       rain particles, painterly post filter, shaders
src/audio    level soundscape
src/ui       HUD, menus, city map, touch controls
levels/      fixed level layouts (JSON) + map graph (index.json)
assets/      character, building kit, props, materials, audio, fonts (see CREDITS.md)
tools/       level generator, Blender kit generators, audio generators, test tooling
```
