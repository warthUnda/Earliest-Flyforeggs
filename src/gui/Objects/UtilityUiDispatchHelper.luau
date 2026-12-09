--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder

-- Libraries --
const DailyRewardRules = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("DailyRewardRules"))
const RewardHandoff = require(Utilities:WaitForChild("UI"):WaitForChild("Controller"):WaitForChild("RewardHandoff"))

-- Configs --
export type Result = { ok: boolean, message: string }

-- Tables --
const UtilityUiDispatchHelper = {}

-- Functions --

-- ============================================================================
-- 1. ASYNC CODE & DAILY REWARD REQUEST DISPATCHER
-- ============================================================================

--[=[
	Dispatches an asynchronous code redemption or daily reward claim, triggers RewardHandoff animations, and displays status popups.
	@param kind "code" or "daily".
	@param pendingAtom Charm boolean atom guarding concurrent requests.
	@param isAlive Query returning true while controller is mounted.
	@param cleanup Owning Janitor for handoff animations.
	@param showMessage Popup message presenter.
	@param callback Optional RPC handler returning Result.
	@param payload Request argument (code string or day number).
	@param onResult Optional result post-processor.
]=]
function UtilityUiDispatchHelper.dispatchRequest(
	kind: "code" | "daily",
	pendingAtom: any,
	isAlive: () -> boolean,
	cleanup: any,
	showMessage: (text: string) -> (),
	callback: ((any) -> Result)?,
	payload: any,
	onResult: ((Result) -> ())?
)
	if pendingAtom() or not isAlive() then
		return
	end
	if not callback then
		showMessage("This feature is not available yet.")
		return
	end
	pendingAtom(true)
	if kind == "code" then
		showMessage("Redeeming code...")
	end

	task.spawn(function()
		const Ok, Response = pcall(callback, payload)
		const IsValid = Ok
			and type(Response) == "table"
			and type(Response.ok) == "boolean"
			and type(Response.message) == "string"
		const RewardSpec = if kind == "daily" and type(payload) == "number"
			then DailyRewardRules.Rewards[payload]
			else nil

		if IsValid and Response.ok and RewardSpec then
			if RewardSpec.kind == "coins" or RewardSpec.kind == "luck" then
				const CurrencyKind = RewardSpec.kind :: "coins" | "luck"
				const Amount = RewardSpec.amount * (if CurrencyKind == "luck" then 10 else 1)
				const function OnArrive()
					RewardHandoff.release(CurrencyKind, Amount)
				end
				if isAlive() then
					RewardHandoff.play(CurrencyKind, Amount, cleanup, OnArrive)
				else
					OnArrive()
				end
			elseif RewardSpec.kind == "luckBoost" and isAlive() then
				RewardHandoff.play("luckBoost", RewardSpec.amount, cleanup, function() end)
			end
		end

		if not isAlive() then
			return
		end
		pendingAtom(false)
		if IsValid then
			const AppliedOk = if onResult then pcall(onResult, Response) else true
			if not AppliedOk then
				showMessage("Reward state unavailable. Please reopen rewards later.")
			elseif not (Response.ok and RewardSpec and RewardSpec.kind ~= "earningsBoost") then
				showMessage(Response.message)
			end
		else
			showMessage("Unable to complete the request. Please try again.")
		end
	end)
end

return UtilityUiDispatchHelper
