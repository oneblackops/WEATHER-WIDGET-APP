// Maps weather API data onto WeatherWidgetVM. No dependencies.
// Temperatures are always sent in °C; set `tempUnit` to "F" to display Fahrenheit.

export function wmoToMode(code, windKmh = 0) {
  if (code <= 3 && windKmh >= 40) return 'wind';
  if (code <= 1) return 'clear';
  if (code === 2) return 'partlyCloudy';
  if (code === 3) return 'cloudy';
  if (code === 45 || code === 48) return 'fog';
  if (code >= 51 && code <= 57) return 'drizzle';
  if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82)) return 'rain';
  if ((code >= 71 && code <= 77) || code === 85 || code === 86) return 'snow';
  if (code >= 95) return 'storm';
  return 'cloudy';
}

const KIND = {
  number: ['wmoCode', 'currentTemp', 'tempHigh', 'tempLow', 'precipChance', 'humidity', 'windSpeed', 'windDirectionDeg', 'daylightProgress',
    'rainIntensity', 'rainSpread', 'rainFlow', 'windSpeedNorm', 'cloudCoverage', 'lightningFrequency', 'glowIntensity', 'dropScale',
    'snowIntensity', 'snowSpread', 'snowFallSpeed', 'snowFlutter', 'snowFlakeSize', 'snowDrift', 'glassOpacity',
    'temp'],
  string: ['cityName', 'conditionLabel', 'forecastSummary', 'timestampLabel', 'sunriseTime', 'sunsetTime', 'daylightDuration', 'tempUnit', 'label'],
  boolean: ['isNight', 'useManualOverrides', 'showBackdrop'],
  enum: ['weatherMode', 'themeMode', 'widgetSize', 'mode'],
};
const kindOf = Object.fromEntries(Object.entries(KIND).flatMap(([kind, names]) => names.map((n) => [n, kind])));

/** Write any subset of properties. Unknown names throw, so typos surface early. */
export function setProps(vm, props) {
  for (const [name, value] of Object.entries(props)) {
    const kind = kindOf[name];
    const prop = kind && vm[kind](name);
    if (!prop) throw new Error(`WeatherWidgetVM has no property "${name}"`);
    if (value !== undefined && value !== null) prop.value = value;
  }
}

/** Update forecast slots in place, so a refresh animates instead of rebuilding. */
export function setForecast(vm, { hourly = [], daily = [] }) {
  const fill = (name, rows) => {
    const list = vm.list(name);
    for (let i = 0; i < Math.min(rows.length, list.length); i++) setProps(list.instanceAt(i), rows[i]);
  };
  fill('hourlyItems', hourly);
  fill('dailyItems', daily);
}

/** Fetch from Open-Meteo (free for non-commercial use, no key). */
export async function fetchOpenMeteo({ latitude, longitude, city }, signal) {
  const q = new URLSearchParams({
    latitude, longitude, timezone: 'auto', forecast_days: '7',
    current: 'temperature_2m,relative_humidity_2m,is_day,weather_code,wind_speed_10m,wind_direction_10m',
    hourly: 'temperature_2m,weather_code,precipitation_probability,is_day,wind_speed_10m',
    daily: 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,daylight_duration',
  });
  const res = await fetch(`https://api.open-meteo.com/v1/forecast?${q}`, { signal });
  if (!res.ok) throw new Error(`Open-Meteo answered ${res.status}`);
  return fromOpenMeteo(await res.json(), city);
}

/** Pure mapping, separate from the request so it can be tested or reused on a server. */
export function fromOpenMeteo(data, city) {
  const { current: c, hourly: h, daily: d } = data;
  // Times arrive as local wall-clock strings ("2026-01-31T14:00"). Read them as text, never through the viewer's time zone.
  const minutes = (iso) => +iso.slice(11, 13) * 60 + +iso.slice(14, 16);
  const weekday = (iso, style) => new Intl.DateTimeFormat('en', { weekday: style, timeZone: 'UTC' }).format(new Date(iso.slice(0, 10) + 'T00:00Z'));
  const clock = (iso) => { const m = minutes(iso), hh = Math.floor(m / 60); return `${hh % 12 || 12}:${String(m % 60).padStart(2, '0')} ${hh < 12 ? 'am' : 'pm'}`; };
  const hour = (iso) => { const hh = +iso.slice(11, 13); return `${hh % 12 || 12} ${hh < 12 ? 'AM' : 'PM'}`; };
  const rise = minutes(d.sunrise[0]), set = minutes(d.sunset[0]), now = minutes(c.time);
  const start = Math.max(0, h.time.findIndex((t) => t.slice(0, 13) === c.time.slice(0, 13)));
  const dayMin = Math.round(d.daylight_duration[0] / 60);
  return {
    props: {
      cityName: city, conditionLabel: '', forecastSummary: '',
      timestampLabel: `${weekday(c.time, 'long')}, ${c.time.slice(11, 16)}`,
      wmoCode: c.weather_code, weatherMode: wmoToMode(c.weather_code, c.wind_speed_10m), isNight: c.is_day === 0,
      currentTemp: c.temperature_2m, tempHigh: d.temperature_2m_max[0], tempLow: d.temperature_2m_min[0],
      precipChance: h.precipitation_probability[start] ?? 0, humidity: c.relative_humidity_2m,
      windSpeed: c.wind_speed_10m, windDirectionDeg: c.wind_direction_10m,
      sunriseTime: clock(d.sunrise[0]), sunsetTime: clock(d.sunset[0]),
      daylightDuration: `${Math.floor(dayMin / 60)} h ${dayMin % 60} m`,
      daylightProgress: Math.min(1, Math.max(0, (now - rise) / Math.max(1, set - rise))),
    },
    forecast: {
      hourly: Array.from({ length: 6 }, (_, i) => start + i).filter((i) => i < h.time.length).map((i) => ({
        label: hour(h.time[i]), mode: wmoToMode(h.weather_code[i], h.wind_speed_10m[i]), isNight: h.is_day[i] === 0,
        temp: h.temperature_2m[i], precipChance: h.precipitation_probability[i] ?? 0,
      })),
      daily: d.time.map((t, i) => ({
        label: i === 0 ? 'Today' : weekday(t, 'short'), mode: wmoToMode(d.weather_code[i]), isNight: false,
        precipChance: d.precipitation_probability_max[i] ?? 0, tempHigh: d.temperature_2m_max[i], tempLow: d.temperature_2m_min[i],
      })),
    },
  };
}
