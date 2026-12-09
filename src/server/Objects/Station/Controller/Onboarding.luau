--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players

-- Static References --
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Berths = require(script.Parent:WaitForChild("Berths"))
const SledUpgrades = require(script.Parent:WaitForChild("SledUpgrades"))
const RampStages = require(script.Parent:WaitForChild("RampStages"))
const DashPanels = require(script.Parent:WaitForChild("DashPanels"))
const LipStages = require(script.Parent:WaitForChild("LipStages"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const POLL_STEP_SECONDS = 0.1
const RESTORE_TIMEOUT_SECONDS = 60
const RETRY_DELAY_SECONDS = 3

-- Tables --
const PriceConnections = {} :: { [Player]: RBXScriptConnection }
const Onboarding = {}

-- Functions --
-- ============================================================================
-- 1. STATION RESTORATION & ONBOARDING PRICE REFRESH
-- ============================================================================

const function RefreshAllPrices(TargetPlayer: Player)
	SledUpgrades.refreshFor(TargetPlayer)
	RampStages.refreshFor(TargetPlayer)
	DashPanels.refreshFor(TargetPlayer)
	LipStages.refreshFor(TargetPlayer)
end

const function WaitStationReady(TargetPlayer: Player, Deadline: number): boolean
	while TargetPlayer.Parent == Players and os.clock() < Deadline do
		const BerthNumber = Berths.berthOf(TargetPlayer)
		const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
		const IsReady = BossProgress.dataOf(TargetPlayer) ~= nil
			and WorldRecord ~= nil
			and not WorldRecord.plate:GetAttribute("Morphing")
			and not WorldRecord.plate:GetAttribute("LipMorphing")
		if IsReady then
			return true
		end
		task.wait(POLL_STEP_SECONDS)
	end
	return false
end

const function RestoreAttempt(TargetPlayer: Player): boolean
	while TargetPlayer.Parent == Players and not TargetPlayer:GetAttribute("PlayerDataReady") do
		task.wait(POLL_STEP_SECONDS)
	end
	if TargetPlayer.Parent ~= Players then
		return false
	end

	const Deadline = os.clock() + RESTORE_TIMEOUT_SECONDS
	if not WaitStationReady(TargetPlayer, Deadline) then
		return false
	end
	if
		not SledUpgrades.restoreFor(TargetPlayer)
		or not RampStages.restoreFor(TargetPlayer)
		or not WaitStationReady(TargetPlayer, Deadline)
		or not DashPanels.restoreFor(TargetPlayer)
		or not LipStages.restoreFor(TargetPlayer)
	then
		return false
	end

	const Completed = WaitStationReady(TargetPlayer, Deadline)
	if Completed then
		RefreshAllPrices(TargetPlayer)
	end
	return Completed
end

const function RestoreLoop(TargetPlayer: Player)
	while TargetPlayer.Parent == Players do
		const CallOk: boolean, RestoredOrErr: any = pcall(RestoreAttempt, TargetPlayer)
		if CallOk and RestoredOrErr == true then
			TargetPlayer:SetAttribute("OnboardingRestoring", nil)
			return
		end
		if TargetPlayer.Parent == Players then
			warn(`[Onboarding] Retrying station restoration for {TargetPlayer.UserId}: {tostring(RestoredOrErr)}`)
			task.wait(RETRY_DELAY_SECONDS)
		end
	end
end

const function WatchPlayer(TargetPlayer: Player)
	PriceConnections[TargetPlayer] = TargetPlayer:GetAttributeChangedSignal("OnboardingStage"):Connect(function()
		RefreshAllPrices(TargetPlayer)
	end)
	TargetPlayer:SetAttribute("OnboardingRestoring", true)
	task.defer(RestoreLoop, TargetPlayer)
end

--[=[
	Starts station restoration and onboarding price listeners for all joining and present players.
]=]
function Onboarding.start()
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		const ExistingConnection = PriceConnections[LeavingPlayer]
		if ExistingConnection then
			ExistingConnection:Disconnect()
		end
		PriceConnections[LeavingPlayer] = nil
	end)
	Players.PlayerAdded:Connect(WatchPlayer)
	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		WatchPlayer(PresentPlayer)
	end
end

return table.freeze(Onboarding)
