--!strict
--!native
--!optimize 2

-- Configs --
export type Box = { number }

export type SpotlightController = {
	update: (targets: { GuiObject }, keepDimmed: boolean?) -> (),
	Destroy: () -> (),
}

-- Tables --
const Spotlight = {}

-- Local Functions --
const function ComputeDimBoxes(Holes: { Box }, Width: number, Height: number): { Box }
	const Edges = { 0, Width } :: { number }
	for _, Hole: Box in ipairs(Holes) do
		table.insert(Edges, Hole[1])
		table.insert(Edges, Hole[3])
	end
	table.sort(Edges)

	const Boxes = {} :: { Box }
	for Index = 1, #Edges - 1 do
		const Left = Edges[Index]
		const Right = Edges[Index + 1]
		if Right <= Left then
			continue
		end

		const Spans = {} :: { Box }
		for _, Hole: Box in ipairs(Holes) do
			if Hole[1] < Right and Hole[3] > Left then
				table.insert(Spans, Hole)
			end
		end
		table.sort(Spans, function(First: Box, Second: Box): boolean
			return First[2] < Second[2]
		end)

		local Top = 0
		for _, Span: Box in ipairs(Spans) do
			if Span[2] > Top then
				table.insert(Boxes, { Left, Top, Right, Span[2] })
			end
			Top = math.max(Top, Span[4])
		end
		if Top < Height then
			table.insert(Boxes, { Left, Top, Right, Height })
		end
	end

	return Boxes
end

const function MeasureTargetHole(Target: GuiObject, Gui: ScreenGui, ParentGui: PlayerGui, Width: number, Height: number): Box?
	const SelectionBounds = Target:FindFirstChild("SelectionHighlight")
	const Surface: GuiObject = if SelectionBounds and SelectionBounds:IsA("GuiObject") then SelectionBounds else Target
	local Low = Surface.AbsolutePosition - Gui.AbsolutePosition
	local High = Low + Surface.AbsoluteSize
	local Ancestor: Instance? = Target
	local IsVisible = Target:IsDescendantOf(ParentGui)

	while Ancestor and Ancestor ~= ParentGui do
		if Ancestor:IsA("GuiObject") then
			IsVisible = IsVisible and Ancestor.Visible
			if Ancestor ~= Target and Ancestor.ClipsDescendants then
				const Origin = Ancestor.AbsolutePosition - Gui.AbsolutePosition
				Low = Low:Max(Origin)
				High = High:Min(Origin + Ancestor.AbsoluteSize)
			end
		elseif Ancestor:IsA("ScreenGui") then
			IsVisible = IsVisible and Ancestor.Enabled
		end
		Ancestor = Ancestor.Parent
	end

	if not IsVisible or High.X <= Low.X or High.Y <= Low.Y then
		return nil
	end

	const ClampedBox = {
		math.clamp(math.floor(Low.X), 0, Width),
		math.clamp(math.floor(Low.Y), 0, Height),
		math.clamp(math.ceil(High.X), 0, Width),
		math.clamp(math.ceil(High.Y), 0, Height),
	}
	if ClampedBox[3] <= ClampedBox[1] or ClampedBox[4] <= ClampedBox[2] then
		return nil
	end

	return ClampedBox
end

-- Functions --

-- ============================================================================
-- 1. SPOTLIGHT LIFECYCLE
-- ============================================================================

--[=[
	Creates an onboarding spotlight overlay that dims everything around target GuiObjects.
	@param parent The owning PlayerGui.
	@return SpotlightController handle with update and Destroy methods.
]=]
function Spotlight.new(parent: PlayerGui): SpotlightController
	const Gui = Instance.new("ScreenGui")
	Gui.Name = "OnboardingSpotlight"
	Gui.ResetOnSpawn = false
	Gui.DisplayOrder = 89
	Gui.ScreenInsets = Enum.ScreenInsets.None
	Gui.Enabled = false
	Gui.Parent = parent

	const Panels = {} :: { Frame }
	local PreviousSignature = {} :: { number }

	const function Update(targets: { GuiObject }, keepDimmed: boolean?)
		const Width = Gui.AbsoluteSize.X
		const Height = Gui.AbsoluteSize.Y
		const Holes = {} :: { Box }
		const Signature = { Width, Height } :: { number }

		for _, Target: GuiObject in ipairs(targets) do
			const Hole = MeasureTargetHole(Target, Gui, parent, Width, Height)
			if not Hole then
				continue
			end
			table.insert(Holes, Hole)
			for _, Value: number in ipairs(Hole) do
				table.insert(Signature, Value)
			end
		end

		Gui.Enabled = keepDimmed == true or #Holes > 0

		local Changed = #Signature ~= #PreviousSignature
		if not Changed then
			for Index, Value: number in ipairs(Signature) do
				if PreviousSignature[Index] ~= Value then
					Changed = true
					break
				end
			end
		end
		if not Changed then
			return
		end

		PreviousSignature = Signature

		const Boxes = ComputeDimBoxes(Holes, Width, Height)
		for Index, BoxRect: Box in ipairs(Boxes) do
			local Panel = Panels[Index]
			if not Panel then
				Panel = Instance.new("Frame")
				Panel.Name = "Dimmer"
				Panel.BorderSizePixel = 0
				Panel.BackgroundColor3 = Color3.new(0, 0, 0)
				Panel.BackgroundTransparency = 0.35
				Panel.Active = false
				Panel.Selectable = false
				Panel.Parent = Gui
				Panels[Index] = Panel
			end
			Panel.Position = UDim2.fromOffset(BoxRect[1], BoxRect[2])
			Panel.Size = UDim2.fromOffset(BoxRect[3] - BoxRect[1], BoxRect[4] - BoxRect[2])
			Panel.Visible = true
		end

		for Index = #Boxes + 1, #Panels do
			Panels[Index].Visible = false
		end
	end

	const function Destroy()
		Gui:Destroy()
	end

	return {
		update = Update,
		Destroy = Destroy,
	}
end

return Spotlight
