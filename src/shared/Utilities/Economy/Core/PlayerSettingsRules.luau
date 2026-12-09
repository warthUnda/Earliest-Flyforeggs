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
const DEFAULTS = SystemsConfigs.PlayerSettings.Defaults

-- Functions --

-- ============================================================================
-- 1. PLAYER SETTINGS VALIDATION & RECONCILIATION
-- ============================================================================

--[=[
	Validates a single player setting key/value pair against `SystemsConfigs.PlayerSettings.Defaults`.
	@param key any -- Setting key (`"music"`, `"sfx"`, `"ownPets"`, `"otherPets"`).
	@param value any -- Candidate setting value.
	@return boolean -- True if `key` exists and `value` matches its expected type/range.
]=]
const function Valid(key: any, value: any): boolean
	if type(key) ~= "string" then
		return false
	end
	const DefaultValue = DEFAULTS[key]
	if type(DefaultValue) == "number" then
		return type(value) == "number" and value >= 0 and value <= 1
	end
	return type(DefaultValue) == "boolean" and type(value) == "boolean"
end

--[=[
	Reconciles a saved settings dictionary against defaults, discarding unknown or out-of-range fields.
	@param saved any -- Candidate persisted settings table.
	@return { [string]: any } -- Sanitized settings map containing all default keys.
]=]
const function Reconcile(saved: any): { [string]: any }
	const Result = table.clone(DEFAULTS)
	if type(saved) == "table" then
		const SavedMap = saved :: { [string]: any }
		for Key: string in pairs(DEFAULTS) do
			if Valid(Key, SavedMap[Key]) then
				Result[Key] = SavedMap[Key]
			end
		end
	end
	return Result
end

const PlayerSettingsRules = table.freeze({
	defaults = DEFAULTS,
	valid = Valid,
	reconcile = Reconcile,
})

return PlayerSettingsRules
