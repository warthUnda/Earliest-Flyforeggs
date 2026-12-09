--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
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
const UtilityUiSettingsHelper = require(script.Parent:WaitForChild("UtilityUiSettingsHelper"))

-- Configs --
type Result = UtilityUiDispatchHelper.Result

export type ScreenBindContext = {
	playerGui: PlayerGui,
	cleanup: any,
	screens: { [string]: ScreenGui },
	bindings: { [ScreenGui]: any },
	panelOpenAtoms: { [string]: any },
	popupStateAtom: any,
	dailyStateAtom: any,
	pendingAtoms: { code: any, daily: any },
	handlers: { redeemCode: ((string) -> Result)?, claimDailyReward: ((number) -> Result)? },
	checkAlive: () -> boolean,
	setOpen: (screenName: string, isEnabled: boolean) -> (),
	finishConfirmation: (accepted: boolean) -> (),
	openDailyWhenReady: () -> (),
	renderDaily: () -> (),
	showMessage: (message: string) -> (),
	openCode: () -> (),
	openDailyRewards: () -> (),
	openSettings: () -> (),
}

-- Tables --
const UtilityUiBindHelper = {}

-- Functions --

-- ============================================================================
-- 1. UTILITY SCREEN INSTANCE DISPATCHER
-- ============================================================================

--[=[
	Validates and binds a candidate UtilityUi ScreenGui (CodeGui, DailyRewardsGui, GenericPopupGui, SettingsButtonGui, SettingsGui).
	@param candidate Candidate PlayerGui child Instance.
	@param ctx ScreenBindContext callbacks and state atoms.
]=]
function UtilityUiBindHelper.bindGui(candidate: Instance, ctx: ScreenBindContext)
	if not candidate:IsA("ScreenGui") or ctx.bindings[candidate] then
		return
	end
	const ScreenName = candidate.Name
	const RequiredList = UtilityUiCommonHelper.REQUIRED[ScreenName]
	if not RequiredList then
		return
	end
	if ScreenName ~= "SettingsButtonGui" then
		candidate.Enabled = false
	end
	for _, Path: string in ipairs(RequiredList) do
		if not UtilityUiCommonHelper.findPath(candidate, Path) then
			return
		end
	end

	const Owned = Janitor.new()
	ctx.bindings[candidate], ctx.screens[ScreenName] = Owned, candidate

	const OpenAtom = ctx.panelOpenAtoms[ScreenName]
	if OpenAtom then
		const BackEvent = Owned:Add(Instance.new("BindableEvent"), "Destroy") :: BindableEvent
		BackEvent.Name, BackEvent.Parent = "ControllerBack", candidate
		Owned:Add(BackEvent.Event:Connect(function()
			if ScreenName == "GenericPopupGui" then
				ctx.finishConfirmation(false)
			else
				ctx.setOpen(ScreenName, false)
			end
		end))
		OpenAtom(candidate.Enabled)
		Owned:Add(Charm.subscribe(OpenAtom, function(IsEnabled: boolean)
			candidate.Enabled = IsEnabled
		end), true)
		candidate.Enabled = OpenAtom()
		Owned:Add(candidate:GetPropertyChangedSignal("Enabled"):Connect(function()
			OpenAtom(candidate.Enabled)
		end))
	end

	ctx.cleanup:Add(Owned, "Destroy", candidate)
	Owned:Add(candidate.AncestryChanged:Connect(function()
		if candidate.Parent == ctx.playerGui then
			return
		end
		if ctx.screens[ScreenName] == candidate then
			if ScreenName == "GenericPopupGui" then
				ctx.finishConfirmation(false)
			end
			ctx.screens[ScreenName] = nil
		end
		ctx.bindings[candidate] = nil
		ctx.cleanup:Remove(candidate)
	end))

	if ScreenName == "CodeGui" then
		UtilityUiCommonHelper.bindCodeScreen(
			candidate,
			Owned,
			function()
				ctx.setOpen(ScreenName, false)
			end,
			function()
				ctx.showMessage("Enter a code first.")
			end,
			function(CodeText: string, OnApplied: (Result) -> ())
				UtilityUiDispatchHelper.dispatchRequest(
					"code", ctx.pendingAtoms.code, ctx.checkAlive, ctx.cleanup, ctx.showMessage, ctx.handlers.redeemCode, CodeText, OnApplied
				)
			end
		)
	elseif ScreenName == "DailyRewardsGui" then
		ctx.setOpen("DailyRewardsGui", false)
		ctx.openDailyWhenReady()
		UtilityUiDailyHelper.bindDailyScreen(
			candidate,
			Owned,
			ctx.dailyStateAtom,
			ctx.pendingAtoms.daily,
			ctx.renderDaily,
			function()
				ctx.setOpen(ScreenName, false)
			end,
			function(DayIndex: number)
				const CurrentState = ctx.dailyStateAtom()
				if CurrentState and DailyRewardRules.day(CurrentState) == DayIndex and DailyRewardRules.claimable(CurrentState, Workspace:GetServerTimeNow()) then
					UtilityUiDispatchHelper.dispatchRequest(
						"daily", ctx.pendingAtoms.daily, ctx.checkAlive, ctx.cleanup, ctx.showMessage, ctx.handlers.claimDailyReward, DayIndex, nil
					)
				end
			end
		)
	elseif ScreenName == "GenericPopupGui" then
		UtilityUiCommonHelper.bindGenericPopupScreen(candidate, Owned, ctx.popupStateAtom, ctx.finishConfirmation)
	elseif ScreenName == "SettingsButtonGui" then
		UtilityUiCommonHelper.bindSettingsButtonScreen(candidate, Owned, ctx.openSettings)
	elseif ScreenName == "SettingsGui" then
		UtilityUiSettingsHelper.bindSettingsScreen(
			candidate,
			Owned,
			function()
				ctx.setOpen("SettingsGui", false)
				ctx.openCode()
			end,
			function()
				ctx.setOpen("SettingsGui", false)
				ctx.openDailyRewards()
			end,
			function()
				ctx.setOpen("SettingsGui", false)
			end
		)
	end
end

return UtilityUiBindHelper
