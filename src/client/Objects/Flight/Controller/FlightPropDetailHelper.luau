--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const DETAIL_DISTANCE = 810
const PARTICLE_DISTANCE = 405
const UPDATE_SECONDS = 0.25
const FADE_SECONDS = 0.45

export type PartDetail = {
	transparency: number,
	shadow: boolean,
	decorative: boolean,
	fadeStarted: number?,
}

export type EmitterDetail = {
	enabled: boolean,
	rate: number,
}

export type Detail = {
	parts: { [BasePart]: PartDetail },
	emitters: { [ParticleEmitter]: EmitterDetail },
	connections: { RBXScriptConnection },
	far: boolean?,
	particlesFar: boolean?,
}

-- Local Functions --
const function IsDecorative(Part: BasePart, OwnerModel: Model, IsRing: boolean): boolean
	if IsRing then
		local Ancestor: Instance? = Part
		while Ancestor and Ancestor ~= OwnerModel do
			const Name = Ancestor.Name
			if Name == "Studs" or Name == "TopButton" or Name:match("^SideThruster_") or Name:match("^BottomNub_") then
				return true
			end
			Ancestor = Ancestor.Parent
		end
		return false
	end

	const Name = Part.Name
	return Name:match("^Rivet_") ~= nil
		or Name == "PipeFront"
		or Name == "PipeBack"
		or Name == "BandFront"
		or Name == "BandBack"
		or Name == "NozzleBand"
		or Name == "FinTop"
		or Name == "FinSideLeft"
		or Name == "FinSideRight"
end

const function RestoreInstance(Target: Instance, DetailRecord: Detail)
	if Target:IsA("BasePart") then
		const OriginalPart = DetailRecord.parts[Target]
		if OriginalPart then
			Target.LocalTransparencyModifier = OriginalPart.transparency
			Target.CastShadow = OriginalPart.shadow
			DetailRecord.parts[Target] = nil
		end
	elseif Target:IsA("ParticleEmitter") then
		const OriginalEmitter = DetailRecord.emitters[Target]
		if OriginalEmitter then
			Target.Enabled = OriginalEmitter.enabled
			Target.Rate = OriginalEmitter.rate
			DetailRecord.emitters[Target] = nil
		end
	end
end

-- Tables --
const FlightPropDetailHelper = {
	DETAIL_DISTANCE = DETAIL_DISTANCE,
	PARTICLE_DISTANCE = PARTICLE_DISTANCE,
	UPDATE_SECONDS = UPDATE_SECONDS,
}

-- Functions --
-- ============================================================================
-- 1. PROP DETAIL VISIBILITY & STREAMING FADE
-- ============================================================================

--[=[
	Updates a tracked prop part's LocalTransparencyModifier for stream-in fading and decorative culling.
	@param Part BasePart -- Prop BasePart to update.
	@param Saved PartDetail -- Cached baseline detail record.
	@param DetailRecord Detail -- Parent model LOD detail state.
	@param Now number -- Current os.clock() timestamp.
	@return boolean -- True while the stream-in fade animation remains active.
]=]
function FlightPropDetailHelper.ApplyPart(
	Part: BasePart,
	Saved: PartDetail,
	DetailRecord: Detail,
	Now: number
): boolean
	local Alpha = 0
	if Saved.fadeStarted then
		Alpha = math.clamp(1 - (Now - Saved.fadeStarted) / FADE_SECONDS, 0, 1)
		if Alpha == 0 then
			Saved.fadeStarted = nil
		end
	end

	const Hidden = Saved.decorative and DetailRecord.far == true
	const Transparency = if Hidden then 1 else Saved.transparency + (1 - Saved.transparency) * Alpha
	if Part.LocalTransparencyModifier ~= Transparency then
		Part.LocalTransparencyModifier = Transparency
	end
	return Saved.fadeStarted ~= nil
end

--[=[
	Disconnects listeners and restores original part/emitter properties for a despawned prop model.
	@param TargetModel Model -- Tracked ring or spring model.
	@param Records { [Model]: Detail } -- Active model detail map.
	@param Fading { [Model]: Detail } -- Active fading model map.
]=]
function FlightPropDetailHelper.UnwatchModel(
	TargetModel: Model,
	Records: { [Model]: Detail },
	Fading: { [Model]: Detail }
)
	const DetailRecord = Records[TargetModel]
	if not DetailRecord then
		return
	end
	Records[TargetModel] = nil
	Fading[TargetModel] = nil

	for _, Connection: RBXScriptConnection in DetailRecord.connections do
		Connection:Disconnect()
	end
	for Part: BasePart in DetailRecord.parts do
		RestoreInstance(Part, DetailRecord)
	end
	for Emitter: ParticleEmitter in DetailRecord.emitters do
		RestoreInstance(Emitter, DetailRecord)
	end
end

--[=[
	Begins tracking a spawned ring or spring model for distance LOD culling and stream-in fading.
	@param Candidate Instance -- Spawned child instance.
	@param IsRing boolean -- True for SpawnedRings models, false for SpawnedSprings.
	@param Records { [Model]: Detail } -- Active model detail map.
	@param Fading { [Model]: Detail } -- Active fading model map.
]=]
function FlightPropDetailHelper.WatchModel(
	Candidate: Instance,
	IsRing: boolean,
	Records: { [Model]: Detail },
	Fading: { [Model]: Detail }
)
	if not Candidate:IsA("Model") or Records[Candidate] then
		return
	end

	const PropModel = Candidate
	const DetailRecord: Detail = {
		parts = {},
		emitters = {},
		connections = {},
		far = nil,
		particlesFar = nil,
	}

	const CurrentCamera = Workspace.CurrentCamera
	if CurrentCamera then
		const Distance = (PropModel:GetPivot().Position - CurrentCamera.CFrame.Position).Magnitude
		DetailRecord.far = Distance > DETAIL_DISTANCE
		DetailRecord.particlesFar = Distance > PARTICLE_DISTANCE
	end
	Records[PropModel] = DetailRecord

	const function OnDescendantAdded(Descendant: Instance)
		if Records[PropModel] ~= DetailRecord or not Descendant:IsDescendantOf(PropModel) then
			return
		end
		if Descendant:IsA("BasePart") then
			if DetailRecord.parts[Descendant] then
				return
			end
			const Now = os.clock()
			const Saved: PartDetail = {
				transparency = Descendant.LocalTransparencyModifier,
				shadow = Descendant.CastShadow,
				decorative = IsDecorative(Descendant, PropModel, IsRing),
				fadeStarted = if Descendant.Transparency < 1 and Descendant.LocalTransparencyModifier < 1
					then Now
					else nil,
			}
			DetailRecord.parts[Descendant] = Saved
			if FlightPropDetailHelper.ApplyPart(Descendant, Saved, DetailRecord, Now) then
				Fading[PropModel] = DetailRecord
			end
			if DetailRecord.far and Saved.decorative then
				Descendant.CastShadow = false
			end
		elseif Descendant:IsA("ParticleEmitter") then
			if DetailRecord.emitters[Descendant] then
				return
			end
			DetailRecord.emitters[Descendant] = {
				enabled = Descendant.Enabled,
				rate = Descendant.Rate,
			}
			Descendant.Rate *= 0.85
			if DetailRecord.particlesFar then
				Descendant.Enabled = false
			end
		end
	end

	DetailRecord.connections = {
		PropModel.DescendantAdded:Connect(OnDescendantAdded),
		PropModel.DescendantRemoving:Connect(function(Descendant: Instance)
			if Records[PropModel] == DetailRecord then
				RestoreInstance(Descendant, DetailRecord)
			end
		end),
	}
	for _, Descendant: Instance in PropModel:GetDescendants() do
		OnDescendantAdded(Descendant)
	end
end

return FlightPropDetailHelper
