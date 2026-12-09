--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedFirst = game:GetService("ReplicatedFirst") :: ReplicatedFirst
const TweenService = game:GetService("TweenService") :: TweenService

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- Libraries --
const LoadingViewHelper = require(script.Parent:WaitForChild("LoadingViewHelper"))

-- Configs --
const WARMUP_TIMEOUT_SECONDS = 20

-- Variables --
local Closed = false
local ProgressTween: Tween? = nil
local WatchdogThread: thread? = nil

-- Tables --
const Connections = {} :: { RBXScriptConnection }
const Elements = LoadingViewHelper.Build()

-- Local Functions --
const function Resize()
	const CanvasSize = Elements.Canvas.AbsoluteSize
	Elements.Scale.Scale = math.max(0.01, math.min(1.15, (CanvasSize.X - 32) / 560, (CanvasSize.Y - 40) / 376))
end

const FloatTween = TweenService:Create(
	Elements.Glider,
	TweenInfo.new(1.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
	{ Position = UDim2.fromOffset(280, 80) }
)
const PulseTween = TweenService:Create(
	Elements.Pulse,
	TweenInfo.new(1.3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1),
	{ Position = UDim2.fromScale(1.2, 0) }
)

const function CloseLoading()
	if Closed then
		return
	end
	Closed = true
	PlayerGui:SetAttribute("LoadingUiActive", false)
	if WatchdogThread and coroutine.status(WatchdogThread) == "suspended" then
		task.cancel(WatchdogThread)
	end
	for _, Connection: RBXScriptConnection in ipairs(Connections) do
		Connection:Disconnect()
	end
	FloatTween:Cancel()
	PulseTween:Cancel()
	if ProgressTween then
		ProgressTween:Cancel()
	end
	Elements.Gui:Destroy()
end

const function RefreshStatus()
	if Closed then
		return
	end
	const WarmupStatus = PlayerGui:GetAttribute("FlightWarmupStatus")
	const WarmupDone = WarmupStatus == "Ready" or WarmupStatus == "Failed" or WarmupStatus == "TimedOut"
	if
		game:IsLoaded()
		and LocalPlayer:GetAttribute("PlayerDataReady") == true
		and LocalPlayer:GetAttribute("UiAtStation") == true
		and LocalPlayer:GetAttribute("OnboardingRestoring") ~= true
		and PlayerGui:GetAttribute("UiBootstrapReady") == true
		and PlayerGui:GetAttribute("StationWarmupStatus") == "Ready"
		and WarmupDone
	then
		CloseLoading()
		return
	end

	if not game:IsLoaded() then
		Elements.ProgressText.Text = "Loading the world..."
	elseif LocalPlayer:GetAttribute("PlayerDataReady") ~= true then
		Elements.ProgressText.Text = "Loading your progress..."
	elseif LocalPlayer:GetAttribute("OnboardingRestoring") == true or LocalPlayer:GetAttribute("UiAtStation") ~= true then
		Elements.ProgressText.Text = "Preparing your station..."
	elseif PlayerGui:GetAttribute("StationWarmupStatus") == "Retrying" then
		Elements.ProgressText.Text = "Retrying ramp loading..."
	elseif PlayerGui:GetAttribute("StationWarmupStatus") ~= "Ready" then
		Elements.ProgressText.Text = "Loading your ramp..."
	elseif PlayerGui:GetAttribute("UiBootstrapReady") ~= true then
		Elements.ProgressText.Text = "Preparing your menus..."
	else
		Elements.ProgressText.Text = "Getting your gear ready..."
	end

	const Completed = PlayerGui:GetAttribute("FlightWarmupCompleted")
	const Total = PlayerGui:GetAttribute("FlightWarmupTotal")
	if type(Completed) == "number" and type(Total) == "number" and Total > 0 then
		Elements.Pulse.Visible = Completed == 0
		if ProgressTween then
			ProgressTween:Cancel()
		end
		const NextTween = TweenService:Create(
			Elements.Fill,
			TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = UDim2.fromScale(math.clamp(Completed / Total, 0, 1), 1) }
		)
		ProgressTween = NextTween
		NextTween:Play()
	end
end

const function WaitChildBeforeDeadline(Parent: Instance?, Name: string, Deadline: number): Instance?
	if not Parent then
		return nil
	end
	return Parent:WaitForChild(Name, math.max(0.01, Deadline - os.clock()))
end

-- Functions --
-- ============================================================================
-- 1. REPLICATEDFIRST BOOTSTRAP & FLIGHT ASSET WARMUP
-- ============================================================================
PlayerGui:SetAttribute("FlightWarmupPending", true)
Elements.Gui.Parent = PlayerGui
PlayerGui:SetAttribute("LoadingUiActive", true)
ReplicatedFirst:RemoveDefaultLoadingScreen()

table.insert(Connections, Elements.Canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(Resize))
Resize()
FloatTween:Play()
PulseTween:Play()
table.insert(Connections, Elements.Gui.Destroying:Connect(CloseLoading))

const GuiAttributes = {
	"FlightWarmupStatus",
	"FlightWarmupCompleted",
	"FlightWarmupTotal",
	"UiBootstrapReady",
	"StationWarmupStatus",
}
for _, AttributeName: string in ipairs(GuiAttributes) do
	table.insert(Connections, PlayerGui:GetAttributeChangedSignal(AttributeName):Connect(RefreshStatus))
end
table.insert(Connections, game.Loaded:Connect(RefreshStatus))

const PlayerAttributes = { "PlayerDataReady", "UiAtStation", "OnboardingRestoring" }
for _, AttributeName: string in ipairs(PlayerAttributes) do
	table.insert(Connections, LocalPlayer:GetAttributeChangedSignal(AttributeName):Connect(RefreshStatus))
end
table.insert(Connections, script.Destroying:Connect(CloseLoading))

WatchdogThread = task.delay(WARMUP_TIMEOUT_SECONDS, function()
	const WarmupStatus = PlayerGui:GetAttribute("FlightWarmupStatus")
	if not Closed and WarmupStatus ~= "Ready" and WarmupStatus ~= "Failed" and WarmupStatus ~= "TimedOut" then
		PlayerGui:SetAttribute("FlightWarmupStatus", "TimedOut")
		PlayerGui:SetAttribute("FlightWarmupPending", false)
	end
end)

task.spawn(function()
	const Deadline = os.clock() + WARMUP_TIMEOUT_SECONDS
	const PlayerScripts = WaitChildBeforeDeadline(LocalPlayer, "PlayerScripts", Deadline)
	const ClientFolder = WaitChildBeforeDeadline(PlayerScripts, "Client", Deadline)
	const ObjectsFolder = WaitChildBeforeDeadline(ClientFolder, "Objects", Deadline)
	const FlightFolder = WaitChildBeforeDeadline(ObjectsFolder, "Flight", Deadline)
	const ControllerFolder = WaitChildBeforeDeadline(FlightFolder, "Controller", Deadline)
	const FlightAssetsModule = WaitChildBeforeDeadline(ControllerFolder, "FlightAssets", Deadline)
	if FlightAssetsModule and FlightAssetsModule:IsA("ModuleScript") then
		const Ok: boolean, Err: any = pcall(function()
			const LoadedModule = require(FlightAssetsModule) :: { start: () -> () }
			LoadedModule.start()
		end)
		if not Ok then
			warn("Flight preparation failed", Err)
			PlayerGui:SetAttribute("FlightWarmupStatus", "Failed")
			PlayerGui:SetAttribute("FlightWarmupPending", false)
		end
	else
		PlayerGui:SetAttribute("FlightWarmupStatus", "TimedOut")
		PlayerGui:SetAttribute("FlightWarmupPending", false)
	end
end)

RefreshStatus()
