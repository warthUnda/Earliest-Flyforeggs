--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))

-- Configs --
const PRICES = SystemsConfigs.Economy.Prices
const DEFAULT_SLED = "Plank"
const TRACK_KINDS = table.freeze({ "height", "length", "dash" })
const TUTORIAL_STAGES = table.freeze({
	sled = "UpgradeSled",
	height = "UpgradeHeight",
	length = "UpgradeLength",
	dash = "UpgradeDash",
})

export type Progress = {
	sled: string,
	height: number,
	length: number,
	dash: number,
}

-- Functions --

-- ============================================================================
-- 1. STATION & GEAR UPGRADE PRICING
-- ============================================================================

--[=[
	Resolves the coin price for a station upgrade (`sled`, `height`, `length`, `dash`, or `pen`), applying $1 tutorial discounts.
	@param kind string -- Upgrade track identifier.
	@param nextLevel number | string -- Target sled ID or 1-based numeric upgrade level.
	@param stage unknown -- Active onboarding stage string, if any.
	@return number? -- Upgrade cost in coins, or nil if invalid.
]=]
const function Cost(kind: string, nextLevel: number | string, stage: unknown): number?
	if kind == "sled" then
		const SledPrices = PRICES.sleds :: { [string]: number? }
		const Amount = SledPrices[nextLevel :: string]
		return if stage == "UpgradeSled" and nextLevel == "OldSled" then 1 else Amount
	end

	const RawPrices = PRICES :: { [string]: any }
	const Track = RawPrices[kind] :: { [number]: number? }?
	if not Track or type(nextLevel) ~= "number" or nextLevel % 1 ~= 0 then
		return nil
	end

	const Amount = Track[nextLevel]
	if Amount == nil then
		return nil
	end

	const TutorialStage = (TUTORIAL_STAGES :: { [string]: string? })[kind]
	return if nextLevel == 1 and TutorialStage ~= nil and TutorialStage == stage then 1 else Amount
end

--[=[
	Resolves the coin price for a glider or booster shop item, applying $1 tutorial discounts during starter stages.
	@param kind string -- Gear category (`"gliders"` or `"boosters"`).
	@param id string -- Gear item ID.
	@param stage unknown -- Active onboarding stage string, if any.
	@return number? -- Gear cost in coins, or nil if invalid.
]=]
const function GearCost(kind: string, id: string, stage: unknown): number?
	if kind ~= "gliders" and kind ~= "boosters" then
		return nil
	end

	const RawPrices = PRICES :: { [string]: { [string]: number? } }
	const Amount = RawPrices[kind][id]
	if Amount == nil then
		return nil
	end

	const IsStarterGlider = stage == "BuyGlider" and kind == "gliders" and (id == "OldGlider" or id == "Balloon")
	const IsStarterBooster = stage == "BuyBooster"
		and kind == "boosters"
		and (id == "WaterJetpack" or id == "Oxygen Tank (VEX)")
	if IsStarterGlider or IsStarterBooster then
		return 1
	end
	return Amount
end

--[=[
	Creates a fresh default station upgrade progress record.
	@return Progress -- Initialized progress table.
]=]
const function Template(): Progress
	return {
		sled = DEFAULT_SLED,
		height = 0,
		length = 0,
		dash = 0,
	}
end

--[=[
	Validates persisted station upgrade progress against authored price tracks.
	@param progress any -- Candidate saved progress table.
	@return boolean -- True when all fields are valid within track bounds.
]=]
const function Valid(progress: any): boolean
	if type(progress) ~= "table" then
		return false
	end

	const Record = progress :: { [string]: any }
	const SledPrices = PRICES.sleds :: { [string]: number? }
	if type(Record.sled) ~= "string" or SledPrices[Record.sled] == nil then
		return false
	end

	const RawPrices = PRICES :: { [string]: { number } }
	for _, KindKey: string in ipairs(TRACK_KINDS) do
		const Level = Record[KindKey]
		const MaxLevel = #RawPrices[KindKey]
		if type(Level) ~= "number" or not (Level >= 0 and Level <= MaxLevel and Level % 1 == 0) then
			return false
		end
	end
	return true
end

const UpgradeEconomy = table.freeze({
	Prices = PRICES,
	cost = Cost,
	gearCost = GearCost,
	template = Template,
	valid = Valid,
})

return UpgradeEconomy
