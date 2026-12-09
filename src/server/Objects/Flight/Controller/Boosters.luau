--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder

-- Libraries --
const BoosterCatalog = require(UtilitiesFolder.Flight.Core.BoosterCatalog)

-- Configs --
type MountTarget = {
	part: BasePart,
	frame: CFrame,
}

-- Tables --
const Boosters = {}

-- Functions --
-- ============================================================================
-- 1. BOOSTER PACK MOUNTING & PARTICLE ACTIVATION
-- ============================================================================

--[=[
	Toggles the `Boosting` attribute and thruster ParticleEmitters on a mounted booster visual model.
	@param BoosterVisual Model -- Mounted `EquippedBooster` model.
	@param IsActive boolean -- Whether thrust visuals should be active.
]=]
function Boosters.setActive(BoosterVisual: Model, IsActive: boolean)
	BoosterVisual:SetAttribute("Boosting", IsActive)
	const Character = BoosterVisual.Parent
	const EquippedGlider = if Character then Character:FindFirstChild("EquippedGlider") else nil
	if EquippedGlider then
		EquippedGlider:SetAttribute("Boosting", IsActive)
	end
	for _, Descendant: Instance in ipairs(BoosterVisual:GetDescendants()) do
		if Descendant:IsA("ParticleEmitter") then
			Descendant.Enabled = IsActive
		end
	end
end

--[=[
	Mounts a catalog booster pack (or dual wing/vessel packs) onto a character and active glider visual.
	@param Character Model -- Pilot character model.
	@param GliderVisual Model -- Mounted `EquippedGlider` model.
	@param BoosterId string -- Catalog booster identifier.
	@return Model? -- Mounted `EquippedBooster` model, or nil on missing template/character parts.
]=]
function Boosters.mount(Character: Model, GliderVisual: Model, BoosterId: string): Model?
	const TemplatesFolder = ReplicatedStorage:FindFirstChild("BoosterTemplates")
	const SourceTemplate = if TemplatesFolder then TemplatesFolder:FindFirstChild(BoosterId) else nil
	const RootPart = Character:FindFirstChild("HumanoidRootPart")
	const TorsoPart = Character:FindFirstChild("UpperTorso") or Character:FindFirstChild("Torso")
	const BoosterSize = if SourceTemplate then SourceTemplate:GetAttribute("BoosterSize") else nil
	const CatalogEntry = BoosterCatalog.Entries[BoosterId]
	if
		not CatalogEntry
		or not SourceTemplate
		or not SourceTemplate:IsA("Model")
		or not RootPart
		or not RootPart:IsA("BasePart")
		or not TorsoPart
		or not TorsoPart:IsA("BasePart")
		or typeof(BoosterSize) ~= "Vector3"
	then
		return nil
	end

	const PreviousBooster = Character:FindFirstChild("EquippedBooster")
	if PreviousBooster then
		PreviousBooster:Destroy()
	end

	const BoosterVisual = Instance.new("Model")
	BoosterVisual.Name = "EquippedBooster"
	BoosterVisual:SetAttribute("BoosterId", BoosterId)
	BoosterVisual:SetAttribute("Group", CatalogEntry.Group)

	const MountTargets = {} :: { MountTarget }
	for _, MountName: string in ipairs({ "BoosterLeftMount", "BoosterRightMount", "BoosterVesselMount" }) do
		const GliderMount = GliderVisual:FindFirstChild(MountName, true)
		if GliderMount and GliderMount:IsA("Attachment") then
			const HalfDepth = BoosterSize.Z * 0.5 + 0.04
			const IsAbove = GliderVisual:GetAttribute("GliderId") == "HotAirBalloon"
			table.insert(MountTargets, {
				part = RootPart,
				frame = GliderMount.WorldCFrame * CFrame.new(0, 0, if IsAbove then HalfDepth else -HalfDepth),
			})
		end
	end

	if #MountTargets == 0 then
		const BackMount = SourceTemplate:FindFirstChild("BoosterBackMount", true)
		local TargetFrame = TorsoPart.CFrame * CFrame.new(0, -0.15, TorsoPart.Size.Z * 0.5 + BoosterSize.Z * 0.5 + 0.04)
		if BackMount and BackMount:IsA("Attachment") then
			const ContactFrame = TorsoPart.CFrame * CFrame.new(0, -0.15, TorsoPart.Size.Z * 0.5 + 0.04)
			TargetFrame = ContactFrame * SourceTemplate:GetPivot():ToObjectSpace(BackMount.WorldCFrame):Inverse()
		end
		table.insert(MountTargets, { part = TorsoPart, frame = TargetFrame })
	end

	for PackIndex: number, Target: MountTarget in ipairs(MountTargets) do
		const PackClone = SourceTemplate:Clone()
		PackClone.Name = "Pack" .. PackIndex
		PackClone:PivotTo(Target.frame)
		for _, Descendant: Instance in ipairs(PackClone:GetDescendants()) do
			if Descendant:IsA("BasePart") then
				Descendant.Anchored = false
				Descendant.Massless = true
				Descendant.CanCollide = false
				Descendant.CanTouch = false
				Descendant.CanQuery = false
				Descendant.EnableFluidForces = false
				Descendant.RootPriority = -127

				const PackWeld = Instance.new("WeldConstraint")
				PackWeld.Name = "BoosterWeld"
				PackWeld.Part0 = Target.part
				PackWeld.Part1 = Descendant
				PackWeld.Parent = Descendant
			end
		end
		PackClone.Parent = BoosterVisual
	end

	BoosterVisual.Parent = Character
	Boosters.setActive(BoosterVisual, false)
	return BoosterVisual
end

return table.freeze(Boosters)
