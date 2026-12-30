-- Shared look-up tables: WMO codes, copy, palettes and icon recipes.
-- One source of truth for the engine, the particles and the mini icons.
local M = {}

export type RGBA = { number }
export type Look = { amb: { number }, glow: number, label: string, summary: string }

M.order = { 'clear', 'partlyCloudy', 'cloudy', 'drizzle', 'rain', 'storm', 'wind', 'fog', 'snow' }

M.looks = {
    clear = { amb = { 0xFFE6E8EF, 0xFFF7DD86, 0xFFF6C3A2, 0xFFB4D6F2 }, glow = 0xFFFFC247, label = 'Sunny', summary = 'Clear skies for the rest of the day' },
    partlyCloudy = { amb = { 0xFFE4E5EA, 0xFFF3E29B, 0xFFF1CDB4, 0xFFBAD6EC }, glow = 0xFFA9CFF6, label = 'Partly cloudy', summary = 'A calm mix of sun and clouds' },
    cloudy = { amb = { 0xFFD6DBE3, 0xFFB9C4D2, 0xFFE2E6EC, 0xFFA7B5C6 }, glow = 0xFFB4C4D8, label = 'Cloudy', summary = 'Overcast through the evening' },
    drizzle = { amb = { 0xFFCFDAE3, 0xFFA5C0D6, 0xFFDDE7EC, 0xFF96B2CB }, glow = 0xFF8FC0EA, label = 'Light drizzle', summary = 'A light drizzle for the next hour' },
    rain = { amb = { 0xFFB6C4D3, 0xFF7D9CBC, 0xFFC4D2DE, 0xFF6785A6 }, glow = 0xFF6BA8E4, label = 'Rainy', summary = 'Rain is expected in the next hour' },
    storm = { amb = { 0xFF7C849B, 0xFF4A5478, 0xFF9A90B8, 0xFF3A4364 }, glow = 0xFF8883E6, label = 'Thunderstorm', summary = 'Thunderstorms nearby, stay indoors' },
    wind = { amb = { 0xFFD5E3E5, 0xFF9FCBCB, 0xFFECF0E4, 0xFFB2C9DC }, glow = 0xFF92D5D2, label = 'Windy', summary = 'Strong gusts through the afternoon' },
    fog = { amb = { 0xFFDADCDE, 0xFFC4C8CD, 0xFFEAE7E2, 0xFFB8BEC6 }, glow = 0xFFCBD1D9, label = 'Foggy', summary = 'Low visibility until late morning' },
    snow = { amb = { 0xFFE0EAF5, 0xFFB9D5F2, 0xFFF3F6FB, 0xFFCBCDEE }, glow = 0xFFB4DAFF, label = 'Snow', summary = 'Light snow settling this evening' },
} :: { [string]: Look }

M.clearNight = { 0xFF111836, 0xFF33448C, 0xFF4A3478, 0xFF123052 }
M.navy = 0xFF0C1126

export type Theme = {
    text1: number, text2: number, cardA: number, cardB: number, rim: number,
    pill: number, pillHi: number, track: number,
    cloudTop: number, cloudMid: number, cloudBot: number, rain: number, snow: number,
}

M.light = {
    text1 = 0xFF0C0D12, text2 = 0xFF5E636D, cardA = 0xFFFFFFFF, cardB = 0xFFEFF2F7, rim = 0xF2FFFFFF,
    pill = 0x3DFFFFFF, pillHi = 0x99FFFFFF, track = 0x40101828,
    cloudTop = 0xFFFFFFFF, cloudMid = 0xFFCBE5FC, cloudBot = 0xFF86BDF3, rain = 0xFF4C9FEA, snow = 0xFF7DB6EE,
} :: Theme
M.dark = {
    text1 = 0xFFF6F7FA, text2 = 0xFFB4B9C4, cardA = 0xFF24272D, cardB = 0xFF0B0C10, rim = 0x40FFFFFF,
    pill = 0x12FFFFFF, pillHi = 0x2BFFFFFF, track = 0x47FFFFFF,
    cloudTop = 0xFFFFFFFF, cloudMid = 0xFFDDE1E8, cloudBot = 0xFF9198A6, rain = 0xFF8CC6FF, snow = 0xFFF4FAFF,
} :: Theme

function M.rgba(v: number): RGBA
    return { bit32.extract(v, 16, 8), bit32.extract(v, 8, 8), bit32.extract(v, 0, 8), bit32.extract(v, 24, 8) }
end

function M.mix(a: RGBA, b: RGBA, t: number): RGBA
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, a[4] + (b[4] - a[4]) * t }
end

function M.pack(c: RGBA): number
    return Color.rgba(math.floor(c[1] + 0.5), math.floor(c[2] + 0.5), math.floor(c[3] + 0.5), math.floor(c[4] + 0.5))
end

function M.clamp(v: number, lo: number, hi: number): number
    return math.max(lo, math.min(hi, v))
end

function M.lerp(a: number, b: number, t: number): number
    return a + (b - a) * t
end

function M.smooth(lo: number, hi: number, v: number): number
    local t = M.clamp((v - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)
end

-- Standard WMO weather interpretation codes -> weatherMode.
function M.fromWmo(code: number, windKmh: number): string
    if code <= 3 and windKmh >= 40 then return 'wind' end
    if code <= 1 then return 'clear' end
    if code == 2 then return 'partlyCloudy' end
    if code == 3 then return 'cloudy' end
    if code == 45 or code == 48 then return 'fog' end
    if code >= 51 and code <= 57 then return 'drizzle' end
    if (code >= 61 and code <= 67) or (code >= 80 and code <= 82) then return 'rain' end
    if (code >= 71 and code <= 77) or code == 85 or code == 86 then return 'snow' end
    if code >= 95 then return 'storm' end
    return 'cloudy'
end

function M.isWet(mode: string): boolean
    return mode == 'rain' or mode == 'drizzle' or mode == 'storm' or mode == 'snow'
end

-- Mini icon recipe, indexed by the weatherMode enum order.
-- sky = sun/moon opacity, skyX/skyY/skyS = its offset and scale.
M.icon = {
    sky = { 1, 1, 0, 0, 0, 0, 0, 0, 0 },
    skyX = { 0, 11, 11, 11, 11, 11, 11, 11, 11 },
    skyY = { 0, -8, -8, -8, -8, -8, -8, -8, -8 },
    skyS = { 1, 0.86, 0.86, 0.86, 0.86, 0.86, 0.86, 0.86, 0.86 },
    cloud = { 0, 1, 1, 1, 1, 1, 0.9, 0.9, 1 },
    dark = { 0, 0, 0.25, 0.15, 0.4, 0.8, 0.1, 0.2, 0 },
    drops = { 0, 0, 0, 0.7, 1, 1, 0, 0, 0 },
    flakes = { 0, 0, 0, 0, 0, 0, 0, 0, 1 },
    bolt = { 0, 0, 0, 0, 0, 1, 0, 0, 0 },
    fog = { 0, 0, 0, 0, 0, 0, 0, 1, 0 },
    wind = { 0, 0, 0, 0, 0, 0, 1, 0, 0 },
} :: { [string]: { number } }

return M
