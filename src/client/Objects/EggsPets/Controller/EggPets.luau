--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const PetLabelStyle = require(ReplicatedStorage.Shared.Utilities.UI.Core.PetLabelStyle)
const FlightCompanion = require(script.Parent.Parent.Parent.Flight.Controller.FlightCompanion)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsWarmupHelper = require(script.Parent.EggPetsWarmupHelper)
const EggPetsGreetingHelper = require(script.Parent.EggPetsGreetingHelper)
const EggPetsRenderHelper = require(script.Parent.EggPetsRenderHelper)

-- Configs --
const RENDER_STEP_NAME = "EggPetVisuals"

-- Tables --
const EggPets = {}

-- Local Functions --
const function CleanupAllVisualState(HoverGui: ScreenGui)
	EggPetsStateHelper.Stopped = true

	for _, Connection in EggPetsStateHelper.PenConnections do
		Connection:Disconnect()
	end
	table.clear(EggPetsStateHelper.PenConnections)

	for EggModel, Egg in EggPetsStateHelper.Eggs do
		EggPetsWarmupHelper.ClearPreparation(Egg)
		EggPetsStateHelper.HatchAudioController.clearShake(Egg.audio)
		for HiddenPart, SavedModifier in Egg.hiddenParts do
			if HiddenPart.Parent then
				HiddenPart.LocalTransparencyModifier = SavedModifier
			end
		end
		if EggModel:IsDescendantOf(Workspace) then
			EggModel:ScaleTo(Egg.sourceScale)
			EggModel:PivotTo(Egg.sourceFrame)
		end
		Egg.countdown:Destroy()
		if Egg.shell then
			Egg.shell:Destroy()
		end
		if Egg.flash then
			Egg.flash:Destroy()
		end
	end

	for _, Pet in EggPetsStateHelper.Pets do
		EggPetsGreetingHelper.ClearHeldPose(Pet)
		FlightCompanion.forget(Pet.model)
		Pet.model:Destroy()
	end

	EggPetsStateHelper.HatchAudioController.destroy()
	table.clear(EggPetsStateHelper.Eggs)
	table.clear(EggPetsStateHelper.Pets)
	table.clear(EggPetsStateHelper.Companions)
	table.clear(EggPetsStateHelper.Affectionate)
	table.clear(EggPetsStateHelper.NextAffection)
	table.clear(EggPetsStateHelper.CompletedHatches)

	for _, CompileThread in EggPetsStateHelper.Compiling do
		if coroutine.status(CompileThread) == "suspended" then
			task.cancel(CompileThread)
		end
	end
	table.clear(EggPetsStateHelper.Compiling)
	table.clear(EggPetsStateHelper.FailedCompilations)
	table.clear(EggPetsStateHelper.Compiled)

	HoverGui:Destroy()
	EggPetsStateHelper.WeightLabel:Destroy()
end

const function WatchPlayerInventory(Lifetime: any, OwnerPlayer: Player)
	if EggPetsStateHelper.Stopped or OwnerPlayer.Parent ~= Players then
		return
	end

	const PlayerSession = Janitor.new()
	Lifetime:Add(PlayerSession, "Destroy", OwnerPlayer)

	const function BindInventoryFolder()
		if EggPetsStateHelper.Stopped or OwnerPlayer.Parent ~= Players then
			return
		end
		PlayerSession:Remove("Inventory")
		const InventoryFolder = OwnerPlayer:FindFirstChild("PetInventory")
		if not InventoryFolder then
			return
		end
		PlayerSession:Add(
			InventoryFolder.ChildRemoved:Connect(function(RemovedRecord: Instance)
				if InventoryFolder.Parent == OwnerPlayer then
					EggPetsStateHelper.CompletedHatches[EggPetsStateHelper.PetKey(RemovedRecord)] = nil
				end
			end),
			"Disconnect",
			"Inventory"
		)
	end

	const function OnOwnerChildChanged(Child: Instance)
		if Child.Name == "PetInventory" then
			BindInventoryFolder()
		end
	end

	PlayerSession:Add(OwnerPlayer.ChildAdded:Connect(OnOwnerChildChanged))
	PlayerSession:Add(OwnerPlayer.ChildRemoved:Connect(OnOwnerChildChanged))
	BindInventoryFolder()
end

-- Functions --
-- ============================================================================
-- 1. PUBLIC LIFECYCLE & INVENTORY READINESS API
-- ============================================================================

--[=[
	Checks whether a replicated pet record has finished hatching/returning and is ready for inventory UI display.

	@param Record Replicated `PetInventory` child record.
	@return True when inventory UI may present the pet as settled.
]=]
function EggPets.inventoryReady(Record: Instance): boolean
	return EggPetsStateHelper.IsInventoryReady(Record)
end

--[=[
	Starts the client egg growth, hatch warmup/reveal, station roaming, companion, and weight hover controller.

	@return Idempotent stop closure that unbinds RenderStep and restores/destroys all visual instances.
]=]
function EggPets.start(): () -> ()
	if EggPetsStateHelper.Started then
		return EggPetsStateHelper.StopCallback :: () -> ()
	end
	EggPetsStateHelper.Started = true

	const Lifetime = Janitor.new()
	const HoverGui = Instance.new("ScreenGui")
	Lifetime:Add(function()
		CleanupAllVisualState(HoverGui)
	end, true)

	const StopFunction = function()
		if EggPetsStateHelper.Stopped then
			return
		end
		EggPetsStateHelper.Stopped = true
		Lifetime:Destroy()
	end
	EggPetsStateHelper.StopCallback = StopFunction

	script.Destroying:Connect(StopFunction)
	if EggPetsStateHelper.Stopped then
		return StopFunction
	end

	HoverGui.Name = "PetWeightHover"
	HoverGui.IgnoreGuiInset = true
	HoverGui.ResetOnSpawn = false
	HoverGui.DisplayOrder = 30

	const WeightLabel = EggPetsStateHelper.WeightLabel
	WeightLabel.Name = "Weight"
	WeightLabel.BackgroundTransparency = 1
	WeightLabel.Size = UDim2.fromOffset(0, 0)
	WeightLabel.AutomaticSize = Enum.AutomaticSize.XY
	WeightLabel.TextSize = 40
	WeightLabel.Visible = false
	PetLabelStyle.name(WeightLabel)
	const WeightStroke = WeightLabel:FindFirstChildWhichIsA("UIStroke") :: UIStroke
	WeightStroke.Thickness = 3
	WeightLabel.Parent = HoverGui

	const PlayerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	if EggPetsStateHelper.Stopped then
		return StopFunction
	end
	HoverGui.Parent = PlayerGui

	Lifetime:Add(UserInputService.TouchTapInWorld:Connect(function(TapPosition: Vector2, WasProcessed: boolean)
		EggPetsStateHelper.TouchWeight = if WasProcessed
			then nil
			else { position = TapPosition, expires = os.clock() + 3 }
	end))
	Lifetime:Add(UserInputService.WindowFocusReleased:Connect(function()
		EggPetsStateHelper.TouchWeight = nil
	end))
	Lifetime:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		EggPetsStateHelper.TouchWeight = nil
	end))

	Lifetime:Add(Players.PlayerAdded:Connect(function(JoiningPlayer: Player)
		WatchPlayerInventory(Lifetime, JoiningPlayer)
	end))
	for _, ExistingPlayer: Player in ipairs(Players:GetPlayers()) do
		WatchPlayerInventory(Lifetime, ExistingPlayer)
	end

	Lifetime:Add(
		Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
			if EggPetsStateHelper.Stopped then
				return
			end
			EggPetsStateHelper.Affectionate[LeavingPlayer.UserId] = nil
			EggPetsStateHelper.NextAffection[LeavingPlayer.UserId] = nil
			Lifetime:Remove(LeavingPlayer)

			const KeyPrefix = tostring(LeavingPlayer.UserId) .. "_"
			for CompletedKey in EggPetsStateHelper.CompletedHatches do
				if string.sub(CompletedKey, 1, #KeyPrefix) == KeyPrefix then
					EggPetsStateHelper.CompletedHatches[CompletedKey] = nil
				end
			end
		end),
		"Disconnect"
	)

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Last.Value + 2, EggPetsRenderHelper.StepRenderFrame)
	Lifetime:Add(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end, true)

	return StopFunction
end

return EggPets
