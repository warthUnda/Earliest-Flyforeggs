--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))

-- Configs --
const OWNS_CLOSE_SCREENS = table.freeze({
	SettingsGui = true,
	WeaponsGui = true,
	GearShopGui = true,
	ShopGui = true,
})

type CloseLayout = {
	anchor: Vector2,
	position: UDim2,
	size: UDim2,
	buttonSize: UDim2,
	buttonAnchor: Vector2,
	buttonPosition: UDim2,
}

-- Tables --
const RusticScreenScaleHelper = {}

-- Functions --

-- ============================================================================
-- 1. RESPONSIVE SCREEN & CLOSE HITBOX BINDING
-- ============================================================================

--[=[
	Binds responsive safe-area scaling and touch-friendly close-button sizing to a Rustic ScreenGui.
	@param playerGui Owning PlayerGui.
	@param cleanup Root Janitor.
	@param screens Active screen-to-Janitor map.
	@param candidate Instance being inspected.
]=]
function RusticScreenScaleHelper.bindScreen(
	playerGui: PlayerGui,
	cleanup: any,
	screens: { [ScreenGui]: any },
	candidate: Instance
)
	if
		not candidate:IsA("ScreenGui")
		or candidate:GetAttribute("Rustic") ~= true
		or candidate.Name == "GameUiNavigation"
		or screens[candidate]
	then
		return
	end

	const Root = candidate:FindFirstChildWhichIsA("Frame")
	if not Root or Root.Size.X.Offset <= 0 or Root.Size.Y.Offset <= 0 then
		return
	end

	const Owned = Janitor.new()
	screens[candidate] = Owned
	cleanup:Add(Owned, "Destroy", candidate)

	const ExistingScale = Root:FindFirstChild("ResponsiveScale")
	const CreatedScale = not ExistingScale or not ExistingScale:IsA("UIScale")
	local ScaleNode: UIScale
	if ExistingScale and ExistingScale:IsA("UIScale") then
		ScaleNode = ExistingScale
	else
		const NewScale = Instance.new("UIScale")
		NewScale.Name = "ResponsiveScale"
		NewScale.Parent = Root
		ScaleNode = NewScale
	end

	const OriginalAnchor, OriginalPosition, OriginalScale = Root.AnchorPoint, Root.Position, ScaleNode.Scale
	const OriginalInsets, OriginalActive = candidate.ScreenInsets, Root.Active
	candidate.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	const CloseFrameChild = Root:FindFirstChild("CloseFrame")
	const CloseFrame: GuiObject? = if CloseFrameChild and CloseFrameChild:IsA("GuiObject") then CloseFrameChild else nil
	const OwnsClose = OWNS_CLOSE_SCREENS[candidate.Name] == true

	local CloseButton: GuiButton? = nil
	if CloseFrame then
		CloseButton = CloseFrame:FindFirstChildWhichIsA("GuiButton")
	else
		const UtilityClose = Root:FindFirstChild("UtilityCloseButton")
		if UtilityClose and UtilityClose:IsA("GuiButton") then
			CloseButton = UtilityClose
		end
	end

	const CloseParent: GuiObject? = if CloseButton then (CloseFrame or CloseButton) else nil
	const SavedCloseLayout: CloseLayout? = if CloseParent and CloseButton
		then {
			anchor = CloseParent.AnchorPoint,
			position = CloseParent.Position,
			size = CloseParent.Size,
			buttonSize = CloseButton.Size,
			buttonAnchor = CloseButton.AnchorPoint,
			buttonPosition = CloseButton.Position,
		}
		else nil

	Root.Active = true
	Root.AnchorPoint, Root.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)

	Owned:Add(function()
		candidate.ScreenInsets, Root.Active = OriginalInsets, OriginalActive
		Root.AnchorPoint, Root.Position = OriginalAnchor, OriginalPosition
		if SavedCloseLayout and CloseParent and CloseButton then
			CloseParent.AnchorPoint, CloseParent.Position, CloseParent.Size =
				SavedCloseLayout.anchor, SavedCloseLayout.position, SavedCloseLayout.size
			CloseButton.Size = SavedCloseLayout.buttonSize
		end
		if CreatedScale then
			ScaleNode:Destroy()
		else
			ScaleNode.Scale = OriginalScale
		end
	end, true)

	const function Resize()
		const Available = candidate.AbsoluteSize
		if Available.X <= 0 or Available.Y <= 0 or Root.Size.X.Offset <= 0 or Root.Size.Y.Offset <= 0 then
			return
		end

		const RawMenuScale = candidate:GetAttribute("MenuScale")
		const MenuScale = if type(RawMenuScale) == "number" then RawMenuScale else 1
		const FitFactor = if candidate:GetAttribute("LayoutFitted")
			then 1
			else math.min(Available.X * 0.9 / Root.Size.X.Offset, Available.Y * 0.88 / Root.Size.Y.Offset, 1.5)
		ScaleNode.Scale = MenuScale * FitFactor

		if not SavedCloseLayout or not CloseParent or not CloseButton then
			return
		end

		const MinDimension = math.min(Available.X, Available.Y)
		if OwnsClose and UserInputService.TouchEnabled and MinDimension >= 650 then
			const HitPixels = math.ceil(44 / ScaleNode.Scale)
			CloseButton.Position = if CloseFrame
				then UDim2.fromScale(0.5, 0.5)
				else SavedCloseLayout.position
					+ UDim2.new(
						SavedCloseLayout.size.X.Scale * (0.5 - SavedCloseLayout.anchor.X),
						SavedCloseLayout.size.X.Offset * (0.5 - SavedCloseLayout.anchor.X),
						SavedCloseLayout.size.Y.Scale * (0.5 - SavedCloseLayout.anchor.Y),
						SavedCloseLayout.size.Y.Offset * (0.5 - SavedCloseLayout.anchor.Y)
					)
			CloseButton.AnchorPoint = Vector2.new(0.5, 0.5)
			CloseButton.Size = UDim2.fromOffset(
				math.max(SavedCloseLayout.buttonSize.X.Offset, HitPixels),
				math.max(SavedCloseLayout.buttonSize.Y.Offset, HitPixels)
			)
		elseif OwnsClose and MinDimension >= 650 then
			CloseButton.AnchorPoint, CloseButton.Position, CloseButton.Size =
				SavedCloseLayout.buttonAnchor, SavedCloseLayout.buttonPosition, SavedCloseLayout.buttonSize
		elseif not OwnsClose then
			const MinCloseSide = math.min(SavedCloseLayout.buttonSize.X.Offset, SavedCloseLayout.buttonSize.Y.Offset)
			if ScaleNode.Scale < 44 / MinCloseSide then
				const HitPixels = math.ceil(44 / ScaleNode.Scale)
				CloseParent.AnchorPoint, CloseParent.Position, CloseParent.Size =
					Vector2.new(1, 0), UDim2.new(1, -8, 0, 4), UDim2.fromOffset(HitPixels, HitPixels)
				if CloseFrame then
					CloseButton.Size = UDim2.fromScale(1, 1)
				end
			else
				CloseParent.AnchorPoint, CloseParent.Position, CloseParent.Size =
					SavedCloseLayout.anchor, SavedCloseLayout.position, SavedCloseLayout.size
				CloseButton.Size = SavedCloseLayout.buttonSize
			end
		end
	end

	Owned:Add(candidate:GetPropertyChangedSignal("AbsoluteSize"):Connect(Resize))
	Owned:Add(UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(Resize))
	Owned:Add(candidate:GetAttributeChangedSignal("MenuScale"):Connect(Resize))
	Owned:Add(candidate:GetAttributeChangedSignal("LayoutFitted"):Connect(Resize))
	Owned:Add(Root:GetPropertyChangedSignal("Size"):Connect(Resize))
	Owned:Add(Root:GetPropertyChangedSignal("AbsoluteSize"):Connect(Resize))
	Owned:Add(candidate:GetPropertyChangedSignal("Enabled"):Connect(Resize))
	Owned:Add(candidate.AncestryChanged:Connect(function()
		if not candidate:IsDescendantOf(playerGui) then
			screens[candidate] = nil
			cleanup:Remove(candidate)
		end
	end))
	Resize()
end

return RusticScreenScaleHelper
