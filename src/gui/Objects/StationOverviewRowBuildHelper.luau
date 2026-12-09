--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const UiCore = Utilities:WaitForChild("UI"):WaitForChild("Core") :: Folder
const NetworkController = Utilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const PetLabelStyle = require(UiCore:WaitForChild("PetLabelStyle"))
const StationOverviewWidgetsHelper = require(script.Parent:WaitForChild("StationOverviewWidgetsHelper"))

-- Configs --
type OverviewUi = StationOverviewWidgetsHelper.OverviewUi
type OverviewRow = StationOverviewWidgetsHelper.OverviewRow

const WOOD_COLOR = StationOverviewWidgetsHelper.WOOD_COLOR
const TEAL_COLOR = StationOverviewWidgetsHelper.TEAL_COLOR

-- Tables --
const StationOverviewRowBuildHelper = {}

-- Functions --
-- ============================================================================
-- 1. EGG PREVIEW, ROW SIZING & ROW CONSTRUCTION
-- ============================================================================

--[=[
	Clones a placed Egg Model into a ViewportFrame preview on the row frame.
]=]
function StationOverviewRowBuildHelper.attachEggPreview(parent: Instance, sourceModel: Model): boolean
	if not sourceModel:FindFirstChildWhichIsA("BasePart", true) then
		return false
	end

	const Viewport = Instance.new("ViewportFrame")
	Viewport.Name, Viewport.BackgroundTransparency = "Preview", 1
	Viewport.Position, Viewport.Size = UDim2.new(1, -112, 0, 8), UDim2.fromOffset(100, 100)
	Viewport.Ambient, Viewport.LightColor, Viewport.Parent = Color3.fromRGB(210, 210, 210), Color3.new(1, 1, 1), parent

	const ClonedModel = sourceModel:Clone()
	for _, Descendant: Instance in ipairs(ClonedModel:GetDescendants()) do
		if Descendant:IsA("LuaSourceContainer") then
			Descendant:Destroy()
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored, Descendant.CanCollide = true, false
		elseif Descendant:IsA("ParticleEmitter") then
			Descendant.Enabled = false
		end
	end

	ClonedModel:PivotTo(CFrame.new())
	const Bounds, BoundsSize = ClonedModel:GetBoundingBox()
	ClonedModel:PivotTo(ClonedModel:GetPivot() - Bounds.Position)

	const World = Instance.new("WorldModel")
	World.Parent, ClonedModel.Parent = Viewport, World

	const ViewportCamera = Instance.new("Camera")
	ViewportCamera.FieldOfView = 35
	const Distance = BoundsSize.Magnitude / (2 * math.tan(math.rad(17.5)))
	ViewportCamera.CFrame = CFrame.lookAt(Vector3.new(0.5, 0.3, -1).Unit * Distance, Vector3.zero)
	ViewportCamera.Parent, Viewport.CurrentCamera = Viewport, ViewportCamera
	return true
end

--[=[
	Updates a single OverviewRow's dimensions, typography, preview box, and Unequip button layout.
]=]
function StationOverviewRowBuildHelper.resizeRow(ui: OverviewUi, row: OverviewRow)
	const IsCompact = math.min(ui.Gui.AbsoluteSize.X, ui.Gui.AbsoluteSize.Y) < 650
	const IsPet = row.kind == "Pets"
	const RowWidth = ui.Drawer.Size.X.Offset - 67
	const IsNarrow = IsCompact and RowWidth < 400
	const PreviewSize = if IsNarrow then 80 else 96
	const ButtonWidth = if IsNarrow then math.clamp(RowWidth - 240, 80, 142) else 142
	const ButtonRight = PreviewSize + 16 + ButtonWidth

	row.frame.Size = UDim2.new(1, -3, 0, if IsCompact then (if IsPet then 108 else 104) else (if IsPet then 120 else 126))
	row.title.Position = UDim2.fromOffset(10, if IsCompact then 4 elseif IsPet then 6 else 8)
	row.title.Size = UDim2.new(1, -120, 0, if IsPet then (if IsCompact then 35 else 39) else 29)
	row.title.TextSize = if IsPet then (if IsCompact then 30 else 33) elseif IsCompact then 26 else 22

	row.detail.Position = UDim2.fromOffset(10, if IsCompact then (if IsPet then 40 else 33) elseif IsPet then 48 else 37)
	row.detail.Size = if IsPet then UDim2.fromOffset(0, if IsCompact then 26 else 30) else UDim2.new(1, -120, 0, 22)
	row.detail.TextSize = if IsPet then (if IsNarrow then 21 else 25) elseif IsCompact then 20 else 17

	if IsCompact or not IsPet then
		row.status.Position = UDim2.fromOffset(10, if IsCompact then (if IsPet then 72 else 58) else 63)
		row.status.Size = UDim2.new(1, if IsPet then -ButtonRight - 14 else -120, 0, if IsPet then 28 else 22)
	end
	row.status.TextSize = if IsPet then 25 elseif IsCompact then 20 else 17

	const UnequipButton = row.frame:FindFirstChild("Unequip")
	if UnequipButton and UnequipButton:IsA("GuiObject") then
		const IsTouch = UserInputService.PreferredInput == Enum.PreferredInput.Touch or IsCompact
		const HitHeight = if IsTouch then math.max(33, math.ceil(44 / ui.Scale.Scale)) else 33
		UnequipButton.Size = UDim2.fromOffset(ButtonWidth, HitHeight)
		UnequipButton.Position = if IsCompact then UDim2.new(1, -ButtonRight, 0, 41) else UDim2.fromOffset(8, 82)
		if not IsCompact then
			row.frame.Size = UDim2.new(1, -3, 0, math.max(120, 87 + HitHeight))
		end
	end

	const Preview = row.frame:FindFirstChild("Preview")
	if Preview and Preview:IsA("GuiObject") then
		Preview.Position = if IsCompact then UDim2.new(1, -PreviewSize - 8, 0, 4) else UDim2.new(1, -112, 0, 8)
		Preview.Size = if IsCompact then UDim2.fromOffset(PreviewSize, PreviewSize) else UDim2.fromOffset(100, if IsPet then 108 else 100)
	end

	const Progress = row.frame:FindFirstChild("Progress")
	if Progress and Progress:IsA("Frame") then
		Progress.Position = UDim2.fromOffset(10, if IsCompact then 87 else 97)
		Progress.Size = UDim2.new(1, -134, 0, if IsCompact then 8 else 12)
	end

	if not IsCompact and row.alignIncome then
		row.alignIncome()
	end
end

--[=[
	Gets or creates an OverviewRow for an active PetInventory record or placed Egg Model.
]=]
function StationOverviewRowBuildHelper.getOrCreateRow(
	ui: OverviewUi, cleanup: any, rows: { [Instance]: OverviewRow }, record: Instance, kind: string, player: Player, onEggChanged: () -> ()
): OverviewRow
	const Existing = rows[record]
	if Existing then
		return Existing
	end

	const Owned = Janitor.new()
	const RowFrame = Instance.new("Frame")
	RowFrame.Name, RowFrame.Size = "Record_" .. record.Name, UDim2.new(1, -3, 0, if kind == "Pets" then 120 else 126)
	RowFrame.BackgroundColor3, RowFrame.BorderSizePixel = Color3.fromRGB(238, 210, 160), 0
	RowFrame.LayoutOrder, RowFrame.Parent = tonumber(record.Name) or 0, ui.Lists[kind]
	StationOverviewWidgetsHelper.applyBorder(RowFrame, WOOD_COLOR, 2)
	Owned:Add(RowFrame)

	const Title = StationOverviewWidgetsHelper.createText(RowFrame, "Name", "", UDim2.fromOffset(10, 8), UDim2.new(1, -120, 0, 29), nil)
	const Detail = StationOverviewWidgetsHelper.createText(RowFrame, "Detail", "", UDim2.fromOffset(10, 37), UDim2.new(1, -120, 0, 22), nil)
	Detail.TextSize = 17
	const Status = StationOverviewWidgetsHelper.createText(RowFrame, "Status", "", UDim2.fromOffset(10, 63), UDim2.new(1, -120, 0, 22), TEAL_COLOR)
	Status.TextSize = 17

	const Created: OverviewRow = {
		frame = RowFrame, title = Title, detail = Detail, status = Status, kind = kind,
		owned = Owned, preview = false, fill = nil, rarity = nil, income = nil, alignIncome = nil,
	}

	if kind == "Pets" then
		Title.TextSize, Title.Position, Title.Size = 33, UDim2.fromOffset(10, 6), UDim2.new(1, -120, 0, 39)
		Detail.TextSize, Detail.Position, Detail.Size = 25, UDim2.fromOffset(10, 48), UDim2.fromOffset(0, 30)
		Detail.AutomaticSize, Detail.TextTruncate = Enum.AutomaticSize.X, Enum.TextTruncate.None

		Status.TextSize, Status.TextScaled = 25, true
		const StatusLimit = Instance.new("UITextSizeConstraint")
		StatusLimit.MinTextSize, StatusLimit.MaxTextSize, StatusLimit.Parent = 15, 25, Status

		PetLabelStyle.name(Title)
		PetLabelStyle.money(Status)

		const function AlignIncome()
			if math.min(ui.Gui.AbsoluteSize.X, ui.Gui.AbsoluteSize.Y) < 650 then
				return
			end
			const UnscaledWidth = RowFrame.AbsoluteSize.X / ui.Scale.Scale
			const IncomeX = math.max(UnscaledWidth * 0.35, 10 + Detail.AbsoluteSize.X / ui.Scale.Scale + 12)
			Status.Position, Status.Size = UDim2.fromOffset(IncomeX, 48), UDim2.new(1, -IncomeX - 120, 0, 30)
		end

		Created.alignIncome = AlignIncome
		Owned:Add(Detail:GetPropertyChangedSignal("AbsoluteSize"):Connect(AlignIncome))
		Owned:Add(RowFrame:GetPropertyChangedSignal("AbsoluteSize"):Connect(AlignIncome))
		AlignIncome()

		const UnequipBtn = StationOverviewWidgetsHelper.createAction(RowFrame, "Unequip", "Unequip", UDim2.fromOffset(8, 82), UDim2.fromOffset(142, 33))
		UnequipBtn.Label.FontFace = PetLabelStyle.Font
		Owned:Add(UnequipBtn.Activated:Connect(function()
			if player:GetAttribute("UiAtStation") == true then
				EggsPetsNetwork.packets.PetInventoryAction.send({
					action = "Unequip",
					id = record.Name,
				})
			end
		end))
	else
		Owned:Add(record:GetAttributeChangedSignal("ReadyAt"):Connect(onEggChanged))
		Owned:Add(record:GetAttributeChangedSignal("HatchStartedAt"):Connect(onEggChanged))
		Owned:Add(record.AncestryChanged:Connect(onEggChanged))

		const Track = Instance.new("Frame")
		Track.Name, Track.Position, Track.Size = "Progress", UDim2.fromOffset(10, 97), UDim2.new(1, -134, 0, 12)
		Track.BackgroundColor3, Track.BorderSizePixel, Track.Parent = WOOD_COLOR, 0, RowFrame
		StationOverviewWidgetsHelper.applyBorder(Track, WOOD_COLOR, 1)

		const Fill = Instance.new("Frame")
		Fill.Name, Fill.Size, Fill.BackgroundColor3, Fill.BorderSizePixel, Fill.Parent = "Fill", UDim2.fromScale(0, 1), TEAL_COLOR, 0, Track

		const FillCorner = Instance.new("UICorner")
		FillCorner.CornerRadius, FillCorner.Parent = UDim.new(0, 6), Fill
		Created.fill = Fill
	end

	StationOverviewRowBuildHelper.resizeRow(ui, Created)
	rows[record] = Created
	cleanup:Add(Owned, "Destroy", record)
	return Created
end

return StationOverviewRowBuildHelper
