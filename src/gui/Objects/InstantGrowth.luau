--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const SystemsConfigs = require(Shared:WaitForChild("SystemsConfigs"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const GliderNetwork = require(Utilities:WaitForChild("Network"):WaitForChild("Controller"):WaitForChild("GliderNetwork"))
const InstantGrowthHelper = require(script.Parent:WaitForChild("InstantGrowthHelper"))

-- Configs --
const GROWTH_CONFIG = SystemsConfigs.Monetization.instantGrowth
const PROMPT_RANGE, PROMPT_HOLD_SECONDS, MINIMUM_REMAINING = GROWTH_CONFIG.range, GROWTH_CONFIG.holdSeconds, GROWTH_CONFIG.minimumRemaining

-- Tables --
const InstantGrowth = {}

-- Local Functions --
const function ReadCredits(TargetPlayer: Player): number
	const RawCredits = TargetPlayer:GetAttribute("InstantGrowthCredits")
	return if type(RawCredits) == "number" then RawCredits else 0
end

const function ResolveEggId(TargetModel: Model): string
	const Attr = TargetModel:GetAttribute("EggId")
	return if type(Attr) == "string" then Attr else TargetModel.Name
end

-- Functions --
-- ============================================================================
-- 1. INSTANT GROWTH MOUNT
-- ============================================================================

--[=[
	Mounts the station placed-egg instant-growth world prompt and monetization request handler.
	@param playerGui Target PlayerGui container.
	@return Teardown callback.
]=]
function InstantGrowth.mount(playerGui: PlayerGui): () -> ()
	const LocalPlayer = Players.LocalPlayer
	const Cleanup, FolderCleanup, TargetCleanup = Janitor.new(), Janitor.new(), Janitor.new()
	Cleanup:Add(FolderCleanup)
	Cleanup:Add(TargetCleanup)

	const Ui = InstantGrowthHelper.createWorldUi(Cleanup, playerGui, PROMPT_RANGE, RusticAssets.InstantGrowthPrompt)
	local ActiveFolder: Instance? = nil
	local ActiveTarget: Model?, ActivePrompt: ProximityPrompt?, AwaitingTarget: Model? = nil, nil, nil
	local Records = {} :: { [Model]: boolean }
	local IsBusy, IsAlive, Elapsed = false, true, 0
	local PointerInput: InputObject? = nil
	local CurrentInputType = Enum.ProximityPromptInputType.Keyboard
	local StatusMessage: string? = nil

	const function UpdateHint()
		const Instruction = if CurrentInputType == Enum.ProximityPromptInputType.Touch
			then "Hold to grow"
			elseif CurrentInputType == Enum.ProximityPromptInputType.Gamepad then "Hold"
			else "Hold E"
		Ui.WorldHint.Text = StatusMessage or Instruction
		Ui.WorldKey.Visible = CurrentInputType == Enum.ProximityPromptInputType.Gamepad and StatusMessage == nil
		if Ui.WorldKey.Visible then
			Ui.WorldKey.Image = UserInputService:GetImageForKeyCode(Enum.KeyCode.ButtonX)
		end
	end

	const function SetWorldVisible(Visible: boolean)
		Ui.World.Enabled, Ui.World.Active, Ui.WorldButton.Active = Visible, Visible, Visible
	end

	const function ResetHold()
		TargetCleanup:Remove("WorldHoldTween")
		Ui.WorldProgress.Size = UDim2.fromOffset(0, 3)
	end

	const function ReleaseHold()
		PointerInput = nil
		if ActivePrompt and ActivePrompt.Parent then
			ActivePrompt:InputHoldEnd()
		end
		ResetHold()
	end

	const function IsEligible(Candidate: Model?): boolean
		return InstantGrowthHelper.isEligible(Candidate, ActiveFolder, LocalPlayer.UserId, MINIMUM_REMAINING)
	end

	local SendRequest: (TargetModel: Model, RedeemOnly: boolean) -> ()
	SendRequest = function(TargetModel: Model, RedeemOnly: boolean)
		const IsControllerGated = not RedeemOnly and playerGui:GetAttribute("ControllerUiActive") == true
		if IsBusy or not IsEligible(TargetModel) or LocalPlayer:GetAttribute("UiAtStation") ~= true or IsControllerGated then
			return
		end

		IsBusy = true
		SetWorldVisible(false)
		ReleaseHold()
		if ActivePrompt then
			ActivePrompt.Enabled = false
		end
		if ReadCredits(LocalPlayer) <= 0 and not RedeemOnly then
			AwaitingTarget = TargetModel
		end

		const Ok, Result = pcall(GliderNetwork.queries.RequestInstantGrowth.invoke, {
			eggId = ResolveEggId(TargetModel),
			redeemOnly = RedeemOnly == true,
		})
		if not IsAlive then
			return
		end

		IsBusy = false
		const Succeeded = Ok and Result ~= nil and Result.ok
		const ResolvedMessage = if Ok and Result then Result.message else "Please try again shortly."
		if not Succeeded then
			AwaitingTarget = nil
		end
		StatusMessage = ResolvedMessage
		UpdateHint()
		Ui.Gui:SetAttribute("LastRequestSucceeded", Succeeded)
		Ui.Gui:SetAttribute("LastMessage", ResolvedMessage)

		if AwaitingTarget == TargetModel and ReadCredits(LocalPlayer) > 0 then
			AwaitingTarget = nil
			if IsEligible(TargetModel) then
				Cleanup:Add(task.defer(SendRequest, TargetModel, true), true, "Redeem")
			end
		end
	end

	const function SelectTarget(NextModel: Model?)
		if ActiveTarget == NextModel then
			return
		end
		ReleaseHold()
		TargetCleanup:Cleanup()
		ActiveTarget, ActivePrompt, StatusMessage, Ui.World.Adornee = NextModel, nil, nil, nil
		SetWorldVisible(false)
		UpdateHint()
		Ui.Gui:SetAttribute("TargetEggId", if NextModel then ResolveEggId(NextModel) else nil)

		if NextModel and NextModel.PrimaryPart then
			ActivePrompt = InstantGrowthHelper.attachTargetPrompt(Ui, TargetCleanup, NextModel, PROMPT_HOLD_SECONDS, PROMPT_RANGE, {
				OnShown = function(NextInputType: Enum.ProximityPromptInputType)
					CurrentInputType = NextInputType
					UpdateHint()
					SetWorldVisible(not IsBusy)
				end,
				OnHidden = function()
					SetWorldVisible(false)
					ReleaseHold()
				end,
				OnResetHold = ResetHold,
				OnTriggered = function()
					SendRequest(NextModel, false)
				end,
			})
		end
	end

	const function BindFolder(NextFolder: Instance?)
		SelectTarget(nil)
		FolderCleanup:Cleanup()
		ActiveFolder, Records = NextFolder, {}
		if not NextFolder then
			return
		end
		const function AddChild(Candidate: Instance)
			if Candidate:IsA("Model") then
				Records[Candidate] = true
			end
		end
		for _, Child: Instance in ipairs(NextFolder:GetChildren()) do
			AddChild(Child)
		end
		FolderCleanup:Add(NextFolder.ChildAdded:Connect(AddChild))
		FolderCleanup:Add(NextFolder.ChildRemoved:Connect(function(Removed: Instance)
			if Removed:IsA("Model") then
				Records[Removed] = nil
				if ActiveTarget == Removed then
					SelectTarget(nil)
				end
			end
		end))
	end

	Cleanup:Add(Ui.WorldButton.InputBegan:Connect(function(Input: InputObject)
		const IsPointer = Input.UserInputType == Enum.UserInputType.Touch
			or Input.UserInputType == Enum.UserInputType.MouseButton1
			or Input.KeyCode == Enum.KeyCode.ButtonA
		const IsReady = not PointerInput and Ui.WorldButton.Active and ActivePrompt and ActivePrompt.Enabled
		const IsUnblocked = not GuiService.MenuIsOpen and playerGui:GetAttribute("ControllerUiActive") ~= true and UserInputService:GetFocusedTextBox() == nil
		if IsReady and IsUnblocked and IsPointer and Input.UserInputState ~= Enum.UserInputState.Change and ActivePrompt then
			PointerInput = Input
			ActivePrompt:InputHoldBegin()
		end
	end))
	const function EndPointerHold(Input: InputObject)
		if Input == PointerInput then
			ReleaseHold()
		end
	end
	Cleanup:Add(Ui.WorldButton.InputEnded:Connect(EndPointerHold))
	Cleanup:Add(UserInputService.InputEnded:Connect(EndPointerHold))
	Cleanup:Add(UserInputService.WindowFocusReleased:Connect(ReleaseHold))
	Cleanup:Add(GuiService.MenuOpened:Connect(ReleaseHold))
	Cleanup:Add(UserInputService.TextBoxFocused:Connect(ReleaseHold))
	Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		ReleaseHold()
		const Preferred = UserInputService.PreferredInput
		CurrentInputType = if Preferred == Enum.PreferredInput.Gamepad or Preferred == Enum.PreferredInput.MicroGamepad
			then Enum.ProximityPromptInputType.Gamepad
			elseif Preferred == Enum.PreferredInput.Touch then Enum.ProximityPromptInputType.Touch
			else Enum.ProximityPromptInputType.Keyboard
		UpdateHint()
	end))
	Cleanup:Add(UserInputService.GamepadConnected:Connect(UpdateHint))
	Cleanup:Add(UserInputService.LastInputTypeChanged:Connect(function(Kind: Enum.UserInputType)
		if Kind.Name:sub(1, 7) == "Gamepad" then
			UpdateHint()
		end
	end))
	Cleanup:Add(UserInputService.GamepadDisconnected:Connect(function()
		ReleaseHold()
		UpdateHint()
	end))
	Cleanup:Add(playerGui:GetAttributeChangedSignal("ControllerUiActive"):Connect(function()
		if playerGui:GetAttribute("ControllerUiActive") == true then
			SelectTarget(nil)
		end
	end))
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(function()
		if LocalPlayer:GetAttribute("UiAtStation") ~= true then
			SelectTarget(nil)
		end
	end))
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("InstantGrowthCredits"):Connect(function()
		const PendingModel = AwaitingTarget
		if ReadCredits(LocalPlayer) > 0 and PendingModel and not IsBusy then
			AwaitingTarget = nil
			if IsEligible(PendingModel) then
				Cleanup:Add(task.spawn(SendRequest, PendingModel, true), true, "Redeem")
			end
		end
	end))

	Cleanup:Add(RunService.Heartbeat:Connect(function(DeltaTime: number)
		Elapsed += DeltaTime
		if Elapsed < 0.1 then
			return
		end
		Elapsed = 0
		if LocalPlayer:GetAttribute("UiAtStation") ~= true or GuiService.MenuIsOpen or playerGui:GetAttribute("ControllerUiActive") == true or UserInputService:GetFocusedTextBox() ~= nil then
			SelectTarget(nil)
			return
		end
		if not ActiveFolder or not ActiveFolder.Parent or ActiveFolder:GetAttribute("OwnerUserId") ~= LocalPlayer.UserId then
			const FoundFolder = InstantGrowthHelper.findOwnedFolder(LocalPlayer.UserId)
			if ActiveFolder ~= FoundFolder then
				BindFolder(FoundFolder)
			end
		end
		SelectTarget(InstantGrowthHelper.findNearestEgg(Records, ActiveFolder, LocalPlayer, PROMPT_RANGE, MINIMUM_REMAINING))
		Ui.WorldLabel.Text = if ReadCredits(LocalPlayer) > 0 then "Use Instant Grow" else "Grow Instantly"
		if ActivePrompt then
			ActivePrompt.Enabled = not IsBusy
		end
	end))

	return function()
		IsAlive = false
		ReleaseHold()
		Cleanup:Destroy()
	end
end

return InstantGrowth
