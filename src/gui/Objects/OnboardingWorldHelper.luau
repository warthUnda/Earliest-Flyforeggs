--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))
const OnboardingNestHelper = require(script.Parent:WaitForChild("OnboardingNestHelper"))

-- Configs --
export type NestVisualState = OnboardingNestHelper.NestVisualState

const OBJECTIVES: { [string]: string } = table.freeze({
	LaunchFirst = "GoButton",
	LaunchSecond = "GoButton",
	LaunchThird = "GoButton",
	LaunchBoost = "GoButton",
	UpgradeSled = "SledButton",
	UpgradeDash = "DashButton",
	UpgradeHeight = "RampButton",
	UpgradeLength = "LipButton",
	BuyGlider = "ShopStand",
	BuyBooster = "ShopStand",
	PlaceFirstEgg = "GrowPatch",
	PlaceSecondEgg = "GrowPatch",
	PlaceThirdEgg = "GrowPatch",
	PlaceFirstPet = "GrowPatch",
})

export type OnboardingUi = {
	Gui: ScreenGui,
	GuidanceFolder: Folder,
	Directions: TextLabel,
	DirectionsLimit: UITextSizeConstraint,
	EdgeArrow: ImageLabel,
	TargetBillboard: BillboardGui,
	Chevrons: { BasePart },
}

-- Tables --
const OnboardingWorldHelper = {
	OBJECTIVES = OBJECTIVES,
	syncStarterNest = OnboardingNestHelper.syncStarterNest,
}

-- Functions --

-- ============================================================================
-- 1. GUIDANCE UI & PART HIDING
-- ============================================================================

--[=[
	Creates a guidance arrow ImageLabel inside parent.
	@param parent Target container Instance.
	@param name ImageLabel name.
	@return Created ImageLabel.
]=]
function OnboardingWorldHelper.createArrow(parent: Instance, name: string): ImageLabel
	const Image = Instance.new("ImageLabel")
	Image.Name, Image.BackgroundTransparency = name, 1
	Image.AnchorPoint, Image.Size = Vector2.new(0.5, 1), UDim2.fromOffset(54, 52)
	Image.Image, Image.ScaleType = RusticAssets.GuidanceArrow, Enum.ScaleType.Fit
	Image.Active, Image.Selectable, Image.Parent = false, false, parent
	return Image
end

--[=[
	Constructs OnboardingGui, Directions banner, OffscreenArrow, ObjectiveArrow BillboardGui, and 12 Neon chevron arms.
	@param playerGui Target PlayerGui container.
	@param cleanup Owning Janitor.
	@return OnboardingUi references.
]=]
function OnboardingWorldHelper.createOnboardingUi(playerGui: PlayerGui, cleanup: any): OnboardingUi
	const Gui = Instance.new("ScreenGui")
	Gui.Name, Gui.ResetOnSpawn, Gui.DisplayOrder = "OnboardingGui", false, 90
	Gui.ScreenInsets, Gui.ZIndexBehavior = Enum.ScreenInsets.CoreUISafeInsets, Enum.ZIndexBehavior.Sibling
	Gui.Enabled, Gui.Parent = false, playerGui
	cleanup:Add(Gui)

	const GuidanceFolder = Instance.new("Folder")
	GuidanceFolder.Name, GuidanceFolder.Parent = "LocalOnboardingGuidance", Workspace
	cleanup:Add(GuidanceFolder)

	const Directions = Instance.new("TextLabel")
	Directions.Name, Directions.BackgroundTransparency, Directions.BorderSizePixel = "Directions", 1, 0
	Directions.FontFace = Font.fromName("BuilderSans", Enum.FontWeight.ExtraBold)
	Directions.TextSize, Directions.TextColor3 = 38, Color3.fromRGB(255, 247, 218)
	Directions.TextWrapped, Directions.TextScaled = true, true
	Directions.AnchorPoint, Directions.Position, Directions.Size = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 66), UDim2.new(0.9, 0, 0, 94)
	Directions.Parent = Gui

	const DirectionsStroke = Instance.new("UIStroke")
	DirectionsStroke.Color, DirectionsStroke.Thickness, DirectionsStroke.Parent = Color3.fromRGB(35, 24, 18), 2, Directions

	const DirectionsLimit = Instance.new("UITextSizeConstraint")
	DirectionsLimit.MinTextSize, DirectionsLimit.MaxTextSize, DirectionsLimit.Parent = 19, 38, Directions

	const SizeLimit = Instance.new("UISizeConstraint")
	SizeLimit.MaxSize, SizeLimit.Parent = Vector2.new(980, 94), Directions

	const EdgeArrow = OnboardingWorldHelper.createArrow(Gui, "OffscreenArrow")
	EdgeArrow.Visible = false

	const TargetBillboard = Instance.new("BillboardGui")
	TargetBillboard.Name, TargetBillboard.Size = "ObjectiveArrow", UDim2.fromOffset(68, 68)
	TargetBillboard.AlwaysOnTop, TargetBillboard.LightInfluence = true, 0
	TargetBillboard.Enabled, TargetBillboard.Parent = false, Gui

	const WorldArrow = OnboardingWorldHelper.createArrow(TargetBillboard, "Arrow")
	WorldArrow.Position = UDim2.fromScale(0.5, 1)

	const Chevrons = table.create(12) :: { BasePart }
	for Index = 1, 12 do
		const Arm = Instance.new("Part")
		Arm.Name, Arm.Size = "ChevronArm", Vector3.new(0.26, 0.18, 1.65)
		Arm.Anchored, Arm.CanCollide, Arm.CanTouch, Arm.CanQuery, Arm.CastShadow = true, false, false, false, false
		Arm.Material, Arm.Color = Enum.Material.Neon, Color3.fromRGB(255, 227, 132)
		Arm.Transparency, Arm.Parent = 1, GuidanceFolder
		Chevrons[Index] = Arm
	end

	return {
		Gui = Gui,
		GuidanceFolder = GuidanceFolder,
		Directions = Directions,
		DirectionsLimit = DirectionsLimit,
		EdgeArrow = EdgeArrow,
		TargetBillboard = TargetBillboard,
		Chevrons = Chevrons,
	}
end

--[=[
	Hides or restores a station button/sign descendant locally during gated onboarding stages.
	@param hidden Map of hidden Instances to original property values.
	@param target Target descendant Instance.
	@param shouldHide True to hide, false to restore.
]=]
function OnboardingWorldHelper.setHidden(hidden: { [Instance]: any }, target: Instance, shouldHide: boolean)
	if shouldHide then
		if hidden[target] ~= nil then
			return
		end
		if target:IsA("BasePart") then
			hidden[target] = target.LocalTransparencyModifier
			target.LocalTransparencyModifier = 1
		elseif target:IsA("Decal") then
			hidden[target] = target.Transparency
			target.Transparency = 1
		elseif target:IsA("SurfaceGui") or target:IsA("BillboardGui") then
			const Layer = target :: LayerCollector
			hidden[target] = Layer.Enabled
			Layer.Enabled = false
		elseif target:IsA("ClickDetector") then
			hidden[target] = target.MaxActivationDistance
			target.MaxActivationDistance = 0
		end
	elseif hidden[target] ~= nil then
		const SavedValue = hidden[target]
		hidden[target] = nil
		if target:IsA("BasePart") and type(SavedValue) == "number" then
			target.LocalTransparencyModifier = SavedValue
		elseif target:IsA("Decal") and type(SavedValue) == "number" then
			target.Transparency = SavedValue
		elseif (target:IsA("SurfaceGui") or target:IsA("BillboardGui")) and type(SavedValue) == "boolean" then
			const Layer = target :: LayerCollector
			Layer.Enabled = SavedValue
		elseif target:IsA("ClickDetector") and type(SavedValue) == "number" then
			target.MaxActivationDistance = SavedValue
		end
	end
end

--[=[
	Restores every currently hidden station descendant in the hidden map.
	@param hidden Map of hidden Instances to original property values.
]=]
function OnboardingWorldHelper.restoreAllHidden(hidden: { [Instance]: any })
	const Snapshot = {} :: { Instance }
	for TargetInstance in pairs(hidden) do
		table.insert(Snapshot, TargetInstance)
	end
	for _, TargetInstance: Instance in ipairs(Snapshot) do
		OnboardingWorldHelper.setHidden(hidden, TargetInstance, false)
	end
end

--[=[
	Resolves the primary interactive BasePart of a station button, prompt host, or egg model.
	@param target Candidate Instance or nil.
	@return Representative BasePart or nil.
]=]
function OnboardingWorldHelper.resolvePartOf(target: Instance?): BasePart?
	if not target then
		return nil
	end
	if target:IsA("BasePart") then
		return target
	end
	const ButtonChild = target:FindFirstChild("Button")
	if ButtonChild and ButtonChild:IsA("BasePart") then
		return ButtonChild
	end
	const Prompt = target:FindFirstChildWhichIsA("ProximityPrompt", true)
	local PromptHost: Instance? = if Prompt then Prompt.Parent else nil
	if PromptHost and PromptHost:IsA("Attachment") then
		PromptHost = PromptHost.Parent
	end
	if PromptHost and PromptHost:IsA("BasePart") then
		return PromptHost
	end
	return target:FindFirstChildWhichIsA("BasePart", true)
end

return OnboardingWorldHelper
