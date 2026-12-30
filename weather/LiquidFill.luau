-- LiquidFill: the water level inside a wet forecast capsule. `level` is 0..1,
-- `agitation` is wind plus hover. Clipped to the capsule by the markup.
type Liquid = {
    level: Input<number>, agitation: Input<number>, stir: Input<number>, width: Input<number>, height: Input<number>, tone: Input<Color>,
    t: number, slosh: number, vel: number, last: number, seed: number, back: Path, body: Path, crest: Path, paint: Paint, line: Paint,
}

local function wave(self: Liquid, path: Path, y: number, amp: number, phase: number, close: boolean)
    path:reset()
    local w = self.width
    for i = 0, 12 do
        local u = i / 12
        local yy = y + math.sin(u * 5.2 + phase) * amp + (u - 0.5) * self.slosh * 14
        if i == 0 then path:moveTo(Vector.xy(0, yy)) else path:lineTo(Vector.xy(u * w, yy)) end
    end
    if close then
        path:lineTo(Vector.xy(w, self.height + 4))
        path:lineTo(Vector.xy(0, self.height + 4))
        path:close()
    end
end

function advance(self: Liquid, seconds: number): boolean
    local dt = math.min(seconds, 0.05)
    self.t += dt * (1.4 + 3 * self.agitation)
    -- A spring for the tilt: hovering in or out gives the water a nudge.
    self.vel += (self.stir - self.last) * 9
    self.last = self.stir
    self.vel += (-self.slosh * 70 - self.vel * 3.2) * dt
    self.slosh += self.vel * dt
    local y = self.height * (1 - self.level)
    local amp = 1.1 + 2.2 * self.agitation + 1.4 * self.stir
    wave(self, self.back, y - 2, amp * 1.15, -self.t * 0.8 + self.seed + 2, true)
    wave(self, self.body, y, amp, self.t + self.seed, true)
    wave(self, self.crest, y, amp, self.t + self.seed, false)
    return true
end

function draw(self: Liquid, renderer: Renderer)
    if self.level < 0.01 then return end
    self.paint.color = Color.opacity(self.tone, 0.24) :: number
    renderer:drawPath(self.back, self.paint)
    self.paint.color = Color.opacity(self.tone, 0.42) :: number
    renderer:drawPath(self.body, self.paint)
    self.line.color = Color.opacity(0xFFFFFFFF, 0.45) :: number
    renderer:drawPath(self.crest, self.line)
end

return function(): Node<Liquid>
    return {
        level = 0, agitation = 0, stir = 0, width = 72, height = 144, tone = 0xFF2C9BD6,
        t = 0, slosh = 0, vel = 0, last = 0, seed = math.random() * 6, back = Path.new(), body = Path.new(), crest = Path.new(),
        paint = Paint.with({ style = 'fill' }), line = Paint.with({ style = 'stroke', thickness = 1.2, cap = 'round' }),
        advance = advance, draw = draw,
    }
end
