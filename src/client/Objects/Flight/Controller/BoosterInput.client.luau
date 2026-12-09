--!strict
--!native
--!optimize 2

-- Services --
const CollectionService = game:GetService("CollectionService") :: CollectionService
const ContextActionService = game:GetService("ContextActionService") :: ContextActionService
const GamepadService = game:GetService("GamepadService") :: GamepadService
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const BoosterCatalog = require(ReplicatedStorage.Shared.Utilities.Flight.Core.BoosterCatalog)
const BoosterInputHelper = require(script.Parent.BoosterInputHelper)
const BoosterInputTouchHelper = require(script.Parent.BoosterInputTouchHelper)

-- Configs --
const ACTION_NAME = "GlideBooster"
const ONBOARDING_ARROW_TAG = "OnboardingArrowTarget"

-- Variables --
local Alive = true
local FlightCleanup: any = nil
local ActiveSession: Folder? = nil
local ActiveRemote: RemoteEvent? = nil
local ActiveView: BoosterInputHelper.GaugeView? = nil
local DisplayedFuel: number? = nil
local JumpButton: GuiButton? = nil
local FallbackButton: GuiButton? = nil
local Held, Focused, Bound = false, true, false

-- Tables --
const Cleanup = Janitor.new()
const HeldInputs = {} :: { [InputObject]: boolean }

-- Local Functions --
const function RefreshHint()
	BoosterInputHelper.UpdateHint(ActiveView, ActiveSession, JumpButton, FallbackButton)
end

const function ReleaseBoost()
	if Held then
		Held = false
		if ActiveRemote and ActiveRemote.Parent then
			ActiveRemote:FireServer(false)
		end
	end
	table.clear(HeldInputs)
end

const function UnbindBoost()
	ReleaseBoost()
	if Bound then
		Bound = false
		ContextActionService:UnbindAction(ACTION_NAME)
	end
	if FallbackButton then
		CollectionService:RemoveTag(FallbackButton, ONBOARDING_ARROW_TAG)
		FallbackButton = nil
	end
	if JumpButton then
		CollectionService:RemoveTag(JumpButton, ONBOARDING_ARROW_TAG)
	end
end

const function StopSession()
	UnbindBoost()
	ActiveSession, ActiveRemote, ActiveView, DisplayedFuel = nil, nil, nil, nil
	if FlightCleanup then
		FlightCleanup:Destroy()
		FlightCleanup = nil
	end
end

const function CanUseBoost(): boolean
	return ActiveSession ~= nil
		and ActiveRemote ~= nil
		and Focused
		and not GuiService.MenuIsOpen
		and not GamepadService.GamepadCursorEnabled
		and PlayerGui:GetAttribute("ControllerUiActive") ~= true
		and GuiService.SelectedObject == nil
		and UserInputService:GetFocusedTextBox() == nil
end

const function HandleAction(
	_ActionName: string,
	InputState: Enum.UserInputState,
	InputObj: InputObject
): Enum.ContextActionResult
	if InputState == Enum.UserInputState.Begin and not CanUseBoost() then
		return Enum.ContextActionResult.Pass
	end
	if InputState == Enum.UserInputState.Cancel then
		ReleaseBoost()
	elseif InputState == Enum.UserInputState.End then
		HeldInputs[InputObj] = nil
		if next(HeldInputs) == nil then
			ReleaseBoost()
		end
	elseif InputState == Enum.UserInputState.Begin and CanUseBoost() then
		HeldInputs[InputObj] = true
		if not Held and ActiveRemote then
			Held = true
			ActiveRemote:FireServer(true)
		end
	end
	return Enum.ContextActionResult.Sink
end

const function UpdateTouchTarget()
	BoosterInputTouchHelper.SyncTouchArrows(LocalPlayer, PlayerGui, Bound, JumpButton, FallbackButton)
	RefreshHint()
end

const function BindJumpButtonCandidate(Candidate: Instance)
	BoosterInputTouchHelper.WatchJumpButton(
		Candidate,
		PlayerGui,
		Cleanup,
		function(NextButton: GuiButton?)
			if JumpButton and NextButton ~= JumpButton then
				CollectionService:RemoveTag(JumpButton, ONBOARDING_ARROW_TAG)
			end
			JumpButton = NextButton
			if NextButton == nil then
				ReleaseBoost()
			end
		end,
		function(InputObj: InputObject)
			if InputObj.UserInputType == Enum.UserInputType.Touch and Bound and CanUseBoost() then
				HandleAction(ACTION_NAME, Enum.UserInputState.Begin, InputObj)
			end
		end,
		function(InputObj: InputObject)
			if HeldInputs[InputObj] then
				HandleAction(ACTION_NAME, Enum.UserInputState.End, InputObj)
			end
		end,
		UpdateTouchTarget
	)
end

const function StartSession(SessionFolder: Folder, UseRemote: RemoteEvent, BoosterEntry: BoosterCatalog.Entry)
	StopSession()
	ActiveSession, ActiveRemote = SessionFolder, UseRemote
	const SessionScope = Janitor.new()
	FlightCleanup = SessionScope

	const View = BoosterInputHelper.CreateGaugeView(BoosterEntry)
	ActiveView = View
	SessionScope:Add(View.gui)
	SessionScope:Add(SessionFolder.Destroying:Connect(StopSession))
	View.gui.Parent = PlayerGui
	SessionScope:Add(View.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(RefreshHint))
	RefreshHint()
end

-- ============================================================================
-- 1. INPUT BINDINGS & SESSION HEARTBEAT
-- ============================================================================

Cleanup:Add(PlayerGui.DescendantAdded:Connect(BindJumpButtonCandidate))
for _, Descendant: Instance in PlayerGui:GetDescendants() do
	BindJumpButtonCandidate(Descendant)
end

Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	ReleaseBoost()
	UpdateTouchTarget()
end))
Cleanup:Add(UserInputService.GamepadConnected:Connect(RefreshHint))
Cleanup:Add(UserInputService.LastInputTypeChanged:Connect(function(InputKind: Enum.UserInputType)
	if InputKind.Name:sub(1, 7) == "Gamepad" then
		RefreshHint()
	end
end))
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("OnboardingStage"):Connect(UpdateTouchTarget))
Cleanup:Add(UserInputService.WindowFocusReleased:Connect(function()
	Focused = false
	UnbindBoost()
end))
Cleanup:Add(UserInputService.WindowFocused:Connect(function()
	Focused = true
end))
Cleanup:Add(GuiService.MenuOpened:Connect(UnbindBoost))
Cleanup:Add(UserInputService.TextBoxFocused:Connect(UnbindBoost))
Cleanup:Add(UserInputService.GamepadDisconnected:Connect(ReleaseBoost))
Cleanup:Add(PlayerGui:GetAttributeChangedSignal("ControllerUiActive"):Connect(UnbindBoost))
Cleanup:Add(GamepadService:GetPropertyChangedSignal("GamepadCursorEnabled"):Connect(UnbindBoost))
Cleanup:Add(GuiService:GetPropertyChangedSignal("SelectedObject"):Connect(UnbindBoost))

Cleanup:Add(UserInputService.InputBegan:Connect(function(InputObj: InputObject, Processed: boolean)
	if not Processed and Bound and InputObj.UserInputType == Enum.UserInputType.MouseButton1 then
		HandleAction(ACTION_NAME, Enum.UserInputState.Begin, InputObj)
	end
end))
Cleanup:Add(UserInputService.InputEnded:Connect(function(InputObj: InputObject)
	if HeldInputs[InputObj] then
		HeldInputs[InputObj] = nil
		if next(HeldInputs) == nil then
			ReleaseBoost()
		end
	end
end))

Cleanup:Add(RunService.Heartbeat:Connect(function(DeltaTime: number)
	if not Alive then
		return
	end
	const SessionFolder, UseRemote, BoosterEntry = BoosterInputTouchHelper.ResolveSession(LocalPlayer)
	if not SessionFolder or not UseRemote or not BoosterEntry then
		if ActiveSession then
			StopSession()
		end
		return
	end
	if ActiveSession ~= SessionFolder then
		StartSession(SessionFolder, UseRemote, BoosterEntry)
	end

	if CanUseBoost() then
		if not Bound then
			Bound = true
			ContextActionService:BindAction(
				ACTION_NAME,
				HandleAction,
				true,
				Enum.KeyCode.Space,
				Enum.KeyCode.ButtonR2,
				Enum.KeyCode.ButtonA,
				Enum.UserInputType.MouseButton1
			)
			ContextActionService:SetTitle(ACTION_NAME, "Boost")
			ContextActionService:SetPosition(ACTION_NAME, UDim2.fromScale(0.65, 0.45))
			FallbackButton = ContextActionService:GetButton(ACTION_NAME)
			if FallbackButton then
				FallbackButton.Size = UDim2.fromOffset(64, 64)
			end
			UpdateTouchTarget()
		end
	else
		UnbindBoost()
	end

	const View = ActiveView
	const RawFraction = SessionFolder:GetAttribute("BoosterFuelFraction")
	if View then
		View.reminder.Visible = CanUseBoost()
			and not Held
			and LocalPlayer:GetAttribute("PlayerDataReady") == true
			and LocalPlayer:GetAttribute("HasUsedBooster") ~= true
			and type(RawFraction) == "number"
			and RawFraction > 0
	end
	if View and type(RawFraction) == "number" then
		const Clamped = math.clamp(RawFraction, 0, 1)
		const NextDisplayed = if DisplayedFuel == nil
			then Clamped
			else DisplayedFuel + (Clamped - DisplayedFuel) * (1 - math.exp(-DeltaTime / 0.08))
		DisplayedFuel = NextDisplayed
		View.fuelNeedle.Rotation = -80 + 160 * NextDisplayed
		const IsTouch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
		const GaugeWidth = if IsTouch then math.clamp(View.gui.AbsoluteSize.Y * 0.4, 104, 164) else 208
		View.gaugeScale.Scale = GaugeWidth / 256
	end
end))

Cleanup:Add(function()
	Alive = false
	StopSession()
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)
