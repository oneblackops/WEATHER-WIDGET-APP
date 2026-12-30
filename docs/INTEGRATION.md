# Weather Widget integration

## Artboards

State machine for all three: `State Machine 1`. View model: `WeatherWidgetVM`, instance `Default`.

| Size | Artboard | Artboard size | Glass card inside it (x, y, w, h, radius) |
|---|---|---|---|
| S | `Weather Widget S` | 480 x 480 | 60, 54, 360, 372, 46 |
| M | `Weather Widget M` | 820 x 460 | 70, 66, 680, 316, 52 |
| L | `Weather Widget L` | 640 x 580 | 62, 56, 516, 458, 46 |

## Glass over your own background

Rive cannot blur what sits behind its canvas. The widget draws its own pre-blurred backdrop by default. To show your page through the glass, set `showBackdrop` to `false` and put a blurred element behind the canvas at the card position above. `web/index.html` does this:

```css
.glass { backdrop-filter: blur(28px) saturate(1.5); border-radius: 46px; }
```

## Weather data

| Property | Type | Notes |
|---|---|---|
| `cityName`, `timestampLabel` | string | |
| `conditionLabel`, `forecastSummary` | string | Empty means automatic text for the condition |
| `sunriseTime`, `sunsetTime`, `daylightDuration` | string | Shown as given |
| `weatherMode` | enum | `clear` `partlyCloudy` `cloudy` `drizzle` `rain` `storm` `wind` `fog` `snow` |
| `wmoCode` | number | 0 or more overrides `weatherMode`; `-1` turns it off |
| `isNight` | boolean | Moon, stars and night colours |
| `themeMode` | enum | `auto` (dark at night) `light` `dark` |
| `currentTemp`, `tempHigh`, `tempLow` | number | Always °C |
| `tempUnit` | string | `C` or `F`, display only |
| `precipChance`, `humidity` | number | 0 to 100 |
| `windSpeed` | number | km/h |
| `windDirectionDeg` | number | Where the wind comes from, 0 to 360 |
| `daylightProgress` | number | 0 sunrise, 1 sunset |
| `hourlyItems` | list of `ForecastItemVM` | 6 slots, size S |
| `dailyItems` | list of `ForecastItemVM` | 7 slots; size M shows 6 |

`ForecastItemVM`: `label` string, `mode` enum, `isNight` boolean, `temp` (hourly), `tempHigh` and `tempLow` (daily), `precipChance` 0 to 100. The other fields, and everything under `fx`, are written by the widget. Do not set them.

## Manual controls

Used only while `useManualOverrides` is `true`, except `dropScale` and `glassOpacity`, which always apply.

| Property | Range | Effect |
|---|---|---|
| `rainIntensity` | 0 to 1 | Amount, speed and streak length. Rain modes only |
| `rainSpread` | 0 to 1 | Up to 0.3 stays under the cloud, 1 covers the card |
| `rainFlow` | -1 to 1 | Slant, left to right |
| `dropScale` | 0.5 to 2 | |
| `snowIntensity` | 0 to 1 | Number of flakes. Snow mode only |
| `snowSpread` | 0 to 1 | As `rainSpread` |
| `snowFallSpeed` | 0 to 1 | |
| `snowFlutter` | 0 to 1 | Sway, lift and tumble |
| `snowFlakeSize` | 0.5 to 2 | |
| `snowDrift` | -1 to 1 | Sideways push |
| `windSpeedNorm` | 0 to 1 | Cloud drift, gusts, wind ribbons |
| `cloudCoverage` | 0 to 1 | |
| `lightningFrequency` | 0 to 1 | Storm mode only |
| `glowIntensity` | 0 to 1 | Colour haze behind the hero |
| `glassOpacity` | 0 to 1 | |

## WMO codes

| Code | Mode |
|---|---|
| 0, 1 | `clear` |
| 2 | `partlyCloudy` |
| 3 | `cloudy` |
| 45, 48 | `fog` |
| 51 to 57 | `drizzle` |
| 61 to 67, 80 to 82 | `rain` |
| 71 to 77, 85, 86 | `snow` |
| 95 and up | `storm` |
| 0 to 3 with wind of 40 km/h or more | `wind` |

## Web adapter

`web/weather-adapter.js` has no dependencies.

```js
import { Rive } from '@rive-app/webgl2'; // tested with 2.61.0
import { setProps, setForecast, fetchOpenMeteo } from './weather-adapter.js';

const rive = new Rive({
  canvas, src: '/weather-widget.riv', artboard: 'Weather Widget M',
  stateMachine: 'State Machine 1', autoplay: true, autoBind: true,
  onLoad: async () => {
    rive.resizeDrawingSurfaceToCanvas();
    const vm = rive.viewModelInstance;
    const { props, forecast } = await fetchOpenMeteo({ latitude: 37.77, longitude: -122.42, city: 'San Francisco' });
    setProps(vm, props);
    setForecast(vm, forecast);
  },
});
```

Update the existing list items instead of replacing them, so numbers count and water levels rise. Open-Meteo is free without a key for non-commercial use only.

## Editing and building

- Weather recipes: the nine timelines in the `Weather Brain` artboard.
- Colours, copy and WMO mapping: `weather/WeatherModes.luau`.
- Particle shapes: the `Weather Sprites` artboard. Keep "Export name" on for `DropSprite` and `FlakeSprite`, or particles disappear in published files.
- `rive .` opens the Weather Lab. `rive . --publish` writes the signed `.riv`; copy it to `web/`.
- Harness: `npx serve web`, then open the address it prints.
