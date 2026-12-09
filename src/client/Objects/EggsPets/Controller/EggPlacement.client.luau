--!strict
--!native
--!optimize 2

-- Services --
const GamepadService = game:GetService("GamepadService") :: GamepadService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const EggsPetsNetwork = require(ReplicatedStorage.Shared.Utilities.Network.Controller.EggsPetsNetwork)
const InputEntry = require(ReplicatedStorage.Shared.Utilities.EggsPets.InputEntry)
const EggPlacementPreviewHelper = require(script.Parent.EggPlacementPreviewHelper)
const EggPlacementPromptHelper = require(script.Parent.EggPlacementPromptHelper)

-- Variables --
local IsStopped = false :: boolean
local ActivePreview: EggPlacementPreviewHelper.PlacementPreview? = nil

-- Tables --
const Cleanup = Janitor.new()

-- Local Functions --
const function ClearPreview()
	Cleanup:Remove("previewRender")
	Cleanup:Remove("placedObserver")
	Cleanup:Remove("carriedReady")
	if ActivePreview then
		ActivePreview.Model:Destroy()
		ActivePreview = nil
	end
end

const function StepPreview()
	if ActivePreview then
		EggPlacementPreviewHelper.RenderPreview(Cleanup, LocalPlayer, PlayerGui, ActivePreview)
	end
end

const function RefreshPreview()
	Cleanup:Remove("carriedReady")
	const Character = LocalPlayer.Character
	const CarriedEgg = Character and Character:FindFirstChild("CarriedEgg")
	const CanShowPreview = not IsStopped
		and LocalPlayer:GetAttribute("NestCaptureState") == "Carrying"
		and UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
		and CarriedEgg ~= nil
		and CarriedEgg:IsA("Model")

	if not CanShowPreview then
		ClearPreview()
		return
	end

	const SourceModel = CarriedEgg :: Model
	if not SourceModel.PrimaryPart then
		ClearPreview()
		Cleanup:Add(
			SourceModel:GetPropertyChangedSignal("PrimaryPart"):Connect(RefreshPreview),
			"Disconnect",
			"carriedReady"
		)
		return
	end

	if ActivePreview and ActivePreview.Source == SourceModel then
		return
	end

	ClearPreview()
	ActivePreview = EggPlacementPreviewHelper.BuildPreview(SourceModel)
	Cleanup:Add(RunService.PreRender:Connect(StepPreview), "Disconnect", "previewRender")
	StepPreview()
end

const function BindCharacterDescendant(Candidate: Instance)
	EggPlacementPromptHelper.BindPrompt(Candidate, PlayerGui, IsStopped)
end

const function WatchCharacter(Character: Model?)
	Cleanup:Remove("characterObserver")
	Cleanup:Remove("carriedAdded")
	Cleanup:Remove("carriedRemoved")
	ClearPreview()
	EggPlacementPromptHelper.ReleaseAll(true)

	if IsStopped or not Character then
		return
	end

	for _, Descendant: Instance in ipairs(Character:GetDescendants()) do
		BindCharacterDescendant(Descendant)
	end
	Cleanup:Add(Character.DescendantAdded:Connect(BindCharacterDescendant), "Disconnect", "characterObserver")
	Cleanup:Add(Character.ChildAdded:Connect(RefreshPreview), "Disconnect", "carriedAdded")
	Cleanup:Add(Character.ChildRemoved:Connect(RefreshPreview), "Disconnect", "carriedRemoved")
	RefreshPreview()
end

const function RefreshPrompts()
	EggPlacementPromptHelper.UpdateAll(PlayerGui, IsStopped)
end

const function SubmitCarriedPlacement(Patch: BasePart?, Point: Vector3?, CustomCheck: (() -> (boolean, string?))?)
	const Character = LocalPlayer.Character
	const CarriedEgg = Character and Character:FindFirstChild("CarriedEgg")
	const EggModel = if CarriedEgg and CarriedEgg:IsA("Model") then CarriedEgg else nil
	const RarityAttr = if EggModel then EggModel:GetAttribute("EggRarity") else nil
	const ZoneAttr = if EggModel then EggModel:GetAttribute("EggNumber") else nil
	const MutationAttr = if EggModel then EggModel:GetAttribute("Mutation") else nil

	InputEntry.SubmitEggPlacement({
		player = LocalPlayer,
		carriedEgg = EggModel,
		isCarrying = LocalPlayer:GetAttribute("NestCaptureState") == "Carrying",
		patch = Patch,
		point = Point,
		rarity = if type(RarityAttr) == "string" then RarityAttr else nil,
		zone = if type(ZoneAttr) == "number" then ZoneAttr else nil,
		mutation = if type(MutationAttr) == "string" then MutationAttr else nil,
		customCheck = CustomCheck,
	})
end

const function PlaceAtScreenPosition(ScreenPosition: Vector2, WasProcessed: boolean)
	if IsStopped or WasProcessed or LocalPlayer:GetAttribute("NestCaptureState") ~= "Carrying" then
		return
	end
	const HitResult = EggPlacementPreviewHelper.PlacementHit(LocalPlayer, PlayerGui, ScreenPosition)
	if HitResult and HitResult.Instance:IsA("BasePart") then
		SubmitCarriedPlacement(HitResult.Instance, HitResult.Position, nil)
	end
end

-- Functions --
-- ============================================================================
-- 1. CHARACTER, INPUT, AND PLACEMENT LIFECYCLE
-- ============================================================================

Cleanup:Add(function()
	IsStopped = true
	ClearPreview()
	EggPlacementPromptHelper.ReleaseAll(true)
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

Cleanup:Add(LocalPlayer.CharacterAdded:Connect(function(NewCharacter: Model)
	if not IsStopped then
		WatchCharacter(NewCharacter)
	end
end))
Cleanup:Add(LocalPlayer.CharacterRemoving:Connect(function()
	if not IsStopped then
		WatchCharacter(nil)
	end
end))
if LocalPlayer.Character then
	WatchCharacter(LocalPlayer.Character)
end

Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	RefreshPrompts()
	RefreshPreview()
end))
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("NestCaptureState"):Connect(RefreshPreview))
Cleanup:Add(PlayerGui:GetAttributeChangedSignal("ControllerUiActive"):Connect(RefreshPrompts))
Cleanup:Add(GamepadService:GetPropertyChangedSignal("GamepadCursorEnabled"):Connect(RefreshPrompts))

Cleanup:Add(InputEntry.OnEffectsTriggered(function(Payload: InputEntry.PlacementEffectPayload)
	if not IsStopped and Payload.player == LocalPlayer then
		EggsPetsNetwork.packets.PlaceCarriedEgg.send(Payload.point)
	end
end), true)

Cleanup:Add(UserInputService.InputBegan:Connect(function(Input: InputObject, WasProcessed: boolean)
	if Input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	if not WasProcessed and ActivePreview then
		StepPreview()
		if ActivePreview.Valid and ActivePreview.Point then
			const HitResult = EggPlacementPreviewHelper.PlacementHit(LocalPlayer, PlayerGui, UserInputService:GetMouseLocation())
			const TargetPatch = if HitResult and HitResult.Instance:IsA("BasePart") then HitResult.Instance else nil
			SubmitCarriedPlacement(TargetPatch, ActivePreview.Point, function(): (boolean, string?)
				return ActivePreview ~= nil and ActivePreview.Valid, if ActivePreview and ActivePreview.Valid then nil else "InvalidPreview"
			end)
		end
		return
	end
	PlaceAtScreenPosition(UserInputService:GetMouseLocation(), WasProcessed)
end))
Cleanup:Add(UserInputService.TouchTapInWorld:Connect(PlaceAtScreenPosition))
