--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Libraries --
const OnboardingRules = require(ReplicatedStorage.Shared.Utilities.Economy.Core.OnboardingRules)

-- Configs --
const PRIVATE_ROOTS: { [string]: boolean } = {
	RampButton = true,
	LipButton = true,
	DashButton = true,
	UpgradeSign = true,
	FuseMachine = true,
	ClockworkJetpack = true,
	ExtinguisherJetpack = true,
	kite = true,
	Balloon = true,
	["Cracked Board"] = true,
}

const BUTTON_ROOTS: { [string]: boolean } = {
	GoButton = true,
	SledButton = true,
	RampButton = true,
	LipButton = true,
	DashButton = true,
}

export type HiddenState = {
	Property: string,
	Value: any,
	Connection: RBXScriptConnection?,
}

export type StationRecord = {
	Hidden: { [Instance]: HiddenState },
	Details: boolean,
}

-- Tables --
const StationVisibilityHelper = {}

-- Local Functions --
const function ResolveHideProperty(TargetInstance: Instance): (string?, any)
	if TargetInstance:IsA("BasePart") then
		return "LocalTransparencyModifier", 1
	elseif TargetInstance:IsA("Decal") or TargetInstance:IsA("Texture") then
		return "Transparency", 1
	elseif TargetInstance:IsA("HandleAdornment") then
		return "Visible", false
	elseif TargetInstance:IsA("ClickDetector") then
		return "MaxActivationDistance", 0
	elseif
		TargetInstance:IsA("ProximityPrompt")
		or TargetInstance:IsA("SurfaceGui")
		or TargetInstance:IsA("BillboardGui")
		or TargetInstance:IsA("ParticleEmitter")
		or TargetInstance:IsA("Trail")
		or TargetInstance:IsA("Beam")
		or TargetInstance:IsA("Light")
		or TargetInstance:IsA("Highlight")
	then
		return "Enabled", false
	end
	return nil, nil
end

const function ShouldHideDescendant(
	LocalPlayer: Player,
	Plate: Instance,
	Record: StationRecord,
	TargetInstance: Instance,
	IsOwned: boolean
): boolean
	local RootFixture = TargetInstance
	while RootFixture.Parent and RootFixture.Parent ~= Plate do
		RootFixture = RootFixture.Parent
	end

	local ShouldHide = not IsOwned
		and RootFixture.Parent == Plate
		and (
			PRIVATE_ROOTS[RootFixture.Name] == true
			or RootFixture:GetAttribute("OwnerOnlyStationFixture") == true
			or TargetInstance.Name == "LockBasePrompt"
			or (RootFixture.Name == "ShopStand" and TargetInstance:IsA("ProximityPrompt"))
		)

	if
		RootFixture.Name == "CommunityRewardChest"
		and (TargetInstance:IsA("BillboardGui") or TargetInstance:IsA("ProximityPrompt"))
	then
		ShouldHide = ShouldHide or not IsOwned or LocalPlayer:GetAttribute("FavoriteRewardClaimed") == true
	end

	if BUTTON_ROOTS[RootFixture.Name] and not Record.Details then
		ShouldHide = ShouldHide
			or TargetInstance:IsA("SurfaceGui")
			or TargetInstance:IsA("BillboardGui")
			or TargetInstance:IsA("ProximityPrompt")
			or TargetInstance.Name == "SledUpgradePreview"
			or TargetInstance:FindFirstAncestor("SledUpgradePreview") ~= nil
	end

	if TargetInstance.Name == "StationButtonPrompt" and TargetInstance:IsA("ProximityPrompt") then
		const Preferred = UserInputService.PreferredInput
		const IsGamepad = Preferred == Enum.PreferredInput.Gamepad or Preferred == Enum.PreferredInput.MicroGamepad
		const StageAttr = LocalPlayer:GetAttribute("OnboardingStage")
		const StageText = if type(StageAttr) == "string" then StageAttr else ""
		ShouldHide = ShouldHide
			or not IsGamepad
			or (IsOwned and not OnboardingRules.buttonsVisible(StageText, RootFixture.Name))
	end

	if
		not IsOwned
		and RootFixture.Name == "SledButton"
		and (TargetInstance:IsA("ClickDetector") or TargetInstance.Name == "StationButtonPrompt")
	then
		ShouldHide = true
	end

	return ShouldHide
end

-- Functions --
-- ============================================================================
-- 1. STATION OWNERSHIP & VISIBILITY HELPERS
-- ============================================================================

--[=[
	Checks whether a station plate belongs to the local player via `RespawnLocation` or `StationOwnerUserId`.

	@param LocalPlayer The local `Player`.
	@param Plate Candidate `PlayerPlate` instance.
	@return True when owned by the local player.
]=]
function StationVisibilityHelper.IsOwnedPlate(LocalPlayer: Player, Plate: Instance): boolean
	const RespawnSpawn = LocalPlayer.RespawnLocation
	return (RespawnSpawn ~= nil and RespawnSpawn.Parent == Plate)
		or Plate:GetAttribute("StationOwnerUserId") == LocalPlayer.UserId
end

--[=[
	Restores a previously hidden station descendant back to its saved property value.

	@param TargetInstance The hidden `Instance`.
	@param SavedState Cached property name, original value, and optional override guard connection.
]=]
function StationVisibilityHelper.RestoreInstance(TargetInstance: Instance, SavedState: HiddenState)
	if SavedState.Connection then
		SavedState.Connection:Disconnect()
	end
	if TargetInstance.Parent then
		const MutableTarget = TargetInstance :: any
		MutableTarget[SavedState.Property] = SavedState.Value
	end
end

--[=[
	Evaluates and applies or restores visibility state for a single station descendant.

	@param LocalPlayer The local `Player`.
	@param Plate Owning `PlayerPlate` instance.
	@param Record Mutable visibility record for the plate.
	@param TargetInstance Descendant instance to evaluate.
]=]
function StationVisibilityHelper.UpdateDescendantVisibility(
	LocalPlayer: Player,
	Plate: Instance,
	Record: StationRecord,
	TargetInstance: Instance
)
	const IsOwned = StationVisibilityHelper.IsOwnedPlate(LocalPlayer, Plate)
	const ShouldHide = ShouldHideDescendant(LocalPlayer, Plate, Record, TargetInstance, IsOwned)
	const ExistingSaved = Record.Hidden[TargetInstance]

	if not ShouldHide then
		if ExistingSaved then
			Record.Hidden[TargetInstance] = nil
			StationVisibilityHelper.RestoreInstance(TargetInstance, ExistingSaved)
		end
		return
	end
	if ExistingSaved then
		return
	end

	const PropertyName, HiddenValue = ResolveHideProperty(TargetInstance)
	if not PropertyName then
		return
	end

	const MutableTarget = TargetInstance :: any
	const StateRecord: HiddenState = {
		Property = PropertyName,
		Value = MutableTarget[PropertyName],
	}
	Record.Hidden[TargetInstance] = StateRecord
	MutableTarget[PropertyName] = HiddenValue

	if TargetInstance:IsA("ProximityPrompt") then
		StateRecord.Connection = TargetInstance:GetPropertyChangedSignal(PropertyName):Connect(function()
			if MutableTarget[PropertyName] ~= HiddenValue then
				StateRecord.Value = MutableTarget[PropertyName]
				MutableTarget[PropertyName] = HiddenValue
			end
		end)
	end
end

--[=[
	Refreshes visibility across every descendant of a bound station plate.

	@param LocalPlayer The local `Player`.
	@param Plate Owning `PlayerPlate` instance.
	@param Record Mutable visibility record for the plate.
]=]
function StationVisibilityHelper.RefreshPlate(LocalPlayer: Player, Plate: Instance, Record: StationRecord)
	for _, Descendant: Instance in ipairs(Plate:GetDescendants()) do
		StationVisibilityHelper.UpdateDescendantVisibility(LocalPlayer, Plate, Record, Descendant)
	end
end

--[=[
	Updates `StationDetailVisible` based on whether the local character is standing inside the plate volume.

	@param LocalPlayer The local `Player`.
	@param Plate Owning `PlayerPlate` `BasePart`.
	@param Record Mutable visibility record for the plate.
]=]
function StationVisibilityHelper.RefreshDetails(LocalPlayer: Player, Plate: BasePart, Record: StationRecord)
	const Character = LocalPlayer.Character
	const RootPart = Character and Character:FindFirstChild("HumanoidRootPart")
	local IsPresent = false
	if RootPart and RootPart:IsA("BasePart") then
		const LocalPoint = Plate.CFrame:PointToObjectSpace(RootPart.Position)
		const HeightAboveTop = LocalPoint.Y - Plate.Size.Y * 0.5
		IsPresent = math.abs(LocalPoint.X) <= Plate.Size.X * 0.5
			and math.abs(LocalPoint.Z) <= Plate.Size.Z * 0.5
			and HeightAboveTop >= -4
			and HeightAboveTop <= 24
	end
	if Record.Details ~= IsPresent then
		Record.Details = IsPresent
		Plate:SetAttribute("StationDetailVisible", IsPresent)
		StationVisibilityHelper.RefreshPlate(LocalPlayer, Plate, Record)
	end
end

return StationVisibilityHelper
