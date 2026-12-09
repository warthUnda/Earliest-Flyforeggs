--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder

-- Libraries --
const GliderCatalog = require(UtilitiesFolder.Flight.Core.GliderCatalog)
const PilotPose = require(script.Parent:WaitForChild("PilotPose"))
const Boosters = require(script.Parent:WaitForChild("Boosters"))

-- Tables --
const RestoresByVisual = {} :: { [Model]: () -> () }
const CargoOffsets = {
	OldGlider = CFrame.new(4, -1, 0),
	HighTechGlider = CFrame.new(4.3, -1, 0),
	ProGlider = CFrame.new(4.5, -1, 0),
	kite = CFrame.new(4, -1, 0),
	Wings = CFrame.new(4, -3.5, 2),
	SailPlane = CFrame.new(4, -1, 0),
	Paratrike = CFrame.new(4.6, -1, -0.4),
	Balloon = CFrame.new(4.1, -1.2, 0),
	Umbrella = CFrame.new(4.1, -1.2, 0),
	Parachute = CFrame.new(4.1, -1.2, 0),
	HotAirBalloon = CFrame.new(5, -1, 0),
	Zeppelin = CFrame.new(5, -4.5, 0),
	CeilingFan = CFrame.new(4, -1, 0),
} :: { [string]: CFrame }

const Gliders = {}

-- Functions --
-- ============================================================================
-- 1. GLIDER VISUAL MOUNTING, CARGO ATTACHMENTS & POSE CLEANUP
-- ============================================================================

const function AttachApexCargoMounts(ClonedPart: BasePart, GliderId: string)
	const ClonedMount = ClonedPart:FindFirstChild("GliderMount", true)
	if not ClonedMount or not ClonedMount:IsA("Attachment") then
		return
	end
	const ExistingCargo = ClonedPart:FindFirstChild("ApexCargoMount")
	if ExistingCargo then
		ExistingCargo:Destroy()
	end
	const CargoAttachment = Instance.new("Attachment")
	CargoAttachment.Name = "ApexCargoMount"
	CargoAttachment.CFrame = ClonedMount.CFrame * (CargoOffsets[GliderId] or CFrame.new(4, -1, 0))
	CargoAttachment.Parent = ClonedPart

	const ExistingTie = ClonedPart:FindFirstChild("ApexCargoTie")
	if ExistingTie then
		ExistingTie:Destroy()
	end
	const HalfSize = ClonedPart.Size * 0.5
	const CargoPos = CargoAttachment.Position
	const TieAttachment = Instance.new("Attachment")
	TieAttachment.Name = "ApexCargoTie"
	TieAttachment.Position = Vector3.new(
		math.clamp(CargoPos.X, -HalfSize.X, HalfSize.X),
		math.clamp(CargoPos.Y, -HalfSize.Y, HalfSize.Y),
		math.clamp(CargoPos.Z, -HalfSize.Z, HalfSize.Z)
	)
	TieAttachment.Parent = ClonedPart
end

--[=[
	Unmounts an equipped glider visual, cleans up any paired booster pack, and restores pilot avatar pose/scale.
	@param Character Model -- Pilot character model.
	@param GliderVisual Model -- Mounted `EquippedGlider` visual model.
]=]
function Gliders.unmount(Character: Model, GliderVisual: Model)
	const EquippedBooster = Character:FindFirstChild("EquippedBooster")
	if EquippedBooster and EquippedBooster:IsA("Model") then
		Boosters.setActive(EquippedBooster, false)
		EquippedBooster:Destroy()
	end
	const RestoreCallback = RestoresByVisual[GliderVisual]
	if RestoreCallback then
		RestoresByVisual[GliderVisual] = nil
		RestoreCallback()
	end
	GliderVisual:Destroy()
end

--[=[
	Mounts a catalog glider visual (plus optional booster pack and pilot pose) onto a gliding character.
	@param Character Model -- Pilot character model.
	@param GliderId string -- Catalog glider identifier.
	@param BoosterId string? -- Optional equipped booster catalog identifier.
	@return Model? -- Newly mounted `EquippedGlider` model, or nil on validation failure.
]=]
function Gliders.mount(Character: Model, GliderId: string, BoosterId: string?): Model?
	const GlidersFolder = ReplicatedStorage:FindFirstChild("Gliders")
	const SourceModel = if GlidersFolder then GlidersFolder:FindFirstChild(GliderId) else nil
	const SourceMount = if SourceModel then SourceModel:FindFirstChild("GliderMount", true) else nil
	const FanHub = if GliderId == "CeilingFan" and SourceModel then SourceModel:FindFirstChild("FanHub", true) else nil
	const TorsoPart = Character:FindFirstChild("UpperTorso") or Character:FindFirstChild("Torso")
	const RootPart = Character:FindFirstChild("HumanoidRootPart")
	if
		not GliderCatalog.Entries[GliderId]
		or not SourceModel
		or not SourceMount
		or not SourceMount:IsA("Attachment")
		or not SourceMount.Parent
		or not SourceMount.Parent:IsA("BasePart")
		or not TorsoPart
		or not TorsoPart:IsA("BasePart")
		or not RootPart
		or not RootPart:IsA("BasePart")
		or (GliderId == "CeilingFan" and (not FanHub or not FanHub:IsA("Attachment")))
	then
		warn(`[Gliders] Cannot mount {GliderId}: expected a template GliderMount and a character torso`)
		return nil
	end

	const PreviousGlider = Character:FindFirstChild("EquippedGlider")
	if PreviousGlider and PreviousGlider:IsA("Model") then
		Gliders.unmount(Character, PreviousGlider)
	end

	const OriginalScale = Character:GetScale()
	const IsScaledPilot = GliderId == "SailPlane"
	if IsScaledPilot then
		Character:ScaleTo(OriginalScale * 0.65)
	end

	const BackAttachment = TorsoPart:FindFirstChild("BodyBackAttachment")
	const BackTargetFrame = if BackAttachment and BackAttachment:IsA("Attachment")
		then BackAttachment.WorldCFrame
		else TorsoPart.CFrame * CFrame.new(0, 0, TorsoPart.Size.Z * 0.5)
	const UsesFlightFrame = SourceModel:GetAttribute("FlightFrame") == true
	const AnchorFrame = if UsesFlightFrame
		then RootPart.CFrame * CFrame.Angles(math.pi * 0.5, 0, 0)
		else BackTargetFrame
	local MountTransform = AnchorFrame * SourceMount.WorldCFrame:Inverse()

	if BoosterId and (GliderId == "kite" or GliderId == "Wings") then
		const BoostersFolder = ReplicatedStorage:FindFirstChild("BoosterTemplates")
		const PackTemplate = if BoostersFolder then BoostersFolder:FindFirstChild(BoosterId) else nil
		const PackSize = if PackTemplate then PackTemplate:GetAttribute("BoosterSize") else nil
		if typeof(PackSize) == "Vector3" then
			const BackOffset = if GliderId == "Wings" then PackSize.Z else math.max(0, PackSize.Z - 0.5)
			MountTransform -= RootPart.CFrame.LookVector * BackOffset
		end
	end

	const HubWorldFrame = if FanHub and FanHub:IsA("Attachment") then MountTransform * FanHub.WorldCFrame else nil
	const GliderVisual = Instance.new("Model")
	local MountedBooster: Model? = nil
	GliderVisual.Name = "EquippedGlider"
	GliderVisual:SetAttribute("GliderId", GliderId)
	GliderVisual:SetAttribute("FlightFrame", UsesFlightFrame)
	GliderVisual:SetAttribute("PilotStyle", SourceModel:GetAttribute("PilotStyle"))

	const SourceParts = SourceModel:GetDescendants()
	if SourceModel:IsA("BasePart") then
		table.insert(SourceParts, SourceModel)
	end

	for _, OriginalDescendant: Instance in ipairs(SourceParts) do
		if not OriginalDescendant:IsA("BasePart") then
			continue
		end
		const ClonedPart = OriginalDescendant:Clone()
		for _, InnerChild: Instance in ipairs(ClonedPart:GetDescendants()) do
			if
				InnerChild:IsA("LuaSourceContainer")
				or InnerChild:IsA("BasePart")
				or InnerChild:IsA("JointInstance")
				or InnerChild:IsA("Constraint")
				or InnerChild:IsA("BodyMover")
			then
				InnerChild:Destroy()
			end
		end

		if OriginalDescendant == SourceMount.Parent then
			AttachApexCargoMounts(ClonedPart, GliderId)
		end

		ClonedPart.Anchored = false
		ClonedPart.Massless = true
		ClonedPart.CanCollide = false
		ClonedPart.CanTouch = false
		ClonedPart.CanQuery = false
		ClonedPart.EnableFluidForces = false
		ClonedPart.RootPriority = -127
		ClonedPart.CFrame = MountTransform * OriginalDescendant.CFrame

		const SourcePartPath = OriginalDescendant:GetAttribute("SourcePartPath")
		if HubWorldFrame and type(SourcePartPath) == "string" and string.find(SourcePartPath, ".blades.", 1, true) then
			const RotorMotor = Instance.new("Motor6D")
			RotorMotor.Name = "FanRotor"
			RotorMotor.Part0 = RootPart
			RotorMotor.Part1 = ClonedPart
			RotorMotor.C0 = RootPart.CFrame:ToObjectSpace(HubWorldFrame)
			RotorMotor:SetAttribute("BoosterLeanFrame", RotorMotor.C0)
			RotorMotor.C1 = ClonedPart.CFrame:ToObjectSpace(HubWorldFrame)
			RotorMotor:SetAttribute("FanSpinSpeed", math.rad(720))
			RotorMotor.Parent = ClonedPart
		elseif SourceModel:GetAttribute("PilotStyle") == "Hanging" then
			const LeanMotor = Instance.new("Motor6D")
			LeanMotor.Name = "BoosterLeanMotor"
			LeanMotor.Part0 = RootPart
			LeanMotor.Part1 = ClonedPart
			LeanMotor.C0 = RootPart.CFrame:ToObjectSpace(ClonedPart.CFrame)
			LeanMotor:SetAttribute("BoosterLeanFrame", LeanMotor.C0)
			LeanMotor.Parent = ClonedPart
		else
			const GliderWeld = Instance.new("WeldConstraint")
			GliderWeld.Name = "GliderWeld"
			GliderWeld.Part0 = if UsesFlightFrame then RootPart else TorsoPart
			GliderWeld.Part1 = ClonedPart
			GliderWeld.Parent = ClonedPart
		end
		ClonedPart.Parent = GliderVisual
	end

	GliderVisual.Parent = Character
	if UsesFlightFrame then
		const PoseRestore = PilotPose.apply(Character, GliderVisual)
		if not PoseRestore then
			GliderVisual:Destroy()
			if IsScaledPilot then
				Character:ScaleTo(OriginalScale)
			end
			return nil
		end
		RestoresByVisual[GliderVisual] = function()
			if MountedBooster and MountedBooster.Parent then
				Boosters.setActive(MountedBooster, false)
				MountedBooster:Destroy()
			end
			PoseRestore()
			if IsScaledPilot and Character.Parent then
				Character:ScaleTo(OriginalScale)
			end
		end
		GliderVisual.Destroying:Connect(function()
			const PendingRestore = RestoresByVisual[GliderVisual]
			if PendingRestore then
				RestoresByVisual[GliderVisual] = nil
				PendingRestore()
			end
		end)
	end

	if BoosterId then
		MountedBooster = Boosters.mount(Character, GliderVisual, BoosterId)
	end
	return GliderVisual
end

return table.freeze(Gliders)
