--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const OnboardingWorldHelper = require(script.Parent:WaitForChild("OnboardingWorldHelper"))

-- Configs --
type OnboardingUi = OnboardingWorldHelper.OnboardingUi
type NestVisualState = OnboardingWorldHelper.NestVisualState

const OBJECTIVES = OnboardingWorldHelper.OBJECTIVES

-- Tables --
const OnboardingRenderHelper = {}

-- Local Functions --
const function IsUiTargetVisible(PlayerGui: PlayerGui, TargetObj: GuiObject): boolean
	if not TargetObj:IsDescendantOf(PlayerGui) then
		return false
	end
	local Current: Instance? = TargetObj
	while Current and Current ~= PlayerGui do
		if Current:IsA("GuiObject") and not Current.Visible then
			return false
		end
		if Current:IsA("ScreenGui") and not Current.Enabled then
			return false
		end
		Current = Current.Parent
	end
	return true
end

-- Functions --

-- ============================================================================
-- 1. OBJECTIVE RESOLUTION & PER-FRAME GUIDANCE RENDERING
-- ============================================================================

--[=[
	Resolves the active world target part, world position, and billboard arrow offset for the current onboarding stage.
	@param player LocalPlayer.
	@param ui OnboardingUi references.
	@param isActive True when onboarding is active.
	@param stage Current OnboardingStage string.
	@param activeStation Player's current PlayerPlate station or nil.
	@param nestState NestVisualState record.
	@return Tuple of (activeTarget, targetPosition, targetArrowOffset).
]=]
function OnboardingRenderHelper.resolveObjectiveTarget(
	player: Player,
	ui: OnboardingUi,
	isActive: boolean,
	stage: string,
	activeStation: Instance?,
	nestState: NestVisualState
): (BasePart?, Vector3?, Vector3)
	local ActiveTarget: BasePart? = nil
	local TargetPosition: Vector3? = nil
	local TargetArrowOffset = Vector3.new(0, 5, 0)
	ui.TargetBillboard.Enabled = false
	if not isActive then
		return nil, nil, TargetArrowOffset
	end

	const RunPhase = player:GetAttribute("UiRunPhase")
	if OBJECTIVES[stage] == "GoButton" and (RunPhase == "readied" or RunPhase == "sliding") then
		return nil, nil, TargetArrowOffset
	end

	if stage == "FlyFirst" and RunPhase == "gliding" then
		const NestPos = player:GetAttribute("OnboardingNestPosition")
		TargetPosition = if typeof(NestPos) == "Vector3" then NestPos else nil
		if nestState.privateNest then
			const EggModel = nestState.privateNest:FindFirstChild("Egg")
			if EggModel and EggModel:IsA("Model") then
				ActiveTarget = OnboardingWorldHelper.resolvePartOf(EggModel)
				if ActiveTarget then
					const Bounds, BoundsSize = EggModel:GetBoundingBox()
					TargetPosition = Bounds.Position
					TargetArrowOffset = Bounds.Position + Vector3.yAxis * (BoundsSize.Y / 2 + 8) - ActiveTarget.Position
				end
			end
		end
	elseif activeStation then
		if stage == "WaitFirstEgg" or stage == "HatchFirstEgg" then
			const PlacedEggs = activeStation:FindFirstChild("PlacedEggs")
			const EggId = player:GetAttribute("OnboardingEggId")
			const TargetEgg = if PlacedEggs
				then (if type(EggId) == "string" then PlacedEggs:FindFirstChild(EggId) else PlacedEggs:FindFirstChildWhichIsA("Model"))
				else nil
			ActiveTarget = OnboardingWorldHelper.resolvePartOf(TargetEgg)
		else
			const ObjectiveName = OBJECTIVES[stage]
			ActiveTarget = if ObjectiveName then OnboardingWorldHelper.resolvePartOf(activeStation:FindFirstChild(ObjectiveName)) else nil
		end
		if ActiveTarget then
			TargetPosition = ActiveTarget.Position
		end
	end

	ui.TargetBillboard.Adornee = ActiveTarget
	ui.TargetBillboard.Enabled = ActiveTarget ~= nil
	return ActiveTarget, TargetPosition, TargetArrowOffset
end

--[=[
	Updates world chevron trail arms, offscreen edge arrow, tagged UI control arrows, and GearShop spotlight on RenderStepped.
	@param player LocalPlayer.
	@param playerGui Owning PlayerGui.
	@param ui OnboardingUi references.
	@param spotlight OnboardingSpotlight instance.
	@param uiArrows Map of tagged GuiObjects to ControlArrow ImageLabels.
	@param stage Current OnboardingStage string.
	@param targetPosition Current objective world Vector3 or nil.
	@param targetArrowOffset Current billboard world Vector3 offset.
	@param previousLayoutSize Last applied viewport Vector2 size.
	@return Updated viewport layout Vector2 size.
]=]
function OnboardingRenderHelper.renderGuidanceFrame(
	player: Player,
	playerGui: PlayerGui,
	ui: OnboardingUi,
	spotlight: any,
	uiArrows: { [GuiObject]: ImageLabel },
	stage: string,
	targetPosition: Vector3?,
	targetArrowOffset: Vector3,
	previousLayoutSize: Vector2
): Vector2
	const Character = player.Character
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const CurrentCamera = Workspace.CurrentCamera
	if not RootPart or not RootPart:IsA("BasePart") or not CurrentCamera then
		return previousLayoutSize
	end

	const Now = os.clock()
	const BobOffset = math.sin(Now * 4) * 5
	const ViewSize = ui.Gui.AbsoluteSize
	const IsCompact = math.min(ViewSize.X, ViewSize.Y) < 650

	local NextLayoutSize = previousLayoutSize
	if ViewSize ~= NextLayoutSize then
		NextLayoutSize = ViewSize
		ui.Directions.Position = UDim2.new(0.5, 0, 0, if IsCompact then 58 else 66)
		ui.Directions.Size = UDim2.new(0.9, 0, 0, if IsCompact then 60 else 94)
		ui.DirectionsLimit.MaxTextSize = if IsCompact then 27 else 38
	end

	ui.TargetBillboard.StudsOffsetWorldSpace = targetArrowOffset + Vector3.yAxis * (BobOffset / 10)
	const IsShowingTrail = targetPosition ~= nil and player:GetAttribute("UiRunPhase") ~= "readied"

	for _, ArmPart: BasePart in ipairs(ui.Chevrons) do
		ArmPart.Transparency = if IsShowingTrail then 0.08 else 1
	end
	ui.EdgeArrow.Visible = false

	if targetPosition and IsShowingTrail then
		const StartPos = RootPart.Position + Vector3.new(0, 0.6, 0)
		const EndPos = targetPosition + Vector3.new(0, 1, 0)
		const Delta = EndPos - StartPos
		if Delta.Magnitude > 3 then
			const Direction = Delta.Unit
			for Index, ArmPart: BasePart in ipairs(ui.Chevrons) do
				const ChevronIdx = math.ceil(Index / 2)
				const Fraction = (ChevronIdx / 7 + Now * 0.12) % 0.86 + 0.07
				const Location = StartPos:Lerp(EndPos, Fraction)
				const Yaw = if Index % 2 == 1 then -math.pi / 4 else math.pi / 4
				const SideX = if Index % 2 == 1 then -0.5 else 0.5
				ArmPart.CFrame = CFrame.lookAt(Location, Location + Direction) * CFrame.Angles(0, Yaw, 0) * CFrame.new(SideX, 0, 0)
			end
		else
			for _, ArmPart: BasePart in ipairs(ui.Chevrons) do
				ArmPart.Transparency = 1
			end
		end

		const Projected, OnScreen = CurrentCamera:WorldToViewportPoint(targetPosition)
		if not OnScreen then
			const ProjectedInGui = Vector2.new(Projected.X, Projected.Y) - ui.Gui.AbsolutePosition
			local ScreenDirection = ProjectedInGui - ViewSize / 2
			if Projected.Z < 0 then
				ScreenDirection = -ScreenDirection
			end
			if ScreenDirection.Magnitude > 0 then
				const DirUnit = ScreenDirection.Unit
				const MaxHalfX = (ViewSize.X / 2 - 46) / math.max(math.abs(DirUnit.X), 0.001)
				const MaxHalfY = (ViewSize.Y / 2 - 90) / math.max(math.abs(DirUnit.Y), 0.001)
				const EdgePoint = ViewSize / 2 + DirUnit * math.min(MaxHalfX, MaxHalfY)
				ui.EdgeArrow.Position = UDim2.fromOffset(EdgePoint.X, EdgePoint.Y)
				ui.EdgeArrow.Rotation = math.deg(math.atan2(DirUnit.Y, DirUnit.X)) - 90
				ui.EdgeArrow.Visible = true
			end
		end
	end

	const GuiOrigin = ui.Gui.AbsolutePosition
	const ShopTargets = {} :: { GuiObject }
	const IsBuyStage = stage == "BuyGlider" or stage == "BuyBooster"
	const IsShopOrBoostStage = IsBuyStage or stage == "Boost"
	for TargetObj, Indicator: ImageLabel in pairs(uiArrows) do
		Indicator.Visible = IsShopOrBoostStage and IsUiTargetVisible(playerGui, TargetObj)
		if Indicator.Visible then
			if IsBuyStage then
				table.insert(ShopTargets, TargetObj)
			end
			const ArrowX = TargetObj.AbsolutePosition.X + TargetObj.AbsoluteSize.X / 2 - GuiOrigin.X
			const ArrowY = TargetObj.AbsolutePosition.Y - GuiOrigin.Y - 8 + BobOffset
			Indicator.Position = UDim2.fromOffset(ArrowX, ArrowY)
		end
	end

	const GearShop = playerGui:FindFirstChild("GearShopGui")
	const ShouldShowSpotlight = IsBuyStage and GearShop ~= nil and GearShop:IsA("ScreenGui") and GearShop.Enabled
	spotlight.update(ShopTargets, ShouldShowSpotlight)
	return NextLayoutSize
end

return OnboardingRenderHelper
