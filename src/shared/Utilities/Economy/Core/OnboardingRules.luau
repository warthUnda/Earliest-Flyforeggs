--!strict
--!native
--!optimize 2

-- Configs --
const BOOLEAN_FLAGS = table.freeze({ "sled", "height", "dash", "length", "successfulRun" })

export type Data = {
	step: string,
	eggId: string,
	petId: string,
	sled: boolean,
	height: boolean,
	dash: boolean,
	length: boolean,
	successfulRun: boolean,
}

-- Tables --
const Stages = table.freeze({
	"LaunchFirst",
	"FlyFirst",
	"PlaceFirstEgg",
	"WaitFirstEgg",
	"HatchFirstEgg",
	"PlaceFirstPet",
	"UpgradeSled",
	"BuyGlider",
	"LaunchSecond",
	"FlySecond",
	"PlaceSecondEgg",
	"UpgradeDash",
	"UpgradeHeight",
	"LaunchThird",
	"FlyThird",
	"PlaceThirdEgg",
	"BuyBooster",
	"UpgradeLength",
	"LaunchBoost",
	"Boost",
	"Complete",
})

const Order = {} :: { [string]: number }
for Index: number, StageName: string in ipairs(Stages) do
	Order[StageName] = Index
end
table.freeze(Order)

const Directions = table.freeze({
	LaunchFirst = "Click on the Launch button to glide and collect eggs.",
	FlyFirst = "Land near the egg to steal it.",
	PlaceFirstEgg = "Set the egg down anywhere in your lot.",
	WaitFirstEgg = "Wait for the egg to hatch.",
	HatchFirstEgg = "Hatch the egg!",
	PlaceFirstPet = "Place your pet down anywhere in the base.",
	UpgradeSled = "Click on the sled upgrade button to upgrade your sled.",
	BuyGlider = "Click on the shop, choose an Old Glider or a Balloon, then buy it.",
	LaunchSecond = "Click on the Launch button and try your new glider!",
	FlySecond = "Glide, collect eggs, and land to earn money.",
	PlaceSecondEgg = "Set the egg down anywhere in your lot.",
	UpgradeDash = "Click on the turbo upgrade button to upgrade your ramp booster.",
	UpgradeHeight = "Click on the height upgrade button to upgrade your ramp height.",
	LaunchThird = "Click on the Launch button and try your upgraded ramp!",
	FlyThird = "Glide, collect eggs, and land to earn money.",
	PlaceThirdEgg = "Set the egg down anywhere in your lot.",
	BuyBooster = "Click on the shop, choose a Water Jetpack or an Oxygen Tank, then buy it.",
	UpgradeLength = "Click on the length upgrade button to upgrade your ramp length.",
	LaunchBoost = "Click on the Launch button and try your new booster!",
	Boost = "Use your booster while in the air!",
	Complete = "",
})

const UpgradeStages = table.freeze({
	sled = "UpgradeSled",
	dash = "UpgradeDash",
	height = "UpgradeHeight",
	length = "UpgradeLength",
})

-- Functions --

-- ============================================================================
-- 1. ONBOARDING STATE MACHINE & GATING RULES
-- ============================================================================

--[=[
	Creates an initial onboarding state record (either at `"LaunchFirst"` or `"Complete"`).
	@param complete boolean? -- Whether to initialize directly as completed.
	@return Data -- Initialized onboarding state.
]=]
const function Template(complete: boolean?): Data
	return {
		step = if complete then "Complete" else "LaunchFirst",
		eggId = "",
		petId = "",
		sled = false,
		height = false,
		dash = false,
		length = false,
		successfulRun = false,
	}
end

--[=[
	Validates persisted onboarding progress fields and step names.
	@param value any -- Candidate saved onboarding state.
	@return boolean -- True when structurally valid.
]=]
const function Valid(value: any): boolean
	if
		type(value) ~= "table"
		or not Order[value.step]
		or type(value.eggId) ~= "string"
		or type(value.petId) ~= "string"
	then
		return false
	end
	for _, Key: string in ipairs(BOOLEAN_FLAGS) do
		if type(value[Key]) ~= "boolean" then
			return false
		end
	end
	return true
end

--[=[
	Resolves the post-flight onboarding stage when returning from an active flight tutorial step.
	@param stage string -- Current flight onboarding stage.
	@param carrying boolean -- True if the player returned carrying a captured egg.
	@param successfulRun boolean -- True if the run settled successfully.
	@return string? -- Next onboarding stage, or nil if `stage` is not a flight step.
]=]
const function ReturnedStage(stage: string, carrying: boolean, successfulRun: boolean): string?
	if stage == "FlyFirst" then
		return if carrying then "PlaceFirstEgg" else "LaunchFirst"
	end
	if stage == "FlySecond" then
		return if carrying then "PlaceSecondEgg" elseif successfulRun then "UpgradeDash" else "LaunchSecond"
	end
	if stage == "FlyThird" then
		return if carrying then "PlaceThirdEgg" elseif successfulRun then "BuyBooster" else "LaunchThird"
	end
	if stage == "Boost" then
		return "LaunchBoost"
	end
	return nil
end

--[=[
	Checks whether the current stage requires interacting with the gear shop.
	@param stage unknown -- Current onboarding stage.
	@return boolean -- True during `"BuyGlider"` or `"BuyBooster"`.
]=]
const function ShopRequired(stage: unknown): boolean
	return stage == "BuyGlider" or stage == "BuyBooster"
end

--[=[
	Checks whether opening the gear shop is permitted at the current stage.
	@param stage unknown -- Current onboarding stage.
	@return boolean -- True when onboarding is complete or at a shop stage.
]=]
const function ShopAllowed(stage: unknown): boolean
	return stage == "Complete" or ShopRequired(stage)
end

--[=[
	Checks whether purchasing/selecting a specific gear item is allowed at the current stage.
	@param stage string -- Current onboarding stage.
	@param kind string -- `"gliders"` or `"boosters"`.
	@param id string -- Gear item ID.
	@return boolean -- True if permitted.
]=]
const function AllowedGear(stage: string, kind: string, id: string): boolean
	return stage == "Complete"
		or (stage == "BuyGlider" and kind == "gliders" and (id == "kite" or id == "OldGlider" or id == "Balloon"))
		or (stage == "BuyBooster" and kind == "boosters" and (id == "WaterJetpack" or id == "Oxygen Tank (VEX)"))
end

--[=[
	Checks whether purchasing a station upgrade track is allowed at the current stage.
	@param stage string -- Current onboarding stage.
	@param kind string -- Station upgrade track (`"sled"`, `"dash"`, `"height"`, `"length"`).
	@return boolean -- True if permitted.
]=]
const function UpgradeAllowed(stage: string, kind: string): boolean
	return stage == "Complete" or (UpgradeStages :: { [string]: string? })[kind] == stage
end

--[=[
	Determines whether a named station pad/sign should be visible during `stage`.
	@param stage string -- Current onboarding stage.
	@param name string -- Station button instance name.
	@return boolean -- True if visible.
]=]
const function ButtonsVisible(stage: string, name: string): boolean
	if stage == "Complete" then
		return true
	end
	const StageIndex = Order[stage] or 0
	if name == "GoButton" then
		return not ShopRequired(stage)
	end
	if name == "SledButton" then
		return StageIndex >= Order.UpgradeSled
	end
	if name == "RampButton" or name == "DashButton" or name == "LipButton" then
		return StageIndex >= Order.UpgradeDash
	end
	return true
end

const OnboardingRules = table.freeze({
	Stages = Stages,
	Order = Order,
	Directions = Directions,
	template = Template,
	valid = Valid,
	shopAllowed = ShopAllowed,
	shopRequired = ShopRequired,
	allowedGear = AllowedGear,
	upgradeAllowed = UpgradeAllowed,
	buttonsVisible = ButtonsVisible,
	returnedStage = ReturnedStage,
})

return OnboardingRules
