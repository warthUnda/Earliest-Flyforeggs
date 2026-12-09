--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Libraries --
const PetTraitVisuals = require(script.Parent.PetTraitVisuals)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)

-- Configs --
const CORNER_SIGNS = { -1, 1 }

-- Tables --
const EggPetsRigHelper = {}

-- Local Functions --
const function ExpandPartBounds(TargetPart: BasePart, CurrentMin: Vector3, CurrentMax: Vector3): (Vector3, Vector3)
	local NextMin = CurrentMin
	local NextMax = CurrentMax
	const HalfSize = TargetPart.Size * 0.5
	for _, SignX: number in ipairs(CORNER_SIGNS) do
		for _, SignY: number in ipairs(CORNER_SIGNS) do
			for _, SignZ: number in ipairs(CORNER_SIGNS) do
				const CornerWorld = TargetPart.CFrame:PointToWorldSpace(HalfSize * Vector3.new(SignX, SignY, SignZ))
				NextMin = NextMin:Min(CornerWorld)
				NextMax = NextMax:Max(CornerWorld)
			end
		end
	end
	return NextMin, NextMax
end

-- Functions --
-- ============================================================================
-- 1. KEYFRAME COMPILATION & RIG PREPARATION
-- ============================================================================

--[=[
	Compiles a `KeyframeSequence` into sorted linear `PoseFrame` snapshots, yielding every 8 keyframes.

	@param ClipName Animation clip identifier.
	@param Sequence Source `KeyframeSequence` instance.
	@return Sorted array of `PoseFrame`s, or `nil` if stopped mid-yield.
]=]
function EggPetsRigHelper.CompileFrames(ClipName: string, Sequence: KeyframeSequence): { EggPetsStateHelper.PoseFrame }?
	const Existing = EggPetsStateHelper.Compiled[ClipName]
	if Existing then
		return Existing
	end

	const CompiledFrames = {} :: { EggPetsStateHelper.PoseFrame }
	const Keyframes = Sequence:GetKeyframes()
	for Index, KeyframeInstance: Instance in ipairs(Keyframes) do
		assert(KeyframeInstance:IsA("Keyframe"), "Animation sequence returned a non-keyframe")
		const PoseMap = {} :: { [string]: CFrame }
		for _, Descendant: Instance in ipairs(KeyframeInstance:GetDescendants()) do
			if Descendant:IsA("Pose") then
				assert(
					Descendant.EasingStyle == Enum.PoseEasingStyle.Linear,
					`Unsupported authored easing for {ClipName}`
				)
				PoseMap[Descendant.Name] = CFrame.new():Lerp(Descendant.CFrame, Descendant.Weight)
			end
		end
		table.insert(CompiledFrames, {
			time = KeyframeInstance.Time,
			poses = PoseMap,
		})
		if Index % 8 == 0 and Index < #Keyframes then
			RunService.Heartbeat:Wait()
			if EggPetsStateHelper.Stopped then
				return nil
			end
		end
	end

	table.sort(CompiledFrames, function(LeftFrame: EggPetsStateHelper.PoseFrame, RightFrame: EggPetsStateHelper.PoseFrame)
		return LeftFrame.time < RightFrame.time
	end)
	assert(#CompiledFrames >= 2 and CompiledFrames[#CompiledFrames].time > 0, `Missing authored motion for {ClipName}`)
	EggPetsStateHelper.Compiled[ClipName] = CompiledFrames
	return CompiledFrames
end

--[=[
	Fetches or schedules background compilation of a pet `KeyframeSequence` from `PetAnimationSources`.

	@param ClipName Animation clip identifier (e.g. `<PetName>` or `<PetName>_Flight`).
	@param WaitForCompilation When true, yields on `Heartbeat` until compilation completes.
	@return Compiled `PoseFrame` array when ready, or `nil`.
]=]
function EggPetsRigHelper.GetFramesOf(
	ClipName: string,
	WaitForCompilation: boolean?
): { EggPetsStateHelper.PoseFrame }?
	if EggPetsStateHelper.Compiled[ClipName] then
		return EggPetsStateHelper.Compiled[ClipName]
	end

	local PendingThread = EggPetsStateHelper.Compiling[ClipName]
	if not PendingThread then
		const SourcesFolder = ReplicatedStorage:FindFirstChild("PetAnimationSources")
		const SequenceCandidate = SourcesFolder and SourcesFolder:FindFirstChild(ClipName)
		if not SequenceCandidate or not SequenceCandidate:IsA("KeyframeSequence") then
			return nil
		end
		if EggPetsStateHelper.FailedCompilations[ClipName] == SequenceCandidate then
			return nil
		end
		if
			#SequenceCandidate:GetDescendants() ~= SequenceCandidate:GetAttribute("SourceDescendantCount")
			or #SequenceCandidate:GetKeyframes() ~= SequenceCandidate:GetAttribute("FrameCount")
		then
			return nil
		end

		PendingThread = task.defer(function()
			const Succeeded, FailureReason = pcall(EggPetsRigHelper.CompileFrames, ClipName, SequenceCandidate)
			EggPetsStateHelper.Compiling[ClipName] = nil
			if not Succeeded then
				EggPetsStateHelper.FailedCompilations[ClipName] = SequenceCandidate
				warn(`[EggPets] Could not compile {ClipName}: {FailureReason}`)
			end
		end)
		EggPetsStateHelper.Compiling[ClipName] = PendingThread
	end

	if WaitForCompilation then
		while not EggPetsStateHelper.Stopped and EggPetsStateHelper.Compiling[ClipName] == PendingThread do
			RunService.Heartbeat:Wait()
		end
	end

	return EggPetsStateHelper.Compiled[ClipName]
end

--[=[
	Scales, trait-styles, sanitizes, and measures a cloned pet rig model at rest rotation.

	@param TargetModel Cloned pet `Model`.
	@param TemplateModel Source template `Model`.
	@param MutationName Pet mutation tier name.
	@param ScaleMultiplier Pet size multiplier.
	@return Computed `PreparedRig` bounds, bone table, and bone-attached effect records.
]=]
function EggPetsRigHelper.PrepareRig(
	TargetModel: Model,
	TemplateModel: Model,
	MutationName: string,
	ScaleMultiplier: number
): EggPetsStateHelper.PreparedRig
	const TemplateScale = TemplateModel:GetScale()
	TargetModel:ScaleTo(TemplateScale * ScaleMultiplier)
	PetTraitVisuals.apply(TargetModel, MutationName)

	const EffectiveRatio = TargetModel:GetScale()
	const BaseRotation = TargetModel:GetPivot().Rotation
	TargetModel:PivotTo(BaseRotation)

	const Bones = {} :: { [string]: Bone }
	const Effects = {} :: { EggPetsStateHelper.BoneEffectAttachment }
	local BoundsMin = Vector3.new(math.huge, math.huge, math.huge)
	local BoundsMax = Vector3.new(-math.huge, -math.huge, -math.huge)

	for _, Descendant: Instance in ipairs(TargetModel:GetDescendants()) do
		if Descendant:IsA("LuaSourceContainer") then
			Descendant:Destroy()
		elseif Descendant:IsA("Bone") then
			Bones[Descendant.Name] = Descendant
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored = true
			Descendant.CastShadow = false
			Descendant.CanCollide = false
			Descendant.CanTouch = false
			Descendant.CanQuery = false

			const BoneRef = Descendant:FindFirstChild("Bone")
			const BoneOffset = Descendant:GetAttribute("BoneOffset")
			if
				BoneRef
				and BoneRef:IsA("ObjectValue")
				and BoneRef.Value
				and BoneRef.Value:IsA("Bone")
				and typeof(BoneOffset) == "CFrame"
			then
				const ParentInstance = Descendant.Parent
				const SourceScale = ParentInstance and ParentInstance:GetAttribute("SourceScale")
				const ReferenceScale = if type(SourceScale) == "number" then SourceScale else TemplateScale
				table.insert(Effects, {
					part = Descendant,
					bone = BoneRef.Value,
					offset = BoneOffset,
					ratio = TargetModel:GetScale() / ReferenceScale,
				})
			else
				Descendant.CanQuery = true
				BoundsMin, BoundsMax = ExpandPartBounds(Descendant, BoundsMin, BoundsMax)
			end
		end
	end

	const RadialExtent = Vector2.new(
		math.max(math.abs(BoundsMin.X), math.abs(BoundsMax.X)),
		math.max(math.abs(BoundsMin.Z), math.abs(BoundsMax.Z))
	).Magnitude
	const BottomHeight = -BoundsMin.Y
	const BoundsCenter = (BoundsMin + BoundsMax) * 0.5
	const BodyBone = Bones.Body
	const BoxOffset = if BodyBone
		then Vector3.new(BodyBone.WorldCFrame.X, BoundsCenter.Y, BodyBone.WorldCFrame.Z)
		else BoundsCenter

	return {
		bones = Bones,
		effects = Effects,
		ratio = EffectiveRatio,
		rotation = BaseRotation,
		minimum = BoundsMin,
		maximum = BoundsMax,
		boxOffset = BoxOffset,
		radius = RadialExtent,
		bottom = BottomHeight,
	}
end

--[=[
	Interpolates and applies bone transforms and attached effect part CFrames for the current clip timestamp.

	@param Pet Active `PetVisual` record.
	@param PetName Canonical pet catalog identifier.
	@param IsCompanionActive True when flying beside a gliding owner.
	@param RevealScale Current hatch/absorb scale factor.
	@param ServerNow Current synchronized server timestamp.
]=]
function EggPetsRigHelper.SampleAnimationPose(
	Pet: EggPetsStateHelper.PetVisual,
	PetName: string,
	IsCompanionActive: boolean,
	RevealScale: number,
	ServerNow: number
)
	const ActiveFrames = if IsCompanionActive and Pet.flightFrames then Pet.flightFrames else Pet.frames
	const ClipTime = ServerNow % ActiveFrames[#ActiveFrames].time
	local FrameIndex = 1
	while FrameIndex < #ActiveFrames - 1 and ActiveFrames[FrameIndex + 1].time <= ClipTime do
		FrameIndex += 1
	end

	const FrameA = ActiveFrames[FrameIndex]
	const FrameB = ActiveFrames[FrameIndex + 1]
	const Alpha = math.clamp((ClipTime - FrameA.time) / (FrameB.time - FrameA.time), 0, 1)

	for BoneName, BoneInstance in Pet.bones do
		const FirstPose = FrameA.poses[BoneName]
		const SecondPose = FrameB.poses[BoneName]
		if FirstPose and SecondPose then
			const Blended = FirstPose:Lerp(SecondPose, Alpha)
			BoneInstance.Transform = Blended.Rotation + Blended.Position * Pet.ratio * RevealScale
		end
	end

	for _, EffectEntry in ipairs(Pet.effects) do
		EffectEntry.part.CFrame = EffectEntry.bone.TransformedWorldCFrame
			* (EffectEntry.offset.Rotation + EffectEntry.offset.Position * EffectEntry.ratio * RevealScale)
	end

	const ClipIdentifier = if IsCompanionActive and Pet.flightFrames then `{PetName}_Flight` else PetName
	if Pet.model:GetAttribute("AnimationClip") ~= ClipIdentifier then
		Pet.model:SetAttribute("AnimationClip", ClipIdentifier)
		const SourcesFolder = ReplicatedStorage:FindFirstChild("PetAnimationSources")
		const ClipSource = SourcesFolder and SourcesFolder:FindFirstChild(ClipIdentifier)
		if ClipSource then
			Pet.model:SetAttribute("AnimationSource", ClipSource:GetAttribute("SourcePath"))
		end
	end
	Pet.model:SetAttribute("AnimationTime", ClipTime)
end

return EggPetsRigHelper
