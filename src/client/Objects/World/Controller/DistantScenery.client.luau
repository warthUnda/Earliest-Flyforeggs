--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)

-- Configs --
const FAR_GROUND_COLOR = Color3.fromRGB(187, 247, 175)
const STATION_GROUND_BANK = "Zone1FixedGround20261026"
const UPDATE_INTERVAL = 0.1

type PartState = {
	transparency: number,
	shadow: boolean,
	nearbyShadow: boolean,
	color: Color3?,
}

type SceneryRecord = {
	center: Vector3,
	radius: number,
	parts: { [BasePart]: PartState },
	ropes: { [RopeConstraint]: boolean },
	ropesNearby: boolean?,
	janitor: any,
	boundsDirty: boolean,
	alpha: number?,
	shadows: boolean?,
	groundTint: number?,
	stationGround: boolean,
}

-- Variables --
local Alive = true

-- Tables --
const Cleanup = Janitor.new()
const Records = {} :: { [Model]: SceneryRecord }

-- Local Functions --
const function RestorePart(Part: BasePart, Record: SceneryRecord)
	const Saved = Record.parts[Part]
	if not Saved then
		return
	end
	Part.LocalTransparencyModifier = Saved.transparency
	Part.CastShadow = Saved.shadow
	if Saved.color then
		Part.Color = Saved.color
	end
	Record.parts[Part] = nil
end

const function UnwatchModel(TargetModel: Model)
	const Record = Records[TargetModel]
	if not Record then
		return
	end
	Records[TargetModel] = nil
	Record.janitor:Destroy()
	for Part: BasePart in Record.parts do
		RestorePart(Part, Record)
	end
	for Rope: RopeConstraint, WasVisible: boolean in Record.ropes do
		Rope.Visible = WasVisible
	end
end

const function UpdateModel(TargetModel: Model, Record: SceneryRecord, Position: Vector3)
	if Record.boundsDirty then
		const BoxFrame: CFrame, BoxSize: Vector3 = TargetModel:GetBoundingBox()
		Record.center = BoxFrame.Position
		Record.radius = math.sqrt(BoxSize.X * BoxSize.X + BoxSize.Z * BoxSize.Z) / 2
		Record.boundsDirty = false
	end

	const Offset = Record.center - Position
	const Distance = math.max(0, math.sqrt(Offset.X * Offset.X + Offset.Z * Offset.Z) - Record.radius)
	const ForwardDistance = TargetModel:GetAttribute("ForwardSceneryDistance")
	local FadeStart = 4000
	local FadeEnd = 5000

	const FadeDistance = TargetModel:GetAttribute("SceneryFadeDistance")
	if type(FadeDistance) == "number" then
		FadeStart = FadeDistance * 0.8
		FadeEnd = FadeDistance
	end
	if type(ForwardDistance) == "number" then
		if Offset.X < 0 then
			FadeStart = ForwardDistance - 2000
			FadeEnd = ForwardDistance
		else
			FadeStart = 800
			FadeEnd = 1200
		end
	end

	const Alpha = math.clamp((Distance - FadeStart) / (FadeEnd - FadeStart), 0, 1)
	if Record.stationGround then
		const CurrentCamera = Workspace.CurrentCamera
		const ViewOrigin = if CurrentCamera then CurrentCamera.CFrame.Position else Position
		const ViewOffset = Record.center - ViewOrigin
		const Horizontal = math.max(0, math.sqrt(ViewOffset.X * ViewOffset.X + ViewOffset.Z * ViewOffset.Z) - Record.radius)
		const ViewDistance = math.sqrt(Horizontal * Horizontal + ViewOffset.Y * ViewOffset.Y)
		local Tint = math.clamp((ViewDistance - 200) / 600, 0, 1)
		Tint = math.floor(Tint * 32 + 0.5) / 32
		if Tint ~= Record.groundTint then
			Record.groundTint = Tint
			for Part: BasePart, Saved: PartState in Record.parts do
				if Saved.color then
					Part.Color = Saved.color:Lerp(FAR_GROUND_COLOR, Tint)
				end
			end
		end
	end

	const ShadowsEnabled = Distance <= 600
	const RopesNearby = Distance <= 1500
	if RopesNearby ~= Record.ropesNearby then
		Record.ropesNearby = RopesNearby
		for Rope: RopeConstraint, WasVisible: boolean in Record.ropes do
			Rope.Visible = RopesNearby and WasVisible
		end
	end
	if Alpha ~= Record.alpha then
		Record.alpha = Alpha
		for Part: BasePart, Saved: PartState in Record.parts do
			Part.LocalTransparencyModifier = Saved.transparency + (1 - Saved.transparency) * Alpha
		end
	end
	if ShadowsEnabled ~= Record.shadows then
		Record.shadows = ShadowsEnabled
		for Part: BasePart, Saved: PartState in Record.parts do
			Part.CastShadow = ShadowsEnabled and Saved.nearbyShadow
		end
	end
end

const function WatchInstance(Candidate: Instance)
	if
		not Alive
		or not Candidate:IsA("Model")
		or Records[Candidate]
		or not Candidate:GetAttribute("DistantSceneryVisuals")
	then
		return
	end

	const SceneryModel = Candidate
	const Record: SceneryRecord = {
		center = Vector3.zero,
		radius = 0,
		parts = {},
		ropes = {},
		ropesNearby = nil,
		janitor = Janitor.new(),
		boundsDirty = true,
		alpha = nil,
		shadows = nil,
		groundTint = nil,
		stationGround = SceneryModel:GetAttribute("SourceBank") == STATION_GROUND_BANK,
	}
	Records[SceneryModel] = Record

	const function OnDescendantAdded(Descendant: Instance)
		if Records[SceneryModel] ~= Record or not Descendant:IsDescendantOf(SceneryModel) then
			return
		end
		if Descendant:IsA("RopeConstraint") and SceneryModel:GetAttribute("Zone4ImportedVisual") then
			if Record.ropes[Descendant] == nil then
				Record.ropes[Descendant] = Descendant.Visible
				Record.ropesNearby = nil
			end
			return
		end
		if not Descendant:IsA("BasePart") or Record.parts[Descendant] then
			return
		end

		const PropsFolder = Workspace:FindFirstChild("Props")
		const Zone3 = if PropsFolder then PropsFolder:FindFirstChild("Zone3") else nil
		const Landscape = if Zone3 then Zone3:FindFirstChild("MountainLandscape") else nil
		const IsMountainUnion = Landscape ~= nil
			and Descendant:IsA("UnionOperation")
			and Descendant:IsDescendantOf(Landscape)

		Record.parts[Descendant] = {
			transparency = Descendant.LocalTransparencyModifier,
			shadow = Descendant.CastShadow,
			nearbyShadow = Descendant.CastShadow and not IsMountainUnion,
			color = if Record.stationGround then Descendant.Color else nil,
		}
		Record.boundsDirty = true
		Record.alpha = nil
		Record.shadows = nil
		Record.groundTint = nil
	end

	Record.janitor:Add(SceneryModel.DescendantAdded:Connect(OnDescendantAdded))
	Record.janitor:Add(SceneryModel.DescendantRemoving:Connect(function(Descendant: Instance)
		if Records[SceneryModel] ~= Record then
			return
		end
		if Descendant:IsA("RopeConstraint") then
			const WasVisible = Record.ropes[Descendant]
			if WasVisible ~= nil then
				Descendant.Visible = WasVisible
				Record.ropes[Descendant] = nil
			end
		elseif Descendant:IsA("BasePart") then
			RestorePart(Descendant, Record)
			Record.boundsDirty = true
		end
	end))

	for _, Descendant: Instance in SceneryModel:GetDescendants() do
		OnDescendantAdded(Descendant)
	end

	const Character = LocalPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	if Root and Root:IsA("BasePart") then
		UpdateModel(SceneryModel, Record, Root.Position)
	end
end

-- ============================================================================
-- 1. DISTANT SCENERY STREAMING & LOD FADE LOOP
-- ============================================================================

Cleanup:Add(Workspace.DescendantAdded:Connect(WatchInstance))
Cleanup:Add(Workspace.DescendantRemoving:Connect(function(Candidate: Instance)
	if Candidate:IsA("Model") then
		UnwatchModel(Candidate)
	end
end))
Cleanup:Add(function()
	Alive = false
	for SceneryModel: Model in Records do
		UnwatchModel(SceneryModel)
	end
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

for _, Descendant: Instance in Workspace:GetDescendants() do
	WatchInstance(Descendant)
end

Cleanup:Add(
	task.spawn(function()
		while true do
			const Character = LocalPlayer.Character
			const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
			if Root and Root:IsA("BasePart") then
				const Position = Root.Position
				for SceneryModel: Model, Record: SceneryRecord in Records do
					UpdateModel(SceneryModel, Record, Position)
				end
			end
			task.wait(UPDATE_INTERVAL)
		end
	end),
	true
)
