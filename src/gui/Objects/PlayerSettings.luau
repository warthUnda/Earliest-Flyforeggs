--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const EconomyCore = Utilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const NetworkController = Utilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const StationNetwork = require(NetworkController:WaitForChild("StationNetwork"))
const PlayerSettingsRules = require(EconomyCore:WaitForChild("PlayerSettingsRules"))
const PlayerSettingsMediaHelper = require(script.Parent:WaitForChild("PlayerSettingsMediaHelper"))
const PlayerSettingsScreenHelper = require(script.Parent:WaitForChild("PlayerSettingsScreenHelper"))

-- Configs --
type SettingsAtoms = PlayerSettingsMediaHelper.SettingsAtoms

export type SettingsController = {
	setVolume: (category: "music" | "sfx", value: number) -> (),
	setPetVisibility: (own: boolean, visible: boolean) -> (),
	destroy: () -> (),
}

type SessionRecord = {
	state: SettingsAtoms,
	dirty: { [string]: any },
	controller: SettingsController?,
}

-- Tables --
const PlayerSettings = {}
const ActiveSessions = setmetatable({}, { __mode = "k" }) :: { [PlayerGui]: SessionRecord }

-- Local Functions --
const function ReadAtom(State: SettingsAtoms, Key: string): any
	if Key == "music" then
		return State.music
	elseif Key == "sfx" then
		return State.sfx
	elseif Key == "ownPets" then
		return State.ownPets
	end
	return State.otherPets
end

-- Functions --

-- ============================================================================
-- 1. PLAYER SETTINGS LIFECYCLE
-- ============================================================================

--[=[
	Mounts audio volume routing, pet visibility filtering, and SettingsGui bindings on PlayerGui.
	@param playerGui Target PlayerGui container.
	@return SettingsController handle.
]=]
function PlayerSettings.mount(playerGui: PlayerGui): SettingsController
	local Session = ActiveSessions[playerGui]
	if not Session then
		const DefaultMusic = if type(PlayerSettingsRules.defaults.music) == "number"
			then PlayerSettingsRules.defaults.music
			else 0.5
		Session = {
			state = {
				music = Charm.atom(DefaultMusic),
				sfx = Charm.atom(1),
				ownPets = Charm.atom(true),
				otherPets = Charm.atom(true),
			},
			dirty = {},
			controller = nil,
		}
		ActiveSessions[playerGui] = Session
	end

	const State = Session.state
	const Dirty = Session.dirty
	if Session.controller then
		Session.controller.destroy()
	end

	const Cleanup = Janitor.new()
	local IsAlive = true
	local IsLoaded = false
	const LocalPlayer = Players.LocalPlayer
	const Controller = {} :: SettingsController
	Session.controller = Controller

	const function Flush()
		Cleanup:Remove("settingsSave")
		if IsLoaded and next(Dirty) then
			StationNetwork.packets.UpdatePlayerSettings.send(table.clone(Dirty) :: StationNetwork.PlayerSettingsPatch)
			table.clear(Dirty)
		end
	end

	const function LoadSavedSettings()
		const Encoded = LocalPlayer:GetAttribute("PlayerSettingsJSON")
		if type(Encoded) ~= "string" or IsLoaded then
			return
		end
		const Ok, Saved = pcall(HttpService.JSONDecode, HttpService, Encoded)
		if not Ok then
			return
		end
		for Key: string, Value: any in pairs(PlayerSettingsRules.reconcile(Saved)) do
			if Dirty[Key] == nil then
				const TargetAtom = ReadAtom(State, Key)
				TargetAtom(Value)
			end
		end
		IsLoaded = true
		Flush()
	end

	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("PlayerSettingsJSON"):Connect(LoadSavedSettings))
	LoadSavedSettings()

	const MediaContext = PlayerSettingsMediaHelper.mountMedia(playerGui, Cleanup, State)
	const Screens = {} :: { [ScreenGui]: any }

	const function SetSetting(Key: string, Value: any)
		const TargetAtom = ReadAtom(State, Key)
		if TargetAtom() == Value then
			return
		end
		TargetAtom(Value)
		Dirty[Key] = Value
		Cleanup:Remove("settingsSave")
		Cleanup:Add(
			task.delay(0.25, function()
				-- Remove ownership before flushing so the running thread is not cancelled.
				Cleanup:RemoveNoClean("settingsSave")
				Flush()
			end),
			true,
			"settingsSave"
		)
	end

	const function BindCandidate(Candidate: Instance)
		PlayerSettingsScreenHelper.bindSettingsScreen(playerGui, Cleanup, Screens, State, SetSetting, Flush, Candidate)
	end

	function Controller.setVolume(category: "music" | "sfx", value: number)
		assert(category == "music" or category == "sfx", "Unknown sound category")
		assert(
			type(value) == "number" and value == value and value >= 0 and value <= 1,
			"Volume must be between 0 and 1"
		)
		if IsAlive then
			SetSetting(category, value)
		end
	end

	function Controller.setPetVisibility(own: boolean, visible: boolean)
		assert(type(own) == "boolean" and type(visible) == "boolean", "Pet visibility must be boolean")
		if IsAlive then
			SetSetting(if own then "ownPets" else "otherPets", visible)
		end
	end

	for _, ChildGui: Instance in ipairs(playerGui:GetChildren()) do
		BindCandidate(ChildGui)
	end

	local IsQueued = false
	Cleanup:Add(playerGui.DescendantAdded:Connect(function()
		if IsQueued then
			return
		end
		IsQueued = true
		task.defer(function()
			IsQueued = false
			if IsAlive then
				for _, ChildGui: Instance in ipairs(playerGui:GetChildren()) do
					BindCandidate(ChildGui)
				end
			end
		end)
	end))

	function Controller.destroy()
		if not IsAlive then
			return
		end
		IsAlive = false
		Flush()
		Cleanup:Destroy()
		PlayerSettingsMediaHelper.teardownMedia(MediaContext)
		if Session.controller == Controller then
			Session.controller = nil
		end
	end

	Cleanup:Add(playerGui.Destroying:Connect(Controller.destroy))
	return Controller
end

--[=[
	Unmounts and destroys any active PlayerSettings controller on PlayerGui.
	@param playerGui Target PlayerGui container.
]=]
function PlayerSettings.unmount(playerGui: PlayerGui)
	const Session = ActiveSessions[playerGui]
	if Session and Session.controller then
		Session.controller.destroy()
	end
end

return PlayerSettings
