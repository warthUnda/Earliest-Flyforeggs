--!strict
--!native
--!optimize 2

-- Services --
const CollectionService = game:GetService("CollectionService") :: CollectionService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)

-- Configs --
const RAINBOW_TAG = "PremiumRainbowEgg"
const TEXTURE_NAME = "PremiumRainbow"
const UPDATE_STEP_SECONDS = 1 / 30
const MAX_RENDER_DISTANCE = 200
const SCROLL_CYCLES_PER_SECOND = 1.5

-- Tables --
const PremiumEggVisuals = {}

-- Local Functions --
const function IsPartSuppressed(TargetPart: BasePart, ActiveCamera: Camera): boolean
	if
		not TargetPart:IsDescendantOf(Workspace)
		or TargetPart.Transparency >= 1
		or TargetPart.LocalTransparencyModifier >= 1
		or (ActiveCamera.CFrame.Position - TargetPart.Position).Magnitude > MAX_RENDER_DISTANCE
	then
		return true
	end

	const RootParent = TargetPart.Parent
	if
		RootParent
		and (RootParent:GetAttribute("CosmeticSuspended") == true or RootParent:GetAttribute("PetVisualHidden") == true)
	then
		return true
	end

	const _, OnScreen = ActiveCamera:WorldToViewportPoint(TargetPart.Position)
	return not OnScreen
end

-- Functions --
-- ============================================================================
-- 1. PUBLIC MOUNT API
-- ============================================================================

--[=[
	Mounts the 30 Hz rainbow texture scrolling loop for all `PremiumRainbowEgg`-tagged parts.

	@return A cleanup function disconnecting tag and `Heartbeat` observers.
]=]
function PremiumEggVisuals.mount(): () -> ()
	const Cleanup = Janitor.new()
	const TrackedTargets = {} :: { [BasePart]: { [Texture]: boolean } }

	const function TrackEggPart(Candidate: Instance)
		if not Candidate:IsA("BasePart") or TrackedTargets[Candidate] then
			return
		end

		const Textures = {} :: { [Texture]: boolean }
		TrackedTargets[Candidate] = Textures
		const PartCleanup = Janitor.new()
		Cleanup:Add(PartCleanup, "Destroy", Candidate)

		const function TryTrackTexture(Child: Instance)
			if Child:IsA("Texture") and Child.Name == TEXTURE_NAME then
				Textures[Child] = true
			end
		end

		PartCleanup:Add(Candidate.ChildAdded:Connect(TryTrackTexture))
		PartCleanup:Add(Candidate.ChildRemoved:Connect(function(Child: Instance)
			if Child:IsA("Texture") then
				Textures[Child] = nil
			end
		end))
		for _, Child: Instance in ipairs(Candidate:GetChildren()) do
			TryTrackTexture(Child)
		end
	end

	Cleanup:Add(CollectionService:GetInstanceAddedSignal(RAINBOW_TAG):Connect(TrackEggPart))
	Cleanup:Add(CollectionService:GetInstanceRemovedSignal(RAINBOW_TAG):Connect(function(RemovedInstance: Instance)
		TrackedTargets[RemovedInstance :: BasePart] = nil
		Cleanup:Remove(RemovedInstance)
	end))
	for _, TaggedInstance: Instance in ipairs(CollectionService:GetTagged(RAINBOW_TAG)) do
		TrackEggPart(TaggedInstance)
	end

	local AccumulatedTime = 0 :: number
	Cleanup:Add(RunService.Heartbeat:Connect(function(DeltaTime: number)
		AccumulatedTime += DeltaTime
		if AccumulatedTime < UPDATE_STEP_SECONDS then
			return
		end
		AccumulatedTime %= UPDATE_STEP_SECONDS

		const ActiveCamera = Workspace.CurrentCamera
		if not ActiveCamera then
			return
		end

		const CurrentClock = time()
		const ScrollFraction = (CurrentClock * SCROLL_CYCLES_PER_SECOND) % 1
		for EggPart, Textures in TrackedTargets do
			if IsPartSuppressed(EggPart, ActiveCamera) then
				continue
			end
			const TilePeriod = EggPart.Size.Y * 0.8
			const TargetOffsetV = ScrollFraction * TilePeriod
			for RainbowTexture in Textures do
				if RainbowTexture.StudsPerTileU ~= EggPart.Size.X then
					RainbowTexture.StudsPerTileU = EggPart.Size.X
				end
				if RainbowTexture.StudsPerTileV ~= TilePeriod then
					RainbowTexture.StudsPerTileV = TilePeriod
				end
				RainbowTexture.OffsetStudsV = TargetOffsetV
			end
		end
	end))

	return function()
		Cleanup:Destroy()
		table.clear(TrackedTargets)
	end
end

return PremiumEggVisuals
