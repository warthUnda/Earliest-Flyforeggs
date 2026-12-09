--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Libraries --
const PetTraitVisuals = require(script.Parent.Parent.Parent.EggsPets.Controller.PetTraitVisuals)

-- Configs --
const VISIBILITY_RANGE = 350
const EGG_EXTENT = 4.5
const TRANSFER_SECONDS = 0.55
const CREAM_COLOR = Color3.fromRGB(248, 225, 170)
const GOLD_COLOR = Color3.fromRGB(255, 190, 55)
const STRAP_SIDES = { -1, 1 }

const VALID_MUTATIONS: { [string]: boolean } = {
	Ordinary = true,
	Silver = true,
	Golden = true,
	Diamond = true,
	Rainbow = true,
}

export type Cargo = {
	id: string,
	zone: number,
	rarity: string,
	mutation: string,
}

export type Landing = {
	model: Model,
	from: CFrame,
	target: CFrame,
	scale: number,
	ratio: number,
	started: number,
	done: boolean,
}

export type Display = {
	model: Model,
	mount: Attachment,
	tie: Attachment,
	beams: { Beam },
	strapsEnabled: boolean,
	origin: Vector3?,
	claimAt: number?,
}

export type LastCargoSnapshot = {
	id: string,
	frame: CFrame,
	extent: number,
	at: number,
}

export type Rider = {
	player: Player,
	cleanup: any,
	character: Model?,
	root: BasePart?,
	humanoid: Humanoid?,
	glider: Instance?,
	mount: Attachment?,
	cargo: Cargo?,
	display: Display?,
	lastCargo: LastCargoSnapshot?,
	landing: Landing?,
	dirty: boolean,
	claimAt: number?,
	claimOrigin: Vector3?,
	newClaim: boolean,
}

-- Local Functions --
const function MakeInert(Part: BasePart)
	Part.Anchored = true
	Part.Massless = true
	Part.CanCollide = false
	Part.CanTouch = false
	Part.CanQuery = false
	Part.CastShadow = false
end

const function CreateRibbonPart(
	Parent: Instance,
	Name: string,
	Dimensions: Vector3,
	PartFrame: CFrame,
	Color: Color3
): Part
	const RibbonPart = Instance.new("Part")
	RibbonPart.Name = Name
	RibbonPart.Size = Dimensions
	RibbonPart.CFrame = PartFrame
	RibbonPart.Color = Color
	RibbonPart.Material = Enum.Material.SmoothPlastic
	RibbonPart.TopSurface = Enum.SurfaceType.Smooth
	RibbonPart.BottomSurface = Enum.SurfaceType.Smooth
	MakeInert(RibbonPart)
	RibbonPart.Parent = Parent
	return RibbonPart
end

-- Tables --
const ApexCargoDisplayHelper = {
	RANGE = VISIBILITY_RANGE,
	EGG_EXTENT = EGG_EXTENT,
	TRANSFER_SECONDS = TRANSFER_SECONDS,
	VALID_MUTATIONS = VALID_MUTATIONS,
}

-- Functions --
-- ============================================================================
-- 1. SLUNG APEX CARGO MODEL & STRAP ASSEMBLY
-- ============================================================================

--[=[
	Builds the slung apex cargo egg display model, gold clasp, and attachment strap beams for a glider mount.
	@param CargoInfo Cargo -- Replicated cargo attributes (id, zone, rarity, mutation).
	@param MountAtt Attachment -- EquippedGlider ApexCargoMount attachment.
	@return Display? -- Constructed display assembly or nil if egg templates are not yet ready.
]=]
function ApexCargoDisplayHelper.CreateDisplay(CargoInfo: Cargo, MountAtt: Attachment): Display?
	const MountParent = MountAtt.Parent
	const TieInst = if MountParent then MountParent:FindFirstChild("ApexCargoTie") else nil
	if not TieInst or not TieInst:IsA("Attachment") then
		return nil
	end

	const EggsBank = ReplicatedStorage:FindFirstChild("Eggs")
	const RarityFolder = if EggsBank then EggsBank:FindFirstChild(CargoInfo.rarity .. " Eggs") else nil
	const Source = if RarityFolder then RarityFolder:FindFirstChild(tostring(CargoInfo.zone)) else nil
	if not Source or not (Source:IsA("Model") or Source:IsA("BasePart")) then
		return nil
	end

	const Expected = Source:GetAttribute("FlightWarmupDescendantCount")
	if type(Expected) ~= "number" or #Source:GetDescendants() < Expected then
		return nil
	end

	const RootModel = Instance.new("Model")
	const EggModel = Instance.new("Model")
	EggModel.Name = "Egg"
	EggModel.Parent = RootModel
	EggModel:SetAttribute("Mutation", CargoInfo.mutation)
	EggModel:SetAttribute("EggRarity", CargoInfo.rarity)
	EggModel:SetAttribute("MutationVisualRange", VISIBILITY_RANGE)

	const VisualClone = Source:Clone()
	VisualClone.Parent = EggModel

	local PartCount = 0
	for _, Item: Instance in EggModel:GetDescendants() do
		if Item:IsA("BasePart") then
			MakeInert(Item)
			PartCount += 1
		elseif
			Item:IsA("LuaSourceContainer")
			or Item:IsA("Constraint")
			or Item:IsA("JointInstance")
			or Item:IsA("BodyMover")
			or Item:IsA("ProximityPrompt")
			or Item:IsA("LayerCollector")
			or Item:IsA("ParticleEmitter")
			or Item:IsA("Trail")
			or Item:IsA("Beam")
			or Item:IsA("Sound")
		then
			Item:Destroy()
		end
	end
	if PartCount == 0 then
		RootModel:Destroy()
		return nil
	end

	const _OrigFrame: CFrame, OriginalSize: Vector3 = EggModel:GetBoundingBox()
	EggModel:ScaleTo(EGG_EXTENT / math.max(OriginalSize.X, OriginalSize.Y, OriginalSize.Z))
	const BoundsFrame: CFrame, ScaledSize: Vector3 = EggModel:GetBoundingBox()
	EggModel:PivotTo(BoundsFrame:Inverse() * EggModel:GetPivot())
	PetTraitVisuals.apply(EggModel, CargoInfo.mutation)

	const BaseY = -ScaledSize.Y * 0.4
	const Cushion = CreateRibbonPart(
		RootModel,
		"Sling",
		Vector3.new(ScaledSize.X * 0.9, 0.32, ScaledSize.Z * 0.9),
		CFrame.new(0, BaseY, 0),
		CREAM_COLOR
	)
	Cushion.Shape = Enum.PartType.Ball

	const Beams = {} :: { Beam }
	for _, Side: number in STRAP_SIDES do
		const StrapFrame = CFrame.new(Side * ScaledSize.X * 0.4, -ScaledSize.Y * 0.1, 0)
			* CFrame.Angles(0, 0, -Side * 0.15)
		const Strap = CreateRibbonPart(
			RootModel,
			"Ribbon",
			Vector3.new(0.16, ScaledSize.Y * 0.72, 0.24),
			StrapFrame,
			CREAM_COLOR
		)
		const EndPoint = Instance.new("Attachment")
		EndPoint.Name = "SlingStrapEnd"
		EndPoint.Position = Vector3.yAxis * (Strap.Size.Y / 2)
		EndPoint.Parent = Strap

		const StrapBeam = Instance.new("Beam")
		StrapBeam.Name = "SlingStrap"
		StrapBeam.Attachment0 = TieInst
		StrapBeam.Attachment1 = EndPoint
		StrapBeam.Color = ColorSequence.new(CREAM_COLOR)
		StrapBeam.Width0 = 0.12
		StrapBeam.Width1 = 0.12
		StrapBeam.FaceCamera = true
		StrapBeam.Segments = 1
		StrapBeam.LightInfluence = 1
		StrapBeam.Enabled = false
		StrapBeam.Parent = Strap
		table.insert(Beams, StrapBeam)
	end

	const ClaspFrame = CFrame.new(0, BaseY + 0.25, -ScaledSize.Z * 0.46) * CFrame.Angles(0, 0, math.pi / 4)
	const Clasp = CreateRibbonPart(RootModel, "GoldClasp", Vector3.new(0.46, 0.46, 0.16), ClaspFrame, GOLD_COLOR)
	Clasp.Material = Enum.Material.Metal

	RootModel.WorldPivot = CFrame.identity
	RootModel:SetAttribute("EggId", CargoInfo.id)
	RootModel:SetAttribute("Zone", CargoInfo.zone)
	RootModel:SetAttribute("Mutation", CargoInfo.mutation)
	RootModel:SetAttribute("EggRarity", CargoInfo.rarity)

	return {
		model = RootModel,
		mount = MountAtt,
		tie = TieInst,
		beams = Beams,
		strapsEnabled = false,
		origin = nil,
		claimAt = nil,
	}
end

return ApexCargoDisplayHelper
