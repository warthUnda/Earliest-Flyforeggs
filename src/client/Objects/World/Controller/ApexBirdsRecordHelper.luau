--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const ApexBirdAnimations = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdAnimations)
const ApexBirdRoute = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdRoute)
const ApexBirdRoutes = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdRoutes)
const PetTraitVisuals = require(script.Parent.Parent.Parent.EggsPets.Controller.PetTraitVisuals)
const ApexBirdsVisualHelper = require(script.Parent.ApexBirdsVisualHelper)

-- Tables --
const ApexBirdsRecordHelper = {}

-- Functions --
-- ============================================================================
-- 1. APEX BIRD RECORD SYNC, TEMPLATE WARMUP & ANIMATION UNPACKING
-- ============================================================================

--[=[
	Synchronizes cached attributes on an apex bird record and invalidates or re-styles its visual when changed.
	@param BirdRecord ApexBirdsVisualHelper.Record -- Replicated bird record to refresh.
]=]
function ApexBirdsRecordHelper.RefreshRecord(BirdRecord: ApexBirdsVisualHelper.Record)
	const Source = BirdRecord.source
	const StateAttr = Source:GetAttribute("State")
	const GenAttr = Source:GetAttribute("Generation")
	const StartAttr = Source:GetAttribute("StartedAt")
	const OffsetAttr = Source:GetAttribute("RouteOffsetSeconds")
	const ClaimedAttr = Source:GetAttribute("ClaimedAt")
	const MutationAttr = Source:GetAttribute("Mutation")
	const RarityAttr = Source:GetAttribute("EggRarity")

	BirdRecord.state = if type(StateAttr) == "string" then StateAttr else nil
	BirdRecord.generation = if type(GenAttr) == "number" then GenAttr else 0
	BirdRecord.startedAt = if type(StartAttr) == "number" then StartAttr else 0
	BirdRecord.routeOffsetSeconds = if type(OffsetAttr) == "number" then OffsetAttr else 0
	BirdRecord.caughtAt = if type(ClaimedAttr) == "number" then ClaimedAttr else nil
	BirdRecord.mutation = if type(MutationAttr) == "string" then MutationAttr else "Golden"
	BirdRecord.eggRarity = if type(RarityAttr) == "string" then RarityAttr else nil

	const CurrentVisual = BirdRecord.visual
	if
		CurrentVisual
		and (
			CurrentVisual.generation ~= BirdRecord.generation
			or CurrentVisual.egg:GetAttribute("EggRarity") ~= BirdRecord.eggRarity
		)
	then
		BirdRecord.cleanup:Remove("Visual")
		BirdRecord.visual = nil
	elseif CurrentVisual and CurrentVisual.egg:GetAttribute("Mutation") ~= BirdRecord.mutation then
		PetTraitVisuals.apply(CurrentVisual.egg, BirdRecord.mutation)
		CurrentVisual.egg:SetAttribute("Mutation", BirdRecord.mutation)
	end
	BirdRecord.dirty = false
end

--[=[
	Registers a ReplicatedStorage.ApexBirds child record into the active route and dirty-tracking map.
	@param Source Instance -- Replicated bird state instance.
	@param SourceFolder Instance? -- Active ReplicatedStorage.ApexBirds folder.
	@param SourceLifetime any -- Janitor owning the current SourceFolder bindings.
	@param Records { [Instance]: ApexBirdsVisualHelper.Record } -- Active bird record map.
	@param Routes { [number]: ApexBirdRoute.Route } -- Cached zone polyline routes.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
]=]
function ApexBirdsRecordHelper.AddSourceRecord(
	Source: Instance,
	SourceFolder: Instance?,
	SourceLifetime: any,
	Records: { [Instance]: ApexBirdsVisualHelper.Record },
	Routes: { [number]: ApexBirdRoute.Route },
	IsStopped: () -> boolean
)
	if IsStopped() or not SourceLifetime or Source.Parent ~= SourceFolder or Records[Source] then
		return
	end

	const Zone = Source:GetAttribute("Zone")
	const Slot = Source:GetAttribute("Slot")
	if type(Zone) ~= "number" or not ApexBirdRoutes[Zone] or type(Slot) ~= "number" then
		if not SourceLifetime:Get(Source) then
			const Pending = Janitor.new()
			SourceLifetime:Add(Pending, "Destroy", Source)
			Pending:Add(Source.AttributeChanged:Connect(function()
				if SourceLifetime:Get(Source) == Pending then
					ApexBirdsRecordHelper.AddSourceRecord(
						Source,
						SourceFolder,
						SourceLifetime,
						Records,
						Routes,
						IsStopped
					)
				end
			end))
		end
		return
	end

	SourceLifetime:Remove(Source)
	const Life = Janitor.new()
	const RouteInput = ApexBirdRoutes[Zone]
	local ZoneRoute = Routes[Zone]
	if not ZoneRoute then
		ZoneRoute = ApexBirdRoute.new(RouteInput.points, RouteInput.speed)
		Routes[Zone] = ZoneRoute
	end

	const BirdRecord: ApexBirdsVisualHelper.Record = {
		source = Source,
		zone = Zone,
		slot = Slot,
		route = ZoneRoute,
		dirty = true,
		state = nil,
		generation = 0,
		startedAt = 0,
		routeOffsetSeconds = 0,
		caughtAt = nil,
		mutation = "Golden",
		eggRarity = nil,
		visual = nil,
		cleanup = Life,
	}
	Records[Source] = BirdRecord
	SourceLifetime:Add(Life, "Destroy", Source)
	Life:Add(function()
		Records[Source] = nil
	end, true)
	Life:Add(
		Source.AttributeChanged:Connect(function()
			BirdRecord.dirty = true
		end),
		"Disconnect"
	)
end

--[=[
	Preloads complete UnderVulture and BirdDemon models from ReplicatedStorage.Shared.ApexBirdTemplates.
	@param OnBankResolved (Bank: Instance) -> () -- Callback receiving the resolved ApexBirdTemplates container.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
]=]
function ApexBirdsRecordHelper.WarmTemplates(
	OnBankResolved: (Bank: Instance) -> (),
	IsStopped: () -> boolean
)
	const Bank = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ApexBirdTemplates")
	if IsStopped() then
		return
	end
	OnBankResolved(Bank)

	const Remaining: { [string]: boolean? } = {
		UnderVulture = true,
		BirdDemon = true,
	}
	const Deadline = os.clock() + 30
	repeat
		const Assets = {} :: { Instance }
		for SpeciesName: string in Remaining do
			const Template = Bank:FindFirstChild(SpeciesName)
			if Template and Template:IsA("Model") and ApexBirdsVisualHelper.IsTemplateReady(Template) then
				Remaining[SpeciesName] = nil
				table.insert(Assets, Template)
			end
		end
		if #Assets > 0 then
			pcall(ContentProvider.PreloadAsync, ContentProvider, Assets)
		end
		if next(Remaining) == nil then
			return
		end
		task.wait(0.2)
	until IsStopped() or os.clock() >= Deadline
end

--[=[
	Converts decoded 12-component JSON arrays in ApexBirdAnimations into native CFrames across time slices.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
	@param OnPrepared () -> () -- Completion callback enabling RenderStepped bird updates.
]=]
function ApexBirdsRecordHelper.PrepareAnimations(IsStopped: () -> boolean, OnPrepared: () -> ())
	for _, AnimData: any in ApexBirdAnimations do
		if typeof(AnimData.facingCorrection) ~= "CFrame" then
			AnimData.facingCorrection = CFrame.new(table.unpack(AnimData.facingCorrection))
		end
		for _, Clip: any in AnimData.clips do
			for FrameIndex: number, FrameEntry: any in Clip.frames do
				for BoneName: string, Components: any in FrameEntry.poses do
					if typeof(Components) ~= "CFrame" then
						FrameEntry.poses[BoneName] = CFrame.new(table.unpack(Components))
					end
				end
				if FrameIndex % 16 == 0 then
					task.wait()
					if IsStopped() then
						return
					end
				end
			end
		end
	end
	OnPrepared()
end

return ApexBirdsRecordHelper
