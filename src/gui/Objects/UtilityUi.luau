--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const DailyRewardRules = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("DailyRewardRules"))
const UtilityUiCommonHelper = require(script.Parent:WaitForChild("UtilityUiCommonHelper"))
const UtilityUiDailyHelper = require(script.Parent:WaitForChild("UtilityUiDailyHelper"))
const UtilityUiDispatchHelper = require(script.Parent:WaitForChild("UtilityUiDispatchHelper"))
const UtilityUiBindHelper = require(script.Parent:WaitForChild("UtilityUiBindHelper"))

-- Configs --
export type DailyState = DailyRewardRules.Progress
export type Result = UtilityUiDispatchHelper.Result
export type Callbacks = {
	redeemCode: ((string) -> Result)?,
	claimDailyReward: ((number) -> Result)?,
}

export type UtilityUiController = {
	showMessage: (message: string) -> (),
	confirm: (message: string, callback: (boolean) -> ()) -> (),
	openCode: () -> (),
	openDailyRewards: () -> (),
	openSettings: () -> (),
	setDailyRewards: (state: DailyState?) -> (),
	destroy: () -> (),
}

type SessionRecord = {
	dailyOpened: any,
	controller: UtilityUiController?,
}

-- Tables --
const UtilityUi = {}
const ActiveSessions = setmetatable({}, { __mode = "k" }) :: { [PlayerGui]: SessionRecord }

-- Functions --

-- ============================================================================
-- 1. UTILITY UI CONTROLLER MOUNT
-- ============================================================================

--[=[
	Mounts CodeGui, DailyRewardsGui, GenericPopupGui, SettingsButtonGui, and SettingsGui controllers.
	@param playerGui Target PlayerGui container.
	@param initialCallbacks Optional RPC handlers for code redemption and daily reward claiming.
	@return UtilityUiController handle.
]=]
function UtilityUi.mount(playerGui: PlayerGui, initialCallbacks: Callbacks?): UtilityUiController
	const Handlers: Callbacks = initialCallbacks or {}
	local Session = ActiveSessions[playerGui]
	if not Session then
		Session = { dailyOpened = Charm.atom(false), controller = nil }
		ActiveSessions[playerGui] = Session
	end
	if Session.controller then
		Session.controller.destroy()
	end

	const Cleanup = Janitor.new()
	const Screens = {} :: { [string]: ScreenGui }
	const Bindings = {} :: { [ScreenGui]: any }
	local IsAlive = true
	const DailyStateAtom = Charm.atom(nil :: DailyState?)
	const PendingAtoms = { code = Charm.atom(false), daily = Charm.atom(false) }
	local ActiveConfirmation: ((boolean) -> ())? = nil
	const PanelOpenAtoms: { [string]: any } = {
		CodeGui = Charm.atom(false),
		DailyRewardsGui = Charm.atom(false),
		SettingsGui = Charm.atom(false),
		GenericPopupGui = Charm.atom(false),
	}
	const PopupStateAtom = Charm.atom(nil :: UtilityUiCommonHelper.PopupState?)
	const Controller = {} :: UtilityUiController
	Session.controller = Controller

	const function CheckAlive(): boolean
		return IsAlive
	end

	const function SetOpen(ScreenName: string, IsEnabled: boolean)
		const IsReady = LocalPlayer:GetAttribute("PlayerDataReady") == true and LocalPlayer:GetAttribute("OnboardingComplete") == true
		if ScreenName == "DailyRewardsGui" and IsEnabled and not IsReady then
			return
		end
		const TargetGui, OpenAtom = Screens[ScreenName], PanelOpenAtoms[ScreenName]
		if TargetGui and TargetGui.Parent == playerGui and OpenAtom then
			OpenAtom(TargetGui.Enabled)
			OpenAtom(IsEnabled)
		end
	end

	const function FinishConfirmation(WasAccepted: boolean)
		const Callback = ActiveConfirmation
		ActiveConfirmation = nil
		SetOpen("GenericPopupGui", false)
		if Callback then
			task.defer(Callback, WasAccepted)
		end
	end

	const function ShowPopup(Message: string, Callback: ((boolean) -> ())?)
		FinishConfirmation(false)
		const PopupGui = Screens.GenericPopupGui
		const IsPopupValid = IsAlive
			and UtilityUiCommonHelper.findPath(PopupGui, "GenericPopupFrame.GenericPopupLabel.GenericPopupText")
			and UtilityUiCommonHelper.findPath(PopupGui, "GenericPopupFrame.OKFrame")
			and UtilityUiCommonHelper.findPath(PopupGui, "GenericPopupFrame.YesNoFrame")
		if not IsPopupValid then
			if Callback then
				task.defer(Callback, false)
			end
			return
		end
		ActiveConfirmation = Callback
		PopupStateAtom({ message = Message, confirm = Callback ~= nil })
		SetOpen("GenericPopupGui", true)
	end

	function Controller.showMessage(message: string)
		ShowPopup(message, nil)
	end
	function Controller.confirm(message: string, callback: (boolean) -> ())
		ShowPopup(message, callback)
	end
	function Controller.openCode()
		SetOpen("CodeGui", true)
	end
	function Controller.openDailyRewards()
		SetOpen("DailyRewardsGui", true)
	end
	function Controller.openSettings()
		SetOpen("SettingsGui", true)
	end

	const function OpenDailyWhenReady()
		const CurrentState = DailyStateAtom()
		const IsReady = LocalPlayer:GetAttribute("PlayerDataReady") == true
			and LocalPlayer:GetAttribute("UiAtStation") == true
			and LocalPlayer:GetAttribute("OnboardingComplete") == true
		if IsAlive and not Session.dailyOpened() and Screens.DailyRewardsGui ~= nil and CurrentState ~= nil and IsReady then
			if DailyRewardRules.claimable(CurrentState, Workspace:GetServerTimeNow()) then
				SetOpen("DailyRewardsGui", true)
				Session.dailyOpened(true)
			end
		end
	end

	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(OpenDailyWhenReady))
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("OnboardingComplete"):Connect(OpenDailyWhenReady))
	Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(OpenDailyWhenReady))

	const function RenderDaily()
		UtilityUiDailyHelper.renderDaily(Screens.DailyRewardsGui, DailyStateAtom(), PendingAtoms.daily() == true, Handlers.claimDailyReward ~= nil)
	end

	function Controller.setDailyRewards(state: DailyState?)
		if not IsAlive then
			return
		end
		Cleanup:Remove("DailyReset")
		DailyStateAtom(if state then table.clone(state) else nil)
		OpenDailyWhenReady()
		if state then
			const Now = Workspace:GetServerTimeNow()
			const WorkerThread = task.delay((math.floor(Now / 86400) + 1) * 86400 - Now + 0.05, function()
				if IsAlive then
					Controller.setDailyRewards(DailyStateAtom())
				end
			end)
			Cleanup:Add(function()
				if WorkerThread ~= coroutine.running() and coroutine.status(WorkerThread) ~= "dead" then
					task.cancel(WorkerThread)
				end
			end, true, "DailyReset")
		end
	end

	const BindContext: UtilityUiBindHelper.ScreenBindContext = {
		playerGui = playerGui,
		cleanup = Cleanup,
		screens = Screens,
		bindings = Bindings,
		panelOpenAtoms = PanelOpenAtoms,
		popupStateAtom = PopupStateAtom,
		dailyStateAtom = DailyStateAtom,
		pendingAtoms = PendingAtoms,
		handlers = Handlers,
		checkAlive = CheckAlive,
		setOpen = SetOpen,
		finishConfirmation = FinishConfirmation,
		openDailyWhenReady = OpenDailyWhenReady,
		renderDaily = RenderDaily,
		showMessage = Controller.showMessage,
		openCode = Controller.openCode,
		openDailyRewards = Controller.openDailyRewards,
		openSettings = Controller.openSettings,
	}

	const function BindGui(Candidate: Instance)
		UtilityUiBindHelper.bindGui(Candidate, BindContext)
	end

	for _, ChildGui: Instance in ipairs(playerGui:GetChildren()) do
		BindGui(ChildGui)
	end
	Cleanup:Add(playerGui.ChildAdded:Connect(BindGui))

	local IsQueued = false
	Cleanup:Add(playerGui.DescendantAdded:Connect(function()
		if IsQueued then
			return
		end
		IsQueued = true
		task.defer(function()
			IsQueued = false
			if IsAlive then
				for _, ChildGui: Instance in ipairs(playerGui:GetChildren()) do
					BindGui(ChildGui)
				end
			end
		end)
	end))

	function Controller.destroy()
		if not IsAlive then
			return
		end
		IsAlive = false
		FinishConfirmation(false)
		for ScreenName: string in pairs(Screens) do
			if ScreenName ~= "SettingsButtonGui" then
				SetOpen(ScreenName, false)
			end
		end
		Cleanup:Destroy()
		if Session.controller == Controller then
			Session.controller = nil
		end
	end

	return Controller
end

return UtilityUi
