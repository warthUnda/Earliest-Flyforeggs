--!strict
--!native
--!optimize 2

-- Services --
const PhysicsService = game:GetService("PhysicsService") :: PhysicsService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const StationControllerFolder = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder

-- Libraries --
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const Sleds = require(StationControllerFolder:WaitForChild("Sleds"))
const PilotPose = require(script.Parent:WaitForChild("PilotPose"))
const Gliders = require(script.Parent:WaitForChild("Gliders"))
const GlideSession = require(script.Parent:WaitForChild("GlideSession"))
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))

-- Configs --
const SLED_RIDER_GROUP = "SledRider"

type SavedGhostFlags = {
	group: string,
	collide: boolean,
	query: boolean,
	massless: boolean,
}

-- Tables --
const RideAttachmentHelper = {}

-- Functions --
-- ============================================================================
-- 1. PROXIMITY PROMPTS, MASSLESS RIDER GHOSTING & WELD LIFECYCLE
-- ============================================================================

--[=[
	Destroys all `ProximityPrompt` children directly parented to a part.
	@param HolderPart BasePart -- Sled or character root part.
]=]
function RideAttachmentHelper.destroyPrompt(HolderPart: BasePart)
	for _, Child: Instance in ipairs(HolderPart:GetChildren()) do
		if Child:IsA("ProximityPrompt") then
			Child:Destroy()
		end
	end
end

--[=[
	Creates a fresh `SlidePrompt` on a readied sled and invokes `OnSlideTriggered` when activated.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Parked physics sled part.
	@param OnSlideTriggered (Player, Model, BasePart) -> () -- Launch callback.
]=]
function RideAttachmentHelper.ensurePrompt(
	RampModel: Model,
	SledPart: BasePart,
	OnSlideTriggered: (Player, Model, BasePart) -> ()
)
	RideAttachmentHelper.destroyPrompt(SledPart)
	const SlidePrompt = Instance.new("ProximityPrompt")
	SlidePrompt.Name = "SlidePrompt"
	SlidePrompt.ObjectText = "Sled"
	SlidePrompt.ActionText = "Start sliding"
	SlidePrompt.KeyboardKeyCode = Enum.KeyCode.E
	SlidePrompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	SlidePrompt.Style = Enum.ProximityPromptStyle.Custom
	SlidePrompt.ClickablePrompt = true
	SlidePrompt.RequiresLineOfSight = false
	SlidePrompt.MaxActivationDistance = 60
	SlidePrompt.Parent = SledPart
	SlidePrompt.Triggered:Connect(function(TriggeringPlayer: Player)
		if SlidePrompt.Parent == SledPart and RideStoreHelper.RunsAtom()[TriggeringPlayer] == "readied" then
			OnSlideTriggered(TriggeringPlayer, RampModel, SledPart)
		end
	end)
end

const function GhostRiderCharacter(Character: Model): () -> ()
	if not PhysicsService:IsCollisionGroupRegistered(SLED_RIDER_GROUP) then
		PhysicsService:RegisterCollisionGroup(SLED_RIDER_GROUP)
	end
	for _, RegisteredGroup in ipairs(PhysicsService:GetRegisteredCollisionGroups()) do
		PhysicsService:CollisionGroupSetCollidable(SLED_RIDER_GROUP, RegisteredGroup.name, false)
	end

	const SavedStates = {} :: { [BasePart]: SavedGhostFlags }
	const function ApplyGhost(TargetInstance: Instance)
		if not TargetInstance:IsA("BasePart") then
			return
		end
		if not SavedStates[TargetInstance] then
			SavedStates[TargetInstance] = {
				group = TargetInstance.CollisionGroup,
				collide = TargetInstance.CanCollide,
				query = TargetInstance.CanQuery,
				massless = TargetInstance.Massless,
			}
		end
		TargetInstance.Massless = true
		TargetInstance.CollisionGroup = SLED_RIDER_GROUP
		TargetInstance.CanCollide = false
		TargetInstance.CanQuery = false
	end

	for _, Descendant: Instance in ipairs(Character:GetDescendants()) do
		ApplyGhost(Descendant)
	end
	const AddedConnection = Character.DescendantAdded:Connect(ApplyGhost)

	return function()
		AddedConnection:Disconnect()
		for Part: BasePart, State: SavedGhostFlags in pairs(SavedStates) do
			if Part.Parent then
				Part.CollisionGroup = State.group
				Part.CanCollide = State.collide
				Part.CanQuery = State.query
				Part.Massless = State.massless
			end
		end
	end
end

--[=[
	Poses and welds a player's character onto a sled, returning full-undo, flight-detach, and landing-restore closures.
	@param TargetPlayer Player -- Boarding rider.
	@param SledPart BasePart -- Parked physics sled root part.
	@param GliderId string -- Selected glider catalog ID for post-release mount.
	@param BoosterId string? -- Optional selected booster catalog ID.
	@return ((() -> ())?, (() -> ())?, (() -> ())?) -- `(FullCleanup, DetachForFlight, RestoreLandingControl)`.
]=]
function RideAttachmentHelper.attach(
	TargetPlayer: Player,
	SledPart: BasePart,
	GliderId: string,
	BoosterId: string?
): ((() -> ())?, (() -> ())?, (() -> ())?)
	SledPart:SetAttribute("GliderId", GliderId)
	const Character = TargetPlayer.Character
	if not Character then
		return nil, nil, nil
	end

	const Humanoid = Character:FindFirstChildOfClass("Humanoid")
	const RootPart = Character:FindFirstChild("HumanoidRootPart")
	if not Humanoid or Humanoid.Health <= 0 or not RootPart or not RootPart:IsA("BasePart") then
		return nil, nil, nil
	end

	const SledVisual = Sleds.visualOf(SledPart)
	const RiderCFrame = Sleds.riderFrame(SledPart)
	if not SledVisual or not RiderCFrame then
		return nil, nil, nil
	end

	local MountedGlider: Model? = nil
	SledPart.RootPriority = 1

	const PreviousPlatformStand = Humanoid.PlatformStand
	Humanoid.PlatformStand = true

	const PreviousRootFrame = RootPart.CFrame
	RootPart.CFrame = RiderCFrame
	local PoseRestore = PilotPose.apply(Character, SledVisual)
	if not PoseRestore then
		RootPart.CFrame = PreviousRootFrame
		Humanoid.PlatformStand = PreviousPlatformStand
		return nil, nil, nil
	end

	const function RestoreSledPoseOnce()
		if PoseRestore then
			PoseRestore()
			PoseRestore = nil
		end
	end
	const SledDestroyedConn = SledPart.Destroying:Connect(RestoreSledPoseOnce)
	const VisualDestroyedConn = SledVisual.Destroying:Connect(RestoreSledPoseOnce)

	const RiderWeld = Instance.new("WeldConstraint")
	RiderWeld.Name = "SledRiderWeld"
	RiderWeld.Part0 = SledPart
	RiderWeld.Part1 = RootPart
	RiderWeld.Parent = RootPart

	const UndoGhost = GhostRiderCharacter(Character)
	const SeparationPairs = {} :: { NoCollisionConstraint }
	local IsArmed = true

	const function DetachRider()
		if not IsArmed then
			return
		end
		IsArmed = false

		const IsLiveSled = SledPart:IsDescendantOf(Workspace)
		const ReleaseMomentum = if IsLiveSled
			then SledPart:GetVelocityAtPosition(RootPart.Position)
			else RootPart.AssemblyLinearVelocity
		if RunTrace.enabled() then
			RunTrace.write(
				TargetPlayer,
				"ride.detach.begin",
				{ momentum = ReleaseMomentum, liveSled = IsLiveSled, state = RunTrace.snapshot(TargetPlayer, RootPart) }
			)
		end

		const HasActiveRun = RideStoreHelper.RunsAtom()[TargetPlayer] ~= nil
		if IsLiveSled and HasActiveRun then
			for _, Descendant: Instance in ipairs(Character:GetDescendants()) do
				if Descendant:IsA("BasePart") then
					const NoCollide = Instance.new("NoCollisionConstraint")
					NoCollide.Part0 = SledPart
					NoCollide.Part1 = Descendant
					NoCollide.Parent = SledPart
					table.insert(SeparationPairs, NoCollide)
				end
			end
			SledPart:SetAttribute("DropOwner", TargetPlayer.UserId)
		end

		RiderWeld:Destroy()
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "ride.detach.unwelded")
		end
		RestoreSledPoseOnce()
		SledDestroyedConn:Disconnect()
		VisualDestroyedConn:Disconnect()

		if IsLiveSled then
			SledPart.AssemblyLinearVelocity = Vector3.zero
			SledPart.AssemblyAngularVelocity = Vector3.zero
		end

		UndoGhost()
		if RootPart:IsDescendantOf(Workspace) then
			if RideStoreHelper.RunsAtom()[TargetPlayer] ~= nil then
				MountedGlider = Gliders.mount(Character, GliderId, BoosterId)
				if RunTrace.enabled() then
					RunTrace.write(
						TargetPlayer,
						"ride.detach.vessel_mounted",
						{ gliderId = GliderId, boosterId = BoosterId, glider = MountedGlider }
					)
				end
			end
			RootPart:SetNetworkOwner(nil)
			RootPart.AssemblyLinearVelocity = ReleaseMomentum
			RootPart.AssemblyAngularVelocity = Vector3.zero
		end

		if Humanoid.Parent then
			Humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
			Humanoid:ChangeState(Enum.HumanoidStateType.Physics)
		end

		if RootPart:IsDescendantOf(Workspace) and RideStoreHelper.RunsAtom()[TargetPlayer] ~= nil then
			RootPart:SetNetworkOwner(TargetPlayer)
			if RunTrace.enabled() then
				RunTrace.write(
					TargetPlayer,
					"ride.detach.ownership_transferred",
					{ momentum = ReleaseMomentum, state = RunTrace.snapshot(TargetPlayer, RootPart) }
				)
			end
			if IsLiveSled then
				SledPart:SetNetworkOwner(TargetPlayer)
			end
		end
	end

	const function RestoreControl()
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "ride.controls.restore", RunTrace.snapshot(TargetPlayer, RootPart))
		end
		RestoreSledPoseOnce()
		GlideSession.stop(TargetPlayer)
		if MountedGlider then
			Gliders.unmount(Character, MountedGlider)
			MountedGlider = nil
		end
		if not Humanoid.Parent then
			return
		end
		Humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
		Humanoid.PlatformStand = false
		if Humanoid:GetState() == Enum.HumanoidStateType.Physics then
			Humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
		if RootPart:IsDescendantOf(Workspace) then
			RootPart:SetNetworkOwnershipAuto()
		end
	end

	const function FullCleanup()
		DetachRider()
		RestoreControl()
		for _, Pair: NoCollisionConstraint in ipairs(SeparationPairs) do
			Pair:Destroy()
		end
		RideAttachmentHelper.destroyPrompt(SledPart)
		RideAttachmentHelper.destroyPrompt(RootPart)
	end

	return FullCleanup, DetachRider, RestoreControl
end

return table.freeze(RideAttachmentHelper)
