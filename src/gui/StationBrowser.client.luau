--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const GuiObjects = script.Parent:WaitForChild("Objects") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const GliderNetwork = require(Utilities:WaitForChild("Network"):WaitForChild("Controller"):WaitForChild("GliderNetwork"))
const StationBrowserUiHelper = require(GuiObjects:WaitForChild("StationBrowserUiHelper"))

-- Configs --
type SavedCameraState = {
	camera: Camera,
	kind: Enum.CameraType,
	frame: CFrame,
	subject: (BasePart | Humanoid)?,
	fov: number,
}

-- Variables --
local SelectedBerth = 1
local ActiveCameraState: SavedCameraState? = nil
local IsBusy = false
local IsStopped = false
local ViewSerial = 0
local PendingStreamPosition: Vector3? = nil
local IsStreaming = false

-- Tables --
const Lifetime = Janitor.new()
const Ui = StationBrowserUiHelper.createBrowserUi(PlayerGui, Lifetime)
const Notices = StationBrowserUiHelper.createNoticeController(Ui, LocalPlayer, Lifetime, function(): boolean
	return IsStopped
end)

script.Destroying:Connect(function()
	Lifetime:Destroy()
end)

-- Local Functions --
const function RequestStreamAround(Position: Vector3)
	PendingStreamPosition = Position
	if IsStreaming then
		return
	end
	IsStreaming = true
	Lifetime:Add(
		task.defer(function()
			while PendingStreamPosition and not IsStopped do
				const Destination = PendingStreamPosition
				PendingStreamPosition = nil
				pcall(LocalPlayer.RequestStreamAroundAsync, LocalPlayer, Destination, 3)
				if PendingStreamPosition == Destination then
					PendingStreamPosition = nil
				end
			end
			IsStreaming = false
			Lifetime:RemoveNoClean("Streaming")
		end),
		true,
		"Streaming"
	)
end

const function CloseBrowser()
	ViewSerial += 1
	PendingStreamPosition = nil
	Lifetime:Remove("View")
	Lifetime:Remove("CameraTween")
	Ui.View.Visible = false
	LocalPlayer:SetAttribute("StationBrowsing", nil)

	if ActiveCameraState then
		const Saved = ActiveCameraState
		ActiveCameraState = nil
		Saved.camera.CFrame = Saved.frame
		Saved.camera.FieldOfView = Saved.fov
		-- A right-click drag may have ended while browsing; let the native camera own its next lock.
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		Saved.camera.CameraSubject = Saved.subject
		Saved.camera.CameraType = Saved.kind
		GuiService.SelectedObject = nil
	end
end

const function ShowSelectedStation()
	ViewSerial += 1
	const CurrentSerial = ViewSerial
	const TargetStation = SelectedBerth
	Lifetime:Remove("View")
	Lifetime:Remove("CameraTween")

	const ViewScope = Janitor.new()
	Lifetime:Add(ViewScope, "Destroy", "View")

	const StationPosition = Workspace:GetAttribute(`Station{TargetStation}Position`)
	if Workspace.StreamingEnabled and typeof(StationPosition) == "Vector3" then
		RequestStreamAround(StationPosition)
	end

	const function RenderStationPlate(Plate: Instance)
		if not Plate:IsA("BasePart") or not ActiveCameraState or CurrentSerial ~= ViewSerial or not Ui.View.Visible then
			return
		end
		ViewScope:Remove("Arrival")

		const function SyncOwnerLabel()
			const OwnerId = Plate:GetAttribute("StationOwnerUserId")
			const OwnerPlayer = if type(OwnerId) == "number" then Players:GetPlayerByUserId(OwnerId) else nil
			local TextValue = if OwnerPlayer then `{OwnerPlayer.DisplayName}'s base` else `Base {SelectedBerth} · Empty`
			if Plate:GetAttribute("StationLocked") == true then
				TextValue ..= " · Locked"
			end
			Ui.OwnerText.Text = TextValue
		end

		SyncOwnerLabel()
		ViewScope:Add(Plate:GetAttributeChangedSignal("StationOwnerUserId"):Connect(SyncOwnerLabel))
		ViewScope:Add(Plate:GetAttributeChangedSignal("StationLocked"):Connect(SyncOwnerLabel))

		-- Keep the base centered regardless of ramp stage or streamed ramp bounds.
		const Focus = Plate.Position + Vector3.new(0, Plate.Size.Y / 2, 0)
		const Radius = math.max(Plate.Size.X, Plate.Size.Z)
		const TargetCamera = ActiveCameraState.camera
		const Destination = CFrame.lookAt(Focus + Vector3.new(Radius * 0.7, Radius * 0.9, Radius * 0.8), Focus)

		const CameraTween = TweenService:Create(
			TargetCamera,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ CFrame = Destination, FieldOfView = 60 }
		)
		Lifetime:Add(CameraTween, "Cancel", "CameraTween")
		CameraTween:Play()

		const function ResizeCurrentView()
			StationBrowserUiHelper.resizeRail(Ui)
		end

		ViewScope:Add(Ui.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(ResizeCurrentView))
		ViewScope:Add(UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(ResizeCurrentView))
		ViewScope:Add(TargetCamera:GetPropertyChangedSignal("ViewportSize"):Connect(ResizeCurrentView))
		ResizeCurrentView()
	end

	const ExistingPlate = Workspace:FindFirstChild(`PlayerPlate{TargetStation}`)
	if ExistingPlate then
		RenderStationPlate(ExistingPlate)
	else
		Ui.OwnerText.Text = "Loading base..."
		ViewScope:Add(
			Workspace.ChildAdded:Connect(function(Arriving: Instance)
				if Arriving.Name == `PlayerPlate{TargetStation}` then
					RenderStationPlate(Arriving)
				end
			end),
			"Disconnect",
			"Arrival"
		)
	end
end

const function StepStation(Delta: number)
	if Ui.View.Visible then
		SelectedBerth = ((SelectedBerth - 1 + Delta) % 6) + 1
		ShowSelectedStation()
	end
end

const function VisitBerth(Berth: number)
	if IsBusy or not Ui.View.Visible then
		return
	end
	IsBusy = true
	const CurrentSerial = ViewSerial
	const Ok, Result = pcall(GliderNetwork.queries.VisitStation.invoke, Berth)
	IsBusy = false
	if IsStopped or CurrentSerial ~= ViewSerial or not Ui.View.Visible then
		return
	end
	if Ok and Result and Result.ok then
		CloseBrowser()
	else
		Notices.Message(if Ok and Result then Result.message else "Could not enter this base. Try again.")
	end
end

-- Functions --

-- ============================================================================
-- 1. NAVIGATION & NETWORK BINDINGS
-- ============================================================================

Lifetime:Add(Ui.LeftButton.Activated:Connect(function()
	StepStation(-1)
end))
Lifetime:Add(Ui.RightButton.Activated:Connect(function()
	StepStation(1)
end))
Lifetime:Add(Ui.CancelButton.Activated:Connect(CloseBrowser))
Lifetime:Add(Ui.EnterButton.Activated:Connect(function()
	VisitBerth(SelectedBerth)
end))

Lifetime:Add(Ui.BackButton.Activated:Connect(function()
	const SpawnLoc = LocalPlayer.RespawnLocation
	const HomeBerth = if SpawnLoc then tonumber(SpawnLoc.Name:match("^SpawnLocation(%d+)$")) else nil
	if HomeBerth then
		VisitBerth(HomeBerth)
	else
		Notices.Message("Your base is not ready. Try again.")
	end
end))

Lifetime:Add(GliderNetwork.packets.OpenStationBrowser.listen(function(Berth: number)
	if Ui.View.Visible then
		CloseBrowser()
	end
	const CurrentCamera = Workspace.CurrentCamera
	if not CurrentCamera then
		return
	end
	const CurrentSubject = CurrentCamera.CameraSubject
	const ValidSubject: (BasePart | Humanoid)? = if CurrentSubject
			and (CurrentSubject:IsA("BasePart") or CurrentSubject:IsA("Humanoid"))
		then CurrentSubject
		else nil

	ActiveCameraState = {
		camera = CurrentCamera,
		kind = CurrentCamera.CameraType,
		frame = CurrentCamera.CFrame,
		subject = ValidSubject,
		fov = CurrentCamera.FieldOfView,
	}
	CurrentCamera.CameraType = Enum.CameraType.Scriptable
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	SelectedBerth = Berth
	Ui.View.Visible = true
	LocalPlayer:SetAttribute("StationBrowsing", true)
	ShowSelectedStation()
end))

const ControllerBack = Instance.new("BindableEvent")
ControllerBack.Name = "ControllerBack"
ControllerBack.Parent = Ui.Gui
Lifetime:Add(ControllerBack.Event:Connect(CloseBrowser))

Lifetime:Add(GliderNetwork.packets.StationNotice.listen(Notices.Message))

Lifetime:Add(UserInputService.InputBegan:Connect(function(Input: InputObject, Processed: boolean)
	if not Ui.View.Visible then
		return
	end
	if Input.KeyCode == Enum.KeyCode.Escape then
		CloseBrowser()
	elseif not Processed and (Input.KeyCode == Enum.KeyCode.Left or Input.KeyCode == Enum.KeyCode.ButtonL1) then
		StepStation(-1)
	elseif not Processed and (Input.KeyCode == Enum.KeyCode.Right or Input.KeyCode == Enum.KeyCode.ButtonR1) then
		StepStation(1)
	end
end))

Lifetime:Add(LocalPlayer.CharacterRemoving:Connect(CloseBrowser))
Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("UiRunPhase"):Connect(function()
	if LocalPlayer:GetAttribute("UiRunPhase") ~= nil then
		CloseBrowser()
	end
end))
Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("VisitingBerth"):Connect(function()
	if Ui.View.Visible then
		CloseBrowser()
	end
end))

Lifetime:Add(function()
	IsStopped = true
	Notices.ClearQueues()
	CloseBrowser()
end, true)
