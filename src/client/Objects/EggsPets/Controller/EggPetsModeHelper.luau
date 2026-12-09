--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)

-- Tables --
const EggPetsModeHelper = {}

-- Functions --
-- ============================================================================
-- 1. GREETING, PENNING, HELD POSE, AND WARMUP VIEWPORT HELPERS
-- ============================================================================

--[=[
	Creates an offscreen 1x1 `ViewportFrame` `ScreenGui` used to force GPU asset warmup on a staged hatch model.

	@param TargetModel Pre-staged pet `Model`.
	@return Mounted `HatchAssetWarmup` `ScreenGui`.
]=]
function EggPetsModeHelper.CreateHatchWarmupGui(TargetModel: Model): ScreenGui
	const WarmupScreen = Instance.new("ScreenGui")
	WarmupScreen.Name = "HatchAssetWarmup"
	WarmupScreen.ResetOnSpawn = false
	WarmupScreen.IgnoreGuiInset = true
	WarmupScreen.DisplayOrder = 1001

	const Viewport = Instance.new("ViewportFrame")
	Viewport.BackgroundTransparency = 1
	Viewport.ImageTransparency = 0
	Viewport.Active = false
	Viewport.Selectable = false
	Viewport.Size = UDim2.fromOffset(1, 1)
	Viewport.Position = UDim2.new(1, -1, 1, -1)
	Viewport.Ambient = Color3.new(1, 1, 1)
	Viewport.Parent = WarmupScreen

	const WorldContainer = Instance.new("WorldModel")
	WorldContainer.Parent = Viewport

	const BoxFrame, BoxSize = TargetModel:GetBoundingBox()
	const ViewportCamera = Instance.new("Camera")
	ViewportCamera.FieldOfView = 45
	const CameraOffset = Vector3.new(0, 0, math.max(BoxSize.Magnitude, 1) * 1.4)
	ViewportCamera.CFrame = CFrame.lookAt(BoxFrame.Position + CameraOffset, BoxFrame.Position)
	ViewportCamera.Parent = Viewport
	Viewport.CurrentCamera = ViewportCamera

	TargetModel.Parent = WorldContainer
	WarmupScreen.Parent = assert(Players.LocalPlayer:FindFirstChildOfClass("PlayerGui"))
	return WarmupScreen
end

--[=[
	Suspends cosmetic emitters/Guis and `CanQuery` flags across a pre-staged hatch model while preserving prior state.

	@param TargetModel Pre-staged pet `Model`.
	@return Map of saved transparency/enabled values and map of original `CanQuery` flags.
]=]
function EggPetsModeHelper.SuspendStagedDescendants(
	TargetModel: Model
): ({ [Instance]: number | boolean }, { [BasePart]: boolean })
	const HiddenState = {} :: { [Instance]: number | boolean }
	const QueryableState = {} :: { [BasePart]: boolean }
	for _, Descendant: Instance in ipairs(TargetModel:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			HiddenState[Descendant] = Descendant.LocalTransparencyModifier
			QueryableState[Descendant] = Descendant.CanQuery
			Descendant.LocalTransparencyModifier = 0
			Descendant.CanQuery = false
		elseif
			Descendant:IsA("ParticleEmitter")
			or Descendant:IsA("Beam")
			or Descendant:IsA("Trail")
			or Descendant:IsA("Highlight")
			or Descendant:IsA("BillboardGui")
			or Descendant:IsA("SurfaceGui")
		then
			HiddenState[Descendant] = Descendant.Enabled
			Descendant.Enabled = false
		end
	end
	return HiddenState, QueryableState
end

--[=[
	Cancels any active affectionate greeting on a pet, destroying greeting billboards and resetting roam filters.

	@param Pet Target `PetVisual` record.
]=]
function EggPetsModeHelper.ClearGreeting(Pet: EggPetsStateHelper.PetVisual)
	const ActiveGreeting = Pet.greeting
	if ActiveGreeting and ActiveGreeting.vfx then
		ActiveGreeting.vfx:Destroy()
	end
	if ActiveGreeting and ActiveGreeting.heartVfx then
		ActiveGreeting.heartVfx:Destroy()
	end
	Pet.greeting = nil

	const OwnerId = Pet.record:GetAttribute("OwnerUserId")
	if type(OwnerId) == "number" and EggPetsStateHelper.Affectionate[OwnerId] == Pet then
		EggPetsStateHelper.Affectionate[OwnerId] = nil
	end

	Pet.moveQuery.FilterDescendantsInstances = { Pet.model }
	Pet.obstacleQuery.FilterDescendantsInstances = { Pet.model }
	Pet.from = Pet.position
	Pet.target = Pet.position
	Pet.targetYaw = Pet.yaw
	Pet.detourUntil = 0
	Pet.detourYaw = nil
	Pet.retreatUntil = 0
	Pet.avoidance = Vector3.zero
	Pet.escapeTarget = nil
	Pet.escapeQuery = nil
	Pet.stepTime = 0
end

--[=[
	Clears any active greeting and destroys R15/R6 `IKControl` attachments created for overhead held mode.

	@param Pet Target `PetVisual` record.
]=]
function EggPetsModeHelper.ClearHeldPose(Pet: EggPetsStateHelper.PetVisual)
	EggPetsModeHelper.ClearGreeting(Pet)
	for _, RigInstance: Instance in ipairs(Pet.heldRig) do
		RigInstance:Destroy()
	end
	table.clear(Pet.heldRig)
	Pet.heldCharacter = nil
end

--[=[
	Locks or unlocks a station pet into the `GrowPatch` pen grid according to `PetsPenned`.

	@param Visual Target `PetVisual` record.
	@param IsLocked True when pets are penned inside `GrowPatch`.
	@param ForceReposition Optional override forcing grid placement even if `penned` matches.
]=]
function EggPetsModeHelper.SetPenMode(
	Visual: EggPetsStateHelper.PetVisual,
	IsLocked: boolean,
	ForceReposition: boolean?
)
	if
		not Visual.plate
		or not Visual.patch
		or not Visual.plate:IsDescendantOf(Workspace)
		or Visual.patch.Parent ~= Visual.plate
		or Visual.mode ~= "Roaming"
		or (Visual.penned == IsLocked and not ForceReposition)
	then
		return
	end

	const Pet = Visual :: EggPetsStateHelper.StationPetVisual
	Pet.penned = IsLocked
	EggPetsModeHelper.ClearGreeting(Pet)
	Pet.roamGoal = nil
	Pet.roamGoalUntil = nil
	table.clear(Pet.escapeParts)
	if not IsLocked then
		return
	end

	local SlotIndex = 0
	local ActiveCount = 0
	const InventoryParent = Pet.record.Parent
	const SelfNumericId = tonumber(Pet.record.Name) or 0
	if InventoryParent then
		for _, SiblingRecord: Instance in ipairs(InventoryParent:GetChildren()) do
			if SiblingRecord:GetAttribute("Active") == true then
				ActiveCount += 1
				if (tonumber(SiblingRecord.Name) or 0) < SelfNumericId then
					SlotIndex += 1
				end
			end
		end
	end

	const Patch = Pet.patch
	const Columns = math.max(1, math.ceil(math.sqrt(math.max(ActiveCount, 1) * Patch.Size.X / Patch.Size.Z)))
	const Rows = math.max(1, math.ceil(math.max(ActiveCount, 1) / Columns))
	const EdgeInset = EggPetsStateHelper.TurnClearance(Pet) + 0.25
	const HalfX = math.max(0, Patch.Size.X * 0.5 - EdgeInset)
	const HalfZ = math.max(0, Patch.Size.Z * 0.5 - EdgeInset)
	const GridOffsetX = ((SlotIndex % Columns + 0.5) / Columns * 2 - 1) * HalfX
	const GridOffsetZ = ((math.floor(SlotIndex / Columns) + 0.5) / Rows * 2 - 1) * HalfZ

	const GridWorldPoint = Patch.CFrame:PointToWorldSpace(Vector3.new(GridOffsetX, 0, GridOffsetZ))
	const LocalPoint = Pet.plate.CFrame:PointToObjectSpace(GridWorldPoint)
	Pet.position = Vector3.new(LocalPoint.X, Pet.plate.Size.Y * 0.5, LocalPoint.Z)
	Pet.from = Pet.position
	Pet.target = Pet.position
	Pet.model:PivotTo(
		Pet.plate.CFrame
			* CFrame.new(Pet.position + Vector3.new(0, Pet.bottom + 0.1 + Pet.flightLift, 0))
			* CFrame.Angles(0, Pet.yaw, 0)
			* Pet.rotation
	)
end

return EggPetsModeHelper
