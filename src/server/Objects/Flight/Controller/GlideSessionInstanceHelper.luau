--!strict
--!native
--!optimize 2

-- Services --
const PhysicsService = game:GetService("PhysicsService") :: PhysicsService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder

-- Libraries --
const GlideMath = require(UtilitiesFolder.Flight.Core.GlideMath)
const BoosterCatalog = require(UtilitiesFolder.Flight.Core.BoosterCatalog)

-- Configs --
const GLIDE_GROUP = "GlideRider"
const SPRING_GROUP = "SpringSurface"

for _, GroupName: string in ipairs({ GLIDE_GROUP, SPRING_GROUP }) do
	if not PhysicsService:IsCollisionGroupRegistered(GroupName) then
		PhysicsService:RegisterCollisionGroup(GroupName)
	end
end
PhysicsService:CollisionGroupSetCollidable(GLIDE_GROUP, SPRING_GROUP, false)
PhysicsService:CollisionGroupSetCollidable(GLIDE_GROUP, "Default", true)
PhysicsService:CollisionGroupSetCollidable(SPRING_GROUP, "Default", true)

export type SessionInstances = {
	folder: Folder,
	boosterUse: RemoteEvent,
	ringBoostReceipt: RemoteEvent,
	springContact: RemoteEvent,
}

-- Tables --
const GlideSessionInstanceHelper = {
	GLIDE_GROUP = GLIDE_GROUP,
	SPRING_GROUP = SPRING_GROUP,
}

-- Functions --
-- ============================================================================
-- 1. GLIDE COLLISION GROUP ISOLATION & CONSTRAINT FOLDER CONSTRUCTION
-- ============================================================================

--[=[
	Assigns all current and future character BaseParts to `GlideRider` and returns an exact restoration closure.
	@param Character Model -- Gliding character model.
	@return () -> () -- Cleanup closure restoring original collision groups.
]=]
function GlideSessionInstanceHelper.assignGlideCollisionGroup(Character: Model): () -> ()
	const SavedGroups = {} :: { [BasePart]: string }
	const function ApplyGlideGroup(TargetInstance: Instance)
		if TargetInstance:IsA("BasePart") then
			if SavedGroups[TargetInstance] == nil then
				SavedGroups[TargetInstance] = TargetInstance.CollisionGroup
			end
			TargetInstance.CollisionGroup = GLIDE_GROUP
		end
	end

	for _, Descendant: Instance in ipairs(Character:GetDescendants()) do
		ApplyGlideGroup(Descendant)
	end
	const AddedConnection = Character.DescendantAdded:Connect(ApplyGlideGroup)

	return function()
		AddedConnection:Disconnect()
		for Part: BasePart, OriginalGroup: string in pairs(SavedGroups) do
			if Part.Parent then
				Part.CollisionGroup = OriginalGroup
			end
		end
	end
end

--[=[
	Constructs the unparented `GlideSession` folder, physics constraints, and per-session RemoteEvents.
	@param TargetPlayer Player -- Gliding player.
	@param RootPart BasePart -- Character `HumanoidRootPart`.
	@param Cleanup any -- Session Janitor instance.
	@param RunId number -- Active run identifier.
	@param DebrisSled BasePart? -- Released sled debris part to ignore during landing probes.
	@param GliderId string -- Equipped glider catalog ID.
	@param IndexTrail number -- Equipped pet index trail tier.
	@param LaunchSpeed number -- Authoritative takeoff airspeed.
	@param GliderStats GlideMath.Stats -- Computed aerodynamic stats.
	@param BoosterEntry BoosterCatalog.Entry? -- Optional equipped booster catalog entry.
	@return SessionInstances -- Constructed session folder and remote endpoints.
]=]
function GlideSessionInstanceHelper.buildSessionInstances(
	TargetPlayer: Player,
	RootPart: BasePart,
	Cleanup: any,
	RunId: number,
	DebrisSled: BasePart?,
	GliderId: string,
	IndexTrail: number,
	LaunchSpeed: number,
	GliderStats: GlideMath.Stats,
	BoosterEntry: BoosterCatalog.Entry?
): SessionInstances
	const GlideAttachment = Instance.new("Attachment")
	GlideAttachment.Name = "GlideAttachment"
	GlideAttachment.Parent = RootPart
	Cleanup:Add(GlideAttachment)

	const SessionFolder = Instance.new("Folder")
	SessionFolder.Name = "GlideSession"
	SessionFolder:SetAttribute("RunId", RunId)
	SessionFolder:SetAttribute("RunTraceId", TargetPlayer:GetAttribute("RunTraceId"))
	SessionFolder:SetAttribute("LaunchSpeed", LaunchSpeed)
	SessionFolder:SetAttribute("GliderId", GliderId)
	SessionFolder:SetAttribute("IndexTrail", IndexTrail)
	SessionFolder:SetAttribute("RingBoostTotal", 0)
	SessionFolder:SetAttribute("RingRollEndTime", 0)
	SessionFolder:SetAttribute("RingRollSerial", 0)
	SessionFolder:SetAttribute("RingRollContinuous", false)
	SessionFolder:SetAttribute("BoosterSpeed", 0)
	SessionFolder:SetAttribute("BoosterActivation", 0)
	SessionFolder:SetAttribute("BoosterFuelFraction", 1)
	if BoosterEntry then
		SessionFolder:SetAttribute("BoosterGroup", BoosterEntry.Group)
	end

	const BoosterUseRemote = Instance.new("RemoteEvent")
	BoosterUseRemote.Name = "BoosterUse"
	BoosterUseRemote.Parent = SessionFolder

	const RingReceiptRemote = Instance.new("RemoteEvent")
	RingReceiptRemote.Name = "RingBoostReceipt"
	RingReceiptRemote.Parent = SessionFolder

	const SpringContactRemote = Instance.new("RemoteEvent")
	SpringContactRemote.Name = "SpringContact"
	SpringContactRemote.Parent = SessionFolder

	const DebrisValue = Instance.new("ObjectValue")
	DebrisValue.Name = "Debris"
	DebrisValue.Value = DebrisSled
	DebrisValue.Parent = SessionFolder

	const LinearVel = Instance.new("LinearVelocity")
	LinearVel.Name = "Velocity"
	LinearVel.Attachment0 = GlideAttachment
	LinearVel.RelativeTo = Enum.ActuatorRelativeTo.World
	LinearVel.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	LinearVel.ForceLimitsEnabled = false
	LinearVel.VectorVelocity = RootPart.AssemblyLinearVelocity
	LinearVel.Enabled = false
	LinearVel.Parent = SessionFolder

	const AlignOrient = Instance.new("AlignOrientation")
	AlignOrient.Name = "Orientation"
	AlignOrient.Attachment0 = GlideAttachment
	AlignOrient.Mode = Enum.OrientationAlignmentMode.OneAttachment
	AlignOrient.MaxTorque = math.huge
	AlignOrient.Responsiveness = math.clamp(8 * GliderStats.PitchRate, 5, 200)
	AlignOrient.CFrame = RootPart.CFrame.Rotation
	AlignOrient.Enabled = false
	AlignOrient.Parent = SessionFolder

	Cleanup:Add(SessionFolder)
	return {
		folder = SessionFolder,
		boosterUse = BoosterUseRemote,
		ringBoostReceipt = RingReceiptRemote,
		springContact = SpringContactRemote,
	}
end

return table.freeze(GlideSessionInstanceHelper)
