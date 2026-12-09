--!strict
--!native
--!optimize 2

-- Services --
const AvatarEditorService = game:GetService("AvatarEditorService") :: AvatarEditorService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const NetworkController = Shared:WaitForChild("Utilities"):WaitForChild("Network"):WaitForChild("Controller") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const StationNetwork = require(NetworkController:WaitForChild("StationNetwork"))

-- Variables --
local IsBusy = false
local IsStopped = false

-- Tables --
const Cleanup = Janitor.new()
Cleanup:Add(function()
	IsStopped = true
end)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

-- Local Functions --

-- Connect before opening the native dialog; cancel/timeout never counts as a favorite.
const function AwaitPromptResult(Signal: RBXScriptSignal, OpenDialog: () -> ()): boolean
	if IsStopped then
		return false
	end
	local PromptResult: Enum.AvatarPromptResult? = nil
	const Connection = Signal:Connect(function(ResultValue: Enum.AvatarPromptResult)
		PromptResult = ResultValue
	end)
	Cleanup:Add(Connection, "Disconnect", "Prompt")

	const OpenedOk = pcall(OpenDialog)
	const Deadline = os.clock() + 40
	while OpenedOk and not IsStopped and PromptResult == nil and os.clock() < Deadline do
		task.wait(0.1)
	end
	Cleanup:Remove("Prompt")
	return OpenedOk and not IsStopped and PromptResult == Enum.AvatarPromptResult.Success
end

const function CheckIsFavorite(): boolean
	return AvatarEditorService:GetFavoriteAsync(game.PlaceId, Enum.AvatarItemType.Asset)
end

-- Functions --

-- ============================================================================
-- 1. COMMUNITY REWARD FAVORITE VERIFICATION
-- ============================================================================

Cleanup:Add(StationNetwork.packets.CommunityRewardPrompt.listen(function()
	if IsBusy then
		return
	end
	IsBusy = true

	const Ok, IsVerified = pcall(function(): boolean
		local IsReadable, FavoriteFlag = pcall(CheckIsFavorite)
		if not IsReadable then
			const Allowed = AwaitPromptResult(AvatarEditorService.PromptAllowInventoryReadAccessCompleted, function()
				AvatarEditorService:PromptAllowInventoryReadAccess()
			end)
			if not Allowed then
				return false
			end
			FavoriteFlag = CheckIsFavorite()
		end
		if FavoriteFlag == true then
			return true
		end
		const Favorited = AwaitPromptResult(AvatarEditorService.PromptSetFavoriteCompleted, function()
			AvatarEditorService:PromptSetFavorite(game.PlaceId, Enum.AvatarItemType.Asset, true)
		end)
		if not Favorited then
			return false
		end
		return CheckIsFavorite()
	end)

	if not IsStopped then
		StationNetwork.packets.CommunityRewardVerify.send(Ok and IsVerified == true)
	end
	IsBusy = false
end), true)
