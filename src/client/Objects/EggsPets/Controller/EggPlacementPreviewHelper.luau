--!strict
--!native
--!optimize 2

-- Services --
const GamepadService = game:GetService("GamepadService") :: GamepadService
const GuiService = game:GetService("GuiService") :: GuiService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const EggPetPools = require(ReplicatedStorage.Shared.Utilities.EggsPets.info.EggPetPools)
const EggPetIncomeHelper = require(ReplicatedStorage.Shared.Utilities.EggsPets.Rewards.EggPetIncomeHelper)
const PlacementRules = require(ReplicatedStorage.Shared.Utilities.EggsPets.InputEntry.PlacementValidator)
const EggPlacementModelHelper = require(script.Parent.EggPlacementModelHelper)

-- Configs --
export type OccupiedFootprint = EggPlacementModelHelper.OccupiedFootprint
export type PlacementPreview = EggPlacementModelHelper.PlacementPreview

-- Variables --
local CachedTargetPatch: BasePart? = nil

-- Tables --
const PatchRaycastParams = RaycastParams.new()
PatchRaycastParams.RespectCanCollide = true
PatchRaycastParams.FilterType = Enum.RaycastFilterType.Include

const EggPlacementPreviewHelper = {
	BuildPreview = EggPlacementModelHelper.BuildPreview,
}

-- Local Functions --
const function WatchPlacedFolder(Cleanup: any, CurrentPreview: PlacementPreview, PlacedFolder: Instance)
	if CurrentPreview.Placed == PlacedFolder then
		return
	end
	Cleanup:Remove("placedObserver")
	const ObserverScope = Janitor.new()
	Cleanup:Add(ObserverScope, "Destroy", "placedObserver")

	const OccupiedMap = {} :: { [Instance]: OccupiedFootprint }
	CurrentPreview.Placed = PlacedFolder
	CurrentPreview.Occupied = OccupiedMap

	const function OnEggAdded(Candidate: Instance)
		if not Candidate:IsA("Model") or ObserverScope:Get(Candidate) then
			return
		end
		const EggScope = Janitor.new()
		ObserverScope:Add(EggScope, "Destroy", Candidate)

		const function RefreshFootprint()
			const CenterAttr = Candidate:GetAttribute("PlacementCenter")
			const ExtentAttr = Candidate:GetAttribute("PlacementExtent")
			OccupiedMap[Candidate] = {
				Center = if typeof(CenterAttr) == "Vector2" then CenterAttr else nil,
				Extent = if typeof(ExtentAttr) == "Vector2" then ExtentAttr else nil,
			}
		end

		EggScope:Add(Candidate:GetAttributeChangedSignal("PlacementCenter"):Connect(RefreshFootprint))
		EggScope:Add(Candidate:GetAttributeChangedSignal("PlacementExtent"):Connect(RefreshFootprint))
		RefreshFootprint()
	end

	ObserverScope:Add(PlacedFolder.ChildAdded:Connect(OnEggAdded))
	ObserverScope:Add(PlacedFolder.ChildRemoved:Connect(function(RemovedEgg: Instance)
		OccupiedMap[RemovedEgg] = nil
		ObserverScope:Remove(RemovedEgg)
	end))
	for _, ExistingEgg: Instance in ipairs(PlacedFolder:GetChildren()) do
		OnEggAdded(ExistingEgg)
	end
end

-- Functions --
-- ============================================================================
-- 1. PLACEMENT RAYCAST & HOLOGRAM PREVIEW POSE
-- ============================================================================

--[=[
	Raycasts from a viewport coordinate onto the local player's owned `GrowPatch` top surface.

	@param LocalPlayer The local `Player`.
	@param PlayerGui The local `PlayerGui`.
	@param ViewportPosition Screen-space pointer coordinates.
	@return Valid upward-facing `GrowPatch` `RaycastResult`, or `nil`.
]=]
function EggPlacementPreviewHelper.PlacementHit(
	LocalPlayer: Player,
	PlayerGui: Instance,
	ViewportPosition: Vector2
): RaycastResult?
	const ActiveCamera = Workspace.CurrentCamera
	if
		not ActiveCamera
		or not LocalPlayer.Character
		or GuiService.MenuIsOpen
		or PlayerGui:GetAttribute("ControllerUiActive") == true
		or GamepadService.GamepadCursorEnabled
		or GuiService.SelectedObject ~= nil
		or UserInputService:GetFocusedTextBox() ~= nil
	then
		return nil
	end

	const RespawnSpawn = LocalPlayer.RespawnLocation
	const StationPlate = RespawnSpawn and RespawnSpawn.Parent
	const GrowPatch = StationPlate and StationPlate:FindFirstChild("GrowPatch")
	const PlacedEggs = StationPlate and StationPlate:FindFirstChild("PlacedEggs")
	if
		not GrowPatch
		or not GrowPatch:IsA("BasePart")
		or not PlacedEggs
		or PlacedEggs:GetAttribute("OwnerUserId") ~= LocalPlayer.UserId
	then
		return nil
	end

	if CachedTargetPatch ~= GrowPatch then
		CachedTargetPatch = GrowPatch
		PatchRaycastParams.FilterDescendantsInstances = { GrowPatch }
	end

	const PickRay = ActiveCamera:ViewportPointToRay(ViewportPosition.X, ViewportPosition.Y)
	const HitResult = Workspace:Raycast(PickRay.Origin, PickRay.Direction * 1000, PatchRaycastParams)
	if
		not HitResult
		or HitResult.Instance.Name ~= "GrowPatch"
		or not HitResult.Instance.Parent
		or HitResult.Normal:Dot(HitResult.Instance.CFrame.UpVector) < 0.99
	then
		return nil
	end
	return HitResult
end

--[=[
	Updates the ghost placement preview's pose, overlap validity, and visibility for the current mouse ray.

	@param Cleanup Root `Janitor` owning placed-egg footprint observers.
	@param LocalPlayer The local `Player`.
	@param PlayerGui The local `PlayerGui`.
	@param CurrentPreview Active `PlacementPreview` state.
]=]
function EggPlacementPreviewHelper.RenderPreview(
	Cleanup: any,
	LocalPlayer: Player,
	PlayerGui: Instance,
	CurrentPreview: PlacementPreview
)
	const HitResult = if UserInputService:GetFocusedTextBox() == nil
		then EggPlacementPreviewHelper.PlacementHit(LocalPlayer, PlayerGui, UserInputService:GetMouseLocation())
		else nil

	if not HitResult or not CurrentPreview.Source.Parent then
		CurrentPreview.Point = nil
		EggPlacementModelHelper.SetPreviewVisible(CurrentPreview, false)
		return
	end

	const HitParent = HitResult.Instance.Parent
	const PlacedFolder = HitParent and HitParent:FindFirstChild("PlacedEggs")
	if not PlacedFolder then
		CurrentPreview.Point = nil
		EggPlacementModelHelper.SetPreviewVisible(CurrentPreview, false)
		return
	end

	WatchPlacedFolder(Cleanup, CurrentPreview, PlacedFolder)

	const LocalBounds = CurrentPreview.Bounds
	const LocalPoint = HitResult.Instance.CFrame:PointToObjectSpace(HitResult.Position)
	const FullGrowthRatio = EggPetPools.plantedScale / EggPetPools.carryScale
	const _, CandidateExtent = PlacementRules.footprint(LocalBounds.Rotation, CurrentPreview.Size * FullGrowthRatio)

	local IsSpotValid = true
	const OccupiedMap: { [Instance]: OccupiedFootprint } = CurrentPreview.Occupied or {}
	const CandidateCenter = Vector2.new(LocalPoint.X, LocalPoint.Z)
	for _, ExistingEgg in OccupiedMap do
		if
			not ExistingEgg.Center
			or not ExistingEgg.Extent
			or PlacementRules.overlaps(CandidateCenter, CandidateExtent, ExistingEgg.Center, ExistingEgg.Extent)
		then
			IsSpotValid = false
			break
		end
	end

	EggPlacementModelHelper.SetPreviewValid(CurrentPreview, IsSpotValid)
	CurrentPreview.Point = HitResult.Position

	const HalfHeight = math.abs(LocalBounds.RightVector.Y) * CurrentPreview.Size.X * 0.5
		+ math.abs(LocalBounds.UpVector.Y) * CurrentPreview.Size.Y * 0.5
		+ math.abs(LocalBounds.LookVector.Y) * CurrentPreview.Size.Z * 0.5
	const GroundInset = EggPetIncomeHelper.eggGroundInset(
		CurrentPreview.Source:GetAttribute("EggRarity") :: EggPetPools.EggRarity,
		CurrentPreview.Source:GetAttribute("EggNumber") :: number,
		HalfHeight * 2
	)
	const TargetFrame = HitResult.Instance.CFrame
		* PlacementRules.pose(
			HitResult.Instance.CFrame,
			HitResult.Instance.Size,
			HitResult.Position,
			LocalBounds,
			CurrentPreview.Size,
			1,
			GroundInset
		)

	if TargetFrame ~= CurrentPreview.Frame then
		CurrentPreview.Model:PivotTo(TargetFrame)
		CurrentPreview.Frame = TargetFrame
	end
	EggPlacementModelHelper.SetPreviewVisible(CurrentPreview, true)
end

return EggPlacementPreviewHelper
