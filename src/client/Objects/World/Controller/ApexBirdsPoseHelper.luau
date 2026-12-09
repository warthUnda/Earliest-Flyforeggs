--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Libraries --
const ApexBirdRules = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdRules)

-- Configs --
const BIRD_SCALE = 2.1
const CAPTURE_RADIUS = ApexBirdRules.CaptureRadius
const OUTLINE_PLANES = {
	CFrame.identity,
	CFrame.Angles(math.rad(62), math.rad(38), 0),
	CFrame.Angles(math.rad(-55), math.rad(-35), math.rad(100)),
}

export type PoseTarget = {
	egg: Model,
	bones: { [string]: Bone },
	beams: { Beam },
	burst: ParticleEmitter,
	sound: Sound,
	released: boolean,
}

-- Tables --
const ApexBirdsPoseHelper = {}

-- Functions --
-- ============================================================================
-- 1. CAPTURE WIND BEAMS, SKELETAL POSING & EGG RELEASE EFFECTS
-- ============================================================================

--[=[
	Creates the 3-plane rotating capture wind Beam rings around an apex bird carrier part.
	@param Carrier BasePart -- Invisible capture center BasePart.
	@return { Beam } -- Created capture wind Beam array.
]=]
function ApexBirdsPoseHelper.BuildCaptureOutline(Carrier: BasePart): { Beam }
	const Beams = {} :: { Beam }
	for Index, Plane: CFrame in OUTLINE_PLANES do
		const Attachments = {} :: { Attachment }
		const StartAngle = (Index - 1) * math.pi * 2 / 3
		for _, Angle: number in { StartAngle, StartAngle + math.pi / 2 } do
			const Position = Vector3.new(math.cos(Angle) * CAPTURE_RADIUS, 0, math.sin(Angle) * CAPTURE_RADIUS)
			const Tangent = Vector3.new(-math.sin(Angle), 0, math.cos(Angle))
			const Att = Instance.new("Attachment")
			Att.CFrame = Plane * CFrame.fromMatrix(Position, Tangent, Vector3.yAxis)
			Att.Parent = Carrier
			table.insert(Attachments, Att)
		end

		for Layer = 1, 2 do
			const WindBeam = Instance.new("Beam")
			WindBeam.Name = "CaptureWind"
			WindBeam.Attachment0 = Attachments[1]
			WindBeam.Attachment1 = Attachments[2]
			WindBeam.CurveSize0 = CAPTURE_RADIUS * 0.55228475
			WindBeam.CurveSize1 = CAPTURE_RADIUS * 0.55228475
			WindBeam.Width0 = if Layer == 1 then 2 else 0.6
			WindBeam.Width1 = if Layer == 1 then 0.65 else 0.18
			WindBeam.Color = ColorSequence.new(
				if Layer == 1 then Color3.fromRGB(255, 205, 100) else Color3.fromRGB(240, 255, 255)
			)
			WindBeam.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.18, 0.52),
				NumberSequenceKeypoint.new(0.55, 0.2),
				NumberSequenceKeypoint.new(1, 1),
			})
			WindBeam.FaceCamera = true
			WindBeam.LightEmission = 0.45
			WindBeam.LightInfluence = 0
			WindBeam.Segments = 24
			WindBeam.Parent = Carrier
			table.insert(Beams, WindBeam)
		end
	end
	return Beams
end

--[=[
	Interpolates and blends a baked skeletal animation clip onto a bird visual's Bone hierarchy.
	@param TargetVisual PoseTarget -- Active bird visual.
	@param AnimData any -- Decoded animation clip entry for the bird species.
	@param ClipName string -- Animation clip name ("CarryFlight", "LookBack", "ReleaseSurprise", "Departure").
	@param Elapsed number -- Elapsed clip time in seconds.
	@param Blend number -- Pose blend weight in [0, 1].
]=]
function ApexBirdsPoseHelper.ApplyPose(
	TargetVisual: PoseTarget,
	AnimData: any,
	ClipName: string,
	Elapsed: number,
	Blend: number
)
	const Clip = AnimData.clips[ClipName]
	const SampleTime = if Clip.loop then Elapsed % Clip.duration else math.clamp(Elapsed, 0, Clip.duration)
	const Frames = Clip.frames
	const FrameIndex = math.min(#Frames - 1, math.floor(SampleTime * AnimData.fps) + 1)
	const FrameA = Frames[FrameIndex]
	const FrameB = Frames[FrameIndex + 1]
	const Alpha = math.clamp((SampleTime - FrameA.time) / (FrameB.time - FrameA.time), 0, 1)

	for BoneName: string, TargetBone: Bone in TargetVisual.bones do
		if ClipName == "LookBack" and (BoneName == "Wing_L" or BoneName == "Wing_R") then
			continue
		end
		local Transform: CFrame = FrameA.poses[BoneName]:Lerp(FrameB.poses[BoneName], Alpha)
		Transform = Transform.Rotation + Transform.Position * BIRD_SCALE
		TargetBone.Transform = if Blend < 1 then TargetBone.Transform:Lerp(Transform, Blend) else Transform
	end
end

--[=[
	Hides the carried egg and triggers release flecks and audio when a player captures the apex egg.
	@param TargetVisual PoseTarget -- Active bird visual transitioning to released state.
	@param CaughtAge number -- Seconds elapsed since ClaimedAt.
]=]
function ApexBirdsPoseHelper.TriggerEggRelease(TargetVisual: PoseTarget, CaughtAge: number)
	if TargetVisual.released then
		return
	end
	TargetVisual.released = true
	for _, WindBeam: Beam in TargetVisual.beams do
		WindBeam.Enabled = false
	end
	for _, Descendant: Instance in TargetVisual.egg:GetDescendants() do
		if Descendant:IsA("BasePart") then
			Descendant.Transparency = 1
		elseif Descendant:IsA("ParticleEmitter") then
			Descendant.Enabled = false
			Descendant:Clear()
		elseif Descendant:IsA("Trail") then
			Descendant.Enabled = false
			Descendant:Clear()
		elseif Descendant:IsA("Beam") then
			Descendant.Enabled = false
		elseif Descendant:IsA("Light") then
			Descendant.Enabled = false
		elseif Descendant:IsA("Highlight") then
			Descendant.Enabled = false
		end
	end
	if CaughtAge < 0.3 then
		TargetVisual.burst:Emit(18)
		TargetVisual.sound:Play()
	end
end

return ApexBirdsPoseHelper
