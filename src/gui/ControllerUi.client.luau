--!strict
--!native
--!optimize 2

-- Services --
const ContextActionService = game:GetService("ContextActionService") :: ContextActionService
const GamepadService = game:GetService("GamepadService") :: GamepadService
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ProximityPromptService = game:GetService("ProximityPromptService") :: ProximityPromptService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const PlayerGui = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const GuiObjects = script.Parent:WaitForChild("Objects") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const ControllerUiHelper = require(GuiObjects:WaitForChild("ControllerUiHelper"))

-- Configs --
type MenuRecord = ControllerUiHelper.MenuRecord
type MovementControls = ControllerUiHelper.MovementControls
type LegacyControls = ControllerUiHelper.LegacyControls

const MODAL_ROOTS = ControllerUiHelper.MODAL_ROOTS :: { [string]: string }
const AUTO_SELECT_BEFORE = GuiService.AutoSelectGuiEnabled

-- Variables --
local TopMenu: MenuRecord? = nil
local SerialCounter = 0
local IsStopped = false
local CursorBeforeMenus: boolean? = nil
local SavedPromptsEnabled: boolean? = nil
local ActiveMovementControls: MovementControls? = nil
local ActiveLegacyControls: LegacyControls? = nil
local MovementBeforeBlock: boolean? = nil

-- Tables --
const Cleanup = Janitor.new()
const Menus = {} :: { [ScreenGui]: MenuRecord }

GuiService.AutoSelectGuiEnabled = false

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

-- Local Functions --
const function SetMovement(NextEnabled: boolean?): boolean?
	return ControllerUiHelper.setMovementEnabled(ActiveMovementControls, ActiveLegacyControls, NextEnabled)
end

const function RefreshControllerState()
	if IsStopped then
		return
	end

	local NextTop: MenuRecord? = nil
	local IsBrowsingStations = false

	for _, Menu: MenuRecord in pairs(Menus) do
		const RootRequirement = MODAL_ROOTS[Menu.gui.Name]
		const IsMenuActive = Menu.gui.Enabled
			and (if RootRequirement == "" then true else Menu.root ~= nil and Menu.root.Visible)
		if IsMenuActive and not Menu.active then
			SerialCounter += 1
			Menu.order = SerialCounter
		end
		Menu.active = IsMenuActive
		IsBrowsingStations = IsBrowsingStations or (IsMenuActive and Menu.gui.Name == "StationBrowserGui")

		if
			IsMenuActive
			and (
				not NextTop
				or Menu.gui.DisplayOrder > NextTop.gui.DisplayOrder
				or (Menu.gui.DisplayOrder == NextTop.gui.DisplayOrder and Menu.order > NextTop.order)
			)
		then
			NextTop = Menu
		end
	end

	const TopChanged = NextTop ~= TopMenu
	TopMenu = NextTop

	const IsLoading = PlayerGui:GetAttribute("LoadingUiActive") == true
	const IsMovementBlocked = IsLoading or IsBrowsingStations
	if IsMovementBlocked and MovementBeforeBlock == nil then
		MovementBeforeBlock = SetMovement(false)
	elseif not IsMovementBlocked and MovementBeforeBlock ~= nil then
		SetMovement(MovementBeforeBlock)
		MovementBeforeBlock = nil
	end

	PlayerGui:SetAttribute("ControllerUiActive", TopMenu ~= nil or IsLoading)

	const PromptsBlocked = TopMenu ~= nil or IsLoading or GuiService.MenuIsOpen
	if PromptsBlocked and SavedPromptsEnabled == nil then
		SavedPromptsEnabled = ProximityPromptService.Enabled
		ProximityPromptService.Enabled = false
	elseif not PromptsBlocked and SavedPromptsEnabled ~= nil then
		ProximityPromptService.Enabled = SavedPromptsEnabled
		SavedPromptsEnabled = nil
	end

	if TopMenu and ControllerUiHelper.isGamepadPreferred() and not GuiService.MenuIsOpen then
		if CursorBeforeMenus == nil then
			CursorBeforeMenus = GamepadService.GamepadCursorEnabled
		end
		if TopChanged or not GamepadService.GamepadCursorEnabled then
			ControllerUiHelper.enableMenuCursor(PlayerGui, TopMenu)
		end
	elseif not TopMenu and CursorBeforeMenus ~= nil and not GuiService.MenuIsOpen then
		if CursorBeforeMenus and ControllerUiHelper.isGamepadPreferred() then
			GamepadService:EnableGamepadCursor(nil)
		elseif not CursorBeforeMenus then
			GamepadService:DisableGamepadCursor()
		end
		CursorBeforeMenus = nil
	end
end

const function BindModalScreen(Candidate: Instance)
	if IsStopped or not Candidate:IsA("ScreenGui") or MODAL_ROOTS[Candidate.Name] == nil or Menus[Candidate] then
		return
	end

	const Owner = Janitor.new()
	Cleanup:Add(Owner, "Destroy", Candidate)
	const Menu: MenuRecord = {
		gui = Candidate,
		root = nil,
		active = false,
		order = 0,
	}
	Menus[Candidate] = Menu
	const RootName = MODAL_ROOTS[Candidate.Name]

	const function ResolveModalRoot()
		if IsStopped or not Menus[Candidate] then
			return
		end
		Owner:Remove("RootVisible")
		const FoundRoot = if RootName ~= "" then Candidate:FindFirstChild(RootName, true) else nil
		Menu.root = if FoundRoot and FoundRoot:IsA("GuiObject") then FoundRoot else nil
		if Menu.root then
			Owner:Add(
				Menu.root:GetPropertyChangedSignal("Visible"):Connect(RefreshControllerState),
				"Disconnect",
				"RootVisible"
			)
		end
		RefreshControllerState()
	end

	Owner:Add(Candidate:GetPropertyChangedSignal("Enabled"):Connect(RefreshControllerState))
	Owner:Add(Candidate:GetPropertyChangedSignal("DisplayOrder"):Connect(RefreshControllerState))
	Owner:Add(Candidate.DescendantAdded:Connect(function(Child: Instance)
		if Child.Name == RootName or Child.Name == "ControllerBack" then
			ResolveModalRoot()
		end
	end))
	Owner:Add(Candidate.DescendantRemoving:Connect(function(Child: Instance)
		if Child == Menu.root then
			task.defer(ResolveModalRoot)
		end
	end))
	Owner:Add(Candidate.AncestryChanged:Connect(function()
		if Candidate.Parent ~= PlayerGui then
			Menus[Candidate] = nil
			Cleanup:Remove(Candidate)
			RefreshControllerState()
		end
	end))
	ResolveModalRoot()
end

-- Functions --

-- ============================================================================
-- 1. CONTROLLER CURSOR & MENU BACK ORCHESTRATION
-- ============================================================================

ControllerUiHelper.resolveMovementControls(
	function(): boolean
		return IsStopped
	end,
	function(Controls: MovementControls?, Legacy: LegacyControls?)
		ActiveMovementControls = Controls
		ActiveLegacyControls = Legacy
		RefreshControllerState()
	end
)

for _, ExistingGui: Instance in ipairs(PlayerGui:GetChildren()) do
	BindModalScreen(ExistingGui)
end
Cleanup:Add(PlayerGui.ChildAdded:Connect(BindModalScreen))
Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	if not ControllerUiHelper.isGamepadPreferred() and GamepadService.GamepadCursorEnabled then
		GamepadService:DisableGamepadCursor()
	end
	RefreshControllerState()
end))
Cleanup:Add(GuiService.MenuOpened:Connect(RefreshControllerState))
Cleanup:Add(GuiService.MenuClosed:Connect(RefreshControllerState))
Cleanup:Add(PlayerGui:GetAttributeChangedSignal("LoadingUiActive"):Connect(RefreshControllerState))

ContextActionService:BindActionAtPriority(
	"ControllerCursor",
	function(_: string, InputState: Enum.UserInputState): Enum.ContextActionResult
		if GuiService.MenuIsOpen then
			return Enum.ContextActionResult.Pass
		end
		if PlayerGui:GetAttribute("LoadingUiActive") == true then
			return Enum.ContextActionResult.Sink
		end
		if InputState == Enum.UserInputState.Begin then
			if GamepadService.GamepadCursorEnabled then
				GamepadService:DisableGamepadCursor()
			elseif TopMenu then
				ControllerUiHelper.enableMenuCursor(PlayerGui, TopMenu)
			else
				GuiService.SelectedObject = nil
				GamepadService:EnableGamepadCursor(nil)
			end
		end
		return Enum.ContextActionResult.Sink
	end,
	false,
	2500,
	Enum.KeyCode.ButtonSelect
)

ContextActionService:BindActionAtPriority(
	"ControllerMenuBack",
	function(_: string, InputState: Enum.UserInputState): Enum.ContextActionResult
		if GuiService.MenuIsOpen then
			return Enum.ContextActionResult.Pass
		end
		if PlayerGui:GetAttribute("LoadingUiActive") == true then
			return Enum.ContextActionResult.Sink
		end
		if TopMenu then
			if InputState == Enum.UserInputState.Begin then
				const BackEvent = TopMenu.gui:FindFirstChild("ControllerBack")
				if BackEvent and BackEvent:IsA("BindableEvent") then
					BackEvent:Fire()
				end
			end
			return Enum.ContextActionResult.Sink
		end
		if GamepadService.GamepadCursorEnabled then
			if InputState == Enum.UserInputState.Begin then
				GamepadService:DisableGamepadCursor()
			end
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end,
	false,
	2500,
	Enum.KeyCode.ButtonB
)

Cleanup:Add(function()
	IsStopped = true
	if MovementBeforeBlock ~= nil then
		SetMovement(MovementBeforeBlock)
		MovementBeforeBlock = nil
	end
	ContextActionService:UnbindAction("ControllerMenuBack")
	ContextActionService:UnbindAction("ControllerCursor")
	PlayerGui:SetAttribute("ControllerUiActive", false)
	if SavedPromptsEnabled ~= nil then
		ProximityPromptService.Enabled = SavedPromptsEnabled
	end
	if not GuiService.MenuIsOpen then
		if CursorBeforeMenus and ControllerUiHelper.isGamepadPreferred() then
			GamepadService:EnableGamepadCursor(nil)
		elseif CursorBeforeMenus == false then
			GamepadService:DisableGamepadCursor()
		end
	end
	GuiService.AutoSelectGuiEnabled = AUTO_SELECT_BEFORE
end, true)
