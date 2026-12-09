--!strict
--!native
--!optimize 2

-- Services --
const TweenService = game:GetService("TweenService") :: TweenService
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
export type WorldPromptUi = {
	Gui: ScreenGui,
	World: BillboardGui,
	WorldButton: TextButton,
	WorldLabel: TextLabel,
	WorldHint: TextLabel,
	WorldKey: ImageLabel,
	WorldProgress: Frame,
}

export type PromptCallbacks = {
	OnShown: (inputType: Enum.ProximityPromptInputType) -> (),
	OnHidden: () -> (),
	OnResetHold: () -> (),
	OnTriggered: () -> (),
}

-- Tables --
const InstantGrowthHelper = {}

-- Functions --

-- ============================================================================
-- 1. WORLD BILLBOARD CONSTRUCTION & ELIGIBILITY QUERIES
-- ============================================================================

--[=[
	Constructs the world-space BillboardGui prompt hierarchy for instant egg growth.
	@param cleanup Root Janitor owning the ScreenGui and BillboardGui.
	@param playerGui Target PlayerGui container.
	@param maxRange Maximum prompt distance in studs.
	@param promptAsset Skin rbxassetid string.
	@return WorldPromptUi references table.
]=]
function InstantGrowthHelper.createWorldUi(
	cleanup: any,
	playerGui: PlayerGui,
	maxRange: number,
	promptAsset: string
): WorldPromptUi
	const Gui = cleanup:Add(Instance.new("ScreenGui")) :: ScreenGui
	Gui.Name, Gui.ResetOnSpawn, Gui.DisplayOrder = "InstantGrowthGui", false, 20
	Gui.Parent = playerGui

	const World = cleanup:Add(Instance.new("BillboardGui")) :: BillboardGui
	World.Name, World.Size = "InstantGrowthWorldPrompt", UDim2.fromOffset(236, 72)
	World.Enabled, World.Active, World.AlwaysOnTop, World.LightInfluence = false, false, false, 0
	World.MaxDistance, World.Parent = maxRange + 6, Gui

	const WorldButton = Instance.new("TextButton")
	WorldButton.Name, WorldButton.Text, WorldButton.BackgroundTransparency = "Hold", "", 1
	WorldButton.AutoButtonColor, WorldButton.Active = false, false
	WorldButton.Size, WorldButton.Parent = UDim2.fromScale(1, 1), World

	const Skin = Instance.new("ImageLabel")
	Skin.Name, Skin.Image, Skin.ScaleType = "Skin", promptAsset, Enum.ScaleType.Fit
	Skin.BackgroundTransparency, Skin.Size, Skin.Parent = 1, UDim2.fromScale(1, 1), WorldButton

	const WorldLabel = Instance.new("TextLabel")
	WorldLabel.Name, WorldLabel.BackgroundTransparency = "Label", 1
	WorldLabel.Font = Enum.Font.FredokaOne
	WorldLabel.TextColor3, WorldLabel.TextScaled, WorldLabel.Text =
		Color3.fromRGB(255, 245, 220), true, "Grow Instantly"
	WorldLabel.TextStrokeColor3, WorldLabel.TextStrokeTransparency = Color3.new(), 0
	WorldLabel.Position, WorldLabel.Size = UDim2.fromOffset(68, 9), UDim2.fromOffset(156, 25)
	WorldLabel.Parent = WorldButton

	const WorldHint = WorldLabel:Clone()
	WorldHint.Name = "Hint"
	WorldHint.Position, WorldHint.Size, WorldHint.Parent =
		UDim2.fromOffset(68, 38), UDim2.fromOffset(156, 22), WorldButton

	const WorldKey = Instance.new("ImageLabel")
	WorldKey.Name, WorldKey.BackgroundTransparency, WorldKey.ScaleType = "GamepadKey", 1, Enum.ScaleType.Fit
	WorldKey.Position, WorldKey.Size, WorldKey.Visible = UDim2.fromOffset(171, 37), UDim2.fromOffset(24, 24), false
	WorldKey.Parent = WorldButton

	const WorldProgress = Instance.new("Frame")
	WorldProgress.Name, WorldProgress.BorderSizePixel = "HoldProgress", 0
	WorldProgress.BackgroundColor3 = Color3.fromRGB(117, 210, 157)
	WorldProgress.Size, WorldProgress.Position = UDim2.fromOffset(0, 3), UDim2.fromOffset(10, 64)
	WorldProgress.Parent = WorldButton

	return {
		Gui = Gui,
		World = World,
		WorldButton = WorldButton,
		WorldLabel = WorldLabel,
		WorldHint = WorldHint,
		WorldKey = WorldKey,
		WorldProgress = WorldProgress,
	}
end

--[=[
	Attaches an InstantGrowthAttachment and custom ProximityPrompt to an eligible placed egg Model.
	@param ui WorldPromptUi references.
	@param targetCleanup Target Janitor cleaned when selection changes.
	@param model Target placed egg Model with a PrimaryPart.
	@param holdSeconds Prompt hold duration.
	@param maxRange Prompt activation range.
	@param callbacks Lifecycle event callbacks.
	@return Created ProximityPrompt.
]=]
function InstantGrowthHelper.attachTargetPrompt(
	ui: WorldPromptUi,
	targetCleanup: any,
	model: Model,
	holdSeconds: number,
	maxRange: number,
	callbacks: PromptCallbacks
): ProximityPrompt
	const Primary = model.PrimaryPart :: BasePart
	const Attachment = targetCleanup:Add(Instance.new("Attachment")) :: Attachment
	Attachment.Name, Attachment.Parent = "InstantGrowthAttachment", Primary
	const FootPos = model:GetAttribute("FootPosition")
	if typeof(FootPos) == "Vector3" then
		Attachment.WorldPosition = FootPos
	end

	const BoundsFrame, BoundsSize = model:GetBoundingBox()
	ui.World.Adornee = Attachment
	ui.World.StudsOffsetWorldSpace =
		Vector3.new(0, BoundsFrame.Position.Y + BoundsSize.Y / 2 - Attachment.WorldPosition.Y + 1.5, 0)

	const Prompt = targetCleanup:Add(Instance.new("ProximityPrompt")) :: ProximityPrompt
	Prompt.Name, Prompt.Style = "InstantGrowthPrompt", Enum.ProximityPromptStyle.Custom
	Prompt.ActionText, Prompt.ObjectText = "Grow instantly", "Egg"
	Prompt.KeyboardKeyCode, Prompt.GamepadKeyCode = Enum.KeyCode.E, Enum.KeyCode.ButtonX
	Prompt.HoldDuration, Prompt.MaxActivationDistance = holdSeconds, maxRange
	Prompt.RequiresLineOfSight, Prompt.ClickablePrompt = false, true
	Prompt.Parent = Attachment

	targetCleanup:Add(Prompt.PromptShown:Connect(callbacks.OnShown))
	targetCleanup:Add(Prompt.PromptHidden:Connect(callbacks.OnHidden))
	targetCleanup:Add(Prompt.PromptButtonHoldBegan:Connect(function()
		callbacks.OnResetHold()
		const WorldTween = targetCleanup:Add(
			TweenService:Create(ui.WorldProgress, TweenInfo.new(holdSeconds, Enum.EasingStyle.Linear), {
				Size = UDim2.fromOffset(216, 3),
			}),
			"Cancel",
			"WorldHoldTween"
		) :: Tween
		WorldTween:Play()
	end))
	targetCleanup:Add(Prompt.PromptButtonHoldEnded:Connect(callbacks.OnResetHold))
	targetCleanup:Add(Prompt.Triggered:Connect(function()
		callbacks.OnResetHold()
		callbacks.OnTriggered()
	end))

	return Prompt
end

--[=[
	Checks whether a placed egg model is currently eligible for instant growth.
	@param model Candidate egg Model.
	@param folder Owning PlacedEggs folder.
	@param userId LocalPlayer UserId.
	@param minimumRemaining Minimum remaining seconds required.
	@return True when eligible.
]=]
function InstantGrowthHelper.isEligible(
	model: Model?,
	folder: Instance?,
	userId: number,
	minimumRemaining: number
): boolean
	if not model or not folder or model.Parent ~= folder then
		return false
	end
	if model:GetAttribute("OwnerUserId") ~= userId or model:GetAttribute("HatchStartedAt") ~= nil then
		return false
	end
	const ReadyAt = model:GetAttribute("ReadyAt")
	return type(ReadyAt) == "number" and ReadyAt - Workspace:GetServerTimeNow() > minimumRemaining
end

--[=[
	Locates the PlacedEggs folder belonging to userId across PlayerPlate1..6.
	@param userId LocalPlayer UserId.
	@return PlacedEggs Instance or nil.
]=]
function InstantGrowthHelper.findOwnedFolder(userId: number): Instance?
	for Index = 1, 6 do
		const Station = Workspace:FindFirstChild("PlayerPlate" .. Index)
		const Candidate = if Station then Station:FindFirstChild("PlacedEggs") else nil
		if Candidate and Candidate:GetAttribute("OwnerUserId") == userId then
			return Candidate
		end
	end
	return nil
end

--[=[
	Finds the nearest eligible placed egg in front of the player and camera.
	@param records Tracked Model set in the PlacedEggs folder.
	@param folder Owning PlacedEggs folder.
	@param player LocalPlayer.
	@param maxRange Maximum search range in studs.
	@param minimumRemaining Minimum remaining seconds required.
	@return Nearest eligible egg Model or nil.
]=]
function InstantGrowthHelper.findNearestEgg(
	records: { [Model]: boolean },
	folder: Instance?,
	player: Player,
	maxRange: number,
	minimumRemaining: number
): Model?
	const Character = player.Character
	const CurrentCamera = Workspace.CurrentCamera
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if not RootPart or not RootPart:IsA("BasePart") or not CurrentCamera or not Humanoid or Humanoid.Health <= 0 then
		return nil
	end

	local NearestModel: Model? = nil
	local BestDistance = maxRange
	const RootPos = RootPart.Position
	const RootLook = Vector3.new(RootPart.CFrame.LookVector.X, 0, RootPart.CFrame.LookVector.Z)
	const CameraPos = CurrentCamera.CFrame.Position
	const CameraLook = CurrentCamera.CFrame.LookVector

	for CandidateModel in pairs(records) do
		const Primary = CandidateModel.PrimaryPart
		if not Primary or not InstantGrowthHelper.isEligible(CandidateModel, folder, player.UserId, minimumRemaining) then
			continue
		end
		const FootPosition = CandidateModel:GetAttribute("FootPosition")
		if typeof(FootPosition) ~= "Vector3" then
			continue
		end

		const Delta = FootPosition - RootPos
		const Distance = Delta.Magnitude
		if Distance > BestDistance then
			continue
		end

		const FlatDelta = Vector3.new(Delta.X, 0, Delta.Z)
		const FacingVector = Primary.Position - CameraPos
		const IsCharacterFacing = FlatDelta.Magnitude <= 0.1 or RootLook:Dot(FlatDelta.Unit) >= 0.35
		const IsCameraFacing = FacingVector.Magnitude > 0 and CameraLook:Dot(FacingVector.Unit) >= 0.35
		if IsCharacterFacing and IsCameraFacing then
			NearestModel, BestDistance = CandidateModel, Distance
		end
	end

	return NearestModel
end

return InstantGrowthHelper
