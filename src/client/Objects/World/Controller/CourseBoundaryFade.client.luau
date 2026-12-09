--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const BoundaryContainer = Workspace:WaitForChild("CourseBoundary")
const DistanceFadeTarget = ReplicatedStorage:WaitForChild("DistanceFade")
	:WaitForChild("Hexagon")
	:WaitForChild("DistanceFade") :: any

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)

-- Configs --
const HEXAGON_TEXTURE = "rbxassetid://18852900044"
const QUERY_RADIUS = 300

type Face = {
	SurfaceNormal: Enum.NormalId,
	SurfacePart: Part,
	SurfaceGui: SurfaceGui,
}

type FadeSettings = {
	DistanceOuter: number?,
	DistanceInner: number?,
	EffectRadius: number?,
	Texture: string?,
	TextureTransparency: number?,
	BackgroundTransparency: number?,
	TextureColor: Color3?,
	BackgroundColor: Color3?,
	TextureSize: Vector2?,
	TextureOffset: Vector2?,
	Brightness: number?,
	PixelsPerStud: number?,
	MaxDistance: number?,
}

type Fade = {
	TargetParts: { [BasePart]: { [Enum.NormalId]: Face } },
	AddFace: (self: Fade, part: BasePart, normal: Enum.NormalId?) -> (),
	UpdateSettings: (self: Fade, settings: FadeSettings?) -> (),
	Step: (self: Fade, position: Vector3?) -> (),
}

const DistanceFade = require(DistanceFadeTarget) :: { new: () -> Fade }

-- Variables --
local Alive = true

-- Tables --
const Cleanup = Janitor.new()
const FadeInstance = DistanceFade.new()
const ActiveFaces = {} :: { [BasePart]: Enum.NormalId }
const SpareGrids = {} :: { Face }

const InitialSettings: FadeSettings = {
	DistanceOuter = 90,
	DistanceInner = 12,
	EffectRadius = 32,
	Texture = HEXAGON_TEXTURE,
	TextureTransparency = 0.2,
	BackgroundTransparency = 0.98,
	TextureColor = Color3.fromRGB(255, 50, 50),
	BackgroundColor = Color3.fromRGB(130, 0, 0),
	TextureSize = Vector2.new(6, 5.5),
	TextureOffset = Vector2.new(0, 0.5),
	Brightness = 2.5,
	PixelsPerStud = 40,
	MaxDistance = 200,
}
FadeInstance:UpdateSettings(InitialSettings)

const OverlapQuery = OverlapParams.new()
OverlapQuery.FilterType = Enum.RaycastFilterType.Include
OverlapQuery.FilterDescendantsInstances = { BoundaryContainer }

-- Local Functions --
const function CreateGrid(Part: BasePart, FaceNormal: Enum.NormalId): (Face, { Instance })
	FadeInstance:AddFace(Part, FaceNormal)
	const FaceInfo = FadeInstance.TargetParts[Part][FaceNormal]
	Cleanup:Add(FaceInfo.SurfaceGui)
	Cleanup:Add(FaceInfo.SurfacePart)

	const Images = {} :: { Instance }
	for _, Descendant: Instance in FaceInfo.SurfaceGui:GetDescendants() do
		if Descendant:IsA("ImageLabel") then
			Descendant.Image = HEXAGON_TEXTURE
			table.insert(Images, Descendant)
		end
	end
	return FaceInfo, Images
end

-- ============================================================================
-- 1. BOUNDARY GRID WARMUP & PROXIMITY POOLING
-- ============================================================================

Cleanup:Add(function()
	Alive = false
	table.clear(ActiveFaces)
	table.clear(SpareGrids)
	table.clear(FadeInstance.TargetParts)
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

Cleanup:Add(
	task.defer(function()
		local SeedPart = BoundaryContainer:FindFirstChildWhichIsA("BasePart", true)
		while not SeedPart do
			BoundaryContainer.DescendantAdded:Wait()
			SeedPart = BoundaryContainer:FindFirstChildWhichIsA("BasePart", true)
		end

		const ValidSeed = SeedPart :: BasePart
		const StartupImages = {} :: { Instance }
		for _ = 1, 4 do
			const FaceInfo, Images = CreateGrid(ValidSeed, Enum.NormalId.Front)
			table.insert(SpareGrids, FaceInfo)
			table.move(Images, 1, #Images, #StartupImages + 1, StartupImages)
			FadeInstance.TargetParts[ValidSeed] = nil
		end

		Cleanup:Add(
			task.defer(function()
				pcall(ContentProvider.PreloadAsync, ContentProvider, StartupImages)
			end),
			true
		)
		if not Alive then
			return
		end

		Cleanup:Add(RunService.Heartbeat:Connect(function()
			const Character = LocalPlayer.Character
			const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
			const Position = if Root and Root:IsA("BasePart") then Root.Position else nil
			const Nearby = {} :: { [BasePart]: Enum.NormalId }

			if Position then
				for _, Part: BasePart in Workspace:GetPartBoundsInRadius(Position, QUERY_RADIUS, OverlapQuery) do
					local Normal = if Part.Position.Z < Position.Z then Enum.NormalId.Back else Enum.NormalId.Front
					if Part.Size.X < Part.Size.Z then
						Normal = if Part.Position.X < Position.X then Enum.NormalId.Right else Enum.NormalId.Left
					end
					Nearby[Part] = Normal
				end
			end

			for Part: BasePart, ActiveNormal: Enum.NormalId in ActiveFaces do
				if Nearby[Part] ~= ActiveNormal then
					const FaceInfo = FadeInstance.TargetParts[Part][ActiveNormal]
					FaceInfo.SurfaceGui.Enabled = false
					table.insert(SpareGrids, FaceInfo)
					FadeInstance.TargetParts[Part] = nil
					ActiveFaces[Part] = nil
				end
			end

			for Part: BasePart, DesiredNormal: Enum.NormalId in Nearby do
				if not ActiveFaces[Part] then
					const Pooled = table.remove(SpareGrids)
					if Pooled then
						Pooled.SurfaceNormal = DesiredNormal
						FadeInstance.TargetParts[Part] = { [DesiredNormal] = Pooled }
					else
						const Created, Images = CreateGrid(Part, DesiredNormal)
						FadeInstance.TargetParts[Part] = { [DesiredNormal] = Created }
						Cleanup:Add(
							task.spawn(function()
								pcall(ContentProvider.PreloadAsync, ContentProvider, Images)
							end),
							true
						)
					end
					ActiveFaces[Part] = DesiredNormal
				end
			end

			if Position and next(ActiveFaces) then
				FadeInstance:Step(Position)
			end
		end))
	end),
	true
)
