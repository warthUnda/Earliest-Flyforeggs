--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const FlightPropDetailHelper = require(script.Parent.FlightPropDetailHelper)

-- Configs --
const DETAIL_DISTANCE = FlightPropDetailHelper.DETAIL_DISTANCE
const PARTICLE_DISTANCE = FlightPropDetailHelper.PARTICLE_DISTANCE
const UPDATE_SECONDS = FlightPropDetailHelper.UPDATE_SECONDS
const FADE_STEP_SECONDS = 1 / 30

-- Variables --
local Alive = true
local FadeElapsed = 0

-- Tables --
const Cleanup = Janitor.new()
const Records = {} :: { [Model]: FlightPropDetailHelper.Detail }
const Fading = {} :: { [Model]: FlightPropDetailHelper.Detail }
const WatchedFolders = {} :: { [Instance]: { RBXScriptConnection } }

-- Local Functions --
const function WatchFolder(FolderInst: Instance)
	if not Alive or WatchedFolders[FolderInst] then
		return
	end
	if FolderInst.Name ~= "SpawnedRings" and FolderInst.Name ~= "SpawnedSprings" then
		return
	end

	const IsRing = FolderInst.Name == "SpawnedRings"
	WatchedFolders[FolderInst] = {
		FolderInst.ChildAdded:Connect(function(Child: Instance)
			if Alive and WatchedFolders[FolderInst] and Child.Parent == FolderInst then
				FlightPropDetailHelper.WatchModel(Child, IsRing, Records, Fading)
			end
		end),
		FolderInst.ChildRemoved:Connect(function(Child: Instance)
			if Child:IsA("Model") then
				FlightPropDetailHelper.UnwatchModel(Child, Records, Fading)
			end
		end),
	}
	for _, Child: Instance in FolderInst:GetChildren() do
		FlightPropDetailHelper.WatchModel(Child, IsRing, Records, Fading)
	end
end

-- ============================================================================
-- 1. FOLDER LIFECYCLE, STREAM FADING & DISTANCE LOD
-- ============================================================================

Cleanup:Add(Workspace.ChildAdded:Connect(WatchFolder))
Cleanup:Add(Workspace.ChildRemoved:Connect(function(FolderInst: Instance)
	const Connections = WatchedFolders[FolderInst]
	if not Connections then
		return
	end
	for _, Connection: RBXScriptConnection in Connections do
		Connection:Disconnect()
	end
	WatchedFolders[FolderInst] = nil
	for PropModel: Model in Records do
		if PropModel:IsDescendantOf(FolderInst) then
			FlightPropDetailHelper.UnwatchModel(PropModel, Records, Fading)
		end
	end
end))

Cleanup:Add(function()
	Alive = false
	for FolderInst: Instance, Connections: { RBXScriptConnection } in WatchedFolders do
		for _, Connection: RBXScriptConnection in Connections do
			Connection:Disconnect()
		end
		WatchedFolders[FolderInst] = nil
	end
	for PropModel: Model in Records do
		FlightPropDetailHelper.UnwatchModel(PropModel, Records, Fading)
	end
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

for _, Child: Instance in Workspace:GetChildren() do
	WatchFolder(Child)
end

Cleanup:Add(RunService.PreRender:Connect(function(DeltaTime: number)
	FadeElapsed += DeltaTime
	if FadeElapsed < FADE_STEP_SECONDS or next(Fading) == nil then
		return
	end
	FadeElapsed = 0

	const Now = os.clock()
	for PropModel: Model, DetailRecord: FlightPropDetailHelper.Detail in Fading do
		local StillActive = false
		for Part: BasePart, Saved: FlightPropDetailHelper.PartDetail in DetailRecord.parts do
			if Saved.fadeStarted then
				StillActive = FlightPropDetailHelper.ApplyPart(Part, Saved, DetailRecord, Now) or StillActive
			end
		end
		if not StillActive then
			Fading[PropModel] = nil
		end
	end
end))

Cleanup:Add(
	task.spawn(function()
		while true do
			const CurrentCamera = Workspace.CurrentCamera
			if CurrentCamera then
				const CameraPos = CurrentCamera.CFrame.Position
				const Now = os.clock()
				for PropModel: Model, DetailRecord: FlightPropDetailHelper.Detail in Records do
					const Distance = (PropModel:GetPivot().Position - CameraPos).Magnitude
					const IsFar = Distance > DETAIL_DISTANCE
					if IsFar ~= DetailRecord.far then
						DetailRecord.far = IsFar
						for Part: BasePart, Original: FlightPropDetailHelper.PartDetail in DetailRecord.parts do
							if Original.decorative then
								FlightPropDetailHelper.ApplyPart(Part, Original, DetailRecord, Now)
								Part.CastShadow = if IsFar then false else Original.shadow
							end
						end
					end

					const IsParticlesFar = Distance > PARTICLE_DISTANCE
					if IsParticlesFar ~= DetailRecord.particlesFar then
						DetailRecord.particlesFar = IsParticlesFar
						for Emitter: ParticleEmitter, Original: FlightPropDetailHelper.EmitterDetail in DetailRecord.emitters do
							Emitter.Enabled = not IsParticlesFar and Original.enabled
						end
					end
				end
			end
			task.wait(UPDATE_SECONDS)
		end
	end),
	true
)
