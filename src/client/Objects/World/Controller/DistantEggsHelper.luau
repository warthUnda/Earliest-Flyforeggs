--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const DistantRecordsFolder = ReplicatedStorage:WaitForChild("DistantEggRecords")
const EggTemplatesFolder = ReplicatedStorage:WaitForChild("Eggs")

-- Libraries --
const PetTraitVisuals = require(script.Parent.Parent.Parent.EggsPets.Controller.PetTraitVisuals)
const PetLabelStyle = require(ReplicatedStorage.Shared.Utilities.UI.Core.PetLabelStyle)

-- Configs --
const HORIZONTAL_RANGE = 5000
const HORIZONTAL_RANGE_SQUARED = HORIZONTAL_RANGE * HORIZONTAL_RANGE
const VERTICAL_RANGE = 6000

export type Candidate = {
	record: Instance,
	frame: CFrame,
	generation: number,
	scale: number,
	distance: number,
	parts: number,
	template: Model | BasePart,
	rarity: string,
	mutation: string,
}

export type Preview = {
	model: Model,
	record: Instance,
	generation: number,
	rainbowTargets: { Instance }?,
}

export type Halo = {
	anchor: Attachment,
	record: Instance,
	generation: number,
}

export type WorldEgg = {
	generation: number?,
	parts: number,
}

-- Tables --
const ReadyTemplates: { [Instance]: number? } = setmetatable({}, { __mode = "k" }) :: any
const LockedGates = {} :: { Instance }
const GateParams = RaycastParams.new()
GateParams.FilterType = Enum.RaycastFilterType.Include

const DistantEggsHelper = {
	DistantRecordsFolder = DistantRecordsFolder,
}

-- Local Functions --
const function IsTemplateReady(Template: Instance): boolean
	const Expected = Template:GetAttribute("FlightWarmupDescendantCount")
	if type(Expected) ~= "number" then
		return false
	end
	if ReadyTemplates[Template] ~= Expected then
		if #Template:GetDescendants() < Expected then
			return false
		end
		ReadyTemplates[Template] = Expected
	end
	return true
end

-- Functions --
-- ============================================================================
-- 1. DISTANT EGG CANDIDATE FILTERING, HALOS & PREVIEWS
-- ============================================================================

--[=[
	Updates the raycast inclusion list of undefeated BossCourse gates that occlude distant egg glows.
]=]
function DistantEggsHelper.RefreshLockedGates()
	table.clear(LockedGates)
	const Course = Workspace:FindFirstChild("BossCourse")
	const Progress = LocalPlayer:GetAttribute("BossesDefeated")
	const Defeated = if type(Progress) == "number" then Progress else 0
	if Course then
		for _, Boss: Instance in Course:GetChildren() do
			const RawId = Boss:GetAttribute("BossId") or tonumber(string.match(Boss.Name, "^Boss(%d+)$"))
			const Gate = Boss:FindFirstChild("Gate")
			if type(RawId) == "number" and RawId > Defeated and Gate then
				table.insert(LockedGates, Gate)
			end
		end
	end
	GateParams.FilterDescendantsInstances = LockedGates
end

--[=[
	Collects already-streamed SpawnedNests eggs matching the wanted candidate IDs.
	@param Wanted { [string]: Candidate } -- Candidate map keyed by NestLocationId string.
	@return { [string]: WorldEgg } -- Streamed world egg part counts and generations.
]=]
function DistantEggsHelper.CompleteWorldEggs(Wanted: { [string]: Candidate }): { [string]: WorldEgg }
	const Result = {} :: { [string]: WorldEgg }
	const NestsFolder = Workspace:FindFirstChild("SpawnedNests")
	if not NestsFolder then
		return Result
	end
	for _, Nest: Instance in NestsFolder:GetChildren() do
		const LocationId = Nest:GetAttribute("NestLocationId")
		if type(LocationId) ~= "number" or not Wanted[tostring(LocationId)] then
			continue
		end
		const EggModel = Nest:FindFirstChild("Egg")
		if EggModel then
			local Count = 0
			for _, Descendant: Instance in EggModel:GetDescendants() do
				if Descendant:IsA("BasePart") then
					Count += 1
				end
			end
			const GenerationAttr = Nest:GetAttribute("EggGeneration")
			Result[tostring(LocationId)] = {
				generation = if type(GenerationAttr) == "number" then GenerationAttr else nil,
				parts = Count,
			}
		end
	end
	return Result
end

--[=[
	Checks whether a distant candidate's physical nest egg is already fully streamed in Workspace.
	@param Entry Candidate -- Distant egg candidate.
	@param WorldEggs { [string]: WorldEgg } -- Streamed world egg lookup.
	@return boolean -- True when the real world egg is already complete.
]=]
function DistantEggsHelper.HasWorldEgg(Entry: Candidate, WorldEggs: { [string]: WorldEgg }): boolean
	const WorldEntry = WorldEggs[Entry.record.Name]
	return WorldEntry ~= nil and WorldEntry.generation == Entry.generation and WorldEntry.parts >= Entry.parts
end

--[=[
	Evaluates a DistantEggRecords entry against camera frustum, range, gate occlusion, and template readiness.
	@param Record Instance -- Replicated distant egg record instance.
	@param CurrentCamera Camera? -- Current Workspace camera.
	@return Candidate? -- Eligible distant egg candidate or nil.
]=]
function DistantEggsHelper.CandidateFor(Record: Instance, CurrentCamera: Camera?): Candidate?
	if Record.Parent ~= DistantRecordsFolder or not CurrentCamera or not LocalPlayer.Character then
		return nil
	end
	const EggFrame = Record:GetAttribute("EggFrame")
	if typeof(EggFrame) ~= "CFrame" then
		return nil
	end

	const Offset = EggFrame.Position - CurrentCamera.CFrame.Position
	const HorizontalSquared = Offset.X * Offset.X + Offset.Z * Offset.Z
	if HorizontalSquared > HORIZONTAL_RANGE_SQUARED or math.abs(Offset.Y) > VERTICAL_RANGE then
		return nil
	end
	const _ViewportPos: Vector3, OnScreen: boolean = CurrentCamera:WorldToViewportPoint(EggFrame.Position)
	if not OnScreen then
		return nil
	end

	const Scale = Record:GetAttribute("EggScale")
	const Generation = Record:GetAttribute("Generation")
	const Parts = Record:GetAttribute("PartCount")
	const Rarity = Record:GetAttribute("EggRarity")
	const EggNumber = Record:GetAttribute("EggNumber")
	const Mutation = Record:GetAttribute("Mutation")
	if
		type(Scale) ~= "number"
		or Scale <= 0
		or type(Generation) ~= "number"
		or type(Parts) ~= "number"
		or type(Rarity) ~= "string"
		or type(EggNumber) ~= "number"
		or type(Mutation) ~= "string"
		or Record:GetAttribute("Claimed") ~= false
		or Record:GetAttribute("Reserved") ~= false
	then
		return nil
	end

	if #LockedGates > 0 and Workspace:Raycast(CurrentCamera.CFrame.Position, Offset, GateParams) then
		return nil
	end

	const RarityColor = PetLabelStyle.RarityColors[Rarity]
	const RarityFolder = EggTemplatesFolder:FindFirstChild(Rarity .. " Eggs")
	const Template = if RarityFolder then RarityFolder:FindFirstChild(tostring(EggNumber)) else nil
	if
		not RarityColor
		or not Template
		or not (Template:IsA("Model") or Template:IsA("BasePart"))
		or not IsTemplateReady(Template)
	then
		return nil
	end

	return {
		record = Record,
		frame = EggFrame,
		generation = Generation,
		scale = Scale,
		distance = Offset:Dot(Offset),
		parts = Parts,
		template = Template,
		rarity = Rarity,
		mutation = Mutation,
	}
end

--[=[
	Creates a Terrain-parented rarity glow and label Attachment for a distant egg.
	@param Entry Candidate -- Distant egg candidate.
	@return Attachment -- Spawned halo anchor attachment.
]=]
function DistantEggsHelper.CreateHalo(Entry: Candidate): Attachment
	const Anchor = Instance.new("Attachment")
	Anchor.Name = "EggRarityGlow_" .. Entry.record.Name
	Anchor:SetAttribute("Generation", Entry.generation)
	Anchor:SetAttribute("Rarity", Entry.rarity)
	Anchor.Parent = Workspace.Terrain
	Anchor.WorldCFrame = Entry.frame

	const Template = Entry.template
	const Extents = if Template:IsA("Model") then Template:GetExtentsSize() else Template.Size
	const Diameter = math.max(Extents.X, Extents.Y, Extents.Z) * Entry.scale * 2.4
	PetLabelStyle.eggGlow(Anchor, Anchor, Diameter, Entry.rarity)
	PetLabelStyle.eggLabel(Anchor, Anchor, Entry.rarity, Vector3.new(0, Extents.Y * Entry.scale / 2 + 2, 0))
	return Anchor
end

--[=[
	Clones and styles an anchored, non-collidable distant egg preview model.
	@param Entry Candidate -- Distant egg candidate.
	@param PreviewsContainer Folder -- Workspace.LocalDistantEggs container.
	@return Model -- Spawned preview egg model.
]=]
function DistantEggsHelper.CreatePreview(Entry: Candidate, PreviewsContainer: Folder): Model
	const PreviewModel = Instance.new("Model")
	PreviewModel.Name = Entry.record.Name
	const Visual: Instance = Entry.template:Clone()
	Visual.Name = "Visual"
	Visual.Parent = PreviewModel

	for _, Descendant: Instance in PreviewModel:GetDescendants() do
		if Descendant:IsA("LuaSourceContainer") then
			Descendant:Destroy()
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored = true
			Descendant.CanCollide = false
			Descendant.CanTouch = false
			Descendant.CanQuery = false
			Descendant.CastShadow = false
		end
	end

	PreviewModel:ScaleTo(Entry.scale)
	PetTraitVisuals.apply(PreviewModel, Entry.mutation)
	PreviewModel:PivotTo(Entry.frame)
	PreviewModel:SetAttribute("Generation", Entry.generation)
	PreviewModel:SetAttribute("Mutation", Entry.mutation)
	PreviewModel:SetAttribute("CosmeticSuspended", true)
	PreviewModel.Parent = PreviewsContainer
	return PreviewModel
end

--[=[
	Steps rainbow HSV color cycling across a preview egg's parts and highlights.
	@param Entry Preview -- Active preview egg record.
]=]
function DistantEggsHelper.StepRainbowPreview(Entry: Preview)
	if Entry.model:GetAttribute("Mutation") ~= "Rainbow" then
		return
	end
	const Hue = (time() * 0.18) % 1
	local PartIndex = 0
	local Targets = Entry.rainbowTargets
	if not Targets then
		Targets = Entry.model:GetDescendants()
		Entry.rainbowTargets = Targets
	end
	for _, Descendant: Instance in Targets :: { Instance } do
		if Descendant:IsA("BasePart") and Descendant.Transparency < 1 then
			PartIndex += 1
			Descendant.Color = Color3.fromHSV((Hue + PartIndex * 0.11) % 1, 0.82, 1)
		elseif Descendant:IsA("Highlight") then
			Descendant.FillColor = Color3.fromHSV(Hue, 0.78, 1)
			Descendant.OutlineColor = Color3.fromHSV((Hue + 0.33) % 1, 0.9, 1)
		end
	end
end

return DistantEggsHelper
