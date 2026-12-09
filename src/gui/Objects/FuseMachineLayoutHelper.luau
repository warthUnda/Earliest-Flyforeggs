--!strict
--!native
--!optimize 2

-- Services --
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Libraries --
const FuseMachineWidgetsHelper = require(script.Parent:WaitForChild("FuseMachineWidgetsHelper"))

-- Configs --
type FuseWindowUi = FuseMachineWidgetsHelper.FuseWindowUi

type SavedCardChildLayout = {
	size: UDim2,
	position: UDim2,
}

export type ResizeController = {
	Resize: () -> (),
	ClearPickerLayout: () -> (),
}

-- Tables --
const FuseMachineLayoutHelper = {}

-- Functions --

-- ============================================================================
-- 1. RESPONSIVE FUSE & SELL WINDOW REFLOW
-- ============================================================================

--[=[
	Creates the responsive desktop/compact/short/touch layout controller for FuseMachineGui.
	@param ui FuseWindowUi references.
	@param isSelling Query returning true when FuseMachineGui is in Sell mode.
	@return ResizeController with Resize and ClearPickerLayout callbacks.
]=]
function FuseMachineLayoutHelper.createResizeController(
	ui: FuseWindowUi,
	isSelling: () -> boolean
): ResizeController
	const DesktopLayout = {} :: { [Instance]: { [string]: any } }
	const PickerLayout = {} :: { [GuiObject]: SavedCardChildLayout }

	const function ApplyLayout(Item: Instance, Properties: { [string]: any })
		local Saved = DesktopLayout[Item]
		if not Saved then
			Saved = {}
			DesktopLayout[Item] = Saved
		end
		const DynamicItem = Item :: any
		for PropertyName: string, Value: any in pairs(Properties) do
			if Saved[PropertyName] == nil then
				Saved[PropertyName] = DynamicItem[PropertyName]
			end
			DynamicItem[PropertyName] = Value
		end
	end

	const function PlaceRect(Item: GuiObject, PosX: number, PosY: number, Width: number, Height: number)
		ApplyLayout(Item, {
			Position = UDim2.fromOffset(PosX + Width * Item.AnchorPoint.X, PosY + Height * Item.AnchorPoint.Y),
			Size = UDim2.fromOffset(Width, Height),
		})
	end

	const function Resize()
		const Available = ui.Overlay.AbsoluteSize
		if Available.X <= 24 or Available.Y <= 24 then
			return
		end

		const SellingMode = isSelling()
		const IsCompact = Available.X < 720 or Available.Y < 600
		local IsShort = false
		local IsFlatOutput = false

		if not IsCompact then
			for Item, Properties: { [string]: any } in pairs(DesktopLayout) do
				const DynamicItem = Item :: any
				for PropertyName: string, Value: any in pairs(Properties) do
					DynamicItem[PropertyName] = Value
				end
			end
			table.clear(DesktopLayout)
			ui.Scale.Scale = math.min(1, (Available.X - 24) / 800, (Available.Y - 24) / 640)

			if UserInputService.TouchEnabled then
				const HitHeight = math.ceil(44 / ui.Scale.Scale)
				for Index, Slot in ipairs(ui.Slots) do
					PlaceRect(Slot.frame, 60 + (Index - 1) * 240, 154, 200, 142 + HitHeight)
					ApplyLayout(Slot.frame, { ScaleType = Enum.ScaleType.Stretch })
					PlaceRect(Slot.remove, 47, 132, 106, HitHeight)
					ApplyLayout(Slot.remove.Label, { Size = UDim2.new(1, -20, 1, -9) })
				end
			end

			ui.Grid.CellSize = UDim2.fromOffset(160, if SellingMode then 220 else 196)
			ui.Grid.CellPadding = UDim2.fromOffset(16, 16)
		else
			const Width = math.min(800, Available.X - 16)
			const Height = math.min(640, Available.Y - 12)
			IsShort = Width > Height and Height < 560
			IsFlatOutput = Height < 560
			const IsTiny = Height < 300
			const Margin = 24
			const RowY = if IsTiny then 68 elseif IsShort then 84 else 122
			const FooterY = Height - (if IsTiny then 16 else 24) - 44
			const OddsY = FooterY - (if IsTiny then 26 else 52)

			ui.Scale.Scale = 1
			ApplyLayout(ui.Window, { Size = UDim2.fromOffset(Width, Height) })
			ApplyLayout(ui.Skin, { Size = UDim2.fromScale(1, 1), SliceScale = if IsShort then 0.4 else 0.55 })
			ApplyLayout(ui.Fusion, { Size = UDim2.fromScale(1, 1) })
			ApplyLayout(ui.Picker, { Size = UDim2.fromScale(1, 1) })
			PlaceRect(ui.Heading, 64, if IsShort then 4 else 8, Width - 128, if IsShort then 40 else 48)
			PlaceRect(ui.Close, Width - 58, 4, 44, 44)
			const SubY = if IsTiny then 46 elseif IsShort then 54 else 72
			const SubHeight = if IsShort then 20 else 44
			PlaceRect(ui.Hint, Margin, SubY, Width - Margin * 2, SubHeight)
			PlaceRect(ui.Message, Margin, SubY, Width - Margin * 2, SubHeight)

			const SlotWidth = math.min(220, (Width - Margin * 2 - 24) / 3)
			const SlotHeight = if IsShort then math.min(144, OddsY - RowY - 10) else 168
			const RowX = (Width - SlotWidth * 3 - 24) / 2

			for Index, Slot in ipairs(ui.Slots) do
				PlaceRect(Slot.frame, RowX + (Index - 1) * (SlotWidth + 12), RowY, SlotWidth, SlotHeight)
				ApplyLayout(Slot.frame, { ScaleType = Enum.ScaleType.Stretch })
				if IsShort then
					const TopHeight = SlotHeight - 52
					const ArtSize = math.min(64, TopHeight - 8)
					const NameHeight = math.min(28, TopHeight * 0.55)
					PlaceRect(Slot.art, 8, 4 + (TopHeight - 8 - ArtSize) / 2, ArtSize, ArtSize)
					PlaceRect(Slot.name, ArtSize + 16, 4, SlotWidth - ArtSize - 24, NameHeight)
					PlaceRect(Slot.rarity, ArtSize + 16, 6 + NameHeight, SlotWidth - ArtSize - 24, math.min(18, TopHeight * 0.33))
				else
					const ArtSize = math.min(64, SlotWidth - 16)
					PlaceRect(Slot.name, 8, 6, SlotWidth - 16, 26)
					PlaceRect(Slot.art, (SlotWidth - ArtSize) / 2, 38, ArtSize, ArtSize)
					PlaceRect(Slot.rarity, 8, 104, SlotWidth - 16, 16)
				end
				PlaceRect(Slot.choose, 8, SlotHeight - 48, SlotWidth - 16, 44)
				PlaceRect(Slot.remove, 8, SlotHeight - 48, SlotWidth - 16, 44)
				ApplyLayout(Slot.remove.Label, { Size = UDim2.new(1, -12, 1, -6), Position = UDim2.fromOffset(6, 3) })
			end

			for _, Child: Instance in ipairs(ui.Fusion:GetChildren()) do
				if string.match(Child.Name, "^Pipe%d$") or Child == ui.Conduit or Child == ui.OutputConduit then
					ApplyLayout(Child, { Visible = false })
				end
			end

			const OutputWidth = if IsFlatOutput then 128 else 180
			const OutputHeight = if IsFlatOutput then 44 else 132
			PlaceRect(
				ui.Output,
				if IsFlatOutput then Margin else (Width - OutputWidth) / 2,
				if IsFlatOutput then FooterY else OddsY - OutputHeight - 12,
				OutputWidth,
				OutputHeight
			)
			PlaceRect(
				ui.OutputLabel,
				if IsFlatOutput then 44 else 6,
				if IsFlatOutput then 4 else 96,
				if IsFlatOutput then 76 else 168,
				if IsFlatOutput then 36 else 27
			)
			PlaceRect(ui.Odds, Margin, OddsY, Width - Margin * 2, 20)
			if not IsTiny then
				PlaceRect(ui.Odds, Margin, OddsY, Width - Margin * 2 - 140, 44)
			end
			PlaceRect(ui.OddsButton, if IsTiny then Margin else Width - Margin - 128, if IsTiny then FooterY else OddsY, 128, 44)
			ApplyLayout(ui.OddsButton.Label, { Size = UDim2.new(1, -12, 1, -8), Position = UDim2.fromOffset(6, 3) })
			ApplyLayout(ui.Output, { Visible = not IsTiny })

			PlaceRect(
				ui.FuseButton,
				if IsFlatOutput then Margin + 140 else Margin,
				FooterY,
				Width - (if IsFlatOutput then Margin * 2 + 140 else Margin * 2),
				44
			)
			ApplyLayout(ui.FuseButton.Label, { Size = UDim2.new(1, -20, 1, -8), Position = UDim2.fromOffset(10, 3) })

			PlaceRect(ui.PickerViewport, Margin, RowY, Width - Margin * 2, FooterY - RowY - 12)
			ApplyLayout(ui.List, { Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 1, -12) })
			PlaceRect(ui.Empty, Margin + 8, RowY + 8, Width - Margin * 2 - 16, math.min(100, FooterY - RowY - 28))
			PlaceRect(ui.Back, Margin, FooterY, if SellingMode then 88 else Width - Margin * 2, 44)
			PlaceRect(ui.SellButton, Margin + 100, FooterY, Width - Margin * 2 - 100, 44)
			ApplyLayout(ui.Back.Label, { Size = UDim2.new(1, -12, 1, -6), Position = UDim2.fromOffset(6, 3) })
			ApplyLayout(ui.SellButton.Label, { Size = UDim2.new(1, -12, 1, -6), Position = UDim2.fromOffset(6, 3) })

			const OddsTop = if IsShort then 54 else 72
			PlaceRect(ui.OddsScroll, Margin, OddsTop, Width - Margin * 2, FooterY - OddsTop - 12)
			PlaceRect(ui.OddsClose, Margin, FooterY, Width - Margin * 2, 44)
			ApplyLayout(ui.OddsClose.Label, { Size = UDim2.new(1, -20, 1, -8), Position = UDim2.fromOffset(10, 3) })

			const ContentWidth = Width - Margin * 2 - 24
			const Columns = math.max(1, math.floor((ContentWidth + 12) / (if IsShort then 192 else 132)))
			const CardWidth = math.min(if IsShort then 260 else 160, (ContentWidth - (Columns - 1) * 12) / Columns)
			ui.Grid.CellPadding = UDim2.fromOffset(12, 12)
			ui.Grid.CellSize = UDim2.fromOffset(
				CardWidth,
				if IsShort then math.min(132, FooterY - RowY - 30) else (if SellingMode then 220 else 196) * CardWidth / 160
			)
		end

		const RawSelectedCount = ui.Gui:GetAttribute("SelectedCount")
		const Count = if type(RawSelectedCount) == "number" then RawSelectedCount else 0
		if IsFlatOutput then
			ui.OutputArt.Position = UDim2.fromOffset(8, 6)
			ui.OutputArt.Size = UDim2.fromOffset(28, 32)
		else
			ui.OutputArt.Position = UDim2.fromOffset(if Count == 3 then 60 else 65, if Count == 3 then 9 else 12)
			ui.OutputArt.Size = UDim2.fromOffset(if Count == 3 then 60 else 50, if Count == 3 then 80 else 67)
			if not IsCompact then
				ui.OutputArt.Position = if Count == 3 then UDim2.fromOffset(60, 9) else UDim2.fromOffset(75, 12)
				ui.OutputArt.Size = if Count == 3 then UDim2.fromOffset(80, 84) else UDim2.fromOffset(50, 67)
			end
		end

		for _, Cell: Instance in ipairs(ui.List:GetChildren()) do
			if not Cell:IsA("Frame") then
				continue
			end
			const Card = Cell:FindFirstChildWhichIsA("TextButton")
			if not Card then
				continue
			end
			Card.Size = UDim2.fromScale(1, 1)
			const Factor = ui.Grid.CellSize.X.Offset / 160
			for _, CardChild: Instance in ipairs(Card:GetChildren()) do
				if CardChild:IsA("GuiObject") then
					local Original = PickerLayout[CardChild]
					if not Original then
						Original = { size = CardChild.Size, position = CardChild.Position }
						PickerLayout[CardChild] = Original
					end
					CardChild.Size = UDim2.new(
						Original.size.X.Scale,
						Original.size.X.Offset * Factor,
						Original.size.Y.Scale,
						Original.size.Y.Offset * Factor
					)
					CardChild.Position = UDim2.new(
						Original.position.X.Scale,
						Original.position.X.Offset * Factor,
						Original.position.Y.Scale,
						Original.position.Y.Offset * Factor
					)
				end
			end

			if IsShort then
				const CardW = ui.Grid.CellSize.X.Offset
				const CardH = ui.Grid.CellSize.Y.Offset
				const ArtPixels = math.min(80, CardH - 16, CardW * 0.4)
				const PetImage = Card:FindFirstChild("PetImage")
				if PetImage and PetImage:IsA("GuiObject") then
					PetImage.Position = UDim2.fromOffset(8, (CardH - ArtPixels) / 2)
					PetImage.Size = UDim2.fromOffset(ArtPixels, ArtPixels)
				end
				const TextX = ArtPixels + 16
				const PetName = Card:FindFirstChild("PetName")
				if PetName and PetName:IsA("GuiObject") then
					PetName.Position = UDim2.fromOffset(TextX, 6)
					PetName.Size = UDim2.fromOffset(CardW - TextX - 8, 32)
				end
				const RarityNode = Card:FindFirstChild("Rarity")
				if RarityNode and RarityNode:IsA("GuiObject") then
					RarityNode.Position = UDim2.fromOffset(TextX, CardH - 42)
					RarityNode.Size = UDim2.fromOffset(CardW - TextX - 8, 16)
				end
				const WeightNode = Card:FindFirstChild("Weight")
				if WeightNode and WeightNode:IsA("GuiObject") then
					WeightNode.Position = UDim2.fromOffset(TextX, CardH - 23)
					WeightNode.Size = UDim2.fromOffset(CardW - TextX - 8, 17)
				end
			end
		end
	end

	return {
		Resize = Resize,
		ClearPickerLayout = function()
			table.clear(PickerLayout)
		end,
	}
end

return FuseMachineLayoutHelper
