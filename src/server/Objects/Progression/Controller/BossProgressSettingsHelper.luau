--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService

-- Static References --
const ServerPackages = ServerScriptService:WaitForChild("ServerPackages") :: Folder
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const EconomyCore = SharedUtilities:WaitForChild("Economy"):WaitForChild("Core") :: Folder
const NetworkController = SharedUtilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

-- Libraries --
const ProfileStore = require(ServerPackages:WaitForChild("profilestorev2"))
const SettingsRules = require(EconomyCore:WaitForChild("PlayerSettingsRules"))
const Network = require(NetworkController:WaitForChild("GliderNetwork"))
const StationNetwork = require(NetworkController:WaitForChild("StationNetwork"))
const SchemaHelper = require(script.Parent:WaitForChild("BossProgressSchemaHelper"))
const SessionHelper = require(script.Parent:WaitForChild("BossProgressSessionHelper"))

-- Configs --
type PlayerData = SchemaHelper.PlayerData
type Profile = SchemaHelper.Profile
type SaveRequest = SchemaHelper.SaveRequest

export type StartupContext = {
	storeName: string,
	profiles: { [Player]: Profile },
	saveRequests: { [Player]: SaveRequest },
	settingsBudgets: { [Player]: { at: number, tokens: number } },
	lastSettingsSave: any,
	sessionContext: SessionHelper.SessionContext,
	dataOf: (Player) -> PlayerData?,
	save: (Player) -> boolean,
	settlePetIncome: (Player) -> number?,
	claimDailyReward: (Player, number) -> (boolean, string),
	releasePlayer: (Player) -> (),
}

-- Tables --
const BossProgressSettingsHelper = {}

-- Functions --

-- ============================================================================
-- 1. PLAYER SETTINGS, PROFILE RUNTIME LOOP & LIFECYCLE BINDINGS
-- ============================================================================

--[=[
	Mounts ReplicatedStorage.UpdatePlayerSettings, ProfileStore error recovery,
	ClaimDailyReward network callback, PlayerAdded/PlayerRemoving lifecycle hooks,
	and the 3-second passive income / dirty save flush loop.

	@param Context StartupContext -- BossProgress runtime bindings.
]=]
function BossProgressSettingsHelper.StartRuntime(Context: StartupContext)
	ProfileStore.OnError:Connect(function(_Message: any, StoreName: any, Key: any)
		if StoreName ~= Context.storeName then
			return
		end
		for ConnectedPlayer: Player, Request: SaveRequest in Context.saveRequests do
			if tostring(ConnectedPlayer.UserId) == Key then
				Request.dirty, Request.saving = true, false
			end
		end
	end)

	StationNetwork.packets.UpdatePlayerSettings.listen(function(Values: StationNetwork.PlayerSettingsPatch, TargetPlayer: Player?)
		if not TargetPlayer then
			return
		end
		const Now = os.clock()
		const Budget = Context.settingsBudgets[TargetPlayer] or { at = Now, tokens = 8 }
		Context.settingsBudgets[TargetPlayer] = Budget
		Budget.tokens, Budget.at = math.min(8, Budget.tokens + (Now - Budget.at) * 10), Now
		if Budget.tokens < 1 then
			return
		end
		Budget.tokens -= 1

		const Data = Context.dataOf(TargetPlayer)
		if not Data or type(Values) ~= "table" then
			return
		end
		local Changed = false :: boolean
		for Key: string in SettingsRules.defaults do
			const Value = (Values :: { [string]: any })[Key]
			if SettingsRules.valid(Key, Value) and Data.Settings[Key] ~= Value then
				Data.Settings[Key], Changed = Value, true
			end
		end
		if Changed then
			TargetPlayer:SetAttribute("PlayerSettingsJSON", HttpService:JSONEncode(Data.Settings))
			if os.clock() - (Context.lastSettingsSave[TargetPlayer] or -math.huge) >= 5 then
				Context.lastSettingsSave[TargetPlayer] = os.clock()
				Context.save(TargetPlayer)
			end
		end
	end)

	Network.queries.ClaimDailyReward.listen(function(DayIndex: number, TargetPlayer: Player): Network.ActionResponse
		if TargetPlayer.Parent ~= Players then
			return { ok = false, message = "Disconnected" }
		end
		const Succeeded: boolean, Message: string = Context.claimDailyReward(TargetPlayer, DayIndex)
		return { ok = Succeeded, message = Message }
	end)
	Players.PlayerAdded:Connect(function(JoinedPlayer: Player)
		task.spawn(SessionHelper.LoadProfile, Context.sessionContext, JoinedPlayer)
	end)
	Players.PlayerRemoving:Connect(Context.releasePlayer)

	local Elapsed = 0 :: number
	RunService.Heartbeat:Connect(function(DeltaTime: number)
		Elapsed += DeltaTime
		if Elapsed < 3 then
			return
		end
		Elapsed = 0
		for ActivePlayer: Player in Context.profiles do
			Context.settlePetIncome(ActivePlayer)
			const Request = Context.saveRequests[ActivePlayer]
			if Request and Request.dirty and not Request.saving and os.clock() >= Request.nextAt and Context.dataOf(ActivePlayer) then
				Request.dirty, Request.saving, Request.nextAt = false, true, os.clock() + 5
				Context.profiles[ActivePlayer]:Save()
			end
		end
	end)

	for _, ExistingPlayer: Player in Players:GetPlayers() do
		task.spawn(SessionHelper.LoadProfile, Context.sessionContext, ExistingPlayer)
	end
end

return BossProgressSettingsHelper
