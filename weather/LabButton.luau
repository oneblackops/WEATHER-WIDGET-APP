-- LabButton: sets an enum or string to `value`, or flips a boolean when `value` is empty.
type Button = {
    label: Input<string>, prop: Input<string>, value: Input<string>, width: Input<number>,
    vm: ViewModel?, enum: PropertyEnum?, bool: Property<boolean>?, text: Property<string>?, font: Font?,
    on: number, hot: number, over: boolean, down: boolean, title: Text?, dark: boolean, path: Path, paint: Paint,
}
local H = 32
function init(self: Button, context: Context): boolean
    local vm = context:viewModel()
    if vm == nil then return true end
    self.vm = vm
    -- Reading a property as the wrong type still returns an object, so pick one by hand.
    if self.value == '' then
        self.bool = vm:getBoolean(self.prop)
    elseif self.prop == 'tempUnit' then
        self.text = vm:getString(self.prop)
    else
        self.enum = vm:getEnum(self.prop)
    end
    self.font = context:font('Inter')
    local w, r, q = self.width, H / 2, H / 2 * 0.4477
    local p = self.path
    p:moveTo(Vector.xy(r, 0))
    p:lineTo(Vector.xy(w - r, 0))
    p:cubicTo(Vector.xy(w - q, 0), Vector.xy(w, q), Vector.xy(w, r))
    p:cubicTo(Vector.xy(w, H - q), Vector.xy(w - q, H), Vector.xy(w - r, H))
    p:lineTo(Vector.xy(r, H))
    p:cubicTo(Vector.xy(q, H), Vector.xy(0, H - q), Vector.xy(0, r))
    p:cubicTo(Vector.xy(0, q), Vector.xy(q, 0), Vector.xy(r, 0))
    p:close()
    return true
end
local function active(self: Button): boolean
    if self.enum then return self.enum.value == self.value end
    if self.bool then return self.bool.value end
    if self.text then return self.text.value == self.value end
    return false
end
local function hit(self: Button, p: Vector): boolean
    return p.x >= 0 and p.x <= self.width and p.y >= 0 and p.y <= H
end
function pointerMove(self: Button, event: PointerEvent) self.over = hit(self, event.position) end
function pointerExit(self: Button, event: PointerEvent) self.over = false end
function pointerDown(self: Button, event: PointerEvent)
    self.down = hit(self, event.position)
    if self.down then event:hit() end
end
function pointerUp(self: Button, event: PointerEvent)
    if self.down and hit(self, event.position) then
        if self.enum then self.enum.value = self.value
        elseif self.bool then self.bool.value = not self.bool.value
        elseif self.text then self.text.value = self.value end
        if self.prop == 'weatherMode' and self.vm then
            local code = self.vm:getNumber('wmoCode')
            if code then code.value = -1 end
        end
        event:hit()
    end
    self.down = false
end
function advance(self: Button, seconds: number): boolean
    local k = 1 - math.exp(-16 * math.min(seconds, 0.05))
    self.on += ((if active(self) then 1 else 0) - self.on) * k
    self.hot += ((if self.over then 1 else 0) - self.hot) * k
    local dark = self.on > 0.5
    if self.font and (self.title == nil or dark ~= self.dark) then
        self.dark = dark
        local t = Text.new()
        t.sizing, t.maxWidth, t.align = 'autoHeight', self.width, 'center'
        t:append(self.label, { font = self.font, size = 12.5, paint = Paint.with({ style = 'fill', color = if dark then 0xFF10131A else 0xE6FFFFFF }) })
        self.title = t
    end
    return true
end
function draw(self: Button, r: Renderer)
    self.paint.color = Color.lerp(Color.lerp(0x1AFFFFFF, 0x33FFFFFF, self.hot), 0xFFFFFFFF, self.on)
    r:drawPath(self.path, self.paint)
    if self.title then
        r:save()
        r:transform(Mat2D.withTranslation(0, 8.5))
        self.title:draw(r)
        r:restore()
    end
end
return function(): Node<Button>
    return {
        label = '', prop = '', value = '', width = 80, vm = nil, enum = nil, bool = nil, text = nil, font = nil,
        on = 0, hot = 0, over = false, down = false, title = nil, dark = false, path = Path.new(), paint = Paint.with({ style = 'fill' }),
        init = init, advance = advance, draw = draw,
        pointerMove = pointerMove, pointerExit = pointerExit, pointerDown = pointerDown, pointerUp = pointerUp,
    }
end
