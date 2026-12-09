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
const SpringContact = require(UtilitiesFolder.Flight.Core.SpringContact)
const FlightPropVisibility = require(CoreFolder:WaitForChild("FlightPropVisibility"))
const GlideSession = require(script.Parent:WaitForChild("GlideSession"))
const SpringPlatformsCourseHelper = require(script.Parent:WaitForChild("SpringPlatformsCourseHelper"))
const SpringPlatformsBoundsHelper = require(script.Parent:WaitForChild("SpringPlatformsBoundsHelper"))

-- Configs --
const SMALL_BOUNCE_HEIGHT = 270
const LARGE_BOUNCE_HEIGHT = 342
const ENTRY_HEIGHT = SpringPlatformsCourseHelper.ENTRY_HEIGHT
const ENTRY_SECONDS = 1
const BOB_SECONDS = 3
const MODEL_SCALE = SpringPlatformsCourseHelper.MODEL_SCALE
const FACE_TILT_DEGREES = 23.04
const CONTACT_MARGIN = SpringPlatformsCourseHelper.CONTACT_MARGIN
const STREAM_BOUNDS = SpringPlatformsCourseHelper.STREAM_BOUNDS

type Entry = SpringPlatformsCourseHelper.Entry

-- Variables --
local NextSpringId = 0

-- Tables --
const SpringPlatformsModelHelper = {
	newEntry = SpringPlatformsBoundsHelper.newEntry,
	removeSpawn = SpringPlatformsBoundsHelper.removeSpawn,
	releaseVisual = SpringPlatformsBoundsHelper.releaseVisual,
}

-- Functions --
-- ============================================================================
-- 1. SPRING PLATFORM MODEL ASSEMBLY, TWEENING & TOUCH/SWEEP BINDING
-- ============================================================================

--[=[
	Instantiates, scales, welds, streams, and animates a live spring platform model in `SpawnedSprings`.
	@param TargetEntry Entry -- Dormant spring entry entering player visibility.
	@param TemplateModel Model -- Small or large spring platform template.
	@param ParentFolder Folder -- `Workspace.SpawnedSprings` container.
	@param AnimateArrival boolean -- True to play the drop-in entrance tween.
	@param LastBounceByPlayer { [Player]: number } -- Per-player bounce cooldown map.
	@param OnSuccessfulBounce (Entry) -> () -- Callback invoked when a rider consumes this spring.
	@param ActiveMembers { [Player]: Vector3 } -- Live player root position map.
]=]
function SpringPlatformsModelHelper.makeModel(
	TargetEntry: Entry,
	TemplateModel: Model,
	ParentFolder: Folder,
	AnimateArrival: boolean,
	LastBounceByPlayer: { [Player]: number },
	OnSuccessfulBounce: (Entry) -> (),
	ActiveMembers: { [Player]: Vector3 }
)
	const SpawnPoint = TargetEntry.point
	const ClonedModel = TemplateModel:Clone()
	ClonedModel:ScaleTo(ClonedModel:GetScale() * MODEL_SCALE)

	for _, Descendant: Instance in ipairs(ClonedModel:GetDescendants()) do
		if Descendant:IsA("BaseScript") then
			Descendant:Destroy()
		elseif Descendant:IsA("ParticleEmitter") and Descendant.Name == "Long Flame" then
			Descendant.EmissionDirection = Enum.NormalId.Bottom
			Descendant.Orientation = Enum.ParticleOrientation.VelocityParallel
			Descendant.Rotation = NumberRange.new(270)
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored = false
			Descendant.CanCollide, Descendant.CanQuery, Descendant.CanTouch = false, false, false
		end
	end

	const TriggerPart = SpringPlatformsBoundsHelper.findTrigger(ClonedModel, SpawnPoint.kind)
	const PackModel = ClonedModel:FindFirstChild("pack")
	const DeckPart = if PackModel then PackModel:FindFirstChild("CenterPlate") else nil
	assert(DeckPart and DeckPart:IsA("BasePart"), "Spring platform is missing its deck")

	const ContactParts = { TriggerPart, DeckPart } :: { BasePart }
	if SpawnPoint.kind == "small" then
		const SonicSpring = ClonedModel:FindFirstChild("Sonic Spring")
		const BasePart = if SonicSpring then SonicSpring:FindFirstChild("Base") else nil
		if BasePart and BasePart:IsA("BasePart") then
			table.insert(ContactParts, BasePart)
		end
	end
	for _, Part: BasePart in ipairs(ContactParts) do
		Part.CollisionGroup = GlideSession.SpringCollisionGroup
	end

	const ClonePivot = ClonedModel:GetPivot()
	const LocalBounds = SpringPlatformsBoundsHelper.getTemplateBounds(TemplateModel, ClonedModel)

	const RootPart = Instance.new("Part")
	RootPart.Name = "SpringRoot"
	RootPart.Size, RootPart.CFrame = Vector3.new(0.25, 0.25, 0.25), ClonePivot
	RootPart.Anchored, RootPart.Transparency, RootPart.CastShadow = true, 1, false
	RootPart.CanCollide, RootPart.CanQuery, RootPart.CanTouch = false, false, false
	RootPart.Parent = ClonedModel

	const HitboxPart = Instance.new("Part")
	HitboxPart.Name = "SpringHitbox"
	NextSpringId += 1
	const SpringId = NextSpringId
	const BounceHeight = if SpawnPoint.kind == "small" then SMALL_BOUNCE_HEIGHT else LARGE_BOUNCE_HEIGHT
	HitboxPart:SetAttribute("SpringContact", Vector2.new(SpringId, BounceHeight))
	HitboxPart.Size = LocalBounds.maximum - LocalBounds.minimum + Vector3.one * (CONTACT_MARGIN * 2)
	HitboxPart.CFrame = ClonePivot * CFrame.new((LocalBounds.minimum + LocalBounds.maximum) * 0.5)
	HitboxPart.Anchored, HitboxPart.Transparency, HitboxPart.CastShadow = false, 1, false
	HitboxPart.CanCollide, HitboxPart.CanQuery, HitboxPart.CanTouch = false, false, false
	HitboxPart.Parent = ClonedModel

	for _, Descendant: Instance in ipairs(ClonedModel:GetDescendants()) do
		if Descendant:IsA("BasePart") and Descendant ~= RootPart then
			const PartWeld = Instance.new("WeldConstraint")
			PartWeld.Part0, PartWeld.Part1, PartWeld.Parent = RootPart, Descendant, RootPart
		end
	end

	ClonedModel.PrimaryPart = RootPart
	ClonedModel.Name = if SpawnPoint.kind == "small" then "SmallSpring" else "LargeSpring"
	ClonedModel:SetAttribute("SpringKind", SpawnPoint.kind)

	const TargetFrame = CFrame.new(SpawnPoint.x, SpawnPoint.y, SpawnPoint.z)
		* CFrame.Angles(0, math.rad(SpawnPoint.yawDegrees - 90), 0)
		* CFrame.Angles(-math.rad(FACE_TILT_DEGREES), 0, 0)
	ClonedModel:PivotTo(if AnimateArrival then TargetFrame + Vector3.new(0, ENTRY_HEIGHT, 0) else TargetFrame)
	ClonedModel.ModelStreamingMode = Enum.ModelStreamingMode.PersistentPerPlayer
	ClonedModel.Parent = ParentFolder
	FlightPropVisibility.sync(ClonedModel, SpawnPoint, STREAM_BOUNDS, ActiveMembers)

	TargetEntry.model, TargetEntry.root, TargetEntry.hitbox = ClonedModel, RootPart, HitboxPart

	const function ExecuteBounce(BouncingPlayer: Player, PlayerRoot: BasePart, Source: GlideSession.SpringSource)
		if
			TargetEntry.state ~= "available"
			or ClonedModel.Parent ~= ParentFolder
			or ParentFolder.Parent ~= Workspace
			or HitboxPart.Parent ~= ClonedModel
			or not HitboxPart.CanTouch
			or os.clock() - (LastBounceByPlayer[BouncingPlayer] or -math.huge) < SpringContact.Cooldown
		then
			return
		end
		if Source == "hint" then
			const Eligible = SpringPlatformsCourseHelper.contactEligible(BouncingPlayer, PlayerRoot, PlayerRoot, HitboxPart)
			if not Eligible or not GlideSession.canReward(BouncingPlayer) then
				return
			end
		end
		GlideSession.bounce(BouncingPlayer, PlayerRoot, BounceHeight, SpringId, Source, function()
			LastBounceByPlayer[BouncingPlayer] = os.clock()
			HitboxPart:SetAttribute("SpringConsumedBy", BouncingPlayer.UserId)
			const TriggerSound = TriggerPart:FindFirstChildWhichIsA("Sound")
			if TriggerSound then
				TriggerSound:Play()
			end
			OnSuccessfulBounce(TargetEntry)
		end)
	end

	const function TryTouchBounce(HitPart: BasePart)
		if TargetEntry.state ~= "available" then
			return
		end
		local TouchingPlayer: Player? = nil
		local Ancestor = HitPart.Parent
		while Ancestor and Ancestor ~= Workspace do
			if Ancestor:IsA("Model") then
				TouchingPlayer = Players:GetPlayerFromCharacter(Ancestor)
				if TouchingPlayer then
					break
				end
			end
			Ancestor = Ancestor.Parent
		end
		if not TouchingPlayer or os.clock() - (LastBounceByPlayer[TouchingPlayer] or -math.huge) < SpringContact.Cooldown then
			return
		end
		const Character = TouchingPlayer.Character
		const PlayerRoot = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
		if
			PlayerRoot
			and PlayerRoot:IsA("BasePart")
			and SpringPlatformsCourseHelper.contactEligible(TouchingPlayer, PlayerRoot, HitPart, HitboxPart)
		then
			ExecuteBounce(TouchingPlayer, PlayerRoot, "touch")
		end
	end

	TargetEntry.state = "entering"
	const function ActivateSpring()
		if TargetEntry.state ~= "entering" or TargetEntry.model ~= ClonedModel or ClonedModel.Parent ~= ParentFolder then
			return
		end
		TargetEntry.state = "available"
		table.insert(TargetEntry.touchConnections, HitboxPart.Touched:Connect(TryTouchBounce))
		HitboxPart.CanTouch = true
		GlideSession.trackSpring(HitboxPart, ExecuteBounce)
		HitboxPart:AddTag(SpringContact.Tag)

		for _, Part: BasePart in ipairs(ContactParts) do
			table.insert(TargetEntry.touchConnections, Part.Touched:Connect(TryTouchBounce))
			Part.CanTouch, Part.CanCollide, Part.CanQuery = true, true, true
		end

		const BobInfo = TweenInfo.new(BOB_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		const BobTween = TweenService:Create(RootPart, BobInfo, { CFrame = TargetFrame + Vector3.new(0, SpringContact.BobHeight, 0) })
		TargetEntry.bobTween = BobTween
		BobTween:Play()
	end

	if AnimateArrival then
		const EntranceInfo = TweenInfo.new(ENTRY_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		const EntranceTween = TweenService:Create(RootPart, EntranceInfo, { CFrame = TargetFrame })
		TargetEntry.entranceTween = EntranceTween
		TargetEntry.entranceConnection = EntranceTween.Completed:Connect(function(State: Enum.PlaybackState)
			TargetEntry.entranceConnection, TargetEntry.entranceTween = nil, nil
			if State == Enum.PlaybackState.Completed then
				ActivateSpring()
			end
		end)
		EntranceTween:Play()
	else
		ActivateSpring()
	end
end

return table.freeze(SpringPlatformsModelHelper)
