--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const SystemsConfigs = require(ReplicatedStorage.Shared.SystemsConfigs)
const BossPresentationHelper = require(script.Parent.BossPresentationHelper)
const BossPresentationUiHelper = require(script.Parent.BossPresentationUiHelper)

-- Configs --
const BOSSES_ENABLED = SystemsConfigs.CourseLayout.BossesEnabled
if not BOSSES_ENABLED then
	return
end

const COURSE_NAME = "BossCourse"
const OWNER_ATTRIBUTE = "SetupOwner"
const OWNER_VALUE = "FlyForeverBossPrototype"
const PROTOTYPE_VERSION = 1

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Variables --
local OwnerAlive = true
local ActiveCourse: Model? = nil
local CourseJanitor: any = nil
local CharacterJanitor: any = nil
local ImpactText: TextLabel? = nil
local ImpactGeneration = 0

-- Tables --
const Cleanup = Janitor.new()
const Bindings = {} :: { [Model]: BossPresentationUiHelper.Binding }
const ById = {} :: { [number]: BossPresentationUiHelper.Binding }

-- Local Functions --
const function GetActiveCourse(): Model?
	return ActiveCourse
end

const function ClearCharacterUi()
	if CharacterJanitor then
		CharacterJanitor:Destroy()
		CharacterJanitor = nil
	end
	ImpactText = nil
	ImpactGeneration += 1
end

const function CreateCharacterUi(Character: Model)
	ClearCharacterUi()
	const GuiParent = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	if not OwnerAlive or LocalPlayer.Character ~= Character then
		return
	end
	const Scope = Janitor.new()
	const Gui, Text = BossPresentationUiHelper.CreateImpactGui(GuiParent)
	Scope:Add(Gui, "Destroy")
	Scope:LinkToInstance(Character)
	ImpactText = Text
	CharacterJanitor = Scope
end

const function RefreshAllBosses()
	for _, TargetBinding: BossPresentationUiHelper.Binding in pairs(Bindings) do
		BossPresentationHelper.UpdateBoss(TargetBinding)
	end
end

const function ReadHitProjection()
	const BossId = BossPresentationUiHelper.NumberAttribute(LocalPlayer, "BossHitId", 0)
	const OutcomeValue = LocalPlayer:GetAttribute("BossHitOutcome")
	const Outcome = if typeof(OutcomeValue) == "string" then OutcomeValue else "gate"
	const Damage = BossPresentationUiHelper.NumberAttribute(LocalPlayer, "BossHitDamage", 0)

	BossPresentationUiHelper.ShowImpact(ImpactText, BossId, Outcome, Damage, function(): number
		ImpactGeneration += 1
		return ImpactGeneration
	end, function(): number
		return ImpactGeneration
	end)

	if BossId > 0 then
		BossPresentationUiHelper.FlashBoss(ById[BossId], Outcome)
	end
end

const function StopCourse()
	const Scope = CourseJanitor
	CourseJanitor = nil
	if Scope then
		Scope:Destroy()
	end
	const BoundModels = {} :: { Model }
	for BoundModel: Model in pairs(Bindings) do
		table.insert(BoundModels, BoundModel)
	end
	for _, BoundModel: Model in ipairs(BoundModels) do
		BossPresentationHelper.ReleaseBinding(BoundModel, Bindings, ById)
	end
	ActiveCourse = nil
end

const function StartCourse(CourseRoot: Model)
	if
		not OwnerAlive
		or CourseRoot:GetAttribute(OWNER_ATTRIBUTE) ~= OWNER_VALUE
		or CourseRoot:GetAttribute("PrototypeVersion") ~= PROTOTYPE_VERSION
	then
		return
	end
	StopCourse()
	ActiveCourse = CourseRoot
	const Scope = Janitor.new()
	CourseJanitor = Scope
	Scope:LinkToInstance(CourseRoot)

	for _, Child: Instance in ipairs(CourseRoot:GetChildren()) do
		if Child:IsA("Model") then
			BossPresentationHelper.BindBoss(Child, Bindings, ById, GetActiveCourse)
		end
	end
	Scope:Add(CourseRoot.ChildAdded:Connect(function(Child: Instance)
		if Child:IsA("Model") then
			BossPresentationHelper.BindBoss(Child, Bindings, ById, GetActiveCourse)
		end
	end))
	Scope:Add(CourseRoot.ChildRemoved:Connect(function(Child: Instance)
		if Child:IsA("Model") then
			BossPresentationHelper.ReleaseBinding(Child, Bindings, ById)
		end
	end))
	Scope:Add(CourseRoot.AncestryChanged:Connect(function()
		if not CourseRoot:IsDescendantOf(Workspace) then
			StopCourse()
		end
	end))
end

-- ============================================================================
-- 1. BOSS COURSE DISCOVERY & PLAYER ATTRIBUTE PROJECTIONS
-- ============================================================================

Cleanup:Add(function()
	OwnerAlive = false
	StopCourse()
	ClearCharacterUi()
end, true)

Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("BossesDefeated"):Connect(RefreshAllBosses))
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("BossHitSerial"):Connect(ReadHitProjection))
Cleanup:Add(LocalPlayer.CharacterAdded:Connect(CreateCharacterUi))
Cleanup:Add(LocalPlayer.CharacterRemoving:Connect(ClearCharacterUi))

Cleanup:Add(
	task.spawn(function()
		const CourseRoot = Workspace:WaitForChild(COURSE_NAME, 60)
		if CourseRoot and CourseRoot:IsA("Model") then
			StartCourse(CourseRoot)
		end
	end),
	true
)

if LocalPlayer.Character then
	CreateCharacterUi(LocalPlayer.Character)
end

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)
