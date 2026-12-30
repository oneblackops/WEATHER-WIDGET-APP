# Asset audit

Source: Rive file "WEATHER WIDGET", pulled with the CLI. `scene.rml` is unchanged; all new work is in `weather/`.

## Reused

| Existing asset | Used for |
|---|---|
| Cloud outline (RAINY, SNOW, THUNDER) | Front and back hero clouds, every forecast icon |
| Teardrop (RAINY) | Every raindrop, stretched into a streak as intensity rises |
| Detailed snowflake (SNOW) | Every foreground flake |
| Bolt (THUNDER) | Hero lightning and storm icon |
| Sun disc and ray layout (SUN) | Hero sun, rebuilt with 8 rounded rays |
| Inner white feather edge (main widget card) | The glass edge on all three cards |
| Clipped light bleed (THUNDER) | Sunlight showing through the cloud |
| Inter | All text |

## Upgraded

| Was | Now |
|---|---|
| Rain: 13 drops on a rigid loop with a visible jump | Pooled particles with depth, wind, splashes and pointer deflection |
| Snow: 12 flakes falling in straight lines | Terminal velocity by size, two-wave sway, lift, spin and tumble |
| Lightning: 126 colour keys, close to a strobe | One soft double flash at most every 1.6 s |
| Sun rays: full turn every 3 s | Slow drift with a gentle pulse |
| One separate rig per condition, swapped | One scene with blended layers |

## New

Moon, stars, fog, wind ribbons, ambient backdrop, glass cards, forecast slots, liquid fill, sun track, chevrons, data model, scripts, lab.

## Problems found in the original, left as they were

- The main widget's state machine has an unconditional "Any State" transition, so it logs "exceeded max iterations in layer" every frame.
- `Location` exists in its view model but is not bound to the text.
- `ball room.jpeg` is not used and is left out of exports.
