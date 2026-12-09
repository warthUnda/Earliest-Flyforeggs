--!strict
--!native
--!optimize 2

-- Services --
const GamepadService = game:GetService("GamepadService") :: GamepadService
const GuiService = game:GetService("GuiService") :: GuiService
const StarterPlayer = game:GetService("StarterPlayer") :: StarterPlayer
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Configs --
const MODAL_ROOTS = table.freeze({
	WeaponsGui = "",
	GearShopGui = "",
	ShopGui = "",
	PetIndexGui = "",
	SettingsGui = "",
	DailyRewardsGui = "",
	CodeGui = "",
	GenericPopupGui = "",
	FuseMachineGui = "",
	StationBrowserGui = "Browser",
	StationOverviewGui = "Drawer",
})

export type MenuRecord = {
	gui: ScreenGui,
	root: GuiObject?,
	active: boolean,
	order: number,
}

export type MovementControls = {
	Enabled: boolean,
}

export type LegacyControls = {
	controlsEnabled: boolean,
	Enable: (self: LegacyControls, enabled: boolean?) -> (),
}

type PlayerModuleResult = {
	ControlModule: MovementControls?,
}

-- Tables --
const ControllerUiHelper = {
	MODAL_ROOTS = MODAL_ROOTS,
}

-- Local Functions --
const function IsDescendantVisible(PlayerGui: PlayerGui, Button: GuiObject): boolean
	local Ancestor: Instance? = Button
	while Ancestor and Ancestor ~= PlayerGui do
		if Ancestor:IsA("GuiObject") and not Ancestor.Visible then
			return false
		end
		if Ancestor:IsA("LayerCollector") and not Ancestor.Enabled then
			return false
		end
		Ancestor = Ancestor.Parent
	end
	return Ancestor == PlayerGui
end

-- Functions --

-- ============================================================================
-- 1. GAMEPAD CURSOR & MOVEMENT CONTROL HELPERS
-- ============================================================================

--[=[
	Returns true when the player's current PreferredInput is a gamepad.
	@return Boolean gamepad preference flag.
]=]
function ControllerUiHelper.isGamepadPreferred(): boolean
	const Preferred = UserInputService.PreferredInput
	return Preferred == Enum.PreferredInput.Gamepad or Preferred == Enum.PreferredInput.MicroGamepad
end

--[=[
	Finds the first visible interactive GuiButton in a modal menu and enables the virtual gamepad cursor on it.
	@param playerGui Owning PlayerGui.
	@param menu Target active MenuRecord.
]=]
function ControllerUiHelper.enableMenuCursor(playerGui: PlayerGui, menu: MenuRecord)
	local Anchor: GuiObject? = nil
	const Container: Instance = menu.root or menu.gui
	for _, Descendant: Instance in ipairs(Container:GetDescendants()) do
		if
			Descendant:IsA("GuiButton")
			and Descendant.Active
			and Descendant.Interactable
			and IsDescendantVisible(playerGui, Descendant)
		then
			Anchor = Descendant
			break
		end
	end
	GuiService.SelectedObject = nil
	GamepadService:EnableGamepadCursor(Anchor)
end

--[=[
	Reads and optionally mutates character movement controls across current or legacy PlayerModule shapes.
	@param movementControls Direct ControlModule record if available.
	@param legacyControls Legacy ControlModule object if available.
	@param nextEnabled Optional new enabled boolean.
	@return Previous enabled boolean or nil if PlayerModule has not loaded.
]=]
function ControllerUiHelper.setMovementEnabled(
	movementControls: MovementControls?,
	legacyControls: LegacyControls?,
	nextEnabled: boolean?
): boolean?
	if movementControls then
		const Previous = movementControls.Enabled
		if nextEnabled ~= nil then
			movementControls.Enabled = nextEnabled
		end
		return Previous
	elseif legacyControls then
		const Previous = legacyControls.controlsEnabled
		if nextEnabled ~= nil then
			legacyControls:Enable(nextEnabled)
		end
		return Previous
	end
	return nil
end

--[=[
	Asynchronously resolves StarterPlayer.PlayerModule movement controls without untyped require aliases.
	@param isStopped Query returning true after script teardown.
	@param onResolved Callback receiving resolved (MovementControls?, LegacyControls?).
]=]
function ControllerUiHelper.resolveMovementControls(
	isStopped: () -> boolean,
	onResolved: (controls: MovementControls?, legacy: LegacyControls?) -> ()
)
	task.defer(function()
		const Deadline = os.clock() + 20
		const ModuleInstance = StarterPlayer:WaitForChild("PlayerModule", 20)
		if not ModuleInstance or not ModuleInstance:IsA("ModuleScript") or isStopped() then
			return
		end

		const LoadedPlayerModule = require(ModuleInstance) :: PlayerModuleResult
		const Controls = LoadedPlayerModule.ControlModule
		local Legacy: LegacyControls? = nil
		if not Controls then
			const Remaining = math.max(0, Deadline - os.clock())
			const ChildModule = ModuleInstance:WaitForChild("ControlModule", Remaining)
			if ChildModule and ChildModule:IsA("ModuleScript") then
				Legacy = require(ChildModule) :: LegacyControls
			end
		end

		if not isStopped() then
			onResolved(Controls, Legacy)
		end
	end)
end

return ControllerUiHelper
