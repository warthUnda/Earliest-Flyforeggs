--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const UiAssetsPreloadHelper = require(script.Parent:WaitForChild("UiAssetsPreloadHelper"))

-- Configs --
type PendingState = {
	id: string,
}

-- Tables --
const UiAssets = {}
const PendingImages = setmetatable({}, { __mode = "k" }) :: { [Instance]: PendingState }

-- Local Functions --
const function SetImageId(Image: ImageLabel | ImageButton, AssetId: string)
	if Image:IsA("ImageLabel") then
		Image.Image = AssetId
	else
		Image.Image = AssetId
	end
end

const function LaunchWorker(Owner: any, Callback: () -> ()): thread
	const WorkerThread = task.defer(Callback)
	Owner:Add(function()
		if coroutine.status(WorkerThread) == "suspended" then
			task.cancel(WorkerThread)
		end
	end, true)
	return WorkerThread
end

-- Functions --

-- ============================================================================
-- 1. TREE DISCOVERY & SEAMLESS IMAGE SWAPPING
-- ============================================================================

--[=[
	Polls until a named ScreenGui and all specified descendant paths exist inside host.
	@param host Container Instance (usually PlayerGui).
	@param name ScreenGui child name.
	@param paths Map of alias keys to descendant name arrays.
	@return The resolved ScreenGui and alias-to-Instance dictionary.
]=]
function UiAssets.waitForTree(
	host: Instance,
	name: string,
	paths: { [string]: { string } }
): (ScreenGui, { [string]: Instance })
	while true do
		const Screen = host:FindFirstChild(name)
		if Screen and Screen:IsA("ScreenGui") then
			const Resolved = {} :: { [string]: Instance }
			local IsComplete = true
			for Key: string, PathSegments: { string } in pairs(paths) do
				local Current: Instance? = Screen
				for _, Segment: string in ipairs(PathSegments) do
					Current = if Current then Current:FindFirstChild(Segment) else nil
				end
				if not Current then
					IsComplete = false
					break
				end
				Resolved[Key] = Current
			end
			if IsComplete then
				return Screen, Resolved
			end
		end
		task.wait(0.05)
	end
end

--[=[
	Swaps an ImageLabel or ImageButton asset seamlessly without flicker by preloading a clone overlay.
	@param image Target ImageLabel or ImageButton.
	@param id Destination rbxassetid string.
	@param owner Janitor owning pending swap lifecycles.
]=]
function UiAssets.setImage(image: ImageLabel | ImageButton, id: string, owner: any)
	const Previous = PendingImages[image]
	if Previous and Previous.id == id then
		return
	end
	owner:Remove(image)
	if image.Image == id then
		return
	end
	if image.Image == "" or id == "" then
		SetImageId(image, id)
		return
	end

	const Scope = Janitor.new()
	owner:Add(Scope, "Destroy", image)
	const State: PendingState = { id = id }
	PendingImages[image] = State
	Scope:Add(function()
		if PendingImages[image] == State then
			PendingImages[image] = nil
		end
	end, true)

	const Replacement = image:Clone() :: ImageLabel | ImageButton
	Replacement:ClearAllChildren()
	Replacement.Name = "PendingArtwork"
	SetImageId(Replacement, id)
	Replacement.AnchorPoint = Vector2.zero
	Replacement.Position = UDim2.new()
	Replacement.Size = UDim2.fromScale(1, 1)
	Replacement.ZIndex = image.ZIndex + 1
	Replacement.BackgroundTransparency = 1
	Replacement.Visible = true
	Replacement.Active = false
	Replacement.Selectable = false
	Replacement.Interactable = false
	Replacement.InputSink = Enum.InputSink.None
	Replacement.Parent = image
	Scope:Add(Replacement)

	const function Publish()
		if PendingImages[image] ~= State then
			return
		end
		if Replacement.IsLoaded then
			SetImageId(image, id)
			if image.IsLoaded then
				owner:Remove(image)
			end
		end
	end

	Scope:Add(Replacement:GetPropertyChangedSignal("IsLoaded"):Connect(Publish))
	Scope:Add(image:GetPropertyChangedSignal("IsLoaded"):Connect(Publish))
	Scope:Add(image.Destroying:Connect(function()
		owner:Remove(image)
	end))

	const function Finish()
		if PendingImages[image] ~= State then
			return
		end
		-- Hidden/clipped images can stay IsLoaded=false after a successful fetch.
		SetImageId(image, id)
		owner:Remove(image)
	end

	LaunchWorker(Scope, function()
		task.wait(8)
		if PendingImages[image] == State then
			Finish()
		end
	end)

	LaunchWorker(Scope, function()
		local FetchFailed = false
		const Ok = pcall(function()
			ContentProvider:PreloadAsync({ Replacement }, function(_: string, Status: Enum.AssetFetchStatus)
				FetchFailed = FetchFailed or Status ~= Enum.AssetFetchStatus.Success
			end)
		end)
		if not Ok or FetchFailed then
			Finish()
		else
			Publish()
		end
	end)
end

--[=[
	Mounts catalog artwork and font warmup tracking on PlayerGui.
	@param playerGui The target PlayerGui container.
	@return Teardown callback.
]=]
function UiAssets.mount(playerGui: PlayerGui): () -> ()
	return UiAssetsPreloadHelper.mountWarmup(playerGui, LaunchWorker)
end

return UiAssets
