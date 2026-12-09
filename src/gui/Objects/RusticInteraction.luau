--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const RusticInteractionHelper = require(script.Parent:WaitForChild("RusticInteractionHelper"))

-- Configs --
type ButtonRecord = RusticInteractionHelper.ButtonRecord
type TargetState = RusticInteractionHelper.TargetState

export type InteractionController = {
	destroy: () -> (),
}

const WATCHED_BUTTON_PROPERTIES = table.freeze({ "Visible", "Active" })

-- Tables --
const RusticInteraction = {}
const MountedControllers = setmetatable({}, { __mode = "k" }) :: { [PlayerGui]: InteractionController }

-- Local Functions --
const function IsEligibleButtonScreen(Screen: ScreenGui?): boolean
	if not Screen then
		return false
	end
	return Screen:GetAttribute("Rustic") == true
		or Screen:GetAttribute("RusticControls") == true
		or Screen.Name == "GameUiNavigation"
		or Screen.Name == "SettingsButtonGui"
end

const function ReadBaseImageColor(Button: ImageButton): Color3
	const Attr = Button:GetAttribute("BaseImageColor")
	return if typeof(Attr) == "Color3" then Attr else Button.ImageColor3
end

-- Functions --

-- ============================================================================
-- 1. RUSTIC INTERACTION CONTROLLER
-- ============================================================================

--[=[
	Mounts hover/press animations and responsive screen scaling across Rustic ScreenGuis in PlayerGui.
	@param playerGui Target PlayerGui container.
	@return InteractionController with a destroy method.
]=]
function RusticInteraction.mount(playerGui: PlayerGui): InteractionController
	const ExistingController = MountedControllers[playerGui]
	if ExistingController then
		ExistingController.destroy()
	end

	const Cleanup = Janitor.new()
	const Buttons = {} :: { [GuiButton]: ButtonRecord }
	const Targets = {} :: { [GuiObject]: TargetState }
	const Screens = {} :: { [ScreenGui]: any }
	local IsAlive = true
	const Controller = {} :: InteractionController
	MountedControllers[playerGui] = Controller

	const function RemoveButton(Button: GuiButton)
		RusticInteractionHelper.removeButton(Cleanup, Buttons, Targets, Button)
	end

	local BindButton: (Candidate: Instance) -> ()
	BindButton = function(Candidate: Instance)
		if not Candidate:IsA("GuiButton") or Buttons[Candidate] or Candidate.Modal then
			return
		end
		const Screen = Candidate:FindFirstAncestorWhichIsA("ScreenGui")
		if not Screen or not IsEligibleButtonScreen(Screen) then
			return
		end

		const ParentObject = Candidate.Parent
		const Target: GuiObject = if Candidate:GetAttribute("HoverTargetParent") == true
				and ParentObject
				and ParentObject:IsA("GuiObject")
			then ParentObject
			else Candidate

		local State = Targets[Target]
		if not State then
			const ExistingScale = Target:FindFirstChild("HoverScale")
			const Created = not ExistingScale or not ExistingScale:IsA("UIScale")
			local ScaleNode: UIScale
			if ExistingScale and ExistingScale:IsA("UIScale") then
				ScaleNode = ExistingScale
			else
				const NewScale = Instance.new("UIScale")
				NewScale.Name, NewScale.Parent = "HoverScale", Target
				ScaleNode = NewScale
			end
			State = { scale = ScaleNode, base = ScaleNode.Scale, created = Created, buttons = {}, owned = Janitor.new() }
			Targets[Target] = State
		end

		const Owned = Janitor.new()
		const Record: ButtonRecord = {
			imageColor = if Candidate:IsA("ImageButton") then ReadBaseImageColor(Candidate) else nil,
			owned = Owned,
			target = Target,
			screen = Screen,
			hovered = false,
			selected = false,
			press = nil,
			colors = {},
			background = Candidate.BackgroundColor3,
			autoButtonColor = Candidate.AutoButtonColor,
		}
		Buttons[Candidate], State.buttons[Candidate] = Record, Record
		Cleanup:Add(Owned, "Destroy", Candidate)
		Candidate.AutoButtonColor = false

		if Candidate:IsA("ImageButton") then
			Owned:Add(Candidate:GetAttributeChangedSignal("BaseImageColor"):Connect(function()
				const Attr = Candidate:GetAttribute("BaseImageColor")
				if typeof(Attr) == "Color3" then
					Record.imageColor = Attr
				end
				RusticInteractionHelper.renderButton(Targets, Candidate, Record)
			end))
		end

		Owned:Add(Candidate.MouseEnter:Connect(function()
			if Screen.Enabled and Candidate.Visible and Candidate.Active then
				Record.hovered = true
				RusticInteractionHelper.renderButton(Targets, Candidate, Record)
			end
		end))
		Owned:Add(Candidate.MouseLeave:Connect(function()
			Record.hovered = false
			RusticInteractionHelper.renderButton(Targets, Candidate, Record)
		end))
		Owned:Add(Candidate.SelectionGained:Connect(function()
			if Screen.Enabled and Candidate.Visible and Candidate.Active then
				Record.selected = true
				RusticInteractionHelper.renderButton(Targets, Candidate, Record)
			end
		end))
		Owned:Add(Candidate.SelectionLost:Connect(function()
			Record.selected, Record.press = false, nil
			RusticInteractionHelper.renderButton(Targets, Candidate, Record)
		end))
		Owned:Add(Candidate.InputBegan:Connect(function(Input: InputObject)
			const InputKind = Input.UserInputType
			const IsPress = InputKind == Enum.UserInputType.MouseButton1
				or InputKind == Enum.UserInputType.Touch
				or Input.KeyCode == Enum.KeyCode.ButtonA
			if Screen.Enabled and Candidate.Visible and Candidate.Active and IsPress then
				Record.press = Input
				RusticInteractionHelper.renderButton(Targets, Candidate, Record)
			end
		end))
		Owned:Add(Screen:GetPropertyChangedSignal("Enabled"):Connect(function()
			if not Screen.Enabled then
				RusticInteractionHelper.resetButton(Targets, Candidate, Record)
			end
		end))
		for _, PropertyName: string in ipairs(WATCHED_BUTTON_PROPERTIES) do
			Owned:Add(Candidate:GetPropertyChangedSignal(PropertyName):Connect(function()
				if not Candidate.Visible or not Candidate.Active then
					RusticInteractionHelper.resetButton(Targets, Candidate, Record)
				end
			end))
		end
		Owned:Add(Candidate.Destroying:Connect(function()
			RemoveButton(Candidate)
		end))
		Owned:Add(Candidate.AncestryChanged:Connect(function()
			if not Candidate:IsDescendantOf(playerGui) or Candidate:FindFirstAncestorWhichIsA("ScreenGui") ~= Screen then
				RemoveButton(Candidate)
				if Candidate:IsDescendantOf(playerGui) then
					BindButton(Candidate)
				end
			end
		end))

		if GuiService.SelectedObject == Candidate and Screen.Enabled then
			Record.selected = true
		end
		RusticInteractionHelper.renderButton(Targets, Candidate, Record)
	end

	const function Discover(TargetInstance: Instance)
		RusticInteractionHelper.bindScreen(playerGui, Cleanup, Screens, TargetInstance)
		BindButton(TargetInstance)
		const AncestorScreen = TargetInstance:FindFirstAncestorWhichIsA("ScreenGui")
		if AncestorScreen then
			RusticInteractionHelper.bindScreen(playerGui, Cleanup, Screens, AncestorScreen)
		end
	end

	for _, Descendant: Instance in ipairs(playerGui:GetDescendants()) do
		Discover(Descendant)
	end
	Cleanup:Add(playerGui.DescendantAdded:Connect(Discover))

	Cleanup:Add(UserInputService.InputBegan:Connect(function(Input: InputObject)
		if Input.KeyCode ~= Enum.KeyCode.ButtonA then
			return
		end
		const Selected = GuiService.SelectedObject
		const Record = if Selected and Selected:IsA("GuiButton") then Buttons[Selected] else nil
		if Selected and Selected:IsA("GuiButton") and Record and Record.screen.Enabled and Selected.Visible and Selected.Active then
			Record.press = Input
			RusticInteractionHelper.renderButton(Targets, Selected, Record)
		end
	end))

	Cleanup:Add(UserInputService.InputEnded:Connect(function(Input: InputObject)
		for Button, Record: ButtonRecord in pairs(Buttons) do
			const ActivePress = Record.press
			if not ActivePress then
				continue
			end
			const SameMouse = ActivePress.UserInputType == Enum.UserInputType.MouseButton1
				and Input.UserInputType == Enum.UserInputType.MouseButton1
			const SameGamepad = ActivePress.KeyCode == Enum.KeyCode.ButtonA and Input.KeyCode == Enum.KeyCode.ButtonA
			if ActivePress == Input or SameMouse or SameGamepad then
				Record.press = nil
				RusticInteractionHelper.renderButton(Targets, Button, Record)
			end
		end
	end))

	Cleanup:Add(UserInputService.WindowFocusReleased:Connect(function()
		for Button, Record: ButtonRecord in pairs(Buttons) do
			RusticInteractionHelper.resetButton(Targets, Button, Record)
		end
	end))

	function Controller.destroy()
		if not IsAlive then
			return
		end
		IsAlive = false
		const Remaining = {} :: { GuiButton }
		for Button in pairs(Buttons) do
			table.insert(Remaining, Button)
		end
		for _, Button: GuiButton in ipairs(Remaining) do
			RemoveButton(Button)
		end
		Cleanup:Destroy()
		if MountedControllers[playerGui] == Controller then
			MountedControllers[playerGui] = nil
		end
	end

	Cleanup:Add(playerGui.Destroying:Connect(Controller.destroy))
	return Controller
end

return RusticInteraction
