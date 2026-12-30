-- WeatherEngine: turns API data (or the manual sliders) into smooth motion.
--
-- The state machine beside this script keys the `r...` inputs, one timeline per
-- weather mode, and blends between them. This script combines that recipe with
-- the live data, damps everything, and writes the results to `fx`, which the
-- artwork and particle layers read. It draws nothing.
local Modes = require('weather/WeatherModes')
local clamp, lerp, smooth = Modes.clamp, Modes.lerp, Modes.smooth

type Num = Property<number>
type Item = {
    mode: PropertyEnum?, isNight: Property<boolean>?, temp: Num?, precip: Num?, high: Num?, low: Num?,
    hover: Property<boolean>?, tapped: Property<boolean>?,
    lift: Num?, fill: Num?, dim: Num?,
    tempText: Property<string>?, highText: Property<string>?, lowText: Property<string>?,
    dwell: number, index: number, hourly: boolean,
}
type Engine = {
    rSun: Input<number>, rCloud: Input<number>, rDark: Input<number>, rRain: Input<number>,
    rSnow: Input<number>, rFog: Input<number>, rWind: Input<number>, rStorm: Input<number>,
    response: Input<number>,
    ready: boolean, first: boolean, t: number,
    n: { [string]: Num }, c: { [string]: Num }, s: { [string]: Property<string> }, b: { [string]: Property<boolean> },
    e: { [string]: PropertyEnum }, v: { [string]: number }, col: { [string]: Modes.RGBA },
    hourly: PropertyList?, daily: PropertyList?, hn: number, dn: number, items: { Item }, dirty: boolean,
    picked: Item?, pickedFor: number,
    drift: number, driftB: number, boltIn: number, boltAge: number, rumble: number, puffAge: number, gust: number, lastTap: number,
}

local ROOT_N = { 'wmoCode', 'currentTemp', 'tempHigh', 'tempLow', 'precipChance', 'humidity', 'windSpeed', 'windDirectionDeg',
    'daylightProgress', 'rainIntensity', 'rainSpread', 'rainFlow', 'windSpeedNorm', 'cloudCoverage', 'lightningFrequency',
    'glowIntensity', 'dropScale', 'snowIntensity', 'snowSpread', 'snowFallSpeed', 'snowFlutter', 'snowFlakeSize', 'snowDrift', 'glassOpacity' }
local FX_N = { 'sun', 'moon', 'cloudA', 'cloudB', 'cloudX', 'cloudY', 'cloudBX', 'cloudBY', 'cloudScale', 'skyX', 'skyY', 'skyScale',
    'rain', 'spread', 'flow', 'wind', 'snow', 'fog', 'stars', 'flash', 'bolt', 'glow', 'px', 'py', 'specX', 'specY', 'burst', 'tap',
    'solarX', 'solarY', 'rayScale', 'bleed', 'backdrop', 'ptrX', 'ptrY', 'glowX', 'glowY',
    'snowSpread', 'snowFall', 'snowFlutter', 'snowSize', 'snowDrift', 'dropScale', 'solarTrim' }
local FX_C = { 'glowColor', 'cloudTop', 'cloudMid', 'cloudBot', 'rainColor', 'snowColor', 'amb0', 'amb1', 'amb2', 'amb3',
    'text1', 'text2', 'cardA', 'cardB', 'rim', 'pill', 'pillHi', 'track' }
local FX_S = { 'tempText', 'highText', 'lowText', 'rainText', 'humText', 'windText', 'condUpper', 'headline', 'summary' }

local function val(self: Engine, k: string, d: number): number
    local p = self.n[k]
    return if p then p.value else d
end
local function setN(self: Engine, k: string, v: number)
    local p = self.n[k]
    if p and math.abs(p.value - v) > 0.0001 then p.value = v end
end
local function setS(self: Engine, k: string, v: string)
    local p = self.s[k]
    if p and p.value ~= v then p.value = v end
end
local function str(self: Engine, k: string): string
    local p = self.s[k]
    return if p then p.value else ''
end
local function flag(self: Engine, k: string): boolean
    local p = self.b[k]
    return if p then p.value else false
end
local function put(p: Num?, v: number)
    if p and math.abs(p.value - v) > 0.0005 then p.value = v end
end
local function putS(p: Property<string>?, v: string)
    if p and p.value ~= v then p.value = v end
end

-- Frame-rate independent smoothing: a slider drag or an API refresh never snaps.
local function damp(self: Engine, k: string, target: number, rate: number, dt: number): number
    local cur = self.v[k]
    if cur == nil or self.first then cur = target end
    local nxt = cur + (target - cur) * (1 - math.exp(-rate * dt))
    self.v[k] = nxt
    return nxt
end
local function dampC(self: Engine, k: string, target: Modes.RGBA, rate: number, dt: number)
    local cur = self.col[k]
    if cur == nil or self.first then cur = target end
    local nxt = Modes.mix(cur, target, 1 - math.exp(-rate * dt))
    self.col[k] = nxt
    local p = self.c[k]
    if p then
        local packed = Modes.pack(nxt)
        if p.value ~= packed then p.value = packed end
    end
end

local function cache(self: Engine, list: PropertyList?, hourly: boolean)
    if list == nil then return end
    for i = 1, list.length do
        local vm = list[i]
        table.insert(self.items, {
            mode = vm:getEnum('mode'), isNight = vm:getBoolean('isNight'), temp = vm:getNumber('temp'),
            precip = vm:getNumber('precipChance'), high = vm:getNumber('tempHigh'), low = vm:getNumber('tempLow'),
            hover = vm:getBoolean('hover'), tapped = vm:getBoolean('tapped'),
            lift = vm:getNumber('lift'), fill = vm:getNumber('fill'), dim = vm:getNumber('dim'),
            tempText = vm:getString('tempText'), highText = vm:getString('highText'), lowText = vm:getString('lowText'),
            dwell = 0, index = i, hourly = hourly,
        })
    end
end

function init(self: Engine, context: Context): boolean
    local vm = context:viewModel()
    if vm == nil then return true end
    local fxp = vm:getViewModel('fx')
    if fxp == nil then return true end
    local fx = fxp.value
    for _, k in ROOT_N do local p = vm:getNumber(k); if p then self.n['in_' .. k] = p end end
    for _, k in FX_N do local p = fx:getNumber(k); if p then self.n[k] = p end end
    for _, k in FX_C do local p = fx:getColor(k); if p then self.c[k] = p end end
    for _, k in FX_S do local p = fx:getString(k); if p then self.s[k] = p end end
    for _, k in { 'conditionLabel', 'forecastSummary', 'tempUnit' } do local p = vm:getString(k); if p then self.s['in_' .. k] = p end end
    for _, k in { 'isNight', 'useManualOverrides', 'showBackdrop' } do local p = vm:getBoolean(k); if p then self.b[k] = p end end
    for _, k in { 'weatherMode', 'themeMode' } do local p = vm:getEnum(k); if p then self.e[k] = p end end
    local m = fx:getEnum('mode')
    if m then self.e.mode = m end
    self.hourly = vm:getList('hourlyItems')
    self.daily = vm:getList('dailyItems')
    if self.hourly then self.hourly:addListener(function() self.dirty = true end) end
    if self.daily then self.daily:addListener(function() self.dirty = true end) end
    self.ready = true
    return true
end

local function degrees(celsius: number, unit: string): string
    local v = if unit == 'F' then celsius * 1.8 + 32 else celsius
    local r = math.floor(v + 0.5)
    return string.format('%d°', if r == 0 then 0 else r)
end

function advance(self: Engine, seconds: number): boolean
    if not self.ready then return true end
    local dt = clamp(seconds, 0, 0.05) -- clamped so a dropped frame never explodes the motion
    self.t += dt
    local t = self.t
    local function inp(k: string, d: number): number return val(self, 'in_' .. k, d) end
    local k = math.max(0.1, self.response)

    ---------------------------------------------------------------- forecast slots
    local hn = if self.hourly then self.hourly.length else 0
    local dn = if self.daily then self.daily.length else 0
    if self.dirty or hn ~= self.hn or dn ~= self.dn then
        self.items = {}
        self.picked = nil
        cache(self, self.hourly, true)
        cache(self, self.daily, false)
        self.hn, self.dn, self.dirty = hn, dn, false
    end
    local hovered: Item? = nil
    self.pickedFor -= dt
    if self.pickedFor <= 0 then self.picked = nil end
    for _, it in self.items do
        if it.hover and it.hover.value then
            it.dwell += dt
            if it.dwell > 0.4 then hovered = it end
        else
            it.dwell = 0
        end
        if it.tapped and it.tapped.value then
            it.tapped.value = false
            if self.picked == it then self.picked = nil; it.dwell = -2 else self.picked, self.pickedFor = it, 5 end
        end
    end
    local show: Item? = self.picked or hovered

    ---------------------------------------------------------------- what to show now
    local modeP, themeP = self.e.weatherMode, self.e.themeMode
    local mode = if modeP then modeP.value else 'clear'
    local wmo = inp('wmoCode', -1)
    if wmo >= 0 then mode = Modes.fromWmo(wmo, inp('windSpeed', 0)) end
    local night = flag(self, 'isNight')
    local precip = inp('precipChance', 0)
    local temp, high, low = inp('currentTemp', 0), inp('tempHigh', 0), inp('tempLow', 0)
    if show then
        if show.mode then mode = show.mode.value end
        if show.isNight then night = show.isNight.value end
        if show.precip then precip = show.precip.value end
        if show.hourly then
            if show.temp then temp = show.temp.value end
        elseif show.high and show.low then
            temp, high, low = show.high.value, show.high.value, show.low.value
        end
    end
    if self.e.mode and self.e.mode.value ~= mode then self.e.mode.value = mode end
    local look = Modes.looks[mode] or Modes.looks.clear
    local p = clamp(precip / 100, 0, 1)
    local manual = flag(self, 'useManualOverrides')
    local windy = clamp(inp('windSpeed', 0) / 70, 0, 1)

    ---------------------------------------------------------------- derived or manual controls
    local wet = clamp(self.rRain * 5, 0, 1)
    local snowy = clamp(self.rSnow * 4, 0, 1)
    -- Meteorological degrees say where wind comes FROM, so flip it for travel.
    local dir = -math.sin(math.rad(inp('windDirectionDeg', 270)))
    local rain: number = 0
    local spread: number = 0
    local flow: number = 0
    local wind: number = 0
    local cover: number = 0
    local bolts: number = 0
    local glow: number = 0
    local snow: number = 0
    local snowSpread: number = 0
    local snowDrift: number = 0
    if manual then
        rain = inp('rainIntensity', 0) * wet
        spread = inp('rainSpread', 0.3)
        flow = inp('rainFlow', 0)
        wind = inp('windSpeedNorm', 0)
        cover = inp('cloudCoverage', 0.5)
        bolts = inp('lightningFrequency', 0) * clamp(self.rStorm * 2, 0, 1)
        glow = inp('glowIntensity', 0.7)
        snow = inp('snowIntensity', 0) * snowy
        snowSpread = inp('snowSpread', 0.5)
        snowDrift = inp('snowDrift', 0)
    else
        rain = clamp(self.rRain * (0.6 + 0.6 * p), 0, 1)
        spread = clamp(0.08 + 0.2 * rain + 0.6 * self.rStorm, 0, 1) -- rain stays under the cloud, storms fill the card
        wind = clamp(math.max(windy, self.rWind), 0, 1)
        flow = clamp(dir * windy * 1.4, -1, 1)
        if self.rStorm > 0.05 then flow = lerp(flow, (if dir < 0 then -1 else 1) * math.max(0.42, math.abs(flow)), self.rStorm) end
        cover = self.rCloud
        bolts = self.rStorm * (0.35 + 0.4 * p)
        glow = 0.75
        snow = clamp(self.rSnow * (0.55 + 0.6 * p), 0, 1)
        snowSpread = clamp(0.14 + 0.16 * snow, 0, 1)
        snowDrift = clamp(dir * windy * 1.2, -1, 1)
    end

    ---------------------------------------------------------------- hero tap reactions
    local tap = val(self, 'tap', 0)
    if tap ~= self.lastTap then
        self.lastTap = tap
        self.puffAge = 0
        if mode == 'storm' then
            self.boltIn = 0
        elseif Modes.isWet(mode) then
            setN(self, 'burst', val(self, 'burst', 0) + 1)
        elseif mode ~= 'clear' then
            self.gust = 1
        end
    end
    self.puffAge += dt
    self.gust *= math.exp(-1.6 * dt)
    local puff = math.sin(self.puffAge * 13) * math.exp(-self.puffAge * 4.5)

    rain = damp(self, 'rain', rain, 3 * k, dt)
    spread = damp(self, 'spread', spread, 4 * k, dt)
    flow = damp(self, 'flow', clamp(flow + self.gust * 0.35, -1, 1), 4 * k, dt)
    wind = damp(self, 'wind', clamp(wind + self.gust * 0.7, 0, 1), 3 * k, dt)
    cover = damp(self, 'cover', cover, 3 * k, dt)
    glow = damp(self, 'glow', glow, 4 * k, dt)
    setN(self, 'rain', rain); setN(self, 'spread', spread); setN(self, 'flow', flow); setN(self, 'wind', wind)
    setN(self, 'fog', damp(self, 'fog', self.rFog, 4 * k, dt))
    setN(self, 'snow', damp(self, 'snow', snow, 3 * k, dt))
    setN(self, 'snowSpread', damp(self, 'snowSpread', snowSpread, 4 * k, dt))
    setN(self, 'snowDrift', damp(self, 'snowDrift', snowDrift, 3 * k, dt))
    setN(self, 'snowFall', damp(self, 'snowFall', if manual then inp('snowFallSpeed', 0.4) else 0.35 + 0.25 * snow, 4 * k, dt))
    setN(self, 'snowFlutter', damp(self, 'snowFlutter', if manual then inp('snowFlutter', 0.5) else 0.55, 4 * k, dt))
    setN(self, 'snowSize', damp(self, 'snowSize', if manual then inp('snowFlakeSize', 1) else 1, 4 * k, dt))
    setN(self, 'dropScale', damp(self, 'dropScale', inp('dropScale', 1), 4 * k, dt))

    ---------------------------------------------------------------- lightning: one soft double flash, never a strobe
    self.boltAge += dt
    if bolts > 0.02 or self.boltIn == 0 then
        self.boltIn -= dt
        if self.boltIn <= 0 and self.boltAge > 1.6 then
            self.boltAge = 0
            self.boltIn = lerp(9, 2.6, clamp(bolts, 0, 1)) * (0.65 + 0.7 * math.random())
        end
    else
        self.boltIn = 1.2
    end
    local a = self.boltAge
    local flash = 0
    if a < 0.07 then flash = a / 0.07
    elseif a < 0.17 then flash = lerp(1, 0.22, (a - 0.07) / 0.1)
    elseif a < 0.24 then flash = lerp(0.22, 0.85, (a - 0.17) / 0.07)
    elseif a < 1.4 then flash = 0.85 * math.exp(-(a - 0.24) * 5.5) end
    flash *= 0.55 + 0.45 * clamp(bolts, 0, 1)
    self.rumble = if a < 1.4 then math.exp(-a * 3) else 0
    setN(self, 'flash', flash)
    setN(self, 'bolt', damp(self, 'boltBase', clamp(self.rStorm * 1.2, 0, 1) * 0.34, 5 * k, dt) + flash * 0.66)

    ---------------------------------------------------------------- pointer parallax
    local px = damp(self, 'px', val(self, 'ptrX', 0), 7, dt)
    local py = damp(self, 'py', val(self, 'ptrY', 0), 7, dt)
    setN(self, 'px', px); setN(self, 'py', py)
    setN(self, 'specX', px * 0.5 + 0.5); setN(self, 'specY', py * 0.5 + 0.5)

    ---------------------------------------------------------------- hero layers
    self.drift += dt * (0.35 + 1.5 * wind)
    self.driftB += dt * (0.22 + 1.1 * wind)
    local shake = math.sin(t * 47) * 1.8 * self.rumble
    setN(self, 'cloudX', 186 + math.sin(self.drift) * (5 + 13 * wind) + flow * 8 + px * 9 + shake)
    setN(self, 'cloudY', 208 + math.sin(self.drift * 0.7 + 1) * 3 + py * 6)
    setN(self, 'cloudBX', 278 + math.sin(self.driftB + 2) * (9 + 20 * wind) + flow * 5 + px * 4 - shake)
    setN(self, 'cloudBY', 158 + math.sin(self.driftB * 0.8) * 3 + py * 3)
    setN(self, 'cloudScale', (0.86 + 0.18 * cover) * (1 + 0.045 * puff))
    setN(self, 'cloudA', smooth(0.02, 0.34, cover))
    setN(self, 'cloudB', smooth(0.42, 0.9, cover))
    local beside = smooth(0.02, 0.4, cover)
    local dayT = damp(self, 'night', if night then 1 else 0, 3.5 * k, dt)
    setN(self, 'skyX', lerp(200, lerp(254, 262, dayT), beside) - px * 7)
    setN(self, 'skyY', lerp(182, lerp(138, 108, dayT), beside) - py * 5) -- the crescent sits higher so the cloud never hides it
    setN(self, 'skyScale', lerp(1.3, 1.06, beside) * (1 + 0.012 * math.sin(t * 1.1)) * (1 + (if mode == 'clear' then 0.09 else 0) * puff))
    setN(self, 'rayScale', 1 + 0.045 * math.sin(t * 1.6) + 0.12 * puff)
    local sky = damp(self, 'sky', self.rSun, 4 * k, dt)
    setN(self, 'sun', sky * smooth(0.5, 0, dayT) + 0)
    setN(self, 'moon', sky * smooth(0.5, 1, dayT))
    setN(self, 'stars', damp(self, 'stars', (if night then 1 else 0) * clamp(1 - self.rCloud * 0.75 - self.rFog, 0, 1), 3 * k, dt))
    setN(self, 'bleed', sky * beside * (1 - dayT))
    setN(self, 'glow', glow)
    setN(self, 'glowX', 200 - px * 12); setN(self, 'glowY', 205 - py * 9)
    setN(self, 'backdrop', damp(self, 'backdrop', if flag(self, 'showBackdrop') then 1 else 0, 6, dt))

    ---------------------------------------------------------------- sun track (size L)
    local day = damp(self, 'day', clamp(inp('daylightProgress', 0), 0, 1), 3, dt)
    setN(self, 'solarX', day); setN(self, 'solarY', -4 * day * (1 - day)); setN(self, 'solarTrim', day)

    ---------------------------------------------------------------- colour
    local theme = if themeP then themeP.value else 'auto'
    local dark = damp(self, 'theme', if theme == 'dark' or (theme == 'auto' and night) then 1 else 0, 5, dt)
    local glass = clamp(inp('glassOpacity', 0.55), 0, 1)
    local L, D = Modes.light, Modes.dark
    local function two(x: number, y: number): Modes.RGBA return Modes.mix(Modes.rgba(x), Modes.rgba(y), dark) end
    local cr = 60 -- already smoothed by `dark`
    dampC(self, 'text1', two(L.text1, D.text1), cr, dt)
    dampC(self, 'text2', two(L.text2, D.text2), cr, dt)
    local ca, cb = two(L.cardA, D.cardA), two(L.cardB, D.cardB)
    ca[4] = 255 * clamp(glass * lerp(1.12, 1, dark), 0, 1)
    cb[4] = 255 * clamp(glass * lerp(0.82, 1.25, dark), 0, 1)
    dampC(self, 'cardA', ca, cr, dt); dampC(self, 'cardB', cb, cr, dt)
    dampC(self, 'rim', two(L.rim, D.rim), cr, dt)
    dampC(self, 'pill', two(L.pill, D.pill), cr, dt)
    dampC(self, 'pillHi', two(L.pillHi, D.pillHi), cr, dt)
    dampC(self, 'track', two(L.track, D.track), cr, dt)
    dampC(self, 'rainColor', two(L.rain, D.rain), cr, dt)
    dampC(self, 'snowColor', two(L.snow, D.snow), cr, dt)
    local gloom = damp(self, 'gloom', clamp(self.rDark + (if manual then rain * 0.35 else 0), 0, 1), 3 * k, dt)
    local lit = flash * 0.7
    local white = Modes.rgba(0xFFF1EEFF)
    dampC(self, 'cloudTop', Modes.mix(Modes.mix(two(L.cloudTop, D.cloudTop), Modes.rgba(0xFFAAB4C4), gloom), white, lit), cr, dt)
    dampC(self, 'cloudMid', Modes.mix(Modes.mix(two(L.cloudMid, D.cloudMid), Modes.rgba(0xFF76849B), gloom), white, lit), cr, dt)
    dampC(self, 'cloudBot', Modes.mix(Modes.mix(two(L.cloudBot, D.cloudBot), Modes.rgba(0xFF46526A), gloom), white, lit * 0.8), cr, dt)
    local g = Modes.rgba(look.glow)
    if night and (mode == 'clear' or mode == 'partlyCloudy') then g = Modes.rgba(0xFF7F97F5) end
    dampC(self, 'glowColor', g, 3 * k, dt)
    for i = 1, 4 do
        local c = Modes.rgba(look.amb[i])
        if night then
            c = if mode == 'clear' or mode == 'partlyCloudy' then Modes.rgba(Modes.clearNight[i]) else Modes.mix(Modes.rgba(Modes.navy), c, 0.3)
        end
        dampC(self, 'amb' .. (i - 1), Modes.mix(c, white, flash * 0.12), 2.4 * k, dt)
    end

    ---------------------------------------------------------------- numbers and copy
    local unit = str(self, 'in_tempUnit')
    local shown = damp(self, 'temp', temp, 5, dt)
    setS(self, 'tempText', degrees(shown, unit))
    setS(self, 'highText', degrees(damp(self, 'high', high, 5, dt), unit))
    setS(self, 'lowText', degrees(damp(self, 'low', low, 5, dt), unit))
    setS(self, 'rainText', string.format('%d%%', math.floor(damp(self, 'precip', precip, 5, dt) + 0.5)))
    setS(self, 'humText', string.format('%d%%', math.floor(damp(self, 'hum', inp('humidity', 0), 5, dt) + 0.5)))
    setS(self, 'windText', string.format('%d km/h', math.floor(damp(self, 'kmh', inp('windSpeed', 0), 5, dt) + 0.5)))
    local label = str(self, 'in_conditionLabel')
    if label == '' or show then
        label = look.label
        if mode == 'clear' and night then label = 'Clear' end
    end
    setS(self, 'condUpper', string.upper(label))
    setS(self, 'headline', label .. ' ' .. degrees(shown, unit) .. (if unit == 'F' then 'F' else 'C'))
    local summary = str(self, 'in_forecastSummary')
    if summary == '' or show then
        summary = look.summary
        if mode == 'clear' and night then summary = 'Clear skies through the night' end
    end
    setS(self, 'summary', summary)

    ---------------------------------------------------------------- per-slot lift, liquid level and text
    for i, it in self.items do
        local key = 'i' .. i
        local on = (it.hover ~= nil and it.hover.value) or self.picked == it
        put(it.lift, damp(self, key .. 'l', if on then 1 else 0, 12, dt))
        local im = if it.mode then it.mode.value else 'clear'
        local level = if Modes.isWet(im) and it.precip then clamp(it.precip.value / 100, 0, 1) else 0
        if manual and level > 0 then level = clamp(level * (0.55 + 0.7 * inp('rainIntensity', 0.5)), 0, 1) end
        put(it.fill, damp(self, key .. 'f', level, 3, dt))
        put(it.dim, if it.hourly and it.index > 4 then lerp(if it.index == 5 then 0.75 else 0.38, 1, self.v[key .. 'l'] or 0) else 1)
        if it.temp then putS(it.tempText, degrees(it.temp.value, unit)) end
        if it.high then putS(it.highText, degrees(it.high.value, unit)) end
        if it.low then putS(it.lowText, degrees(it.low.value, unit)) end
    end
    self.first = false
    return true
end

return function(): Node<Engine>
    return {
        rSun = 1, rCloud = 0, rDark = 0, rRain = 0, rSnow = 0, rFog = 0, rWind = 0, rStorm = 0, response = 1,
        ready = false, first = true, t = 0, n = {}, c = {}, s = {}, b = {}, e = {}, v = {}, col = {},
        hourly = nil, daily = nil, hn = -1, dn = -1, items = {}, dirty = true, picked = nil, pickedFor = 0,
        drift = 0, driftB = 0, boltIn = 1.2, boltAge = 10, rumble = 0, puffAge = 10, gust = 0, lastTap = 0,
        init = init, advance = advance,
    }
end
