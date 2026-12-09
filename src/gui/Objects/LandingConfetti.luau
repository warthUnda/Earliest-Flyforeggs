--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))

-- Configs --
const CONFETTI_COLORS = table.freeze({
	Color3.fromRGB(255, 204, 83),
	Color3.fromRGB(255, 113, 139),
	Color3.fromRGB(88, 218, 193),
	Color3.fromRGB(109, 184, 255),
})

const TRAVEL_SCALE = 0.75
const MOTION_RATE = 1.33 / TRAVEL_SCALE
const PAPER_LIFETIME = 1.5 / MOTION_RATE
const STREAM_EXTENSION = 1.5
const PAPERS_PER_SIDE = 71
const DURATION = PAPER_LIFETIME + STREAM_EXTENSION + 0.06
const HALF_HEIGHT = 20 * math.tan(math.rad(30))
const SIDES = table.freeze({ -1, 1 })

type PaperEntry = {
	part: Part,
	side: number,
	index: number,
}

export type ConfettiController = {
	play: () -> (),
	clear: () -> (),
	Destroy: () -> (),
}

-- Tables --
const LandingConfetti = {}

-- Local Functions --
const function BuildConfettiPapers(Viewport: ViewportFrame): { PaperEntry }
	const Papers = table.create(PAPERS_PER_SIDE * 4) :: { PaperEntry }
	const ColorCount = #CONFETTI_COLORS

	for _, Side: number in ipairs(SIDES) do
		for Index = 1, PAPERS_PER_SIDE * 2 do
			const Paper = Instance.new("Part")
			Paper.Name = if Side == -1 then "Left" else "Right"
			Paper.Color = CONFETTI_COLORS[(Index - 1) % ColorCount + 1]
			Paper.Material = Enum.Material.SmoothPlastic
			Paper.Anchored = true
			Paper.CanCollide = false
			Paper.CanTouch = false
			Paper.CanQuery = false
			Paper.CastShadow = false
			Paper.Transparency = 1
			Paper.Parent = Viewport
			table.insert(Papers, {
				part = Paper,
				side = Side,
				index = Index,
			})
		end
	end

	return Papers
end

const function StepConfettiPapers(Viewport: ViewportFrame, Papers: { PaperEntry }, Elapsed: number)
	const ViewportSize = Viewport.AbsoluteSize
	if ViewportSize.X <= 0 or ViewportSize.Y <= 0 then
		return
	end

	const HalfWidth = HALF_HEIGHT * ViewportSize.X / ViewportSize.Y
	const PaperScale = math.min(HalfWidth, HALF_HEIGHT)

	for _, Item: PaperEntry in ipairs(Papers) do
		const Index = Item.index
		const Side = Item.side
		const Paper = Item.part
		const Phase = Index * 2.399963
		const Spread = ((Index - 1) % PAPERS_PER_SIDE) / (PAPERS_PER_SIDE - 1)
		const Delay = if Index <= PAPERS_PER_SIDE
			then (Index % 6) * 0.012
			else 0.06 + ((Index - PAPERS_PER_SIDE) / PAPERS_PER_SIDE) * STREAM_EXTENSION
		const Age = Elapsed - Delay
		const ScaledTime = math.max(0, Age) * MOTION_RATE
		const Horizontal = Side * 0.98
			+ TRAVEL_SCALE
				* (-Side * (0.58 + Spread * 0.64) * ScaledTime + math.sin(ScaledTime * 12 + Phase) * 0.025 * ScaledTime)
		const Vertical = -1.02
			+ TRAVEL_SCALE * ((2.5 + (Index % 7) * 0.16) * ScaledTime - 2.2 * ScaledTime * ScaledTime)
		const Spin = ScaledTime * TRAVEL_SCALE

		Paper.Size = Vector3.new(PaperScale * 0.026, PaperScale * (0.043 + Spread * 0.018), 0.012)
		Paper.CFrame = CFrame.new(Horizontal * HalfWidth, Vertical * HALF_HEIGHT, 0)
			* CFrame.Angles(Phase + Spin * 8, Spin * 6 + Phase * 0.4, Side * Spin * 5 + Phase)
		Paper.Transparency = if Age < 0 then 1 else math.clamp((ScaledTime - 1.05) / 0.45, 0, 1)
	end
end

-- Functions --

-- ============================================================================
-- 1. CONFETTI MOUNT
-- ============================================================================

--[=[
	Mounts a screen-space 3D ViewportFrame confetti burst presenter on PlayerGui.
	@param playerGui The target PlayerGui container.
	@return ConfettiController with play, clear, and Destroy methods.
]=]
function LandingConfetti.mount(playerGui: PlayerGui): ConfettiController
	const Owner = Janitor.new()
	const Burst = Janitor.new()
	Owner:Add(Burst, "Destroy")
	local IsDestroyed = false

	const function Clear()
		if not IsDestroyed then
			Burst:Cleanup()
		end
	end

	const function Play()
		if IsDestroyed then
			return
		end
		Clear()

		const Gui = Instance.new("ScreenGui")
		Gui.Name = "LandingConfetti"
		Gui.IgnoreGuiInset = true
		Gui.ResetOnSpawn = false
		Gui.DisplayOrder = 38
		Burst:Add(Gui, "Destroy")

		const Viewport = Instance.new("ViewportFrame")
		Viewport.Name = "Paper"
		Viewport.Size = UDim2.fromScale(1, 1)
		Viewport.BackgroundTransparency = 1
		Viewport.BorderSizePixel = 0
		Viewport.Active = false
		Viewport.Selectable = false
		Viewport.Ambient = Color3.new(1, 1, 1)
		Viewport.LightColor = Color3.new(0, 0, 0)
		Viewport.Parent = Gui

		const CameraInstance = Instance.new("Camera")
		CameraInstance.CFrame = CFrame.new(0, 0, 20)
		CameraInstance.FieldOfView = 60
		CameraInstance.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
		CameraInstance.Parent = Viewport
		Viewport.CurrentCamera = CameraInstance

		const Papers = BuildConfettiPapers(Viewport)

		-- A private camera and flat ambient lighting isolate the paper from the world.
		Gui.Parent = playerGui
		StepConfettiPapers(Viewport, Papers, 0)
		const StartedAt = os.clock()

		Burst:Add(
			RunService.RenderStepped:Connect(function()
				const Elapsed = os.clock() - StartedAt
				if Elapsed >= DURATION then
					Clear()
				else
					StepConfettiPapers(Viewport, Papers, Elapsed)
				end
			end),
			"Disconnect"
		)
	end

	const function Destroy()
		if IsDestroyed then
			return
		end
		IsDestroyed = true
		Owner:Destroy()
	end

	Owner:Add(playerGui.Destroying:Connect(Destroy), "Disconnect")

	return {
		play = Play,
		clear = Clear,
		Destroy = Destroy,
	}
end

return LandingConfetti
