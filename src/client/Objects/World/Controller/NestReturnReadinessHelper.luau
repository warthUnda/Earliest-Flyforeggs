--!strict
--!native
--!optimize 2

-- Services --
const MaterialService = game:GetService("MaterialService") :: MaterialService
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const ARM_SIDES = { "Left", "Right" }
const PBR_MAP_PROPERTIES = { "ColorMapContent", "NormalMapContent", "RoughnessMapContent", "MetalnessMapContent" }
const GROUND_MATERIALS = { Enum.Material.Grass, Enum.Material.LeafyGrass, Enum.Material.Sand }

-- Tables --
const NestReturnReadinessHelper = {}

-- Functions --
-- ============================================================================
-- 1. STATION & CARRY READINESS CHECKS + VIEW ASSET COLLECTION
-- ============================================================================

--[=[
	Verifies that a returning character's CarriedEgg visual and R15 IK arm constraints have settled above the head.
	@param Character Model -- Local player's character model.
	@return boolean -- True when the egg-carrying pose is ready to reveal.
]=]
function NestReturnReadinessHelper.IsCarryReady(Character: Model): boolean
	const Egg = Character:FindFirstChild("CarriedEgg")
	const Head = Character:FindFirstChild("Head")
	const HumanoidObj = Character:FindFirstChildOfClass("Humanoid")
	if
		not Egg
		or not Egg:FindFirstChildWhichIsA("BasePart", true)
		or not Head
		or not Head:IsA("BasePart")
		or not HumanoidObj
	then
		return false
	end

	if HumanoidObj.RigType == Enum.HumanoidRigType.R15 then
		for _, Side: string in ARM_SIDES do
			const Hand = Character:FindFirstChild(Side .. "Hand")
			const Control = HumanoidObj:FindFirstChild(Side .. "EggArm")
			if
				not Hand
				or not Hand:IsA("BasePart")
				or Hand.Position.Y <= Head.Position.Y
				or not Control
				or not Control:IsA("IKControl")
				or not Control.Enabled
				or not Control.ChainRoot
				or Control.EndEffector ~= Hand
				or not Control.Target
				or not Control.Pole
			then
				return false
			end
		end
	end
	return true
end

--[=[
	Checks whether the target player station plate, spawn location, and ramp geometry are streamed and opaque.
	@param Berth number? -- Assigned 1..6 berth number.
	@return boolean -- True when station geometry is ready to reveal.
]=]
function NestReturnReadinessHelper.IsStationReady(Berth: number?): boolean
	if not Berth then
		return false
	end
	const BerthText = tostring(Berth)
	const Plate = Workspace:FindFirstChild("PlayerPlate" .. BerthText)
	const Spawn = if Plate then Plate:FindFirstChild("SpawnLocation" .. BerthText) else nil
	const Ramp = Workspace:FindFirstChild("MegaRamp" .. BerthText)
	return Plate ~= nil
		and Plate:IsA("BasePart")
		and Plate.Transparency == 0
		and Plate.LocalTransparencyModifier == 0
		and Spawn ~= nil
		and Spawn:IsA("SpawnLocation")
		and Ramp ~= nil
		and Ramp:FindFirstChildWhichIsA("BasePart", true) ~= nil
end

--[=[
	Collects parts, decals, meshes, and PBR material texture URIs around the return destination for preloading.
	@param Destination Vector3 -- World-space return spawn destination.
	@param Berth number? -- Assigned 1..6 berth number.
	@param Character Model -- Local player's character model.
	@return { any } -- Deduplicated asset and Instance list for ContentProvider:PreloadAsync.
]=]
function NestReturnReadinessHelper.CollectViewAssets(
	Destination: Vector3,
	Berth: number?,
	Character: Model
): { any }
	const Assets = {} :: { any }
	const Seen = {} :: { [any]: boolean }
	const Overrides = {} :: { [Enum.Material]: string }

	for _, Descendant: Instance in MaterialService:GetDescendants() do
		if Descendant:IsA("MaterialVariant") and Overrides[Descendant.BaseMaterial] == nil then
			Overrides[Descendant.BaseMaterial] = MaterialService:GetBaseMaterialOverride(Descendant.BaseMaterial)
		end
	end

	const function AddAsset(Asset: any)
		if Asset ~= nil and Asset ~= "" and not Seen[Asset] then
			Seen[Asset] = true
			table.insert(Assets, Asset)
		end
	end

	const function AddTextureMaps(Source: Instance)
		for _, PropertyName: string in PBR_MAP_PROPERTIES do
			if Source:IsA("MaterialVariant") then
				AddAsset(Source:GetAttribute("Return" .. PropertyName))
			else
				const AppearanceRecord = Source :: { [string]: any }
				const MapContent = AppearanceRecord[PropertyName]
				AddAsset(MapContent.Uri)
			end
		end
	end

	const function AddMaterialMaps(BaseMaterial: Enum.Material, VariantName: string)
		local ResolvedName = VariantName
		if ResolvedName == "" then
			ResolvedName = Overrides[BaseMaterial] or ""
		end
		if ResolvedName ~= "" then
			const Variant = MaterialService:GetMaterialVariant(BaseMaterial, ResolvedName)
			if Variant and not Seen[Variant] then
				Seen[Variant] = true
				AddTextureMaps(Variant)
			end
		end
	end

	const function VisitInstance(Target: Instance)
		if Target:IsA("BasePart") then
			AddAsset(Target)
			AddMaterialMaps(Target.Material, Target.MaterialVariant)
		elseif Target:IsA("SurfaceAppearance") then
			AddTextureMaps(Target)
		elseif Target:IsA("Decal") or Target:IsA("SpecialMesh") then
			AddAsset(Target)
		end
	end

	for _, GroundMaterial: Enum.Material in GROUND_MATERIALS do
		AddMaterialMaps(GroundMaterial, "")
	end
	for _, Part: BasePart in Workspace:GetPartBoundsInRadius(Destination, 160) do
		VisitInstance(Part)
		for _, Descendant: Instance in Part:GetDescendants() do
			VisitInstance(Descendant)
		end
	end

	const BerthRoots: { Instance? } = {
		Character,
		Workspace:FindFirstChild("PlayerPlate" .. tostring(Berth)),
		Workspace:FindFirstChild("MegaRamp" .. tostring(Berth)),
	}
	for _, RootInst: Instance? in BerthRoots do
		if RootInst then
			VisitInstance(RootInst)
			for _, Descendant: Instance in RootInst:GetDescendants() do
				VisitInstance(Descendant)
			end
		end
	end

	return Assets
end

return NestReturnReadinessHelper
