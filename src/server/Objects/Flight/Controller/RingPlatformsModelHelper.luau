--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const RingCrossingMath = require(UtilitiesFolder.Flight.Core.RingCrossingMath)
const RingVesselContact = require(UtilitiesFolder.Flight.Core.RingVesselContact)
const RingChainRules = require(UtilitiesFolder.Flight.Core.RingChainRules)
const FlightPropVisibility = require(CoreFolder:WaitForChild("FlightPropVisibility"))
const GlideSession = require(script.Parent:WaitForChild("GlideSession"))
const RingPlatformsCourseHelper = require(script.Parent:WaitForChild("RingPlatformsCourseHelper"))

-- Configs --
const ENTRY_HEIGHT = RingPlatformsCourseHelper.ENTRY_HEIGHT
const ENTRY_SECONDS = RingPlatformsCourseHelper.ENTRY_SECONDS
const RIM_SEGMENTS = RingPlatformsCourseHelper.RIM_SEGMENTS

type Entry = RingPlatformsCourseHelper.Entry
type Rider = RingPlatformsCourseHelper.Rider
type StreamBounds = RingPlatformsCourseHelper.StreamBounds
type CrossingPass = { entry: Entry, crossing: RingCrossingMath.State, fraction: number }

-- Tables --
const RingPlatformsModelHelper = {}

-- Functions --
-- ============================================================================
-- 1. SWEPT RING CROSSING EVALUATION & HOLLOW RIM MODEL CONSTRUCTION
-- ============================================================================

--[=[
	Evaluates swept vessel and root crossings against all active streamed rings and awards boosts/chain luck.
	@param SpawnedFolder Folder -- `Workspace.SpawnedRings` container.
	@param ActiveEntries { [Entry]: boolean } -- Set of currently streamed-in ring entries.
]=]
function RingPlatformsModelHelper.updateRingCrossings(SpawnedFolder: Folder, ActiveEntries: { [Entry]: boolean })
	if next(ActiveEntries) == nil then
		return
	end

	const ActiveRiders = {} :: { Rider }
	for _, TargetPlayer: Player in ipairs(Players:GetPlayers()) do
		const Character = TargetPlayer.Character
		const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
		const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
		const SessionFolder = if RootPart then RootPart:FindFirstChild("GlideSession") else nil
		if
			Humanoid
			and Humanoid.Health > 0
			and RootPart
			and RootPart:IsA("BasePart")
			and RootPart:IsDescendantOf(Workspace)
			and SessionFolder
			and SessionFolder:IsA("Folder")
			and SessionFolder.Parent == RootPart
		then
			table.insert(ActiveRiders, { player = TargetPlayer, root = RootPart, session = SessionFolder })
		end
	end
	if #ActiveRiders == 0 then
		return
	end

	for TargetEntry: Entry in pairs(ActiveEntries) do
		if not TargetEntry.yellowBase or not TargetEntry.yellowBase:IsDescendantOf(SpawnedFolder) then
			RingPlatformsCourseHelper.releaseVisual(TargetEntry, ActiveEntries, false)
		end
	end

	for _, CurrentRider: Rider in ipairs(ActiveRiders) do
		const VesselBody = GlideSession.ringBody(CurrentRider.player)
		if not VesselBody then
			continue
		end

		const Passes = {} :: { CrossingPass }
		for TargetEntry: Entry in pairs(ActiveEntries) do
			const YellowBase = TargetEntry.yellowBase :: BasePart
			const RingFrame, RingSize = YellowBase.CFrame, YellowBase.Size
			local CrossingState = TargetEntry.crossings[CurrentRider.session]
			if CrossingState and CrossingState.passed then
				continue
			end
			if not CrossingState then
				CrossingState = RingCrossingMath.newState()
				TargetEntry.crossings[CurrentRider.session] = CrossingState
			end
			const VerifiedCrossing = assert(CrossingState, "Ring crossing state was not initialized")
			local LocalPos = RingFrame:PointToObjectSpace(CurrentRider.root.Position)
			if TargetEntry.chain then
				LocalPos = -LocalPos
			end

			local DidPass, PassFraction = false, 0
			if not TargetEntry.chain or TargetEntry.chainIndex == 1 then
				DidPass, PassFraction = RingVesselContact.advance(VerifiedCrossing, VesselBody, RingFrame, RingSize, TargetEntry.chain ~= nil)
			else
				const PreviousLocal = VerifiedCrossing.previous
				const HalfThickness, RootRadius = RingSize.X * 0.5, CurrentRider.root.Size.Magnitude * 0.5
				const OpenRad = RingCrossingMath.openingRadius(RingSize)
				DidPass = RingCrossingMath.advance(VerifiedCrossing, LocalPos, HalfThickness, RootRadius, OpenRad, true)
				if DidPass then
					assert(PreviousLocal, "Swept ring crossing requires its previous position")
					PassFraction = (HalfThickness + RootRadius - PreviousLocal.X) / (LocalPos.X - PreviousLocal.X)
				end
			end
			if DidPass then
				table.insert(Passes, { entry = TargetEntry, crossing = VerifiedCrossing, fraction = PassFraction })
			end
		end

		table.sort(Passes, function(Left: CrossingPass, Right: CrossingPass): boolean
			return Left.fraction < Right.fraction
		end)

		for _, PassItem: CrossingPass in ipairs(Passes) do
			const TargetEntry = PassItem.entry
			local BoostSpeed, ChainCompleted, NextChainProgress = RingCrossingMath.BOOST_SPEED, false, 0
			const ActiveChain = TargetEntry.chain
			if ActiveChain then
				NextChainProgress, ChainCompleted = RingChainRules.advance(
					ActiveChain.progress[CurrentRider.session] or 0,
					TargetEntry.chainIndex :: number
				)
				BoostSpeed = if TargetEntry.chainIndex == 1 then RingCrossingMath.BOOST_SPEED * RingChainRules.BoostMultiplier else 0
			end
			const RollTurns = if ActiveChain then (if TargetEntry.chainIndex == 1 then RingChainRules.Length else 0) else 1
			if GlideSession.boost(CurrentRider.player, CurrentRider.root, TargetEntry.ringId, BoostSpeed, ChainCompleted, ActiveChain ~= nil, RollTurns) then
				if ActiveChain then
					ActiveChain.progress[CurrentRider.session] = NextChainProgress
				end
			else
				PassItem.crossing.passed = false
				RingCrossingMath.reset(PassItem.crossing)
			end
		end
	end
end

--[=[
	Instantiates a streamed boost ring model with 24-segment hollow rim colliders, chain UI, and entrance tween.
	@param TargetEntry Entry -- Dormant ring entry entering player visibility.
	@param TemplateModel Model -- `ServerStorage.Rings.ring` template model.
	@param ParentFolder Folder -- `Workspace.SpawnedRings` container.
	@param ActiveEntries { [Entry]: boolean } -- Active streamed ring registry.
	@param Bounds StreamBounds -- Directional streaming hysteresis bounds.
	@param ActiveMembers { [Player]: Vector3 } -- Live player root position map.
]=]
function RingPlatformsModelHelper.makeModel(
	TargetEntry: Entry,
	TemplateModel: Model,
	ParentFolder: Folder,
	ActiveEntries: { [Entry]: boolean },
	Bounds: StreamBounds,
	ActiveMembers: { [Player]: Vector3 }
)
	const ClonedModel = TemplateModel:Clone()
	const InnerGeometry = RingPlatformsCourseHelper.ringGeometry(ClonedModel)
	const YellowBase = InnerGeometry:FindFirstChild("YellowBase")
	assert(YellowBase and YellowBase:IsA("UnionOperation"), "Ring template is missing YellowBase")

	for _, Descendant: Instance in ipairs(ClonedModel:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			Descendant.Anchored = false
			const IsSolid = Descendant ~= YellowBase and not Descendant:IsA("IntersectOperation")
			Descendant.CanCollide, Descendant.CanQuery, Descendant.CanTouch = IsSolid, IsSolid, false
		end
	end

	const OuterRadius = YellowBase.Size.Y * 0.5
	const WallThickness = OuterRadius * 0.25
	const RimRadius = OuterRadius - WallThickness * 0.5
	const SegmentLength = 2 * OuterRadius * math.tan(math.pi / RIM_SEGMENTS)
	const CollisionFolder = Instance.new("Folder")
	CollisionFolder.Name, CollisionFolder.Parent = "RingCollision", ClonedModel

	for SegmentIndex = 1, RIM_SEGMENTS do
		const Angle = (SegmentIndex - 1) * 2 * math.pi / RIM_SEGMENTS
		const RimSegment = Instance.new("Part")
		RimSegment.Name = `Rim_{SegmentIndex}`
		RimSegment.Size = Vector3.new(YellowBase.Size.X + 0.04, WallThickness, SegmentLength)
		RimSegment.CFrame = YellowBase.CFrame * CFrame.new(0, RimRadius * math.cos(Angle), RimRadius * math.sin(Angle)) * CFrame.Angles(Angle, 0, 0)
		RimSegment.Anchored, RimSegment.Transparency, RimSegment.CastShadow = false, 1, false
		RimSegment.CanCollide, RimSegment.CanQuery, RimSegment.CanTouch = true, true, false
		RimSegment.Parent = CollisionFolder
	end

	const RootPart = Instance.new("Part")
	RootPart.Name = "RingRoot"
	RootPart:SetAttribute("RingId", TargetEntry.ringId)

	const ActiveChain = TargetEntry.chain
	if ActiveChain then
		for _, AttrTarget: Instance in ipairs({ RootPart, ClonedModel } :: { Instance }) do
			AttrTarget:SetAttribute("RingChainId", ActiveChain.id)
			AttrTarget:SetAttribute("RingChainIndex", TargetEntry.chainIndex)
			AttrTarget:SetAttribute("RingChainZone", ActiveChain.zone)
			AttrTarget:SetAttribute("RingChainSlot", ActiveChain.slot)
		end
		if TargetEntry.chainIndex == 1 then
			const LuckBillboard = Instance.new("BillboardGui")
			LuckBillboard.Name, LuckBillboard.Adornee = "ChainLuck", RootPart
			LuckBillboard.Size, LuckBillboard.MaxDistance = UDim2.fromScale(32, 32), 6000
			LuckBillboard.AlwaysOnTop, LuckBillboard.LightInfluence = false, 0

			const LuckIcon = Instance.new("ImageLabel")
			LuckIcon.Name, LuckIcon.BackgroundTransparency = "Luck", 1
			LuckIcon.Size, LuckIcon.Image = UDim2.fromScale(1, 1), "rbxassetid://132077968976025"
			LuckIcon.Parent, LuckBillboard.Parent = LuckBillboard, RootPart
		end
	end

	RootPart.Size, RootPart.CFrame = Vector3.new(0.25, 0.25, 0.25), YellowBase.CFrame
	RootPart.Anchored, RootPart.Transparency, RootPart.CastShadow = true, 1, false
	RootPart.CanCollide, RootPart.CanQuery, RootPart.CanTouch = false, false, false
	RootPart.Parent = ClonedModel

	for _, Descendant: Instance in ipairs(ClonedModel:GetDescendants()) do
		if Descendant:IsA("BasePart") and Descendant ~= RootPart then
			const PartWeld = Instance.new("WeldConstraint")
			PartWeld.Part0, PartWeld.Part1, PartWeld.Parent = RootPart, Descendant, RootPart
		end
	end
	ClonedModel.PrimaryPart = RootPart

	const SpawnPoint = TargetEntry.point
	const TargetFrame = CFrame.new(SpawnPoint.x, SpawnPoint.y, SpawnPoint.z)
	ClonedModel:PivotTo(TargetFrame + Vector3.new(0, ENTRY_HEIGHT, 0))
	ClonedModel.ModelStreamingMode = Enum.ModelStreamingMode.PersistentPerPlayer
	ClonedModel.Parent = ParentFolder
	FlightPropVisibility.sync(ClonedModel, SpawnPoint, Bounds, ActiveMembers)

	TargetEntry.model, TargetEntry.root, TargetEntry.yellowBase = ClonedModel, RootPart, YellowBase
	ActiveEntries[TargetEntry] = true

	const EntranceInfo = TweenInfo.new(ENTRY_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	const EntranceTween = TweenService:Create(RootPart, EntranceInfo, { CFrame = TargetFrame })
	TargetEntry.entranceTween = EntranceTween
	TargetEntry.entranceConnection = EntranceTween.Completed:Connect(function()
		TargetEntry.entranceConnection, TargetEntry.entranceTween = nil, nil
	end)
	EntranceTween:Play()
end

return table.freeze(RingPlatformsModelHelper)
