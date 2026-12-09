--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const TextService = game:GetService("TextService") :: TextService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UiCore = Shared:WaitForChild("Utilities"):WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const RusticAssets = require(UiCore:WaitForChild("RusticAssets"))

-- Configs --
const EXCLUDED_SCREENS = table.freeze({ Freecam = true, FlightAssetWarmup = true, FlightLoading = true, HatchAssetWarmup = true })
const IMAGE_BUTTON_PROPERTIES = table.freeze({ "Image", "HoverImage", "PressedImage" })
const IMAGE_LABEL_PROPERTIES = table.freeze({ "Image" })

export type WorkerLauncher = (Owner: any, Callback: () -> ()) -> thread

-- Tables --
const UiAssetsPreloadHelper = {}

-- Local Functions --
const function ReadImageProperty(Target: ImageLabel | ImageButton, PropertyName: string): string
	if PropertyName == "Image" then
		return Target.Image
	elseif Target:IsA("ImageButton") and PropertyName == "HoverImage" then
		return Target.HoverImage
	elseif Target:IsA("ImageButton") and PropertyName == "PressedImage" then
		return Target.PressedImage
	end
	return ""
end

const function WarmFontFace(Lifetime: any, Fonts: { [string]: boolean }, LaunchWorker: WorkerLauncher, TextObject: TextLabel | TextButton | TextBox)
	const FontValue = TextObject.FontFace
	const FontKey = `Font:{tostring(FontValue.Family)}:{FontValue.Weight.Name}:{FontValue.Style.Name}`
	if Fonts[FontKey] ~= nil or TextObject.Text == "" then
		return
	end
	Fonts[FontKey] = true

	const FontScope = Janitor.new()
	Lifetime:Add(FontScope, "Destroy", FontKey)
	const Params = FontScope:Add(Instance.new("GetTextBoundsParams")) :: GetTextBoundsParams
	Params.Font, Params.Text, Params.Size = FontValue, TextObject.Text, TextObject.TextSize

	LaunchWorker(FontScope, function()
		local Ok = pcall(TextService.GetTextBoundsAsync, TextService, Params)
		if not Ok then
			Ok = pcall(TextService.GetTextBoundsAsync, TextService, Params)
		end
		Fonts[FontKey] = Ok
		Lifetime:Remove(FontKey)
	end)
	LaunchWorker(FontScope, function()
		task.wait(8)
		Fonts[FontKey] = false
		Lifetime:Remove(FontKey)
	end)
end

-- Functions --

-- ============================================================================
-- 1. CATALOG & FONT WARMUP
-- ============================================================================

--[=[
	Mounts background artwork and font warmup tracking on PlayerGui.
	@param playerGui The target PlayerGui container.
	@param launchWorker Helper that spawns a deferred thread bound to a Janitor scope.
	@return Teardown callback destroying the warmup ScreenGui and watchers.
]=]
function UiAssetsPreloadHelper.mountWarmup(playerGui: PlayerGui, launchWorker: WorkerLauncher): () -> ()
	const Lifetime = Janitor.new()
	const Retained, Attempts, Failed = {} :: { [string]: ImageLabel }, {} :: { [ImageLabel]: number }, {} :: { [ImageLabel]: boolean }
	const Queue, Fonts = {} :: { ImageLabel }, {} :: { [string]: boolean }
	local IsRunning, IsCatalogComplete, ArtworkCount = false, false, 0

	const Warmer = Instance.new("ScreenGui")
	Warmer.Name, Warmer.ResetOnSpawn, Warmer.IgnoreGuiInset, Warmer.Enabled = "UiArtworkWarmup", false, true, true
	Warmer.Parent = playerGui
	Lifetime:Add(Warmer)

	playerGui:SetAttribute("CatalogArtworkWarm", false)
	playerGui:SetAttribute("CatalogArtworkFailures", 0)

	const function ReportStatus()
		local FailureCount = 0
		for _ in pairs(Failed) do
			FailureCount += 1
		end
		playerGui:SetAttribute("CatalogArtworkFailures", FailureCount)
		playerGui:SetAttribute("CatalogArtworkWarm", IsCatalogComplete and not IsRunning and FailureCount == 0)
	end

	const function DrainArtworkQueue()
		while #Queue > 0 do
			const Batch, PreloadTargets = {} :: { ImageLabel }, {} :: { Instance }
			for _ = 1, math.min(16, #Queue) do
				const QueuedImage = table.remove(Queue, 1)
				if not QueuedImage then
					break
				end
				Attempts[QueuedImage] = (Attempts[QueuedImage] or 0) + 1
				table.insert(Batch, QueuedImage)
				table.insert(PreloadTargets, QueuedImage)
			end

			const BatchScope = Janitor.new()
			Lifetime:Add(BatchScope, "Destroy", "ArtworkBatch")
			local IsFinished, FetchOk, FetchFailed = false, false, false

			launchWorker(BatchScope, function()
				FetchOk = pcall(function()
					ContentProvider:PreloadAsync(PreloadTargets, function(_: string, Status: Enum.AssetFetchStatus)
						FetchFailed = FetchFailed or Status ~= Enum.AssetFetchStatus.Success
					end)
				end)
				IsFinished = true
			end)

			const Deadline = os.clock() + 8
			local AllLoaded = false
			repeat
				RunService.Heartbeat:Wait()
				AllLoaded = true
				for _, Label: ImageLabel in ipairs(Batch) do
					AllLoaded = AllLoaded and Label.IsLoaded
				end
			until AllLoaded or (IsFinished and (not FetchOk or FetchFailed)) or os.clock() >= Deadline

			for _, Label: ImageLabel in ipairs(Batch) do
				Failed[Label] = if Label.IsLoaded then nil else true
				if not Label.IsLoaded and (Attempts[Label] or 0) < 2 then
					table.insert(Queue, Label)
				end
			end

			Lifetime:Remove("ArtworkBatch")
			task.wait()
		end
		IsRunning = false
		ReportStatus()
	end

	const function CollectAsset(AssetId: any, Owner: any?, Key: string?)
		if Owner and Key then
			Owner:Remove(Key)
		end
		if type(AssetId) ~= "string" or AssetId == "" or (not Owner and Retained[AssetId]) then
			return
		end

		const Image = Instance.new("ImageLabel")
		const SlotIndex = if Owner then 0 else ArtworkCount
		if not Owner then
			ArtworkCount += 1
		end
		Image.Name, Image.Size = if Owner then "TransientArtwork" else "Artwork", UDim2.fromOffset(1, 1)
		Image.Position = UDim2.fromOffset(SlotIndex % 128, math.floor(SlotIndex / 128))
		Image.BackgroundTransparency, Image.ImageTransparency = 1, 0.999
		Image.Active, Image.Selectable, Image.Image, Image.Parent = false, false, AssetId, Warmer

		if Owner and Key then
			const TransientScope = Janitor.new()
			Owner:Add(TransientScope, "Destroy", Key)
			TransientScope:Add(Image)
			launchWorker(TransientScope, function()
				pcall(ContentProvider.PreloadAsync, ContentProvider, { Image })
			end)
			return
		end

		Retained[AssetId], Attempts[Image] = Image, 0
		Lifetime:Add(Image:GetPropertyChangedSignal("IsLoaded"):Connect(function()
			if Image.IsLoaded then
				Failed[Image] = nil
				if not IsRunning then
					ReportStatus()
				end
			end
		end))
		table.insert(Queue, Image)
		playerGui:SetAttribute("CatalogArtworkWarm", false)
		if not IsRunning then
			IsRunning = true
			launchWorker(Lifetime, DrainArtworkQueue)
		end
	end

	const function BindScreen(Screen: Instance)
		if not Screen:IsA("ScreenGui") or Screen == Warmer or EXCLUDED_SCREENS[Screen.Name] then
			return
		end
		const ScreenScope = Janitor.new()
		Lifetime:Add(ScreenScope, "Destroy", Screen)

		const function WatchDescendant(Child: Instance)
			if Child:IsA("TextLabel") or Child:IsA("TextButton") or Child:IsA("TextBox") then
				const TextTarget = Child :: TextLabel | TextButton | TextBox
				const Owned = Janitor.new()
				ScreenScope:Add(Owned, "Destroy", TextTarget)
				local WarmTextFont: () -> ()
				WarmTextFont = function()
					Owned:Remove("FontText")
					if TextTarget.Text == "" then
						Owned:Add(TextTarget:GetPropertyChangedSignal("Text"):Connect(WarmTextFont), "Disconnect", "FontText")
					else
						WarmFontFace(Lifetime, Fonts, launchWorker, TextTarget)
					end
				end
				Owned:Add(TextTarget:GetPropertyChangedSignal("FontFace"):Connect(WarmTextFont))
				WarmTextFont()
				return
			end
			if not Child:IsA("ImageLabel") and not Child:IsA("ImageButton") then
				return
			end
			const ImageTarget = Child :: ImageLabel | ImageButton
			const Owned = Janitor.new()
			ScreenScope:Add(Owned, "Destroy", ImageTarget)
			if ImageTarget:IsA("ImageButton") and ImageTarget.Image == RusticAssets.Close then
				ImageTarget.HoverImage, ImageTarget.PressedImage = RusticAssets.CloseHover, RusticAssets.ClosePressed
			end
			const Properties = if ImageTarget:IsA("ImageButton") then IMAGE_BUTTON_PROPERTIES else IMAGE_LABEL_PROPERTIES
			for _, PropertyName: string in ipairs(Properties) do
				const function CollectProperty()
					const TransientOwner = if ImageTarget:GetAttribute("TransientArtwork") == true then Owned else nil
					CollectAsset(ReadImageProperty(ImageTarget, PropertyName), TransientOwner, PropertyName)
				end
				CollectProperty()
				Owned:Add(ImageTarget:GetPropertyChangedSignal(PropertyName):Connect(CollectProperty))
			end
		end

		for _, Descendant: Instance in ipairs(Screen:GetDescendants()) do
			WatchDescendant(Descendant)
		end
		ScreenScope:Add(Screen.DescendantAdded:Connect(WatchDescendant))
		ScreenScope:Add(Screen.DescendantRemoving:Connect(function(Removed: Instance)
			ScreenScope:Remove(Removed)
		end))
		Screen:SetAttribute("ArtworkReady", nil)
		Screen:SetAttribute("ArtworkPresented", nil)
	end

	local CatalogBatchCount = 0
	local WalkCatalog: (Value: any) -> ()
	WalkCatalog = function(Value: any)
		if type(Value) == "string" then
			const BeforeCount = ArtworkCount
			CollectAsset(Value, nil, nil)
			if ArtworkCount > BeforeCount then
				CatalogBatchCount += 1
				if CatalogBatchCount == 16 then
					CatalogBatchCount = 0
					RunService.Heartbeat:Wait()
				end
			end
		elseif type(Value) == "table" then
			for _, ChildValue: any in pairs(Value) do
				WalkCatalog(ChildValue)
			end
		end
	end

	launchWorker(Lifetime, function()
		WalkCatalog(RusticAssets)
		for _, Screen: Instance in ipairs(playerGui:GetChildren()) do
			BindScreen(Screen)
		end
		Lifetime:Add(playerGui.ChildAdded:Connect(BindScreen))
		Lifetime:Add(playerGui.ChildRemoved:Connect(function(Screen: Instance)
			Lifetime:Remove(Screen)
		end))
		IsCatalogComplete = true
		ReportStatus()
	end)

	return function()
		Lifetime:Destroy()
	end
end

return UiAssetsPreloadHelper
