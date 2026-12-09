--!strict
--!native
--!optimize 2

-- Services --
const GamepadService = game:GetService("GamepadService") :: GamepadService
const GuiService = game:GetService("GuiService") :: GuiService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const PlayerSettingsMediaHelper = require(script.Parent:WaitForChild("PlayerSettingsMediaHelper"))
const PlayerSettingsRowStyleHelper = require(script.Parent:WaitForChild("PlayerSettingsRowStyleHelper"))

-- Configs --
type SettingsAtoms = PlayerSettingsMediaHelper.SettingsAtoms

const TOGGLE_ROWS = table.freeze({
	{ RowName = "OtherPetsRow", Key = "otherPets" },
	{ RowName = "OwnPetsRow", Key = "ownPets" },
})

-- Tables --
const PlayerSettingsScreenHelper = {}

-- Local Functions --
const function ReadAtom(State: SettingsAtoms, Key: string): any
	if Key == "music" then
		return State.music
	elseif Key == "sfx" then
		return State.sfx
	elseif Key == "ownPets" then
		return State.ownPets
	end
	return State.otherPets
end

const function BindSliderRow(
	Gui: ScreenGui,
	Panel: GuiObject,
	Owned: any,
	State: SettingsAtoms,
	RowName: string,
	Key: string,
	SetSetting: (Key: string, Value: any) -> (),
	Flush: () -> ()
)
	const Row = Panel:FindFirstChild(RowName) :: GuiObject
	const Track = Row:FindFirstChild("Track") :: GuiButton
	const Thumb = Row:FindFirstChild("Thumb") :: GuiButton
	const ValueLabel = Row:FindFirstChild("Value") :: TextLabel
	const Atom = ReadAtom(State, Key)

	local ActiveDrag: InputObject? = nil
	local StickDirection = 0
	Thumb.Selectable, Track.Selectable = true, true

	const function RenderSlider()
		const CurrentValue = Atom() :: number
		const Fraction = math.max(0, Track.AbsoluteSize.X - Thumb.AbsoluteSize.X)
		const LocalX = Track.AbsolutePosition.X - Row.AbsolutePosition.X + Thumb.AbsoluteSize.X / 2
		Thumb.AnchorPoint = Vector2.new(0.5, 0.5)
		const RowWidth = math.max(1, Row.AbsoluteSize.X)
		const RowHeight = math.max(1, Row.AbsoluteSize.Y)
		const ScaleX = (LocalX + Fraction * CurrentValue) / RowWidth
		const ScaleY = (Track.AbsolutePosition.Y - Row.AbsolutePosition.Y + Track.AbsoluteSize.Y / 2) / RowHeight
		Thumb.Position = UDim2.fromScale(ScaleX, ScaleY)
		ValueLabel.Text = `{math.round(CurrentValue * 100)}%`
		const Fill = Track:FindFirstChild("Fill")
		if Fill and Fill:IsA("GuiObject") then
			Fill.Size = UDim2.fromScale(CurrentValue, 1)
		end
	end

	const function ApplyPointer(Input: InputObject)
		const UsableWidth = Track.AbsoluteSize.X - Thumb.AbsoluteSize.X
		if UsableWidth <= 0 then
			return
		end
		const PointerX = if Input.KeyCode == Enum.KeyCode.ButtonA
			then UserInputService:GetMouseLocation().X
			else Input.Position.X
		SetSetting(Key, math.clamp((PointerX - Track.AbsolutePosition.X - Thumb.AbsoluteSize.X / 2) / UsableWidth, 0, 1))
	end

	const function BeginDrag(Input: InputObject)
		const IsPointer = Input.UserInputType == Enum.UserInputType.MouseButton1
			or Input.UserInputType == Enum.UserInputType.Touch
			or (Input.KeyCode == Enum.KeyCode.ButtonA and GamepadService.GamepadCursorEnabled)
		if Gui.Enabled and Panel.Visible and not GuiService.MenuIsOpen and IsPointer then
			ActiveDrag = Input
			ApplyPointer(Input)
		end
	end

	const function StopDragAndFlush()
		ActiveDrag, StickDirection = nil, 0
		Flush()
	end

	const function ActivateCursor(Input: InputObject)
		if
			Input.KeyCode == Enum.KeyCode.ButtonA
			and GamepadService.GamepadCursorEnabled
			and Gui.Enabled
			and Panel.Visible
			and not GuiService.MenuIsOpen
		then
			ApplyPointer(Input)
			Flush()
		end
	end

	Owned:Add(Track.InputBegan:Connect(BeginDrag))
	Owned:Add(Thumb.InputBegan:Connect(BeginDrag))
	Owned:Add(Track.Activated:Connect(ActivateCursor))
	Owned:Add(Thumb.Activated:Connect(ActivateCursor))
	Owned:Add(Gui:GetPropertyChangedSignal("Enabled"):Connect(function()
		if not Gui.Enabled then
			StopDragAndFlush()
		end
	end))
	Owned:Add(UserInputService.WindowFocusReleased:Connect(StopDragAndFlush))
	Owned:Add(GuiService.MenuOpened:Connect(StopDragAndFlush))
	Owned:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(StopDragAndFlush))
	Owned:Add(UserInputService.GamepadDisconnected:Connect(StopDragAndFlush))

	Owned:Add(UserInputService.InputChanged:Connect(function(Input: InputObject)
		if not Gui.Enabled or not Panel.Visible or GuiService.MenuIsOpen then
			ActiveDrag, StickDirection = nil, 0
			return
		end
		const IsMouseDrag = ActiveDrag ~= nil
			and ActiveDrag.UserInputType == Enum.UserInputType.MouseButton1
			and Input.UserInputType == Enum.UserInputType.MouseMovement
		if ActiveDrag and (Input == ActiveDrag or IsMouseDrag) then
			ApplyPointer(Input)
		end
		if Input.KeyCode == Enum.KeyCode.Thumbstick1 then
			StickDirection = if math.abs(Input.Position.X) > 0.3 then Input.Position.X else 0
		end
	end))

	Owned:Add(UserInputService.InputEnded:Connect(function(Input: InputObject)
		const SameButtonA = ActiveDrag ~= nil
			and Input.KeyCode == Enum.KeyCode.ButtonA
			and ActiveDrag.KeyCode == Input.KeyCode
		if Input == ActiveDrag or SameButtonA then
			ActiveDrag = nil
			Flush()
		end
	end))

	Owned:Add(UserInputService.InputBegan:Connect(function(Input: InputObject)
		if
			not Gui.Enabled
			or not Panel.Visible
			or GuiService.MenuIsOpen
			or GamepadService.GamepadCursorEnabled
			or (GuiService.SelectedObject ~= Thumb and GuiService.SelectedObject ~= Track)
		then
			return
		end
		if Input.KeyCode == Enum.KeyCode.DPadLeft or Input.KeyCode == Enum.KeyCode.Left then
			SetSetting(Key, math.max(0, (Atom() :: number) - 0.05))
		elseif Input.KeyCode == Enum.KeyCode.DPadRight or Input.KeyCode == Enum.KeyCode.Right then
			SetSetting(Key, math.min(1, (Atom() :: number) + 0.05))
		end
	end))

	Owned:Add(RunService.RenderStepped:Connect(function(DeltaTime: number)
		if not Gui.Enabled or not Panel.Visible or GuiService.MenuIsOpen then
			ActiveDrag, StickDirection = nil, 0
			return
		end
		if ActiveDrag and ActiveDrag.KeyCode == Enum.KeyCode.ButtonA then
			ApplyPointer(ActiveDrag)
			return
		end
		if
			StickDirection ~= 0
			and not GamepadService.GamepadCursorEnabled
			and (GuiService.SelectedObject == Thumb or GuiService.SelectedObject == Track)
		then
			SetSetting(Key, math.clamp((Atom() :: number) + StickDirection * DeltaTime * 0.65, 0, 1))
		end
	end))

	Owned:Add(Row:GetPropertyChangedSignal("AbsoluteSize"):Connect(RenderSlider))
	Owned:Add(Track:GetPropertyChangedSignal("AbsolutePosition"):Connect(RenderSlider))
	Owned:Add(Track:GetPropertyChangedSignal("AbsoluteSize"):Connect(RenderSlider))
	Owned:Add(Thumb:GetPropertyChangedSignal("AbsoluteSize"):Connect(RenderSlider))
	Owned:Add(Charm.subscribe(Atom, RenderSlider), true)
	RenderSlider()
end

-- Functions --

-- ============================================================================
-- 1. SETTINGS SCREEN BINDING
-- ============================================================================

--[=[
	Validates and binds the SettingsGui slider and toggle rows to the live Charm state atoms.
	@param playerGui Owning PlayerGui.
	@param cleanup Root Janitor.
	@param screens Active bound SettingsGui map.
	@param state Charm settings atoms.
	@param setSetting Setter mutating state and queuing persistence.
	@param flush Immediate settings save flush callback.
	@param candidate Child ScreenGui candidate.
]=]
function PlayerSettingsScreenHelper.bindSettingsScreen(
	playerGui: PlayerGui,
	cleanup: any,
	screens: { [ScreenGui]: any },
	state: SettingsAtoms,
	setSetting: (Key: string, Value: any) -> (),
	flush: () -> (),
	candidate: Instance
)
	if candidate.Name ~= "SettingsGui" or not candidate:IsA("ScreenGui") or screens[candidate] then
		return
	end
	const Panel = candidate:FindFirstChild("SettingsFrame")
	if not Panel or not Panel:IsA("GuiObject") or not PlayerSettingsRowStyleHelper.hasRequiredRows(Panel) then
		return
	end

	const Owned = Janitor.new()
	screens[candidate] = Owned
	cleanup:Add(Owned, "Destroy", candidate)

	PlayerSettingsRowStyleHelper.styleSettingsRows(Panel, Owned)

	Owned:Add(candidate.AncestryChanged:Connect(function()
		if candidate.Parent ~= playerGui then
			screens[candidate] = nil
			cleanup:Remove(candidate)
		end
	end))

	BindSliderRow(candidate, Panel, Owned, state, "MusicRow", "music", setSetting, flush)
	BindSliderRow(candidate, Panel, Owned, state, "SfxRow", "sfx", setSetting, flush)

	for _, ToggleSpec in ipairs(TOGGLE_ROWS) do
		const Row = Panel:FindFirstChild(ToggleSpec.RowName) :: GuiObject
		const Toggle = Row:FindFirstChild("Toggle") :: GuiButton
		const StateLabel = Row:FindFirstChild("State") :: TextLabel
		const Atom = ReadAtom(state, ToggleSpec.Key)

		Toggle.Selectable = true
		Owned:Add(Toggle.Activated:Connect(function()
			setSetting(ToggleSpec.Key, not Atom())
			flush()
		end))

		const function RenderToggle()
			const IsOn = Atom() == true
			StateLabel.Text = if IsOn then "ON" else "OFF"
			const Knob = Toggle:FindFirstChild("Knob")
			if Knob and Knob:IsA("GuiObject") then
				Knob.AnchorPoint = Vector2.new(0.5, 0.5)
				Knob.Position = UDim2.fromScale(if IsOn then 0.72 else 0.28, 0.42)
				const Gradient = Knob:FindFirstChild("HandleGradient")
				if Gradient and Gradient:IsA("UIGradient") then
					Gradient.Color = if IsOn
						then PlayerSettingsRowStyleHelper.HANDLE_ON_GRADIENT
						else PlayerSettingsRowStyleHelper.HANDLE_OFF_GRADIENT
				end
			end
		end

		Owned:Add(Charm.subscribe(Atom, RenderToggle), true)
		RenderToggle()
	end
end

return PlayerSettingsScreenHelper
