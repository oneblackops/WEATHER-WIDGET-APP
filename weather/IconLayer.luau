-- Converter: weatherMode (as its enum index) -> the value of one icon layer.
-- The runtime hands converters boxed values, so read and write through `.value`.
local Modes = require('weather/WeatherModes')
type IconLayer = { layer: Input<string>, out: DataValueNumber }

local function convert(self: IconLayer, input: DataValueNumber): DataValueNumber
    local row = Modes.icon[self.layer]
    self.out.value = if row then row[math.floor(input.value + 0.5) + 1] or 0 else 0
    return self.out
end
local function reverseConvert(self: IconLayer, input: DataValueNumber): DataValueNumber
    return input
end

return function(): Converter<IconLayer, DataValueNumber, DataValueNumber>
    return { layer = 'cloud', out = DataValue.number(), convert = convert, reverseConvert = reverseConvert }
end
