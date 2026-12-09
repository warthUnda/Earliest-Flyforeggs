--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const RunSettlement = require(Utilities:WaitForChild("Flight"):WaitForChild("Core"):WaitForChild("RunSettlement"))
const RewardHandoff = require(Utilities:WaitForChild("UI"):WaitForChild("Controller"):WaitForChild("RewardHandoff"))
const LandingConfetti = require(script.Parent:WaitForChild("LandingConfetti"))
const RunResultsPanelHelper = require(script.Parent:WaitForChild("RunResultsPanelHelper"))
const RunResultsLayoutHelper = require(script.Parent:WaitForChild("RunResultsLayoutHelper"))

-- Configs --
type PendingReward = RunResultsLayoutHelper.PendingReward

export type RunResultsController = {
	destroy: () -> (),
}

-- Tables --
const RunResults = {}

-- Functions --

-- ============================================================================
-- 1. RUN RESULTS MOUNT
-- ============================================================================

--[=[
	Mounts the post-glide RunResultsGui summary card, landing confetti, and currency handoff presenter.
	@param playerGui Target PlayerGui container.
	@return RunResultsController with destroy callback.
]=]
function RunResults.mount(playerGui: PlayerGui): RunResultsController
	const LocalPlayer = Players.LocalPlayer
	const Lifetime, Travel = Janitor.new(), Janitor.new()
	Lifetime:Add(Travel, "Destroy")

	local IsDestroyed, LastConfettiRunId = false, 0
	const Confetti = LandingConfetti.mount(playerGui)
	Lifetime:Add(Confetti, "Destroy")

	const function CelebrateRun(RunId: any)
		const IsValidRun = type(RunId) == "number" and RunId > LastConfettiRunId and RunId < math.huge and RunId % 1 == 0
		if IsDestroyed or not IsValidRun then
			return
		end
		const Character = LocalPlayer.Character
		const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
		if Humanoid and Humanoid.Health > 0 then
			LastConfettiRunId = RunId
			Confetti.play()
		end
	end

	const function CelebrateEgg()
		const CaptureState = LocalPlayer:GetAttribute("NestCaptureState")
		const HasApexEgg = type(LocalPlayer:GetAttribute("ApexEggId")) == "string"
		const IsApexLanding = (CaptureState == "Landing" or CaptureState == "Celebrating") and HasApexEgg
		if LocalPlayer:GetAttribute("UiRunPhase") == "landed" and (CaptureState == "Walking" or IsApexLanding) then
			CelebrateRun(LocalPlayer:GetAttribute("RunTraceRunId"))
		end
	end

	Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("NestCaptureState"):Connect(CelebrateEgg))
	Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("ApexEggId"):Connect(CelebrateEgg))

	const LandingSounds = RunResultsPanelHelper.createLandingSounds(Lifetime)
	const Ui = RunResultsPanelHelper.createPanelUi(playerGui, Lifetime)

	local LastSoundRunId: number? = nil
	const ResultAtom = Charm.atom(nil :: RunSettlement.Result?)
	local PendingRewardState: PendingReward? = nil
	local ShownAt, ViewportScale = 0, 1

	const function UpdateLayout()
		ViewportScale = RunResultsLayoutHelper.layoutPanel(Ui, Lifetime, ViewportScale)
	end

	const function Hide()
		if PendingRewardState then
			RewardHandoff.release("coins", PendingRewardState.coins, PendingRewardState.runId)
			RewardHandoff.release("luck", PendingRewardState.luck, PendingRewardState.runId)
			PendingRewardState = nil
		end
		Lifetime:Remove("PendingDismissal")
		const Current = ResultAtom()
		if Current then
			playerGui:SetAttribute("DismissedRunResult", Current.runId)
		end
		Lifetime:Remove("Entrance")
		Lifetime:Remove("EntrancePosition")
		Lifetime:Remove("Exit")
		Lifetime:Remove("ExitComplete")
		for _, Key: string in ipairs(RunResultsPanelHelper.STAT_KEYS) do
			Lifetime:Remove(Key .. "Pulse")
			Ui.Rows[Key].pulse.Scale = 1
		end
		Ui.Gui.Enabled, Ui.Gui.DisplayOrder = false, 39
		ResultAtom(nil)
	end

	const function ReturnToStation()
		if not Ui.Gui.Enabled then
			return
		end
		if LocalPlayer:GetAttribute("NestCaptureState") == "Returning" then
			Ui.Gui.DisplayOrder = 1001
			const Current = ResultAtom()
			if Current then
				playerGui:SetAttribute("DismissedRunResult", Current.runId)
			end
		end
		if Ui.Gui.DisplayOrder ~= 1001 or Lifetime:Get("Exit") then
			return
		end
		Lifetime:Remove("PendingDismissal")

		const CoveredAt = playerGui:GetAttribute("RunReturnCoveredAt")
		const Current = ResultAtom()
		if not Current or (type(CoveredAt) ~= "number" and LocalPlayer:GetAttribute("NestCaptureState") == "Returning") then
			return
		end

		const TargetTime = math.max(ShownAt + 5, if type(CoveredAt) == "number" then CoveredAt + 0.15 else 0)
		Lifetime:Add(task.delay(math.max(0, TargetTime - os.clock()), function()
			Lifetime:RemoveNoClean("PendingDismissal")
			if ResultAtom() ~= Current or not Ui.Gui.Enabled then
				return
			end
			playerGui:SetAttribute("DismissedRunResult", Current.runId)
			const Gain = PendingRewardState
			PendingRewardState = nil
			RunResultsLayoutHelper.playExitAndHandoff(Ui, Lifetime, Travel, Gain, Hide)
		end), true, "PendingDismissal")
	end

	Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("NestCaptureState"):Connect(ReturnToStation))
	Lifetime:Add(playerGui:GetAttributeChangedSignal("RunReturnCoveredAt"):Connect(ReturnToStation))

	Lifetime:Add(Charm.subscribe(ResultAtom, function(Current: RunSettlement.Result?)
		if not Current then
			return
		end
		Lifetime:Remove("PendingDismissal")
		Lifetime:Remove("Exit")
		Lifetime:Remove("ExitComplete")
		Ui.Gui.DisplayOrder, ShownAt = 39, os.clock()
		ViewportScale = RunResultsLayoutHelper.populateResult(Ui, Current, Lifetime, ViewportScale)
		ReturnToStation()
	end), true)

	const function Receive(IsInitial: boolean?)
		const Character = LocalPlayer.Character
		const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
		const Encoded = LocalPlayer:GetAttribute("UiRunResult")
		if type(Encoded) ~= "string" then
			if ResultAtom() then
				Hide()
			end
			return
		end

		const Decoded = RunResultsLayoutHelper.parseRunResult(Encoded)
		if not Decoded then
			return
		end

		const function ReleaseHiddenReward()
			Travel:Cleanup()
			RewardHandoff.release("coins", Decoded.total, Decoded.runId)
			RewardHandoff.release("luck", Decoded.luckGain, Decoded.runId)
		end

		const RunPhase = LocalPlayer:GetAttribute("UiRunPhase")
		const ShouldDismissInitial = IsInitial and (LocalPlayer:GetAttribute("NestCaptureState") == "Returning" or RunPhase == "readied" or RunPhase == "sliding")
		if ShouldDismissInitial then
			ReleaseHiddenReward()
			playerGui:SetAttribute("DismissedRunResult", Decoded.runId)
			return
		end
		if (Humanoid and Humanoid.Health <= 0) or playerGui:GetAttribute("DismissedRunResult") == Decoded.runId or (IsInitial and RunPhase == "gliding") then
			ReleaseHiddenReward()
			return
		end
		const Current = ResultAtom()
		if Current and Current.runId == Decoded.runId then
			return
		end

		if not IsInitial and LastSoundRunId ~= Decoded.runId then
			LastSoundRunId = Decoded.runId
			if Decoded.newBests.Distance then
				CelebrateRun(Decoded.runId)
			end
			for _, LandingSound: Sound in ipairs(LandingSounds) do
				LandingSound:Stop()
				LandingSound:Play()
			end
		end

		Travel:Cleanup()
		if PendingRewardState then
			RewardHandoff.release("coins", PendingRewardState.coins, PendingRewardState.runId)
			RewardHandoff.release("luck", PendingRewardState.luck, PendingRewardState.runId)
		end
		PendingRewardState = { coins = Decoded.total, luck = Decoded.luckGain, runId = Decoded.runId }
		ResultAtom(Decoded)
	end

	Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("UiRunResult"):Connect(function()
		Receive(false)
	end))
	Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("UiRunPhase"):Connect(function()
		const RunPhase = LocalPlayer:GetAttribute("UiRunPhase")
		if RunPhase == "readied" or RunPhase == "sliding" then
			Confetti.clear()
			Hide()
		elseif RunPhase == "landed" then
			CelebrateEgg()
			Receive(false)
		end
	end))

	const function WatchCharacter(Character: Model)
		Hide()
		Lifetime:Remove("Death")
		Lifetime:Remove("HumanoidAdded")
		const function WatchHumanoid(Child: Instance)
			if Child:IsA("Humanoid") then
				Lifetime:Add(Child.Died:Connect(function()
					Confetti.clear()
					Hide()
				end), "Disconnect", "Death")
			end
		end
		const Humanoid = Character:FindFirstChildOfClass("Humanoid")
		if Humanoid then
			WatchHumanoid(Humanoid)
		else
			Lifetime:Add(Character.ChildAdded:Connect(WatchHumanoid), "Disconnect", "HumanoidAdded")
		end
	end

	Lifetime:Add(LocalPlayer.CharacterAdded:Connect(WatchCharacter))
	Lifetime:Add(LocalPlayer.CharacterRemoving:Connect(function()
		Confetti.clear()
		Hide()
	end))
	if LocalPlayer.Character then
		WatchCharacter(LocalPlayer.Character)
	end

	const function WatchCamera()
		Lifetime:Remove("Viewport")
		const CurrentCamera = Workspace.CurrentCamera
		if CurrentCamera then
			Lifetime:Add(CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(UpdateLayout), "Disconnect", "Viewport")
		end
		UpdateLayout()
	end

	Lifetime:Add(Ui.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(UpdateLayout))
	Lifetime:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(WatchCamera))
	WatchCamera()
	Receive(true)

	return {
		destroy = function()
			if not IsDestroyed then
				IsDestroyed = true
				Hide()
				Lifetime:Destroy()
			end
		end,
	}
end

return RunResults
