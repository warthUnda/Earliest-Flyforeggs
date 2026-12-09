--!strict
--!native
--!optimize 2

-- Static References --
const ConfigsFolder = script.Parent:WaitForChild("Configs") :: Folder

-- Libraries --
const CourseLayoutConfig = require(ConfigsFolder:WaitForChild("CourseLayoutConfig"))
const EconomyConfig = require(ConfigsFolder:WaitForChild("EconomyConfig"))
const GlideTuningConfig = require(ConfigsFolder:WaitForChild("GlideTuningConfig"))
const MonetizationConfig = require(ConfigsFolder:WaitForChild("MonetizationConfig"))
const PlayerSettingsConfig = require(ConfigsFolder:WaitForChild("PlayerSettingsConfig"))

-- Tables --
const SystemsConfigs = table.freeze({
	CourseLayout = CourseLayoutConfig,
	Economy = EconomyConfig,
	GlideTuning = GlideTuningConfig,
	Monetization = MonetizationConfig,
	PlayerSettings = PlayerSettingsConfig,
})

return SystemsConfigs
