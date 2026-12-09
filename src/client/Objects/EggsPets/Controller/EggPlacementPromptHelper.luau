--!strict
--!native
--!optimize 2

-- Services --
const GamepadService = game:GetService("GamepadService") :: GamepadService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Configs --
type PromptBinding = {
	Enabled: boolean,
	Style: Enum.ProximityPromptStyle,
	Connections: { RBXScriptConnection },
}

-- Tables --
const BoundPrompts = {} :: { [ProximityPrompt]: PromptBinding }
const EggPlacementPromptHelper = {}

-- Functions --
-- ============================================================================
-- 1. PLACE-CARRIED-EGG GAMEPAD PROMPT MANAGEMENT
-- ============================================================================

--[=[
	Releases a bound `PlaceCarriedEgg` `ProximityPrompt` and optionally restores its server style/availability.

	@param PromptInstance The `ProximityPrompt` to release.
	@param ShouldRestore Whether to restore original style and `PlacementAvailable`-gated enabled state.
]=]
function EggPlacementPromptHelper.ReleasePrompt(PromptInstance: ProximityPrompt, ShouldRestore: boolean)
	const ExistingBinding = BoundPrompts[PromptInstance]
	if not ExistingBinding then
		return
	end

	BoundPrompts[PromptInstance] = nil
	for _, Connection: RBXScriptConnection in ipairs(ExistingBinding.Connections) do
		Connection:Disconnect()
	end

	if ShouldRestore and PromptInstance.Parent then
		PromptInstance.Enabled = false
		PromptInstance.Style = ExistingBinding.Style
		PromptInstance.Enabled = ExistingBinding.Enabled and PromptInstance:GetAttribute("PlacementAvailable") == true
	end
end

--[=[
	Releases all tracked `PlaceCarriedEgg` prompts across the local character.

	@param ShouldRestore Whether to restore original prompt properties.
]=]
function EggPlacementPromptHelper.ReleaseAll(ShouldRestore: boolean)
	for PromptInstance in BoundPrompts do
		EggPlacementPromptHelper.ReleasePrompt(PromptInstance, ShouldRestore)
	end
end

--[=[
	Synchronizes a single `PlaceCarriedEgg` prompt's `Style` and `Enabled` state for the active input mode.

	@param PromptInstance The bound `ProximityPrompt`.
	@param PlayerGui Local `PlayerGui` checked for `ControllerUiActive`.
	@param IsStopped True when the placement controller has shut down.
]=]
function EggPlacementPromptHelper.UpdatePrompt(PromptInstance: ProximityPrompt, PlayerGui: Instance, IsStopped: boolean)
	if IsStopped or not BoundPrompts[PromptInstance] then
		return
	end

	const Preferred = UserInputService.PreferredInput
	const IsGamepad = Preferred == Enum.PreferredInput.Gamepad or Preferred == Enum.PreferredInput.MicroGamepad

	-- Disable prior to switching Style so keyboard fallback UI never flashes on mouse/touch.
	PromptInstance.Enabled = false
	PromptInstance.Style = if IsGamepad then Enum.ProximityPromptStyle.Default else Enum.ProximityPromptStyle.Custom
	PromptInstance.Enabled = IsGamepad
		and PlayerGui:GetAttribute("ControllerUiActive") ~= true
		and not GamepadService.GamepadCursorEnabled
		and PromptInstance:GetAttribute("PlacementAvailable") == true
end

--[=[
	Refreshes all currently bound `PlaceCarriedEgg` prompts.

	@param PlayerGui Local `PlayerGui`.
	@param IsStopped True when the placement controller has shut down.
]=]
function EggPlacementPromptHelper.UpdateAll(PlayerGui: Instance, IsStopped: boolean)
	for PromptInstance in BoundPrompts do
		EggPlacementPromptHelper.UpdatePrompt(PromptInstance, PlayerGui, IsStopped)
	end
end

--[=[
	Binds a newly discovered `PlaceCarriedEgg` `ProximityPrompt` on the local character.

	@param Candidate Candidate descendant `Instance`.
	@param PlayerGui Local `PlayerGui`.
	@param IsStopped True when the placement controller has shut down.
]=]
function EggPlacementPromptHelper.BindPrompt(Candidate: Instance, PlayerGui: Instance, IsStopped: boolean)
	if
		IsStopped
		or not Candidate:IsA("ProximityPrompt")
		or Candidate.Name ~= "PlaceCarriedEgg"
		or BoundPrompts[Candidate]
	then
		return
	end

	const NewBinding: PromptBinding = {
		Enabled = Candidate.Enabled,
		Style = Candidate.Style,
		Connections = {},
	}
	BoundPrompts[Candidate] = NewBinding
	EggPlacementPromptHelper.UpdatePrompt(Candidate, PlayerGui, IsStopped)

	table.insert(
		NewBinding.Connections,
		Candidate:GetAttributeChangedSignal("PlacementAvailable"):Connect(function()
			if BoundPrompts[Candidate] == NewBinding then
				EggPlacementPromptHelper.UpdatePrompt(Candidate, PlayerGui, IsStopped)
			end
		end)
	)
	table.insert(
		NewBinding.Connections,
		Candidate.Destroying:Once(function()
			EggPlacementPromptHelper.ReleasePrompt(Candidate, false)
		end)
	)
end

return EggPlacementPromptHelper
