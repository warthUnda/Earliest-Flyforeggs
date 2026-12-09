--!strict
--!native
--!optimize 2

-- Configs --
const ABBREVIATION_THRESHOLD = 10000
const THOUSAND_STEP = 1000
const DEFAULT_ABBREVIATED_DECIMALS = 2
const SUFFIXES = table.freeze({ "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" })

-- Functions --

-- ============================================================================
-- 1. CURRENCY & METRIC NUMBER FORMATTING
-- ============================================================================

--[=[
	Formats numbers with comma separators below 10,000 and abbreviated magnitude suffixes (K..Dc) at or above 10,000.
	@param value number -- Numeric value to format.
	@param decimals number? -- Decimal places below 10,000 (defaults to 0).
	@param abbreviatedDecimals number? -- Decimal places when abbreviated (defaults to 2).
	@return string -- Formatted display string.
]=]
const function FormatNumber(value: number, decimals: number?, abbreviatedDecimals: number?): string
	const IsNegative = value < 0
	local Magnitude = math.abs(value)
	local Precision = decimals or 0
	local SuffixIndex = 0

	if Magnitude < ABBREVIATION_THRESHOLD then
		Magnitude = tonumber(string.format("%." .. Precision .. "f", Magnitude)) :: number
	end
	if Magnitude >= ABBREVIATION_THRESHOLD then
		Magnitude /= THOUSAND_STEP
		SuffixIndex = 1
		while Magnitude >= THOUSAND_STEP and SuffixIndex < #SUFFIXES do
			Magnitude /= THOUSAND_STEP
			SuffixIndex += 1
		end
		Precision = abbreviatedDecimals or DEFAULT_ABBREVIATED_DECIMALS
	end

	local FormattedText = string.format("%." .. Precision .. "f", Magnitude)
	if SuffixIndex > 0 and (tonumber(FormattedText) :: number) >= THOUSAND_STEP and SuffixIndex < #SUFFIXES then
		SuffixIndex += 1
		FormattedText = string.format("%." .. Precision .. "f", Magnitude / THOUSAND_STEP)
	end
	if Precision > 0 then
		FormattedText = FormattedText:gsub("0+$", ""):gsub("%.$", "")
	end
	if SuffixIndex == 0 then
		const IntegerPart: string?, FractionPart: string? = FormattedText:match("^(%d+)(.*)$")
		const GroupedInteger = (IntegerPart :: string):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
		FormattedText = GroupedInteger .. (FractionPart :: string)
	end

	const Prefix = if IsNegative and Magnitude ~= 0 then "-" else ""
	const Suffix = SUFFIXES[SuffixIndex] or ""
	return Prefix .. FormattedText .. Suffix
end

return FormatNumber
