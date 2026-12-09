--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const UiCore = Utilities:WaitForChild("UI"):WaitForChild("Core") :: Folder
const NetworkController = Utilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))

-- Tables --
const PetIndexUnlockHelper = {}

-- Functions --

-- ============================================================================
-- 1. TRAIL UNLOCK FLYOVER & UNREAD SYNC
-- ============================================================================

--[=[
	Mounts the TrailUnlockGui fly-to-button animation and unread trail acknowledgement handler.
	@param player LocalPlayer.
	@param playerGui Owning PlayerGui.
	@param baseGui PetIndexGui ScreenGui.
	@param indexButton HUD Index button destination for the fly animation.
	@param cleanup Owning Janitor.
	@param isDestroyed Query returning true after controller teardown.
	@return readTrails callback marking unread trails read when PetIndexGui is open.
]=]
function PetIndexUnlockHelper.mountUnlockPresenter(
	player: Player,
	playerGui: PlayerGui,
	baseGui: ScreenGui,
	indexButton: GuiButton,
	cleanup: any,
	isDestroyed: () -> boolean
): () -> ()
	const UnlockCleanup = Janitor.new()
	cleanup:Add(UnlockCleanup, "Destroy")

	const UnlockGui = Instance.new("ScreenGui")
	UnlockGui.Name = "TrailUnlockGui"
	UnlockGui.ResetOnSpawn = false
	UnlockGui.DisplayOrder = baseGui.DisplayOrder + 20
	UnlockGui.ScreenInsets = baseGui.ScreenInsets
	UnlockGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	UnlockGui.Enabled = false
	UnlockGui.Parent = playerGui
	cleanup:Add(UnlockGui)

	const UnlockRoot = Instance.new("Frame")
	UnlockRoot.Name = "AnimationBounds"
	UnlockRoot.BackgroundTransparency = 1
	UnlockRoot.Size = UDim2.fromScale(1, 1)
	UnlockRoot.Active = false
	UnlockRoot.Selectable = false
	UnlockRoot.Interactable = false
	UnlockRoot.Parent = UnlockGui

	local PendingUnlocks = 0
	local IsShowingUnlock = false

	local ShowNextUnlock: () -> ()
	ShowNextUnlock = function()
		if IsShowingUnlock or PendingUnlocks == 0 or isDestroyed() then
			return
		end

		local Zone = 1
		while bit32.band(PendingUnlocks, bit32.lshift(1, Zone - 1)) == 0 do
			Zone += 1
		end
		PendingUnlocks = bit32.band(PendingUnlocks, bit32.bnot(bit32.lshift(1, Zone - 1)))
		IsShowingUnlock = true
		UnlockGui.Enabled = true

		const Icon = UnlockCleanup:Add(Instance.new("ImageLabel")) :: ImageLabel
		Icon.Name = "UnlockedTrail"
		Icon.BackgroundTransparency = 1
		Icon.Image = RusticAssets.IndexTrails[Zone]
		Icon.ScaleType = Enum.ScaleType.Fit
		Icon.AnchorPoint = Vector2.new(0.5, 0.5)
		Icon.Position = UDim2.fromScale(0.5, 0.5)
		const IconSize = math.clamp(math.min(UnlockGui.AbsoluteSize.X, UnlockGui.AbsoluteSize.Y) * 0.3, 80, 164)
		Icon.Size = UDim2.fromOffset(IconSize, IconSize)
		Icon.Active = false
		Icon.Selectable = false
		Icon.Interactable = false
		Icon.Parent = UnlockRoot

		UnlockCleanup:Add(
			task.delay(0.55, function()
				UnlockCleanup:RemoveNoClean("Hold")
				const TargetCenter = indexButton.AbsolutePosition + indexButton.AbsoluteSize / 2 - UnlockRoot.AbsolutePosition
				const FlyTween = UnlockCleanup:Add(
					TweenService:Create(Icon, TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
						Position = UDim2.fromOffset(TargetCenter.X, TargetCenter.Y),
						Size = UDim2.fromOffset(24, 24),
						ImageTransparency = 1,
					}),
					"Cancel"
				) :: Tween
				FlyTween:Play()

				UnlockCleanup:Add(
					task.delay(0.8, function()
						UnlockCleanup:RemoveNoClean("Finish")
						UnlockCleanup:Cleanup()
						IsShowingUnlock = false
						UnlockGui.Enabled = false
						ShowNextUnlock()
					end),
					true,
					"Finish"
				)
			end),
			true,
			"Hold"
		)
	end

	local PreviousUnread = 0
	const function AnimateUnread()
		const Mask = player:GetAttribute("UnreadIndexTrails")
		if type(Mask) ~= "number" then
			return
		end
		-- Four distinct zone bits bound the queue, including completions before UI startup.
		PendingUnlocks = bit32.bor(PendingUnlocks, bit32.band(Mask, bit32.bnot(PreviousUnread)))
		PreviousUnread = Mask
		ShowNextUnlock()
	end

	cleanup:Add(player:GetAttributeChangedSignal("UnreadIndexTrails"):Connect(AnimateUnread))
	AnimateUnread()

	const function ReadTrails()
		const Mask = player:GetAttribute("UnreadIndexTrails")
		if baseGui.Enabled and type(Mask) == "number" and Mask > 0 then
			EggsPetsNetwork.packets.PetInventoryAction.send({
				action = "ReadIndex",
				mask = Mask,
			})
		end
	end

	cleanup:Add(player:GetAttributeChangedSignal("UnreadIndexTrails"):Connect(ReadTrails))
	ReadTrails()

	return ReadTrails
end

return PetIndexUnlockHelper
