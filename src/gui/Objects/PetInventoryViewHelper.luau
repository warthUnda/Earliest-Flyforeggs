--!strict
--!native
--!optimize 2

-- Services --
const GamepadService = game:GetService("GamepadService") :: GamepadService
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PlayerScripts = Players.LocalPlayer:WaitForChild("PlayerScripts") :: PlayerScripts
const ClientEggsPetsController = PlayerScripts:WaitForChild("Client"):WaitForChild("Objects"):WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const EggsPetsUtilities = Utilities:WaitForChild("EggsPets") :: Folder
const NetworkController = Utilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsUtilities:WaitForChild("info"):WaitForChild("EggPetPools"))
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const PetTraitVisuals = require(ClientEggsPetsController:WaitForChild("PetTraitVisuals"))
const PetInventoryUiHelper = require(script.Parent:WaitForChild("PetInventoryUiHelper"))

-- Configs --
export type HotbarUi = PetInventoryUiHelper.HotbarUi

export type PetCard = {
	button: TextButton,
	viewport: ViewportFrame,
	stroke: UIStroke,
	number: TextLabel,
	preview: Model?,
}

-- Tables --
const PetInventoryViewHelper = {
	createHotbarUi = PetInventoryUiHelper.createHotbarUi,
	layoutBar = PetInventoryUiHelper.layoutBar,
}

-- Functions --

-- ============================================================================
-- 1. CARD CREATION, VIEWPORT PREVIEWS & WORLD PLACEMENT RAYCAST
-- ============================================================================

--[=[
	Gets or creates a PetCard slot button in the hotbar ScrollingFrame.
	@param list Pets ScrollingFrame.
	@param cards Active petId-to-PetCard map.
	@param record PetInventory child Instance.
	@param onActivate Activation callback receiving (petId, button).
	@return PetCard or nil if PetName is invalid.
]=]
function PetInventoryViewHelper.getOrCreateCard(
	list: ScrollingFrame,
	cards: { [string]: PetCard },
	record: Instance,
	onActivate: (petId: string, button: TextButton) -> ()
): PetCard?
	const PetId = record.Name
	if cards[PetId] then
		return cards[PetId]
	end

	const PetName = record:GetAttribute("PetName")
	const Definition = if type(PetName) == "string" then EggPetPools.pets[PetName] else nil
	if not Definition then
		return nil
	end

	const Button = Instance.new("TextButton")
	Button.Name, Button.Text = "Pet_" .. PetId, ""
	Button.Size, Button.LayoutOrder = UDim2.fromOffset(64, 64), tonumber(PetId) or 0
	Button.BackgroundTransparency, Button.BorderSizePixel = 0.45, 0
	Button.BackgroundColor3, Button.Parent = Color3.fromRGB(15, 15, 15), list

	const Rounded = Instance.new("UICorner")
	Rounded.CornerRadius, Rounded.Parent = UDim.new(0, 8), Button

	const Stroke = Instance.new("UIStroke")
	Stroke.ApplyStrokeMode, Stroke.Thickness = Enum.ApplyStrokeMode.Border, 3
	Stroke.Color, Stroke.Enabled, Stroke.Parent = Color3.new(1, 1, 1), false, Button

	const Viewport = Instance.new("ViewportFrame")
	Viewport.Name, Viewport.Size, Viewport.BackgroundTransparency = "Preview", UDim2.fromScale(0.86, 0.86), 1
	Viewport.AnchorPoint, Viewport.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
	Viewport.Ambient, Viewport.LightColor = Color3.fromRGB(210, 210, 210), Color3.new(1, 1, 1)
	Viewport.LightDirection, Viewport.Active, Viewport.Parent = Vector3.new(-1, -1, -1), false, Button

	const SlotNumber = Instance.new("TextLabel")
	SlotNumber.Name, SlotNumber.Text, SlotNumber.BackgroundTransparency = "SlotNumber", "", 1
	SlotNumber.Position, SlotNumber.Size = UDim2.fromOffset(5, 2), UDim2.fromOffset(24, 18)
	SlotNumber.TextColor3, SlotNumber.TextSize = Color3.new(1, 1, 1), 14
	SlotNumber.FontFace = Font.fromName("BuilderSans", Enum.FontWeight.Bold)
	SlotNumber.TextXAlignment, SlotNumber.ZIndex, SlotNumber.Parent = Enum.TextXAlignment.Left, 3, Button

	Button.Activated:Connect(function()
		onActivate(PetId, Button)
	end)

	const Created: PetCard = { button = Button, viewport = Viewport, stroke = Stroke, number = SlotNumber, preview = nil }
	cards[PetId] = Created
	return Created
end

--[=[
	Clones and mounts a 3D pet model preview inside a visible hotbar card's ViewportFrame.
	@param card Target PetCard.
	@param record PetInventory record Instance.
]=]
function PetInventoryViewHelper.populatePreview(card: PetCard, record: Instance)
	const PetName = record:GetAttribute("PetName")
	if type(PetName) ~= "string" then
		return
	end
	const Definition = EggPetPools.pets[PetName]
	const PetsRoot = ReplicatedStorage:FindFirstChild("Pets")
	const RarityFolder = if PetsRoot and Definition then PetsRoot:FindFirstChild(Definition.rarity) else nil
	const Template = if RarityFolder and Definition then RarityFolder:FindFirstChild(Definition.model) else nil
	if not Template or not Template:IsA("Model") then
		return
	end

	const AnimSources = ReplicatedStorage:FindFirstChild("PetAnimationSources")
	const AnimSequence = if AnimSources then AnimSources:FindFirstChild(PetName) else nil
	const ExpectedDescendants = if AnimSequence then AnimSequence:GetAttribute("RigDescendantCount") else nil
	if type(ExpectedDescendants) ~= "number" or #Template:GetDescendants() ~= ExpectedDescendants then
		return
	end

	const ClonedModel = Template:Clone()
	PetTraitVisuals.apply(ClonedModel, tostring(record:GetAttribute("Mutation") or "Ordinary"))

	for _, Descendant: Instance in ipairs(ClonedModel:GetDescendants()) do
		if Descendant:IsA("LuaSourceContainer") then
			Descendant:Destroy()
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored, Descendant.CanCollide = true, false
			Descendant.CanTouch, Descendant.CanQuery = false, false
		elseif Descendant:IsA("ParticleEmitter") then
			Descendant.Enabled = false
		end
	end

	ClonedModel:PivotTo(ClonedModel:GetPivot().Rotation)
	const Bounds, BoundsSize = ClonedModel:GetBoundingBox()
	ClonedModel:PivotTo(ClonedModel:GetPivot() - Bounds.Position)

	const World = Instance.new("WorldModel")
	World.Parent = card.viewport
	ClonedModel.Parent = World

	const ViewportCamera = Instance.new("Camera")
	ViewportCamera.FieldOfView = 35
	const Distance = BoundsSize.Magnitude / (2 * math.tan(math.rad(ViewportCamera.FieldOfView / 2)))
	ViewportCamera.CFrame = CFrame.lookAt(Vector3.new(0.6, 0.35, -1).Unit * Distance, Vector3.zero)
	ViewportCamera.Parent = card.viewport
	card.viewport.CurrentCamera = ViewportCamera
	card.preview = ClonedModel
end

--[=[
	Clears any cloned 3D preview model and camera inside a PetCard's ViewportFrame.
	@param card Target PetCard.
]=]
function PetInventoryViewHelper.clearPreview(card: PetCard)
	for _, Child: Instance in ipairs(card.viewport:GetChildren()) do
		Child:Destroy()
	end
	card.preview = nil
	card.viewport.CurrentCamera = nil
end

--[=[
	Raycasts from a screen pointer position onto the player's own PlayerPlate and fires Place if hit.
	@param player LocalPlayer.
	@param playerGui Owning PlayerGui.
	@param selectedId Currently selected pet ID or nil.
	@param position Screen pixel coordinates.
	@param processed GameProcessedEvent flag.
	@param isStopped True after script teardown.
]=]
function PetInventoryViewHelper.placeAtScreenPoint(
	player: Player,
	playerGui: PlayerGui,
	selectedId: string?,
	position: Vector2,
	processed: boolean,
	isStopped: boolean
)
	const IsBlocked = isStopped
		or processed
		or player:GetAttribute("UiAtStation") ~= true
		or not selectedId
		or player:GetAttribute("NestCaptureState") == "Carrying"
		or GuiService.MenuIsOpen
		or UserInputService:GetFocusedTextBox() ~= nil
		or playerGui:GetAttribute("ControllerUiActive") == true
		or GamepadService.GamepadCursorEnabled
	if IsBlocked then
		return
	end

	const CurrentCamera, Character = Workspace.CurrentCamera, player.Character
	if not CurrentCamera or not Character or not selectedId then
		return
	end

	const Inventory = player:FindFirstChild("PetInventory")
	const Record = if Inventory then Inventory:FindFirstChild(selectedId) else nil
	const StationName = if Record then Record:GetAttribute("StationName") else nil
	const Station = if type(StationName) == "string" then Workspace:FindFirstChild(StationName) else nil
	if not Record or not Station then
		return
	end

	const ScreenRay = CurrentCamera:ScreenPointToRay(position.X, position.Y)
	const Params = RaycastParams.new()
	const Excluded = { Character :: Instance }
	const Fence = Station:FindFirstChild("Fence")
	if Fence then
		table.insert(Excluded, Fence)
	end
	Params.FilterDescendantsInstances = Excluded
	Params.RespectCanCollide = true

	const HitResult = Workspace:Raycast(ScreenRay.Origin, ScreenRay.Direction * 1000, Params)
	local HitPlate: Instance? = if HitResult then HitResult.Instance else nil
	while HitPlate and not string.match(HitPlate.Name, "^PlayerPlate[1-6]$") do
		HitPlate = HitPlate.Parent
	end
	if HitResult and HitPlate and Record:GetAttribute("StationName") == HitPlate.Name then
		EggsPetsNetwork.packets.PetInventoryAction.send({
			action = "Place",
			point = HitResult.Position,
		})
	end
end

return PetInventoryViewHelper
