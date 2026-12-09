--!strict
--!native
--!optimize 2

-- Configs --
export type State = {
	initialized: boolean,
	eligible: boolean,
	inGameSeconds: number,
	events: { [string]: number },
	sent: { [string]: boolean },
}

export type Event = {
	key: string,
	step: number,
	label: string,
	funnel: string?,
}

-- Tables --
const Events: { Event } = {
	{ key = "Joined", step = 1, label = "Joined" },
	{ key = "FirstFlight", step = 2, label = "Launched first flight" },
	{ key = "FirstEggReturned", step = 3, label = "Returned with first egg" },
	{ key = "FirstEggPlaced", step = 4, label = "Placed first egg" },
	{ key = "FirstEggReady", step = 5, label = "First egg ready to hatch" },
	{ key = "FirstPetHatched", step = 6, label = "Hatched first pet" },
	{ key = "FirstPetPlaced", step = 7, label = "Placed first pet" },
	{ key = "SledBought", step = 8, label = "Bought sled upgrade" },
	{ key = "StarterGliderBought", step = 9, label = "Bought starter glider" },
	{ key = "SecondFlight", step = 10, label = "Launched second flight" },
	{ key = "SecondRunFinished", step = 11, label = "Finished second run" },
	{ key = "RampBoosterBought", step = 12, label = "Bought ramp booster upgrade" },
	{ key = "RampHeightBought", step = 13, label = "Bought ramp height upgrade" },
	{ key = "ThirdFlight", step = 14, label = "Launched third flight" },
	{ key = "ThirdRunFinished", step = 15, label = "Finished third run" },
	{ key = "StarterBoosterBought", step = 16, label = "Bought starter booster" },
	{ key = "RampLengthBought", step = 17, label = "Bought ramp length upgrade" },
	{ key = "BoosterFlight", step = 18, label = "Launched booster flight" },
	{ key = "OnboardingComplete", step = 19, label = "Completed onboarding" },
	{ key = "NormalPurchase", step = 2, label = "Made first purchase", funnel = "FF_FirstPurchase_v1" },
	{ key = "Zone2Egg", step = 2, label = "Returned with zone 2 egg", funnel = "FF_Zone2Egg_v1" },
	{ key = "FirstPenUpgrade", step = 2, label = "Bought first pen upgrade", funnel = "FF_FirstPenUpgrade_v1" },
	{ key = "Zone3Egg", step = 2, label = "Returned with zone 3 egg", funnel = "FF_Zone3Egg_v1" },
	{ key = "Zone4Egg", step = 2, label = "Returned with zone 4 egg", funnel = "FF_Zone4Egg_v1" },
}

const ByKey = {} :: { [string]: Event }
for _, Entry: Event in ipairs(Events) do
	ByKey[Entry.key] = table.freeze(Entry)
end

const StageEvents = table.freeze({
	FlyFirst = "FirstFlight",
	PlaceFirstEgg = "FirstEggReturned",
	WaitFirstEgg = "FirstEggPlaced",
	HatchFirstEgg = "FirstEggReady",
	PlaceFirstPet = "FirstPetHatched",
	UpgradeSled = "FirstPetPlaced",
	BuyGlider = "SledBought",
	LaunchSecond = "StarterGliderBought",
	FlySecond = "SecondFlight",
	PlaceSecondEgg = "SecondRunFinished",
	UpgradeDash = "SecondRunFinished",
	UpgradeHeight = "RampBoosterBought",
	LaunchThird = "RampHeightBought",
	FlyThird = "ThirdFlight",
	PlaceThirdEgg = "ThirdRunFinished",
	BuyBooster = "ThirdRunFinished",
	UpgradeLength = "StarterBoosterBought",
	LaunchBoost = "RampLengthBought",
	Boost = "BoosterFlight",
	Complete = "OnboardingComplete",
})

const Progression = table.freeze({
	"Joined",
	"FirstEggPlaced",
	"OnboardingComplete",
	"NormalPurchase",
	"Zone2Egg",
	"FirstPenUpgrade",
	"Zone3Egg",
	"Zone4Egg",
})

-- Local Functions --
const function IsNonNegativeFinite(Value: any): boolean
	return type(Value) == "number" and Value >= 0 and Value < math.huge
end

-- Functions --

-- ============================================================================
-- 1. FUNNEL ANALYTICS STATE & VALIDATION
-- ============================================================================

--[=[
	Creates an uninitialized analytics funnel tracking state.
	@return State -- Default analytics state record.
]=]
const function Template(): State
	return {
		initialized = false,
		eligible = false,
		inGameSeconds = 0,
		events = {},
		sent = {},
	}
end

--[=[
	Computes the highest contiguous milestone index reached in `Progression`.
	@param observed { [string]: number } -- Map of observed event keys to elapsed seconds.
	@return number -- Contiguous milestone count (`0..#Progression`).
]=]
const function ProgressStep(observed: { [string]: number }): number
	for Index: number, Key: string in ipairs(Progression) do
		if observed[Key] == nil then
			return Index - 1
		end
	end
	return #Progression
end

--[=[
	Validates persisted analytics funnel timestamps and sent markers.
	@param value any -- Candidate saved analytics state.
	@return boolean -- True when all recorded timestamps and sent flags are consistent.
]=]
const function Valid(value: any): boolean
	if
		type(value) ~= "table"
		or type(value.initialized) ~= "boolean"
		or type(value.eligible) ~= "boolean"
		or not IsNonNegativeFinite(value.inGameSeconds)
		or type(value.events) ~= "table"
		or type(value.sent) ~= "table"
	then
		return false
	end

	for Key: any, Seconds: any in pairs(value.events) do
		if type(Key) ~= "string" or not ByKey[Key] or not IsNonNegativeFinite(Seconds) or Seconds > value.inGameSeconds then
			return false
		end
	end
	for Key: any, WasSent: any in pairs(value.sent) do
		if WasSent ~= true or value.events[Key] == nil then
			return false
		end
	end
	return true
end

const ProgressAnalyticsRules = table.freeze({
	Events = table.freeze(Events),
	ByKey = table.freeze(ByKey),
	StageEvents = StageEvents,
	Progression = Progression,
	progressStep = ProgressStep,
	template = Template,
	valid = Valid,
})

return ProgressAnalyticsRules
