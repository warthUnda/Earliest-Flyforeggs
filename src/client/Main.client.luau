--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const ClientRoot = script.Parent
const ObjectsFolder = ClientRoot.Objects

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const NumberFormat = require(ReplicatedStorage.Shared.Utilities.Economy.Core.NumberFormat)
const ButtonEffects = require(ObjectsFolder.Station.Controller.ButtonEffects)
const SledUpgradeDisplay = require(ObjectsFolder.Station.Controller.SledUpgradeDisplay)
const ButtonLabelDisplay = require(ObjectsFolder.Station.Controller.ButtonLabelDisplay)
const EggPets = require(ObjectsFolder.EggsPets.Controller.EggPets)
const IndexTrails = require(ObjectsFolder.World.Controller.IndexTrails)
const PersonalBestMarker = require(ObjectsFolder.World.Controller.PersonalBestMarker)
const ApexCargo = require(ObjectsFolder.World.Controller.ApexCargo)

-- Configs --
const BUTTON_PART_NAME = "Button"
const BUTTON_MODEL_NAMES: { [string]: boolean } = {
	RampButton = true,
	LipButton = true,
	DashButton = true,
	GoButton = true,
	SledButton = true,
}
const BUTTON_TITLES: { [string]: string } = {
	RampButton = "Ramp Height ↕",
	DashButton = "Turbo⚡",
	LipButton = "Ramp Length ↔",
	GoButton = "Launch!",
}

type ButtonBinding = {
	Controller: ButtonEffects.ButtonEffects,
	Cleanup: any,
}

-- Variables --
local IsAlive = true :: boolean

-- Tables --
const Cleanup = Janitor.new()
const ActiveBindings = {} :: { [Model]: ButtonBinding }

-- Local Functions --
const function ReleaseBinding(TargetModel: Model)
	const ExistingBinding = ActiveBindings[TargetModel]
	if not ExistingBinding then
		return
	end

	ActiveBindings[TargetModel] = nil
	ExistingBinding.Controller:Destroy()
	ExistingBinding.Cleanup:Destroy()
end

const function ResolveButtonModel(Candidate: Instance): Model?
	if Candidate:IsA("Model") and BUTTON_MODEL_NAMES[Candidate.Name] then
		return Candidate
	end

	if Candidate.Name ~= BUTTON_PART_NAME then
		return nil
	end

	const ParentInstance = Candidate.Parent
	if ParentInstance and ParentInstance:IsA("Model") and BUTTON_MODEL_NAMES[ParentInstance.Name] then
		return ParentInstance
	end

	return nil
end

const function AttachPriceDisplay(TargetModel: Model, TitleText: string, BindingCleanup: any)
	const LabelInstance, RemoveLabel = ButtonLabelDisplay.mount(TargetModel, TitleText)
	BindingCleanup:Add(RemoveLabel, true)

	if TargetModel.Name == "GoButton" then
		return
	end

	const function RefreshPrice()
		const CostAttribute = TargetModel:GetAttribute("UpgradeCost")
		const PriceText = if TargetModel:GetAttribute("Maxed") == true
			then "MAX"
			elseif type(CostAttribute) == "number" then "$" .. NumberFormat(CostAttribute)
			else "..."
		LabelInstance.Text = `{TitleText}  <font color="#55FF55">{PriceText}</font>`
	end

	BindingCleanup:Add(TargetModel:GetAttributeChangedSignal("UpgradeCost"):Connect(RefreshPrice))
	BindingCleanup:Add(TargetModel:GetAttributeChangedSignal("Maxed"):Connect(RefreshPrice))
	RefreshPrice()
end

const function BindCandidate(Candidate: Instance)
	const TargetModel = ResolveButtonModel(Candidate)
	if not IsAlive or not TargetModel or ActiveBindings[TargetModel] then
		return
	end

	const ButtonPart = TargetModel:FindFirstChild(BUTTON_PART_NAME)
	if not ButtonPart or not ButtonPart:IsA("BasePart") then
		return
	end

	const BindingCleanup = Janitor.new()
	const EffectController = ButtonEffects.new(TargetModel, {
		onActivate = function() end,
	})

	ActiveBindings[TargetModel] = {
		Controller = EffectController,
		Cleanup = BindingCleanup,
	}

	const TitleText = BUTTON_TITLES[TargetModel.Name]
	if TargetModel.Name == "SledButton" then
		BindingCleanup:Add(SledUpgradeDisplay.mount(TargetModel), true)
	elseif TitleText then
		AttachPriceDisplay(TargetModel, TitleText, BindingCleanup)
	end

	print(`[ButtonEffects] bound {TargetModel:GetFullName()}`)

	BindingCleanup:Add(TargetModel.AncestryChanged:Connect(function()
		if not TargetModel:IsDescendantOf(Workspace) then
			ReleaseBinding(TargetModel)
		end
	end))
	BindingCleanup:Add(ButtonPart.AncestryChanged:Connect(function()
		if ButtonPart.Parent == TargetModel then
			return
		end
		ReleaseBinding(TargetModel)
		if TargetModel:IsDescendantOf(Workspace) then
			BindCandidate(TargetModel)
		end
	end))
end

-- Functions --
-- ============================================================================
-- 1. SUBSYSTEM STARTUP & WORLD BUTTON DISCOVERY
-- ============================================================================

Cleanup:Add(EggPets.start(), true)
Cleanup:Add(IndexTrails.start(), true)
Cleanup:Add(PersonalBestMarker.start(), "Destroy")
Cleanup:Add(ApexCargo.start(), "Destroy")

Cleanup:Add(function()
	IsAlive = false
	for BoundModel in ActiveBindings do
		ReleaseBinding(BoundModel)
	end
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

if IsAlive then
	for _, Descendant: Instance in ipairs(Workspace:GetDescendants()) do
		BindCandidate(Descendant)
	end
	Cleanup:Add(Workspace.DescendantAdded:Connect(BindCandidate))
end
