--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const NumberFormat = require(ReplicatedStorage.Shared.Utilities.Economy.Core.NumberFormat)
const BossPresentationUiHelper = require(script.Parent.BossPresentationUiHelper)

-- Local Functions --
const function UpdateVisual(TargetBinding: BossPresentationUiHelper.Binding, IsBossAlive: boolean)
	const Visual = TargetBinding.model:FindFirstChild("Visual")
	if not Visual then
		return
	end
	const Modifier = if IsBossAlive then 0 else 1
	for _, Descendant: Instance in ipairs(Visual:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			Descendant.LocalTransparencyModifier = Modifier
		end
	end
end

const function UpdateGate(TargetBinding: BossPresentationUiHelper.Binding)
	const Gate = TargetBinding.model:FindFirstChild("Gate")
	if not Gate then
		return
	end
	const Defeated = BossPresentationUiHelper.NumberAttribute(LocalPlayer, "BossesDefeated", 0)
	const Cleared = Defeated >= TargetBinding.bossId

	for _, Descendant: Instance in ipairs(Gate:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			Descendant.LocalTransparencyModifier = if Cleared then 1 else 0
		elseif Descendant:IsA("SurfaceGui") then
			Descendant.AlwaysOnTop = false
			if Descendant.Name == "DefeatLabel" then
				Descendant.ZOffset = 1
				const PanelPart = Descendant.Parent
				if PanelPart and PanelPart:IsA("BasePart") then
					Descendant.CanvasSize = Vector2.new(math.round(PanelPart.Size.Z), math.round(PanelPart.Size.Y))
				end
				const MessageLabel = Descendant:FindFirstChild("Message")
				if MessageLabel and MessageLabel:IsA("TextLabel") then
					MessageLabel.AnchorPoint = Vector2.new(0.5, 0.5)
					MessageLabel.Position = UDim2.fromScale(0.5, 0.42)
					MessageLabel.Size = UDim2.fromScale(0.8, 0.07)
				end
			end

			local OriginalEnabled = TargetBinding.surfaceEnabled[Descendant]
			if OriginalEnabled == nil then
				OriginalEnabled = Descendant.Enabled
				TargetBinding.surfaceEnabled[Descendant] = OriginalEnabled
			end
			const IsFrontBossGui = Descendant.Name == "DefeatLabel" or Descendant.Name == "BossHealthGui"
			const ShouldShow = if IsFrontBossGui then TargetBinding.bossId == Defeated + 1 else not Cleared
			Descendant.Enabled = OriginalEnabled and ShouldShow
		end
	end
end

-- Tables --
const BossPresentationHelper = {}

-- Functions --
-- ============================================================================
-- 1. BOSS MODEL BINDING & HEALTH/GATE RECONCILIATION
-- ============================================================================

--[=[
	Updates health bar fill, formatted HP copy, boss mesh visibility, and gate transparency for a boss binding.
	@param TargetBinding BossPresentationUiHelper.Binding -- Boss binding to refresh.
]=]
function BossPresentationHelper.UpdateBoss(TargetBinding: BossPresentationUiHelper.Binding)
	const Count = LocalPlayer:GetAttribute("BossesDefeated")
	const IsBossAlive = type(Count) ~= "number" or Count < TargetBinding.bossId
	const MaxHealth = math.max(BossPresentationUiHelper.NumberAttribute(TargetBinding.model, "MaxHealth", 10000), 1)
	const CurrentHealth = math.clamp(
		BossPresentationUiHelper.NumberAttribute(LocalPlayer, `Boss{TargetBinding.bossId}Health`, MaxHealth),
		0,
		MaxHealth
	)

	if TargetBinding.healthFill then
		TargetBinding.healthFill.Size = UDim2.fromScale(CurrentHealth / MaxHealth, 1)
	end
	if TargetBinding.healthText then
		TargetBinding.healthText.Text = NumberFormat(CurrentHealth) .. " / " .. NumberFormat(MaxHealth)
	end
	UpdateVisual(TargetBinding, IsBossAlive)
	UpdateGate(TargetBinding)
end

--[=[
	Releases and destroys an active boss binding by model reference.
	@param BossModel Model -- Bound boss model.
	@param Bindings { [Model]: BossPresentationUiHelper.Binding } -- Model-to-binding map.
	@param ById { [number]: BossPresentationUiHelper.Binding } -- BossId-to-binding map.
]=]
function BossPresentationHelper.ReleaseBinding(
	BossModel: Model,
	Bindings: { [Model]: BossPresentationUiHelper.Binding },
	ById: { [number]: BossPresentationUiHelper.Binding }
)
	const TargetBinding = Bindings[BossModel]
	if not TargetBinding then
		return
	end
	Bindings[BossModel] = nil
	if ById[TargetBinding.bossId] == TargetBinding then
		ById[TargetBinding.bossId] = nil
	end
	TargetBinding.janitor:Destroy()
end

--[=[
	Binds a Boss1..Boss4 model inside BossCourse, attaching health SurfaceGui and attribute listeners.
	@param BossModel Model -- Candidate boss model child of BossCourse.
	@param Bindings { [Model]: BossPresentationUiHelper.Binding } -- Model-to-binding map.
	@param ById { [number]: BossPresentationUiHelper.Binding } -- BossId-to-binding map.
	@param GetCourse () -> Model? -- Accessor returning the active BossCourse model.
]=]
function BossPresentationHelper.BindBoss(
	BossModel: Model,
	Bindings: { [Model]: BossPresentationUiHelper.Binding },
	ById: { [number]: BossPresentationUiHelper.Binding },
	GetCourse: () -> Model?
)
	if Bindings[BossModel] then
		return
	end
	local RawBossId = BossModel:GetAttribute("BossId")
	if typeof(RawBossId) ~= "number" then
		const Suffix = string.match(BossModel.Name, "^Boss(%d+)$")
		RawBossId = if Suffix then tonumber(Suffix) else nil
	end
	if typeof(RawBossId) ~= "number" or RawBossId < 1 or RawBossId > 4 or ById[RawBossId] then
		return
	end

	const BossId = RawBossId :: number
	const TargetBinding: BossPresentationUiHelper.Binding = {
		model = BossModel,
		bossId = BossId,
		janitor = Janitor.new(),
		healthGui = nil,
		healthFill = nil,
		healthText = nil,
		flash = nil,
		surfaceEnabled = {},
	}
	Bindings[BossModel] = TargetBinding
	ById[BossId] = TargetBinding

	const function ResolveChildren()
		if TargetBinding.healthGui and not TargetBinding.healthGui.Parent then
			TargetBinding.healthGui = nil
		end
		const Anchor = BossModel:FindFirstChild("HealthAnchor")
		if Anchor then
			const OldBillboard = Anchor:FindFirstChild("BossHealthGui")
			if OldBillboard then
				OldBillboard:Destroy()
			end
		end
		const Gate = BossModel:FindFirstChild("Gate")
		const Panel = if Gate then Gate:FindFirstChild("Panel2") else nil
		if Panel and Panel:IsA("BasePart") and not TargetBinding.healthGui then
			TargetBinding.healthGui = BossPresentationUiHelper.CreateHealthGui(TargetBinding, Panel)
		end
		BossPresentationHelper.UpdateBoss(TargetBinding)
	end

	local Queued = false
	const function QueueResolveChildren()
		if Queued then
			return
		end
		Queued = true
		task.defer(function()
			Queued = false
			const CurrentCourse = GetCourse()
			if Bindings[BossModel] == TargetBinding and CurrentCourse and BossModel:IsDescendantOf(CurrentCourse) then
				ResolveChildren()
			end
		end)
	end

	TargetBinding.janitor:Add(BossModel:GetAttributeChangedSignal("MaxHealth"):Connect(function()
		BossPresentationHelper.UpdateBoss(TargetBinding)
	end))
	TargetBinding.janitor:Add(LocalPlayer:GetAttributeChangedSignal(`Boss{BossId}Health`):Connect(function()
		BossPresentationHelper.UpdateBoss(TargetBinding)
	end))
	TargetBinding.janitor:Add(BossModel.DescendantAdded:Connect(QueueResolveChildren))
	TargetBinding.janitor:Add(BossModel.DescendantRemoving:Connect(QueueResolveChildren))
	TargetBinding.janitor:Add(BossModel.AncestryChanged:Connect(function()
		const CurrentCourse = GetCourse()
		if CurrentCourse == nil or not BossModel:IsDescendantOf(CurrentCourse) then
			BossPresentationHelper.ReleaseBinding(BossModel, Bindings, ById)
		end
	end))
	ResolveChildren()
end

return BossPresentationHelper
