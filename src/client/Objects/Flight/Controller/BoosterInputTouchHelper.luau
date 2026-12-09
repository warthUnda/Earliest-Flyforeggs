--!strict
--!native
--!optimize 2

-- Services --
const CollectionService = game:GetService("CollectionService") :: CollectionService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const BoosterCatalog = require(ReplicatedStorage.Shared.Utilities.Flight.Core.BoosterCatalog)

-- Configs --
const ONBOARDING_ARROW_TAG = "OnboardingArrowTarget"

-- Tables --
const BoosterInputTouchHelper = {}

-- Functions --
-- ============================================================================
-- 1. TOUCH JUMP BUTTON WATCHER & SESSION ELIGIBILITY
-- ============================================================================

--[=[
	Checks whether a TouchGui JumpButton and all its UI ancestors are currently visible.
	@param JumpButton GuiButton? -- TouchGui JumpButton instance.
	@param RootPlayerGui PlayerGui -- Local player's PlayerGui root.
	@return boolean -- True when the native touch jump button is visible on screen.
]=]
function BoosterInputTouchHelper.IsJumpButtonAvailable(JumpButton: GuiButton?, RootPlayerGui: PlayerGui): boolean
	if JumpButton == nil then
		return false
	end
	local Ancestor: Instance? = JumpButton
	while Ancestor and Ancestor ~= RootPlayerGui do
		const HiddenGui = (Ancestor:IsA("GuiObject") and not Ancestor.Visible)
			or (Ancestor:IsA("ScreenGui") and not Ancestor.Enabled)
		if HiddenGui then
			return false
		end
		Ancestor = Ancestor.Parent
	end
	return true
end

--[=[
	Updates OnboardingArrowTarget tags and fallback button visibility for touch boost onboarding.
	@param TargetPlayer Player -- LocalPlayer reference.
	@param RootPlayerGui PlayerGui -- LocalPlayer PlayerGui.
	@param Bound boolean -- Whether ContextActionService boost action is bound.
	@param JumpButton GuiButton? -- TouchGui JumpButton reference.
	@param FallbackButton GuiButton? -- ContextActionService fallback boost button.
]=]
function BoosterInputTouchHelper.SyncTouchArrows(
	TargetPlayer: Player,
	RootPlayerGui: PlayerGui,
	Bound: boolean,
	JumpButton: GuiButton?,
	FallbackButton: GuiButton?
)
	const Guided = TargetPlayer:GetAttribute("OnboardingStage") == "Boost"
	const IsTouch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	const JumpAvailable = BoosterInputTouchHelper.IsJumpButtonAvailable(JumpButton, RootPlayerGui)

	if JumpButton then
		if Guided and Bound and JumpAvailable and IsTouch then
			CollectionService:AddTag(JumpButton, ONBOARDING_ARROW_TAG)
		else
			CollectionService:RemoveTag(JumpButton, ONBOARDING_ARROW_TAG)
		end
	end
	if FallbackButton then
		FallbackButton.Visible = not JumpAvailable
		if Guided and not JumpAvailable and IsTouch then
			CollectionService:AddTag(FallbackButton, ONBOARDING_ARROW_TAG)
		else
			CollectionService:RemoveTag(FallbackButton, ONBOARDING_ARROW_TAG)
		end
	end
end

--[=[
	Attaches visibility and touch input pass-through listeners when TouchGui.JumpButton appears.
	@param Candidate Instance -- Newly added PlayerGui descendant.
	@param RootPlayerGui PlayerGui -- LocalPlayer PlayerGui.
	@param RootCleanup any -- Root BoosterInput Janitor.
	@param OnJumpButtonChanged (NextButton: GuiButton?) -> () -- Setter updating the tracked JumpButton reference.
	@param OnTouchBegin (InputObj: InputObject) -> () -- Callback invoked on touch InputBegan.
	@param OnTouchEnd (InputObj: InputObject) -> () -- Callback invoked on touch InputEnded.
	@param OnVisibilityChanged () -> () -- Callback refreshing touch arrow tags and hints.
]=]
function BoosterInputTouchHelper.WatchJumpButton(
	Candidate: Instance,
	RootPlayerGui: PlayerGui,
	RootCleanup: any,
	OnJumpButtonChanged: (NextButton: GuiButton?) -> (),
	OnTouchBegin: (InputObj: InputObject) -> (),
	OnTouchEnd: (InputObj: InputObject) -> (),
	OnVisibilityChanged: () -> ()
)
	if not Candidate:IsA("GuiButton") or Candidate.Name ~= "JumpButton" or not Candidate:FindFirstAncestor("TouchGui") then
		return
	end
	RootCleanup:Remove("JumpButton")
	OnJumpButtonChanged(Candidate)

	const Owner = Janitor.new()
	RootCleanup:Add(Owner, "Destroy", "JumpButton")
	local Ancestor: Instance? = Candidate
	while Ancestor and Ancestor ~= RootPlayerGui do
		if Ancestor:IsA("GuiObject") then
			Owner:Add(Ancestor:GetPropertyChangedSignal("Visible"):Connect(OnVisibilityChanged))
		elseif Ancestor:IsA("ScreenGui") then
			Owner:Add(Ancestor:GetPropertyChangedSignal("Enabled"):Connect(OnVisibilityChanged))
		end
		Ancestor = Ancestor.Parent
	end

	Owner:Add(Candidate.InputBegan:Connect(OnTouchBegin))
	Owner:Add(Candidate.InputEnded:Connect(OnTouchEnd))
	Owner:Add(Candidate.AncestryChanged:Connect(function()
		if not Candidate:IsDescendantOf(RootPlayerGui) then
			CollectionService:RemoveTag(Candidate, ONBOARDING_ARROW_TAG)
			OnJumpButtonChanged(nil)
			OnVisibilityChanged()
		end
	end))
	OnVisibilityChanged()
end

--[=[
	Resolves the active GlideSession folder, BoosterUse RemoteEvent, and catalog entry when booster flight is eligible.
	@param TargetPlayer Player -- LocalPlayer reference.
	@return Folder? -- Active GlideSession folder or nil.
	@return RemoteEvent? -- Active BoosterUse RemoteEvent or nil.
	@return BoosterCatalog.Entry? -- Equipped booster catalog entry or nil.
]=]
function BoosterInputTouchHelper.ResolveSession(
	TargetPlayer: Player
): (Folder?, RemoteEvent?, BoosterCatalog.Entry?)
	const Character = TargetPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const HumanoidObj = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const SessionFolder = if Root then Root:FindFirstChild("GlideSession") else nil
	const UseRemote = if SessionFolder then SessionFolder:FindFirstChild("BoosterUse") else nil
	const Velocity = if SessionFolder then SessionFolder:FindFirstChild("Velocity") else nil
	const Visual = if Character then Character:FindFirstChild("EquippedBooster") else nil
	const BoosterId = if Visual then Visual:GetAttribute("BoosterId") else nil
	const BoosterEntry = if type(BoosterId) == "string" then BoosterCatalog.Entries[BoosterId] else nil

	if
		not Root
		or not Root:IsDescendantOf(Workspace)
		or Root:FindFirstChild("SledRiderWeld")
		or not HumanoidObj
		or HumanoidObj.Health <= 0
		or not SessionFolder
		or not SessionFolder:IsA("Folder")
		or not UseRemote
		or not UseRemote:IsA("RemoteEvent")
		or not Velocity
		or not Velocity:IsA("LinearVelocity")
		or not Velocity.Enabled
		or not Visual
		or not Visual:IsA("Model")
		or not BoosterEntry
		or SessionFolder:GetAttribute("BoosterGroup") == nil
	then
		return nil, nil, nil
	end
	return SessionFolder, UseRemote, BoosterEntry
end

return BoosterInputTouchHelper
