--!strict
--!native
--!optimize 2

-- Tables --
const Fixtures = {
	Fence = true,
	GrowPatch = true,
	ButtonPlate = true,
	GoButton = true,
	RampButton = true,
	LipButton = true,
	DashButton = true,
	SledButton = true,
	UpgradeSign = true,
	ShopStand = true,
	["Shop Sign"] = true,
	Shopkeeper = true,
	FuseMachine = true,
	Teleporter = true,
	CommunityRewardChest = true,
} :: { [string]: boolean }

const StationLayout = {
	fixtures = Fixtures,
}

-- Functions --
-- ============================================================================
-- 1. STATION ALIGNMENT & FIXTURE REPLICATION
-- ============================================================================

const function MoveSubtree(TargetInstance: Instance, DeltaTransform: CFrame)
	if TargetInstance:IsA("PVInstance") then
		TargetInstance:PivotTo(DeltaTransform * TargetInstance:GetPivot())
		return
	end
	for _, Child: Instance in ipairs(TargetInstance:GetChildren()) do
		MoveSubtree(Child, DeltaTransform)
	end
end

const function TagSourceButtonPlates(SourcePlate: BasePart)
	for _, BaseChild: Instance in ipairs(SourcePlate:GetChildren()) do
		if BaseChild.Name ~= "ButtonPlate" or not BaseChild:IsA("BasePart") then
			continue
		end
		local IsPublic = false
		for _, ButtonName: string in ipairs({ "GoButton", "SledButton" }) do
			const ButtonModel = SourcePlate:FindFirstChild(ButtonName)
			const ButtonPart = if ButtonModel then ButtonModel:FindFirstChild("Button") else nil
			if ButtonPart and ButtonPart:IsA("BasePart") then
				const LocalPoint = BaseChild.CFrame:PointToObjectSpace(ButtonPart.Position)
				const InsideFootprint = math.abs(LocalPoint.X) <= BaseChild.Size.X * 0.5
					and math.abs(LocalPoint.Z) <= BaseChild.Size.Z * 0.5
				IsPublic = IsPublic or InsideFootprint
			end
		end
		BaseChild:SetAttribute("OwnerOnlyStationFixture", not IsPublic)
	end
end

const function FindNearestButtonPlate(
	Candidates: { Instance },
	SourcePlate: BasePart,
	TargetPlate: BasePart,
	TemplatePart: BasePart
): Instance?
	const ExpectedFrame = TargetPlate.CFrame * SourcePlate.CFrame:ToObjectSpace(TemplatePart.CFrame)
	const ExpectedPosition = ExpectedFrame.Position
	local NearestIndex: number? = nil
	local NearestDistance = math.huge
	for CandidateIndex: number, Candidate: Instance in ipairs(Candidates) do
		if not Candidate:IsA("BasePart") then
			continue
		end
		const Gap = (Candidate.Position - ExpectedPosition).Magnitude
		if Gap < NearestDistance then
			NearestIndex = CandidateIndex
			NearestDistance = Gap
		end
	end
	return if NearestIndex then table.remove(Candidates, NearestIndex) else nil
end

const function SyncFixtureTransform(
	SourcePlate: BasePart,
	TargetPlate: BasePart,
	Template: Instance,
	TargetFixture: Instance,
	WasExisting: boolean
)
	if not WasExisting then
		if TargetFixture:IsA("PVInstance") and Template:IsA("PVInstance") then
			TargetFixture:PivotTo(TargetPlate.CFrame * SourcePlate.CFrame:ToObjectSpace(Template:GetPivot()))
		else
			for _, Descendant: Instance in ipairs(TargetFixture:GetDescendants()) do
				if Descendant:IsA("BasePart") then
					Descendant.CFrame = TargetPlate.CFrame * SourcePlate.CFrame:ToObjectSpace(Descendant.CFrame)
				end
			end
		end
		TargetFixture.Parent = TargetPlate
	end

	if TargetFixture:IsA("BasePart") and Template:IsA("BasePart") then
		TargetFixture.Size = Template.Size
		TargetFixture.Color = Template.Color
		TargetFixture.Material = Template.Material
		TargetFixture.MaterialVariant = Template.MaterialVariant
		TargetFixture.CFrame = TargetPlate.CFrame * SourcePlate.CFrame:ToObjectSpace(Template.CFrame)
		if Template.Name == "ButtonPlate" then
			TargetFixture:SetAttribute("OwnerOnlyStationFixture", Template:GetAttribute("OwnerOnlyStationFixture"))
		end
		return
	end

	if TargetFixture:IsA("Model") and Template:IsA("Model") then
		const ExpectedFrame = TargetPlate.CFrame * SourcePlate.CFrame:ToObjectSpace(Template:GetPivot())
		const CurrentFrame = TargetFixture:GetPivot()
		const PositionDrift = (CurrentFrame.Position - ExpectedFrame.Position).Magnitude > 0.001
		const RightDrift = (CurrentFrame.RightVector - ExpectedFrame.RightVector).Magnitude > 0.00001
		const LookDrift = (CurrentFrame.LookVector - ExpectedFrame.LookVector).Magnitude > 0.00001
		if PositionDrift or RightDrift or LookDrift then
			TargetFixture:PivotTo(ExpectedFrame)
		end
	end
end

--[=[
	Aligns a station plate and its ramp onto the authored station axis while recording ramp offset.
	@param SourcePlate BasePart -- Canonical authored station plate (Berth 1).
	@param TargetPlate BasePart -- Destination station plate to align.
	@param RampInstance PVInstance? -- Optional paired mega-ramp model.
]=]
function StationLayout.align(SourcePlate: BasePart, TargetPlate: BasePart, RampInstance: PVInstance?)
	const LocalPoint = SourcePlate.CFrame:PointToObjectSpace(TargetPlate.Position)
	const TargetCFrame = SourcePlate.CFrame * CFrame.new(LocalPoint.X, 0, 0)
	const DeltaTransform = TargetCFrame * TargetPlate.CFrame:Inverse()

	if RampInstance then
		const DeckPart = RampInstance:FindFirstChild("base", true)
		const AnchorCFrame = if DeckPart and DeckPart:IsA("BasePart")
			then DeckPart.CFrame * CFrame.new(0, -DeckPart.Size.Y * 0.5, 0)
			else RampInstance:GetPivot()
		TargetPlate:SetAttribute("StationRampOffset", TargetPlate.CFrame:ToObjectSpace(AnchorCFrame))
	end

	const PosDrift = (TargetPlate.Position - TargetCFrame.Position).Magnitude
	if PosDrift < 0.0001 and TargetPlate.CFrame.Rotation == TargetCFrame.Rotation then
		return
	end

	for _, Child: Instance in ipairs(TargetPlate:GetChildren()) do
		MoveSubtree(Child, DeltaTransform)
	end
	TargetPlate.CFrame = TargetCFrame
	if RampInstance then
		MoveSubtree(RampInstance, DeltaTransform)
	end
end

--[=[
	Synchronizes authored station fixtures and surface properties from the canonical plate onto a berth plate.
	@param SourcePlate BasePart -- Canonical authored station plate.
	@param TargetPlate BasePart -- Target station plate to populate and align.
]=]
function StationLayout.apply(SourcePlate: BasePart, TargetPlate: BasePart)
	if SourcePlate == TargetPlate then
		TagSourceButtonPlates(SourcePlate)
		return
	end

	if (TargetPlate.Size - SourcePlate.Size).Magnitude > 0.001 then
		const OldFence = TargetPlate:FindFirstChild("Fence")
		if OldFence then
			OldFence:Destroy()
		end
	end

	TargetPlate.Size = SourcePlate.Size
	TargetPlate.Color = SourcePlate.Color
	TargetPlate.Material = SourcePlate.Material
	TargetPlate.MaterialVariant = SourcePlate.MaterialVariant

	const TargetsByName = {} :: { [string]: { Instance } }
	for _, Child: Instance in ipairs(TargetPlate:GetChildren()) do
		if Fixtures[Child.Name] then
			const Bucket = TargetsByName[Child.Name] or {}
			TargetsByName[Child.Name] = Bucket
			table.insert(Bucket, Child)
		end
	end

	const CountsByName = {} :: { [string]: number }
	for _, Template: Instance in ipairs(SourcePlate:GetChildren()) do
		if not Fixtures[Template.Name] then
			continue
		end
		const NextIndex = (CountsByName[Template.Name] or 0) + 1
		CountsByName[Template.Name] = NextIndex

		const Bucket = TargetsByName[Template.Name]
		local ExistingFixture = if Bucket then Bucket[NextIndex] else nil
		if Template.Name == "ButtonPlate" and Template:IsA("BasePart") and Bucket then
			ExistingFixture = FindNearestButtonPlate(Bucket, SourcePlate, TargetPlate, Template)
		end

		const TargetFixture = ExistingFixture
			or assert(Template:Clone(), `Station fixture {Template.Name} must be archivable`)
		SyncFixtureTransform(SourcePlate, TargetPlate, Template, TargetFixture, ExistingFixture ~= nil)
	end
end

return table.freeze(StationLayout)
