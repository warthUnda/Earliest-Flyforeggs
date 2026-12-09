--!strict
--!native
--!optimize 2

-- Services --
const TweenService = game:GetService("TweenService") :: TweenService

-- Libraries --
const RusticScreenScaleHelper = require(script.Parent:WaitForChild("RusticScreenScaleHelper"))

-- Configs --
const ANIMATION = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

export type ButtonRecord = {
	imageColor: Color3?,
	owned: any,
	target: GuiObject,
	screen: ScreenGui,
	hovered: boolean,
	selected: boolean,
	press: InputObject?,
	colors: { [ImageLabel]: Color3 },
	background: Color3,
	autoButtonColor: boolean,
}

export type TargetState = {
	scale: UIScale,
	base: number,
	created: boolean,
	buttons: { [GuiButton]: ButtonRecord },
	owned: any,
}

-- Tables --
const RusticInteractionHelper = {
	bindScreen = RusticScreenScaleHelper.bindScreen,
}

-- Local Functions --
const function Animate(Owned: any, TargetInstance: Instance, Properties: { [string]: any }, Key: string)
	const Tween = TweenService:Create(TargetInstance, ANIMATION, Properties)
	Owned:Add(Tween, "Cancel", Key)
	Tween:Play()
end

-- Functions --

-- ============================================================================
-- 1. BUTTON & TARGET SCALE RENDERING
-- ============================================================================

--[=[
	Updates the hover/press UIScale tween on a shared target GuiObject.
	@param targets Map of tracked target GuiObjects to TargetState records.
	@param target The GuiObject being updated.
]=]
function RusticInteractionHelper.renderTarget(targets: { [GuiObject]: TargetState }, target: GuiObject)
	const State = targets[target]
	if not State then
		return
	end

	local IsHovered, IsPressed = false, false
	for _, Record: ButtonRecord in pairs(State.buttons) do
		IsHovered = IsHovered or Record.hovered or Record.selected
		IsPressed = IsPressed or Record.press ~= nil
	end

	const ScaleMultiplier = if IsPressed then 1.03 elseif IsHovered then 1.06 else 1
	Animate(State.owned, State.scale, { Scale = State.base * ScaleMultiplier }, "Tween")
end

--[=[
	Updates button color tint and target scale tweens for hover, selection, and press states.
	@param targets Map of tracked target GuiObjects to TargetState records.
	@param button The GuiButton being rendered.
	@param record Associated ButtonRecord state.
]=]
function RusticInteractionHelper.renderButton(
	targets: { [GuiObject]: TargetState },
	button: GuiButton,
	record: ButtonRecord
)
	RusticInteractionHelper.renderTarget(targets, record.target)

	const Multiplier = if record.press then 0.8 elseif record.hovered or record.selected then 0.93 else 1
	if button:IsA("ImageButton") and button.HoverImage == "" then
		const BaseColor = record.imageColor or button.ImageColor3
		Animate(
			record.owned,
			button,
			{ ImageColor3 = Color3.new(BaseColor.R * Multiplier, BaseColor.G * Multiplier, BaseColor.B * Multiplier) },
			"Color"
		)
		return
	end

	if not button:IsA("TextButton") then
		return
	end

	const Artwork = button:FindFirstChild("Artwork")
	if Artwork and Artwork:IsA("ImageLabel") then
		if not record.colors[Artwork] then
			record.colors[Artwork] = Artwork.ImageColor3
		end
		const BaseColor = record.colors[Artwork]
		Animate(
			record.owned,
			Artwork,
			{ ImageColor3 = Color3.new(BaseColor.R * Multiplier, BaseColor.G * Multiplier, BaseColor.B * Multiplier) },
			"Color"
		)
	else
		const BaseColor = record.background
		Animate(
			record.owned,
			button,
			{ BackgroundColor3 = Color3.new(BaseColor.R * Multiplier, BaseColor.G * Multiplier, BaseColor.B * Multiplier) },
			"Color"
		)
	end
end

--[=[
	Clears hover, selection, and active press flags on a button record and re-renders.
	@param targets Map of tracked target GuiObjects to TargetState records.
	@param button The GuiButton to reset.
	@param record Associated ButtonRecord state.
]=]
function RusticInteractionHelper.resetButton(
	targets: { [GuiObject]: TargetState },
	button: GuiButton,
	record: ButtonRecord
)
	record.hovered, record.selected, record.press = false, false, nil
	RusticInteractionHelper.renderButton(targets, button, record)
end

--[=[
	Removes a tracked button record, restoring original colors and cleaning up empty UIScale targets.
	@param cleanup Root Janitor.
	@param buttons Active GuiButton-to-ButtonRecord dictionary.
	@param targets Active GuiObject-to-TargetState dictionary.
	@param button Target GuiButton being removed.
]=]
function RusticInteractionHelper.removeButton(
	cleanup: any,
	buttons: { [GuiButton]: ButtonRecord },
	targets: { [GuiObject]: TargetState },
	button: GuiButton
)
	const Record = buttons[button]
	if not Record then
		return
	end
	buttons[button] = nil
	cleanup:Remove(button)
	button.AutoButtonColor = Record.autoButtonColor

	if button:IsA("ImageButton") and Record.imageColor then
		button.ImageColor3 = Record.imageColor
	end
	if button:IsA("TextButton") then
		button.BackgroundColor3 = Record.background
		for Image, SavedColor: Color3 in pairs(Record.colors) do
			Image.ImageColor3 = SavedColor
		end
	end

	const State = targets[Record.target]
	if not State then
		return
	end
	State.buttons[button] = nil
	if next(State.buttons) then
		RusticInteractionHelper.renderTarget(targets, Record.target)
	else
		State.owned:Destroy()
		State.scale.Scale = State.base
		if State.created then
			State.scale:Destroy()
		end
		targets[Record.target] = nil
	end
end

return RusticInteractionHelper
