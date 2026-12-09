--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const GlideMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.GlideMath)
const GliderCatalog = require(ReplicatedStorage.Shared.Utilities.Flight.Core.GliderCatalog)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)

-- Configs --
export type ValidatedSession = {
	launchSpeed: number,
	runId: number,
	gliderId: string,
	stats: GlideMath.Stats,
	velocity: LinearVelocity,
	orientation: AlignOrientation,
	debris: ObjectValue,
	ringBoostReceipt: RemoteEvent,
}

-- Variables --
local RejectedSession: Folder? = nil
local RejectedReason: string? = nil

-- Local Functions --
const function ReportRejection(
	Session: Folder,
	Root: BasePart,
	LaunchSpeed: any,
	RunId: any,
	GliderId: any,
	HasStats: boolean,
	Velocity: Instance?,
	Orientation: Instance?,
	AttachmentInst: Instance?,
	Debris: Instance?,
	Receipt: Instance?
)
	if not RunTrace.enabled() then
		return
	end
	const VelClass = if Velocity then Velocity.ClassName else "missing"
	const OriClass = if Orientation then Orientation.ClassName else "missing"
	const AttClass = if AttachmentInst then AttachmentInst.ClassName else "missing"
	const DebClass = if Debris then Debris.ClassName else "missing"
	const RecClass = if Receipt then Receipt.ClassName else "missing"
	const VelMatch = Velocity ~= nil and Velocity:IsA("LinearVelocity") and Velocity.Attachment0 == AttachmentInst
	const OriMatch = Orientation ~= nil and Orientation:IsA("AlignOrientation") and Orientation.Attachment0 == AttachmentInst
	const Reason = `launch={tostring(LaunchSpeed)} run={tostring(RunId)} glider={tostring(GliderId)} stats={tostring(HasStats)} velocity={VelClass} orientation={OriClass} attachment={AttClass} debris={DebClass} receipt={RecClass} velocityAttachmentMatches={tostring(VelMatch)} orientationAttachmentMatches={tostring(OriMatch)}`
	if RejectedSession == Session and RejectedReason == Reason then
		return
	end
	RejectedSession, RejectedReason = Session, Reason
	RunTrace.write(LocalPlayer, "glide.client.start_rejected", {
		traceId = Session:GetAttribute("RunTraceId") or false,
		runId = RunId,
		reason = Reason,
		state = RunTrace.snapshot(LocalPlayer, Root),
	})
end

-- Tables --
const GlideSessionValidationHelper = {}

-- Functions --
-- ============================================================================
-- 1. GLIDE SESSION CONSTRAINT & ATTRIBUTE VALIDATION
-- ============================================================================

--[=[
	Validates all required attributes, physics constraints, and RemoteEvents on a newly replicated GlideSession folder.
	@param Root BasePart -- Pilot HumanoidRootPart.
	@param Session Folder -- Replicated GlideSession folder.
	@return ValidatedSession? -- Validated session payload or nil when incomplete.
]=]
function GlideSessionValidationHelper.Validate(Root: BasePart, Session: Folder): ValidatedSession?
	const LaunchSpeed = Session:GetAttribute("LaunchSpeed")
	const RunId = Session:GetAttribute("RunId")
	const GliderId = Session:GetAttribute("GliderId")
	const Stats = if type(GliderId) == "string"
		then GliderCatalog.statsFor(GliderId, GlideTypesHelper.NumberAttribute(Session, "IndexTrail"))
		else nil
	const Velocity = Session:FindFirstChild("Velocity")
	const Orientation = Session:FindFirstChild("Orientation")
	const AttachmentInst = Root:FindFirstChild("GlideAttachment")
	const Debris = Session:FindFirstChild("Debris")
	const RingBoostReceipt = Session:FindFirstChild("RingBoostReceipt")

	const ValidNumbers = type(LaunchSpeed) == "number"
		and LaunchSpeed >= 0
		and LaunchSpeed < math.huge
		and type(RunId) == "number"
		and RunId % 1 == 0
		and math.abs(RunId) < math.huge

	if
		not ValidNumbers
		or type(GliderId) ~= "string"
		or not Stats
		or not Velocity
		or not Velocity:IsA("LinearVelocity")
		or not Orientation
		or not Orientation:IsA("AlignOrientation")
		or not AttachmentInst
		or not AttachmentInst:IsA("Attachment")
		or not Debris
		or not Debris:IsA("ObjectValue")
		or not RingBoostReceipt
		or not RingBoostReceipt:IsA("RemoteEvent")
		or Velocity.Attachment0 ~= AttachmentInst
		or Orientation.Attachment0 ~= AttachmentInst
	then
		ReportRejection(
			Session,
			Root,
			LaunchSpeed,
			RunId,
			GliderId,
			Stats ~= nil,
			Velocity,
			Orientation,
			AttachmentInst,
			Debris,
			RingBoostReceipt
		)
		return nil
	end

	RejectedSession, RejectedReason = nil, nil
	return {
		launchSpeed = LaunchSpeed :: number,
		runId = RunId :: number,
		gliderId = GliderId,
		stats = Stats,
		velocity = Velocity,
		orientation = Orientation,
		debris = Debris,
		ringBoostReceipt = RingBoostReceipt,
	}
end

return GlideSessionValidationHelper
