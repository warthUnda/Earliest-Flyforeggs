--!strict
--!native
--!optimize 2

-- Tables --
const NetworkSchema = {}

-- Functions --
-- ============================================================================
-- 1. BOUNDED PAYLOAD VALIDATORS
-- ============================================================================

--[=[
	Checks whether an untrusted value is a valid UTF-8 string within `[MinLength, MaxLength]`.
	@param Value any -- Untrusted network payload argument.
	@param MinLength number -- Inclusive minimum byte length.
	@param MaxLength number -- Inclusive maximum byte length.
	@return boolean -- True when the string satisfies length and UTF-8 bounds.
]=]
function NetworkSchema.ValidString(Value: any, MinLength: number, MaxLength: number): boolean
	if type(Value) ~= "string" then
		return false
	end
	const ByteLength = #Value
	if ByteLength < MinLength or ByteLength > MaxLength then
		return false
	end
	return utf8.len(Value) ~= nil
end

--[=[
	Checks whether an untrusted value is an integer byte in `[0, 255]`.
	@param Value any -- Untrusted network payload argument.
	@return boolean -- True when the value is a valid unsigned 8-bit integer.
]=]
function NetworkSchema.ValidByte(Value: any): boolean
	if type(Value) ~= "number" then
		return false
	end
	return Value >= 0 and Value <= 255 and Value % 1 == 0
end

--[=[
	Checks whether an untrusted value is a finite number (excluding NaN and Infinity).
	@param Value any -- Untrusted network payload argument.
	@return boolean -- True when finite.
]=]
function NetworkSchema.ValidFiniteNumber(Value: any): boolean
	if type(Value) ~= "number" then
		return false
	end
	return Value == Value and Value > -math.huge and Value < math.huge
end

return table.freeze(NetworkSchema)
