--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder

-- Libraries --
const SledCatalog = require(UtilitiesFolder.Flight.Core.SledCatalog)
const SledsVisualHelper = require(script.Parent:WaitForChild("SledsVisualHelper"))

-- Configs --
const SLED_NAME = "Sled"
const SPAWN_CLEARANCE = 0.1
const SPAWNED_FOLDER = "Spawned"

-- Tables --
const TemplateNames = { "Sled", "Sleigh", "SledTemplate" }

const Sleds = {
	SLED_NAME = SLED_NAME,
	SPAWNED_FOLDER = SPAWNED_FOLDER,
	preparedOf = SledsVisualHelper.preparedOf,
	visualOf = SledsVisualHelper.visualOf,
	riderFrame = SledsVisualHelper.riderFrame,
	mount = SledsVisualHelper.mount,
}

-- Functions --
-- ============================================================================
-- 1. RAMP SLED TEMPLATE & SPAWN LIFECYCLE
-- ============================================================================

const function GetSourceSled(): BasePart?
	const SledsFolder = ReplicatedStorage:FindFirstChild("Sleds")
	const OldSled = if SledsFolder then SledsFolder:FindFirstChild("OldSled") else nil
	return if OldSled and OldSled:IsA("BasePart") then OldSled else nil
end

const function GetTemplateOf(RampInstance: Instance): BasePart?
	for _, CandidateName: string in ipairs(TemplateNames) do
		const Candidate = RampInstance:FindFirstChild(CandidateName)
		if Candidate and Candidate:IsA("BasePart") then
			return Candidate
		end
	end
	return nil
end

const function GetSpawnedFolder(RampInstance: Instance, ShouldCreate: boolean): Folder?
	const ExistingFolder = RampInstance:FindFirstChild(SPAWNED_FOLDER)
	if ExistingFolder and ExistingFolder:IsA("Folder") then
		return ExistingFolder
	end
	if not ShouldCreate then
		return nil
	end
	const CreatedFolder = Instance.new("Folder")
	CreatedFolder.Name = SPAWNED_FOLDER
	CreatedFolder.Parent = RampInstance
	return CreatedFolder
end

--[=[
	Renders the authored placeholder sled on a ramp invisible and non-collidable while retaining its transform.
	@param RampInstance Instance -- Mega-ramp instance to prepare.
	@return boolean -- True when an authored sled placeholder was found and prepared.
]=]
function Sleds.prepare(RampInstance: Instance): boolean
	const TemplatePart = GetTemplateOf(RampInstance)
	if not TemplatePart then
		return false
	end
	TemplatePart.Transparency = 1
	TemplatePart.CanCollide = false
	TemplatePart.CanQuery = false
	TemplatePart.CanTouch = false
	return true
end

--[=[
	Returns the active spawned sled root part currently parked on a ramp, if any.
	@param RampInstance Instance -- Mega-ramp instance to query.
	@return BasePart? -- Spawned sled part or nil.
]=]
function Sleds.of(RampInstance: Instance): BasePart?
	const Container = GetSpawnedFolder(RampInstance, false)
	const FoundSled = if Container then Container:FindFirstChild(SLED_NAME) else nil
	return if FoundSled and FoundSled:IsA("BasePart") then FoundSled else nil
end

const function AlignSledToRampDeck(SledPart: BasePart, RampInstance: Instance)
	const StartPlatform = RampInstance:FindFirstChild("StartPlatform")
	if not StartPlatform or not StartPlatform:IsA("BasePart") then
		return
	end

	const GeneratedFolder = RampInstance:FindFirstChild("Generated")
	const RampGeometry = if GeneratedFolder then GeneratedFolder:FindFirstChild("MegaRamp") else nil
	const LipPart = if RampGeometry then RampGeometry:FindFirstChild("lip", true) else nil
	if LipPart and LipPart:IsA("BasePart") then
		const Centerline = Vector3.new(
			LipPart.Position.X - StartPlatform.Position.X,
			0,
			LipPart.Position.Z - StartPlatform.Position.Z
		)
		const LookVec = SledPart.CFrame.LookVector
		const HorizontalLook = Vector3.new(LookVec.X, 0, LookVec.Z)
		if Centerline.Magnitude > 1e-4 and HorizontalLook.Magnitude > 1e-4 then
			const Direction = Centerline.Unit
			const Forward = -HorizontalLook.Unit
			const ProjectedPos = StartPlatform.Position
				+ Direction * (SledPart.Position - StartPlatform.Position):Dot(Direction)
			const YawDelta = math.atan2(Forward:Cross(Direction).Y, Forward:Dot(Direction))
			const CurrentFrame = SledPart.CFrame
			SledPart.CFrame = CFrame.new(ProjectedPos.X, SledPart.Position.Y, ProjectedPos.Z)
				* CFrame.Angles(0, YawDelta, 0)
				* (CurrentFrame - CurrentFrame.Position)
		end
	end

	const PlatformTop = StartPlatform.Position.Y + SledsVisualHelper.halfHeight(StartPlatform)
	const SledBottom = SledPart.Position.Y - SledsVisualHelper.halfHeight(SledPart)
	SledPart.CFrame += Vector3.new(0, PlatformTop + SPAWN_CLEARANCE - SledBottom, 0)
end

--[=[
	Spawns an anchored player sled on the ramp's start platform with the equipped sled visual mounted.
	@param RampInstance Instance -- Mega-ramp instance to populate.
	@return BasePart? -- Spawned sled root part, or nil when unavailable.
]=]
function Sleds.spawn(RampInstance: Instance): BasePart?
	const ExistingSled = Sleds.of(RampInstance)
	if ExistingSled then
		return ExistingSled
	end

	const SourceSled = GetSourceSled()
	if not SourceSled then
		warn("[Sleds] ReplicatedStorage.Sleds.OldSled is missing, cannot spawn")
		return nil
	end

	const TemplatePart = GetTemplateOf(RampInstance)
	if not TemplatePart then
		return nil
	end

	const NewSled = SourceSled:Clone()
	NewSled.Name = SLED_NAME
	for _, Child: Instance in ipairs(NewSled:GetChildren()) do
		Child:Destroy()
	end
	NewSled.Transparency = 1
	NewSled.RootPriority = 1
	NewSled.CanCollide = true
	NewSled.CanQuery = true
	NewSled.CanTouch = true
	NewSled.Anchored = true
	NewSled.CFrame = TemplatePart.CFrame

	AlignSledToRampDeck(NewSled, RampInstance)

	const SelectedAttr = RampInstance:GetAttribute("EquippedSledId")
	const SledId = if type(SelectedAttr) == "string" and SledCatalog.Entries[SelectedAttr]
		then SelectedAttr
		else SledCatalog.DefaultId
	if not SledsVisualHelper.mount(NewSled, SledId) then
		NewSled:Destroy()
		return nil
	end

	NewSled.Parent = GetSpawnedFolder(RampInstance, true)
	return NewSled
end

--[=[
	Destroys any active spawned sled on a ramp while preserving the inert authored template.
	@param RampInstance Instance -- Mega-ramp instance to clear.
]=]
function Sleds.despawn(RampInstance: Instance)
	const ActiveSled = Sleds.of(RampInstance)
	if ActiveSled then
		ActiveSled:Destroy()
	end
end

return table.freeze(Sleds)
