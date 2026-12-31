-- WeatherParticles: pooled rain, snow, fog, wind and stars.
--
-- Placed twice in every card: plane 0 sits behind the hero artwork, plane 1 in
-- front. It reads the smoothed controls from `fx`. The raindrop and snowflake
-- silhouettes come from the `Weather Sprites` artboard, so redrawing them there
-- changes every particle.
local Modes = require('weather/WeatherModes')
local clamp, lerp, smooth = Modes.clamp, Modes.lerp, Modes.smooth

type Drop = { x: number, y: number, vx: number, vy: number, d: number, seed: number, floor: number, top: number, live: boolean }
type Flake = { x: number, y: number, d: number, seed: number, size: number, a: number, b: number, spin: number, tumble: number, floor: number, top: number, live: boolean }
type Splash = { x: number, y: number, vx: number, vy: number, age: number, life: number }
type Star = { x: number, y: number, r: number, seed: number }
type Ribbon = { age: number, life: number, x: number, y: number, len: number, seed: number, path: Path }
type FX = {
    plane: Input<number>, width: Input<number>, height: Input<number>,
    emitterX: Input<number>, emitterY: Input<number>, emitterW: Input<number>, floorY: Input<number>,
    -- The area the pointer is tracked over, when it is larger than the particle area (0 = same).
    trackX: Input<number>, trackY: Input<number>, trackW: Input<number>, trackH: Input<number>,
    size: Input<number>, density: Input<number>, sprites: Input<Artboard<nil>>,
    ready: boolean, t: number, n: { [string]: Property<number> }, c: { [string]: Property<number> },
    spr: Artboard<nil>?, dropPath: Path?, flakePath: Path?, dot: Path,
    drops: { Drop }, flakes: { Flake }, splashes: { Splash }, stars: { Star }, ribbons: { Ribbon }, nextSplash: number,
    dropPaths: { Path }, flakePaths: { Path }, splashPath: Path, haloPath: Path, starPaths: { Path }, bandPath: Path,
    paint: Paint, soft: Paint, line: Paint,
    mx: number, my: number, over: boolean, lastBurst: number, downAt: Vector?,
}

local BUCKETS = 4 -- opacity steps per depth, so fading drops still batch into few paths

local function get(self: FX, k: string): number
    local p = self.n[k]
    return if p then p.value else 0
end
local function rnd(a: number, b: number): number return a + (b - a) * math.random() end

local function circle(path: Path, x: number, y: number, r: number)
    local q = r * 0.5523
    path:moveTo(Vector.xy(x, y - r))
    path:cubicTo(Vector.xy(x + q, y - r), Vector.xy(x + r, y - q), Vector.xy(x + r, y))
    path:cubicTo(Vector.xy(x + r, y + q), Vector.xy(x + q, y + r), Vector.xy(x, y + r))
    path:cubicTo(Vector.xy(x - q, y + r), Vector.xy(x - r, y + q), Vector.xy(x - r, y))
    path:cubicTo(Vector.xy(x - r, y - q), Vector.xy(x - q, y - r), Vector.xy(x, y - r))
    path:close()
end

function init(self: FX, context: Context): boolean
    local vm = context:viewModel()
    if vm == nil then return true end
    local fxp = vm:getViewModel('fx')
    if fxp == nil then return true end
    local fx = fxp.value
    for _, k in { 'rain', 'spread', 'flow', 'wind', 'snow', 'fog', 'stars', 'flash', 'burst', 'tap', 'ptrX', 'ptrY', 'px', 'py',
        'snowSpread', 'snowFall', 'snowFlutter', 'snowSize', 'snowDrift', 'dropScale' } do
        local p = fx:getNumber(k)
        if p then self.n[k] = p end
    end
    for _, k in { 'rainColor', 'snowColor', 'text1' } do
        local p = fx:getColor(k)
        if p then self.c[k] = p end
    end
    self.spr = self.sprites:instance()
    local front = self.plane > 0.5
    local many = math.max(0.2, self.density)
    for i = 1, math.floor((if front then 130 else 70) * many) do
        self.drops[i] = { x = 0, y = 0, vx = 0, vy = 0, d = 0, seed = math.random(), floor = 0, top = 0, live = false }
    end
    for i = 1, math.floor((if front then 120 else 90) * many) do
        self.flakes[i] = { x = 0, y = 0, d = 0, seed = math.random(), size = 1, a = 0, b = 0, spin = 0, tumble = 0, floor = 0, top = 0, live = false }
    end
    if front then
        for i = 1, 48 do self.splashes[i] = { x = 0, y = 0, vx = 0, vy = 0, age = 1, life = 0 } end
    else
        for i = 1, 34 do
            self.stars[i] = { x = rnd(0.04, 0.96) * self.width, y = rnd(0.04, 0.62) * self.height, r = rnd(0.6, 1.5), seed = rnd(0, 6.28) }
        end
    end
    for i = 1, 4 do self.ribbons[i] = { age = rnd(0, 1), life = 0, x = 0, y = 0, len = 0, seed = 0, path = Path.new() } end
    for i = 1, 3 * BUCKETS do self.dropPaths[i] = Path.new(); self.flakePaths[i] = Path.new() end
    for i = 1, 3 do self.starPaths[i] = Path.new() end
    self.lastBurst = get(self, 'burst')
    self.ready = true
    return true
end

-- Where a particle starts: under the cloud when it is near the emitter,
-- sliding up to the card's top edge as the spread reaches past the cloud.
local function spawnX(self: FX, spread: number): (number, number)
    local wide = clamp((spread - 0.3) / 0.7, 0, 1) -- up to 0.3 stays under the cloud, 1 covers the card
    local w = lerp(lerp(self.emitterW * 0.55, self.emitterW * 0.95, clamp(spread / 0.3, 0, 1)), self.width * 1.3, wide)
    local cx = lerp(self.emitterX, self.width * 0.5, wide)
    local x = cx + rnd(-0.5, 0.5) * w
    local out = (math.abs(x - self.emitterX) - self.emitterW * 0.5) / (self.emitterW * 0.35)
    return x, lerp(self.emitterY, -24 * self.size, smooth(0, 1, out))
end

local function splash(self: FX, x: number, y: number, power: number)
    if #self.splashes == 0 then return end
    self.nextSplash = self.nextSplash % #self.splashes + 1
    local s = self.splashes[self.nextSplash]
    s.x, s.y, s.vx, s.vy = x, y, rnd(-34, 34) * power, rnd(-62, -24) * power
    s.age, s.life = 0, rnd(0.22, 0.42)
end

local function stepRain(self: FX, dt: number)
    local amount, spread, flow = get(self, 'rain'), get(self, 'spread'), get(self, 'flow')
    local wind, front = get(self, 'wind'), self.plane > 0.5
    local active = amount * #self.drops
    local floorAll = lerp(self.floorY, self.height + 20, smooth(0.45, 1, spread))
    for i, p in self.drops do
        if not p.live then
            if i <= active and math.random() < dt * 7 then
                p.d = if front then (if math.random() < 0.38 then 2 else 1) else 0
                p.x, p.top = spawnX(self, spread)
                p.y = p.top - rnd(0, 26) * self.size
                p.vy = lerp(210, 430, p.d / 2) * lerp(0.62, 1.15, amount) * (1 + 0.35 * math.abs(flow)) * rnd(0.9, 1.12) * self.size
                p.vx = 0
                p.floor = floorAll - rnd(0, 26) * self.size
                p.seed = math.random()
                p.live = true
            end
        else
            local gust = math.sin(self.t * 1.7 + p.seed * 6.28 + p.y * 0.012) * wind * 0.09
            local want = (flow * 0.62 + gust) * p.vy
            -- Foreground streaks part around the pointer.
            if self.over and p.d == 2 then
                local dx, dy = p.x - self.mx, p.y - self.my
                local r = 62 * self.size
                local q = dx * dx + dy * dy
                if q < r * r then want += (if dx < 0 then -1 else 1) * (1 - math.sqrt(q) / r) * 300 * self.size end
            end
            p.vx += (want - p.vx) * (1 - math.exp(-9 * dt))
            p.x += p.vx * dt
            p.y += p.vy * dt
            if p.y > p.floor then
                p.live = false
                if p.d == 2 and p.floor < self.height and math.random() < 0.35 + 0.5 * amount then
                    for _ = 1, 2 do splash(self, p.x, p.floor, 0.7 * self.size) end
                end
            end
        end
    end
end

-- Snow: terminal velocity follows size, sway is two sines out of phase, spin is
-- fed by the sideways motion, and each flake tumbles so it thins as it turns.
local function stepSnow(self: FX, dt: number)
    local amount, spread, drift = get(self, 'snow'), get(self, 'snowSpread'), get(self, 'snowDrift')
    local fall, flutter, wind = get(self, 'snowFall'), get(self, 'snowFlutter'), get(self, 'wind')
    local front = self.plane > 0.5
    local active = amount * #self.flakes
    local floorAll = lerp(self.floorY, self.height + 16, smooth(0.45, 1, spread))
    for i, p in self.flakes do
        if not p.live then
            if i <= active and math.random() < dt * 1.6 then
                p.d = if front then (if math.random() < 0.42 then 2 else 1) else 0
                p.x, p.top = spawnX(self, spread)
                p.y = p.top - rnd(0, 14) * self.size
                p.size = (if p.d == 2 then rnd(0.42, 0.72) elseif p.d == 1 then rnd(0.24, 0.42) else rnd(0.16, 0.3))
                p.a, p.b = rnd(0, 6.28), rnd(0, 6.28)
                p.spin, p.tumble = rnd(0, 6.28), rnd(0, 6.28)
                p.seed = math.random()
                p.floor = floorAll - rnd(0, 20) * self.size
                p.live = true
            end
        else
            local pace = 0.7 + 0.6 * p.seed
            p.a += dt * pace * (1.1 + 1.5 * flutter)
            p.b += dt * pace * (2.3 + 2 * flutter)
            local sway = (math.sin(p.a) * 20 + math.sin(p.b) * 8) * flutter * (0.5 + p.size)
            local gust = (0.65 + 0.35 * math.sin(self.t * 0.8 + p.y * 0.01 + p.seed * 3)) * drift * (46 + 70 * wind)
            local vx = (sway + gust * (0.5 + p.d * 0.3)) * self.size
            -- Lift at the ends of each swing, the way a flat flake catches air.
            local lift = 1 - 0.38 * flutter * math.abs(math.cos(p.a))
            local vy = lerp(14, 105, fall) * (0.62 + p.size * 0.8) * lift * self.size
            if self.over and p.d == 2 then
                local dx, dy = p.x - self.mx, p.y - self.my
                local r = 54 * self.size
                local q = dx * dx + dy * dy
                if q < r * r then vx += (if dx < 0 then -1 else 1) * (1 - math.sqrt(q) / r) * 80 * self.size end
            end
            p.x += vx * dt
            p.y += vy * dt
            p.spin += (vx * 0.03 + (p.seed - 0.5) * 0.7) * dt
            p.tumble += dt * pace * (0.5 + 1.3 * flutter)
            if p.y > p.floor + 14 then p.live = false end
        end
    end
end

local function stepWind(self: FX, dt: number)
    local wind, flow = get(self, 'wind'), get(self, 'flow')
    for _, r in self.ribbons do
        r.age += dt
        if r.age > r.life then
            if wind > 0.3 and math.random() < dt * 2.4 * wind then
                r.age, r.life = 0, rnd(1.1, 1.9) / (0.6 + 0.7 * wind)
                r.len = rnd(0.28, 0.5) * self.width
                r.x, r.y = rnd(-0.1, 0.25) * self.width, self.emitterY + rnd(-0.34, 0.2) * self.height
                r.seed = rnd(0, 6.28)
            end
            r.path:reset()
        else
            local u = r.age / r.life
            local left = flow < -0.05
            local head = r.x + u * (self.width * 1.05 + r.len)
            r.path:reset()
            for j = 0, 14 do
                local x = head - r.len * (1 - j / 14)
                local y = r.y + math.sin(x * 0.021 / self.size + r.seed) * 8 * self.size + math.sin(x * 0.008 + r.seed) * 10 * self.size
                local pt = Vector.xy(if left then self.width - x else x, y)
                if j == 0 then r.path:moveTo(pt) else r.path:lineTo(pt) end
            end
        end
    end
end

local function bucketOf(alpha: number): number
    return clamp(math.ceil(alpha * BUCKETS), 1, BUCKETS)
end

local function build(self: FX)
    local amount = get(self, 'rain')
    local ds = get(self, 'dropScale') * self.size
    local sprite = self.dropPath
    for _, q in self.dropPaths do q:reset() end
    if sprite then
        for _, p in self.drops do
            if p.live and p.y > p.top - 4 then
                local v = math.sqrt(p.vx * p.vx + p.vy * p.vy)
                local ux, uy = p.vx / v, p.vy / v
                -- The authored teardrop stretches into a streak as intensity climbs.
                local w = lerp(0.105, 0.058, amount) * lerp(0.62, 1.12, p.d / 2) * ds
                local h = lerp(0.12, 0.34, amount) * lerp(0.6, 1.1, p.d / 2) * ds
                local fade = smooth(0, 26 * self.size, p.y - p.top) * smooth(0, 34 * self.size, p.floor - p.y + 8)
                if fade > 0.03 then
                    self.dropPaths[p.d * BUCKETS + bucketOf(fade)]:add(sprite, Mat2D.values(uy * w, -ux * w, ux * h, uy * h, p.x, p.y))
                end
            end
        end
    end
    local flake = self.flakePath
    for _, q in self.flakePaths do q:reset() end
    self.haloPath:reset()
    if flake then
        local s0 = get(self, 'snowSize') * self.size
        for _, p in self.flakes do
            if p.live then
                local fade = smooth(-8, 22 * self.size, p.y - p.top) * smooth(0, 30 * self.size, p.floor + 14 - p.y)
                if fade > 0.03 then
                    local q = self.flakePaths[p.d * BUCKETS + bucketOf(fade)]
                    local s = p.size * s0
                    if p.d == 2 then
                        local thin = 0.42 + 0.58 * math.abs(math.cos(p.tumble))
                        local cs, sn = math.cos(p.spin), math.sin(p.spin)
                        q:add(flake, Mat2D.values(cs * s * thin, sn * s * thin, -sn * s, cs * s, p.x, p.y))
                        if fade > 0.5 then circle(self.haloPath, p.x, p.y, s * 9) end
                    else
                        q:add(self.dot, Mat2D.withScaleAndTranslation(s * 6, s * 6, p.x, p.y))
                    end
                end
            end
        end
    end
    self.splashPath:reset()
    for _, s in self.splashes do
        if s.age < s.life then circle(self.splashPath, s.x, s.y, 1.25 * ds * (1 - s.age / s.life * 0.6)) end
    end
    for i, q in self.starPaths do
        q:reset()
        for j, s in self.stars do
            if j % 3 == i - 1 then circle(q, s.x - get(self, 'px') * 4 * s.r, s.y - get(self, 'py') * 3 * s.r, s.r * self.size) end
        end
    end
    self.bandPath:reset()
    circle(self.bandPath, 0, 0, 1)
end

function advance(self: FX, seconds: number): boolean
    if not self.ready then return true end
    local dt = clamp(seconds, 0, 0.05)
    self.t += dt
    local spr = self.spr
    -- Mirrored because the authored outlines wind anticlockwise, which script paints leave empty.
    if spr and (self.dropPath == nil or self.flakePath == nil) then
        spr:advance(0)
        local a, b = spr:node('DropSprite'), spr:node('FlakeSprite')
        local pa, pb = if a then a:asPath() else nil, if b then b:asPath() else nil
        if pa and #pa > 0 then local q = Path.new(); q:add(pa, Mat2D.values(-1, 0, 0, 1, 0, -44)); self.dropPath = q end
        if pb and #pb > 0 then local q = Path.new(); q:add(pb, Mat2D.values(-1, 0, 0, 1, 0, 0)); self.flakePath = q end
        if #self.dot == 0 then circle(self.dot, 0, 0, 1) end
    end
    local burst = get(self, 'burst')
    if burst ~= self.lastBurst then
        self.lastBurst = burst
        for _ = 1, 16 do splash(self, self.emitterX + rnd(-0.4, 0.4) * self.emitterW, self.emitterY + rnd(0, 26) * self.size, 2.1 * self.size) end
    end
    stepRain(self, dt)
    stepSnow(self, dt)
    stepWind(self, dt)
    for _, s in self.splashes do
        if s.age < s.life then
            s.age += dt
            s.vy += 260 * dt * self.size
            s.x += s.vx * dt
            s.y += s.vy * dt
        end
    end
    build(self)
    return true
end

local function tint(color: number, alpha: number): number
    return Color.opacity(color, clamp(alpha, 0, 1)) :: number
end

function draw(self: FX, renderer: Renderer)
    if not self.ready then return end
    local front = self.plane > 0.5
    local cr, cs, ct = self.c.rainColor, self.c.snowColor, self.c.text1
    local rainC = if cr then cr.value else 0xFF4C9FEA
    local snowC = if cs then cs.value else 0xFFFFFFFF
    local dark = if ct then (Color.red(ct.value) :: number) / 255 else 0
    local paint, soft, line = self.paint, self.soft, self.line

    if not front then
        local flash = get(self, 'flash')
        if flash > 0.01 then -- soft sheet light through the glass
            renderer:save()
            renderer:transform(Mat2D.withScaleAndTranslation(self.emitterW * 1.5, self.emitterW * 1.1, self.emitterX, self.emitterY - self.emitterW * 0.2))
            soft.feather = 0.75
            soft.color = tint(0xFFC9C2FF, flash * lerp(0.6, 0.42, dark))
            renderer:drawPath(self.bandPath, soft)
            renderer:restore()
        end
        local stars = get(self, 'stars')
        if stars > 0.01 then
            for i, q in self.starPaths do
                paint.color = tint(0xFFFFFFFF, stars * dark * (0.5 + 0.38 * math.sin(self.t * (0.7 + i * 0.35) + i * 2)))
                renderer:drawPath(q, paint)
            end
        end
    end

    for d = 0, 2 do
        for b = 1, BUCKETS do
            local q = self.dropPaths[d * BUCKETS + b]
            if #q > 0 then
                paint.color = tint(rainC, (b / BUCKETS) * lerp(0.34, 0.86, d / 2) * lerp(0.75, 1, get(self, 'rain')) * smooth(0, 0.06, get(self, 'rain')))
                renderer:drawPath(q, paint)
            end
        end
    end
    if front then
        if #self.splashPath > 0 then
            paint.color = tint(rainC, 0.6)
            renderer:drawPath(self.splashPath, paint)
        end
    end
    if #self.haloPath > 0 then -- a soft frost halo, as on the original flakes, in one cheap pass
        soft.feather = 9 * self.size
        soft.color = tint(if dark > 0.5 then 0xFFBFE0FF else 0xFFFFFFFF, 0.4 * smooth(0, 0.08, get(self, 'snow')))
        renderer:drawPath(self.haloPath, soft)
    end
    for d = 0, 2 do
        for b = 1, BUCKETS do
            local q = self.flakePaths[d * BUCKETS + b]
            if #q > 0 then
                local a = (b / BUCKETS) * lerp(0.5, 0.95, d / 2) * smooth(0, 0.08, get(self, 'snow')) -- melts away when snow ends
                paint.color = tint(snowC, a)
                renderer:drawPath(q, paint)
            end
        end
    end

    local fog = get(self, 'fog')
    if fog > 0.01 then
        local drift = self.t * (0.10 + 0.25 * get(self, 'wind'))
        for i = (if front then 1 else 4), (if front then 3 else 6) do
            local dirn = if i % 2 == 0 then 1 else -1
            local x = self.emitterX + math.sin(drift * (0.8 + i * 0.13) + i * 1.9) * self.emitterW * 0.55 * dirn
            local y = self.emitterY + ((i - 1) % 3 - 1.25) * self.emitterW * 0.3 + math.sin(drift + i) * 4
            local breathe = 0.75 + 0.25 * math.sin(self.t * 0.6 + i * 1.3)
            renderer:save()
            renderer:transform(Mat2D.withScaleAndTranslation(self.emitterW * (1.0 + 0.12 * (i % 3)), self.emitterW * 0.13, x, y))
            soft.feather = 0.8
            soft.color = tint(if dark > 0.5 then 0xFFD5DCE6 else 0xFFFFFFFF, fog * breathe * lerp(0.92, 0.42, dark))
            renderer:drawPath(self.bandPath, soft)
            renderer:restore()
        end
    end

    local wind = get(self, 'wind')
    for i, r in self.ribbons do
        if r.age < r.life and #r.path > 0 then
            line.thickness = (if front then 2.4 else 1.5) * self.size * (0.8 + 0.12 * i)
            line.color = tint(if dark > 0.5 then 0xFFE6F2F5 else 0xFF7FB4C4, math.sin(math.pi * r.age / r.life) * smooth(0.25, 0.6, wind) * (if front then 0.6 else 0.35))
            renderer:drawPath(r.path, line)
        end
    end
end

---------------------------------------------------------------- pointer (front plane only)
local function inside(self: FX, p: Vector): boolean
    return p.x >= 0 and p.y >= 0 and p.x <= self.width and p.y <= self.height
end
local function aim(self: FX, p: Vector)
    if self.plane < 0.5 or not self.ready then return end
    self.over = inside(self, p)
    self.mx, self.my = p.x, p.y
    local w = if self.trackW > 0 then self.trackW else self.width
    local h = if self.trackH > 0 then self.trackH else self.height
    local ux, uy = (p.x - self.trackX) / w, (p.y - self.trackY) / h
    local on = ux >= 0 and ux <= 1 and uy >= 0 and uy <= 1
    local tx, ty = self.n.ptrX, self.n.ptrY
    if tx then tx.value = if on then ux * 2 - 1 else 0 end
    if ty then ty.value = if on then uy * 2 - 1 else 0 end
end
function pointerMove(self: FX, event: PointerEvent) aim(self, event.position) end
function pointerDown(self: FX, event: PointerEvent)
    aim(self, event.position)
    self.downAt = event.position
end
function pointerUp(self: FX, event: PointerEvent)
    local at = self.downAt
    self.downAt = nil
    if at == nil or self.plane < 0.5 or not self.ready then return end
    local p = event.position
    local dx, dy = p.x - self.emitterX, p.y - (self.emitterY - self.emitterW * 0.25)
    if dx * dx + dy * dy < (self.emitterW * 0.75) ^ 2 and math.abs(p.x - at.x) + math.abs(p.y - at.y) < 14 then
        local tap = self.n.tap
        if tap then tap.value += 1 end
    end
end
function pointerExit(self: FX, event: PointerEvent)
    aim(self, Vector.xy(-9999, -9999))
end

return function(): Node<FX>
    return {
        plane = 1, width = 360, height = 372, emitterX = 180, emitterY = 225, emitterW = 150, floorY = 285, trackX = 0, trackY = 0, trackW = 0, trackH = 0, size = 1, density = 1,
        sprites = late(), ready = false, t = 0, n = {}, c = {}, spr = nil, dropPath = nil, flakePath = nil, dot = Path.new(),
        drops = {}, flakes = {}, splashes = {}, stars = {}, ribbons = {}, nextSplash = 0,
        dropPaths = {}, flakePaths = {}, splashPath = Path.new(), haloPath = Path.new(), starPaths = {}, bandPath = Path.new(),
        paint = Paint.with({ style = 'fill' }), soft = Paint.with({ style = 'fill', feather = 1 }),
        line = Paint.with({ style = 'stroke', cap = 'round', join = 'round', thickness = 2 }),
        mx = -999, my = -999, over = false, lastBurst = 0, downAt = nil,
        init = init, advance = advance, draw = draw,
        pointerMove = pointerMove, pointerDown = pointerDown, pointerUp = pointerUp, pointerExit = pointerExit,
    }
end
