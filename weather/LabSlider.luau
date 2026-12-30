-- LabSlider: a test slider bound by name to any number on WeatherWidgetVM.
type Slider = {
    label: Input<string>, prop: Input<string>, min: Input<number>, max: Input<number>, width: Input<number>,
    decimals: Input<number>, manual: Input<boolean>, needs: Input<string>,
    vm: ViewModel?, value: Property<number>?, font: Font?, down: boolean, hot: number, over: boolean, shown: number,
    paint: Paint, title: Text?, readout: Text?, path: Path, groove: Path, knob: Path, last: string,
}
local function box(path: Path, x: number, y: number, w: number, h: number)
    local r = math.min(w, h) / 2
    local q = r * 0.4477
    path:reset()
    path:moveTo(Vector.xy(x + r, y))
    path:lineTo(Vector.xy(x + w - r, y))
    path:cubicTo(Vector.xy(x + w - q, y), Vector.xy(x + w, y + q), Vector.xy(x + w, y + r))
    path:lineTo(Vector.xy(x + w, y + h - r))
    path:cubicTo(Vector.xy(x + w, y + h - q), Vector.xy(x + w - q, y + h), Vector.xy(x + w - r, y + h))
    path:lineTo(Vector.xy(x + r, y + h))
    path:cubicTo(Vector.xy(x + q, y + h), Vector.xy(x, y + h - q), Vector.xy(x, y + h - r))
    path:lineTo(Vector.xy(x, y + r))
    path:cubicTo(Vector.xy(x, y + q), Vector.xy(x + q, y), Vector.xy(x + r, y))
    path:close()
end
function init(self: Slider, context: Context): boolean
    local vm = context:viewModel()
    if vm == nil then return true end
    self.vm = vm
    self.value = vm:getNumber(self.prop)
    self.font = context:font('Inter')
    return true
end
local function write(self: Slider, x: number)
    local vm, value = self.vm, self.value
    if vm == nil or value == nil then return end
    local u = math.max(0, math.min(1, x / self.width))
    value.value = self.min + (self.max - self.min) * u
    if self.manual then
        local m = vm:getBoolean('useManualOverrides')
        if m and not m.value then m.value = true end
    end
    -- A rain slider needs rain on screen: switch modes when nothing would show.
    if self.needs ~= '' then
        local mode, code = vm:getEnum('weatherMode'), vm:getNumber('wmoCode')
        if mode and not string.find(',' .. self.needs .. ',', ',' .. mode.value .. ',', 1, true) then
            mode.value = string.match(self.needs, '^[^,]+') or mode.value
            if code then code.value = -1 end
        end
    end
end
local function hit(self: Slider, p: Vector): boolean
    return p.x >= -10 and p.x <= self.width + 10 and p.y >= 10 and p.y <= 40
end
function pointerDown(self: Slider, event: PointerEvent)
    if hit(self, event.position) then self.down = true; write(self, event.position.x); event:hit() end
end
function pointerMove(self: Slider, event: PointerEvent)
    self.over = hit(self, event.position)
    if self.down then write(self, event.position.x); event:hit() end
end
function pointerUp(self: Slider, event: PointerEvent)
    if self.down then self.down = false; event:hit() end
end
function pointerExit(self: Slider, event: PointerEvent) self.over = false end
function advance(self: Slider, seconds: number): boolean
    local k = 1 - math.exp(-14 * math.min(seconds, 0.05))
    self.hot += ((if self.over or self.down then 1 else 0) - self.hot) * k
    local value = self.value
    local v = if value then value.value else 0
    local u = math.max(0, math.min(1, (v - self.min) / (self.max - self.min)))
    self.shown += (u - self.shown) * (if self.down then 1 else k)
    local kx = self.shown * self.width
    box(self.groove, 0, 23, self.width, 6)
    box(self.path, 0, 23, math.max(6, kx), 6)
    local r = 8 + self.hot * 1.5
    box(self.knob, kx - r, 26 - r, r * 2, r * 2)
    local font = self.font
    if font then
        if self.title == nil then
            local a = Text.new()
            a:append(self.label, { font = font, size = 12.5, paint = Paint.with({ style = 'fill', color = 0xB3FFFFFF }) })
            self.title = a
        end
        local s = string.format('%.' .. math.floor(self.decimals) .. 'f', v)
        if s ~= self.last then
            self.last = s
            local b = Text.new()
            b.sizing, b.maxWidth, b.align = 'autoHeight', 80, 'right'
            b:append(s, { font = font:withOptions(nil, { tnum = 1 }), size = 12.5, paint = Paint.with({ style = 'fill', color = 0xFFFFFFFF }) })
            self.readout = b
        end
    end
    return true
end
function draw(self: Slider, r: Renderer)
    self.paint.color = 0x24FFFFFF
    r:drawPath(self.groove, self.paint)
    self.paint.color = 0xFF6FB6F5
    r:drawPath(self.path, self.paint)
    self.paint.color = 0xFFFFFFFF
    r:drawPath(self.knob, self.paint)
    if self.title then self.title:draw(r) end
    if self.readout then
        r:save()
        r:transform(Mat2D.withTranslation(self.width - 80, 0))
        self.readout:draw(r)
        r:restore()
    end
end
return function(): Node<Slider>
    return {
        label = '', prop = '', min = 0, max = 1, width = 220, decimals = 2, manual = true, needs = '',
        vm = nil, value = nil, font = nil, down = false, hot = 0, over = false, shown = 0,
        paint = Paint.with({ style = 'fill' }), title = nil, readout = nil, path = Path.new(), groove = Path.new(), knob = Path.new(), last = '',
        init = init, advance = advance, draw = draw,
        pointerDown = pointerDown, pointerMove = pointerMove, pointerUp = pointerUp, pointerExit = pointerExit,
    }
end
