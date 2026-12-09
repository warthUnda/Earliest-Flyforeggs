--!strict
--!native
--!optimize 2

-- Configs --
const PIECES = 6
const CAPACITY = 96
const MAX_LENGTH = 30
const MAX_AGE = 0.5
const FADE_BREAKPOINTS = { 0.12, 0.6 }

export type LayerDefinition = {
	name: string,
	width: number,
	opacity: number,
	texture: string,
	flow: boolean,
}

export type Path = {
	positions: { Vector3 },
	times: { number },
	distances: { number },
	knots: { Vector3 },
	tangents: { Vector3 },
	handles: { number },
	newest: number,
	count: number,
	total: number,
	lastMotion: number,
	length: number,
	fade: number,
}

export type Wake = {
	root: BasePart,
	humanoid: Humanoid,
	knots: { Attachment },
	beams: { { Beam } },
	path: Path,
	position: Vector3,
	resumeAt: number,
	riding: boolean,
}

-- Tables --
const TrailColors: { ColorSequence } = {
	ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(224, 188, 255)),
		ColorSequenceKeypoint.new(0.35, Color3.fromRGB(168, 102, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(104, 74, 209)),
	}),
	ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 183, 167)),
		ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 85, 116)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 42, 102)),
	}),
	ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 243, 189)),
		ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 198, 72)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(242, 130, 43)),
	}),
	ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 143, 177)),
		ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 199, 119)),
		ColorSequenceKeypoint.new(0.4, Color3.fromRGB(137, 247, 181)),
		ColorSequenceKeypoint.new(0.6, Color3.fromRGB(111, 204, 255)),
		ColorSequenceKeypoint.new(0.8, Color3.fromRGB(183, 139, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(241, 120, 198)),
	}),
}

const Layers: { LayerDefinition } = {
	{ name = "IndexTrailGlow", width = 2.5, opacity = 0.45, texture = "rbxassetid://117739873139595", flow = false },
	{
		name = "IndexCompletionTrail",
		width = 0.52,
		opacity = 0.95,
		texture = "rbxassetid://117739873139595",
		flow = false,
	},
	{ name = "IndexTrailFlow", width = 1.6, opacity = 0.85, texture = "rbxassetid://112023401257916", flow = true },
}

-- Local Functions --
const function ColorAt(Sequence: ColorSequence, SampleTime: number): Color3
	const Keys = Sequence.Keypoints
	for Index = 2, #Keys do
		const KeyA = Keys[Index - 1]
		const KeyB = Keys[Index]
		if SampleTime <= KeyB.Time then
			return KeyA.Value:Lerp(KeyB.Value, (SampleTime - KeyA.Time) / (KeyB.Time - KeyA.Time))
		end
	end
	return Keys[#Keys].Value
end

const function OpacityAt(SampleTime: number): number
	if SampleTime <= 0.12 then
		return 0.6 + 0.4 * SampleTime / 0.12
	elseif SampleTime <= 0.6 then
		return 1 - 0.35 * (SampleTime - 0.12) / 0.48
	end
	return 0.65 * (1 - SampleTime) / 0.4
end

const Palettes = {} :: { { ColorSequence } }
for Zone, Sequence: ColorSequence in TrailColors do
	const Slices = {} :: { ColorSequence }
	for Piece = 1, PIECES do
		const First = (Piece - 1) / PIECES
		const Last = Piece / PIECES
		const Keys = { ColorSequenceKeypoint.new(0, ColorAt(Sequence, First)) }
		for _, Key: ColorSequenceKeypoint in Sequence.Keypoints do
			if Key.Time > First and Key.Time < Last then
				table.insert(Keys, ColorSequenceKeypoint.new((Key.Time - First) * PIECES, Key.Value))
			end
		end
		table.insert(Keys, ColorSequenceKeypoint.new(1, ColorAt(Sequence, Last)))
		Slices[Piece] = ColorSequence.new(Keys)
	end
	Palettes[Zone] = Slices
end

const Fades = {} :: { { NumberSequence } }
for LayerIndex, Layer: LayerDefinition in Layers do
	const Slices = {} :: { NumberSequence }
	for Piece = 1, PIECES do
		const First = (Piece - 1) / PIECES
		const Last = Piece / PIECES
		const Keys = { NumberSequenceKeypoint.new(0, 1 - Layer.opacity * OpacityAt(First)) }
		for _, Breakpoint: number in FADE_BREAKPOINTS do
			if Breakpoint > First and Breakpoint < Last then
				table.insert(
					Keys,
					NumberSequenceKeypoint.new((Breakpoint - First) * PIECES, 1 - Layer.opacity * OpacityAt(Breakpoint))
				)
			end
		end
		table.insert(Keys, NumberSequenceKeypoint.new(1, 1 - Layer.opacity * OpacityAt(Last)))
		Slices[Piece] = NumberSequence.new(Keys)
	end
	Fades[LayerIndex] = Slices
end

const IndexTrailsHelper = {
	PIECES = PIECES,
	TrailColors = TrailColors,
	Layers = Layers,
	Palettes = Palettes,
	Fades = Fades,
}

-- Functions --
-- ============================================================================
-- 1. RING-BUFFER WAKE PATH INTEGRATION & SPLINE SAMPLING
-- ============================================================================

--[=[
	Allocates a fixed-capacity ring-buffer wake path seeded at Position.
	@param Position Vector3 -- Initial world origin point.
	@param Now number -- Initial os.clock() timestamp.
	@return Path -- Pre-allocated wake path state.
]=]
function IndexTrailsHelper.NewPath(Position: Vector3, Now: number): Path
	return {
		positions = table.create(CAPACITY, Position),
		times = table.create(CAPACITY, Now),
		distances = table.create(CAPACITY, 0),
		knots = table.create(PIECES + 1, Position),
		tangents = table.create(PIECES + 1, Vector3.xAxis),
		handles = table.create(PIECES + 1, 0),
		newest = 1,
		count = 1,
		total = 0,
		lastMotion = Now,
		length = 0,
		fade = 0,
	}
end

--[=[
	Resets a wake path in-place without allocating new arrays.
	@param TargetPath Path -- Wake path to reset.
	@param Position Vector3 -- Reset world origin point.
	@param Now number -- Current os.clock() timestamp.
]=]
function IndexTrailsHelper.ClearPath(TargetPath: Path, Position: Vector3, Now: number)
	TargetPath.newest, TargetPath.count, TargetPath.total = 1, 1, 0
	TargetPath.positions[1], TargetPath.times[1], TargetPath.distances[1] = Position, Now, 0
	TargetPath.lastMotion, TargetPath.length, TargetPath.fade = Now, 0, 0
end

--[=[
	Appends a new rider position observation, trims expired tail samples, and advances length/fade envelopes.
	@param TargetPath Path -- Wake path state.
	@param Position Vector3 -- Current trail emitter world position.
	@param Now number -- Current os.clock() timestamp.
	@param Dt number -- Render frame delta time.
	@param Speed number -- Estimated rider speed in studs/sec.
]=]
function IndexTrailsHelper.UpdatePath(TargetPath: Path, Position: Vector3, Now: number, Dt: number, Speed: number)
	if Now - TargetPath.lastMotion > MAX_AGE then
		IndexTrailsHelper.ClearPath(TargetPath, Position, Now)
		return
	end

	const StepDistance = (Position - TargetPath.positions[TargetPath.newest]).Magnitude
	if StepDistance > 0.01 then
		TargetPath.newest = TargetPath.newest % CAPACITY + 1
		TargetPath.count = math.min(CAPACITY, TargetPath.count + 1)
		TargetPath.total += StepDistance
		TargetPath.positions[TargetPath.newest] = Position
		TargetPath.times[TargetPath.newest] = Now
		TargetPath.distances[TargetPath.newest] = TargetPath.total
		TargetPath.lastMotion = Now
	end

	while TargetPath.count > 2 do
		const NextOldest = (TargetPath.newest - TargetPath.count + 1) % CAPACITY + 1
		const WithinAge = Now - TargetPath.times[NextOldest] <= MAX_AGE
		const WithinLength = TargetPath.total - TargetPath.distances[NextOldest] < MAX_LENGTH
		if WithinAge and WithinLength then
			break
		end
		TargetPath.count -= 1
	end

	const Oldest = (TargetPath.newest - TargetPath.count) % CAPACITY + 1
	local OldestDistance = TargetPath.distances[Oldest]
	if TargetPath.count > 1 and TargetPath.times[Oldest] < Now - MAX_AGE then
		const NextOldest = Oldest % CAPACITY + 1
		const TimeSpan = TargetPath.times[NextOldest] - TargetPath.times[Oldest]
		const Alpha = math.clamp((Now - MAX_AGE - TargetPath.times[Oldest]) / TimeSpan, 0, 1)
		OldestDistance += (TargetPath.distances[NextOldest] - OldestDistance) * Alpha
	end

	const Available = TargetPath.total - OldestDistance
	const TargetLength = if Speed > 2 then math.clamp(16.1604 + 0.004 * (Speed - 300), 12, MAX_LENGTH) else 0
	TargetPath.length = math.min(
		Available,
		TargetPath.length + (TargetLength - TargetPath.length) * (1 - math.exp(-Dt / 0.12))
	)
	const Moving = Speed > 2 and Available > 0.1 and TargetPath.length > 0.1
	TargetPath.fade = math.clamp(TargetPath.fade + (if Moving then Dt / 0.12 else -Dt / 0.28), 0, 1)
	if Speed <= 2 and TargetPath.fade == 0 then
		IndexTrailsHelper.ClearPath(TargetPath, Position, Now)
	end
end

--[=[
	Samples equidistant spline knots, tangents, and Bezier handle lengths along the active wake path.
	@param TargetPath Path -- Wake path state to sample.
]=]
function IndexTrailsHelper.SamplePath(TargetPath: Path)
	local Newer = TargetPath.newest
	local Remaining = TargetPath.count - 1
	TargetPath.knots[1] = TargetPath.positions[Newer]

	for Knot = 2, PIECES + 1 do
		const TargetDist = TargetPath.total - TargetPath.length * (Knot - 1) / PIECES
		local Older = (Newer - 2) % CAPACITY + 1
		while Remaining > 1 and TargetPath.distances[Older] > TargetDist do
			Newer = Older
			Remaining -= 1
			Older = (Newer - 2) % CAPACITY + 1
		end
		const Span = TargetPath.distances[Newer] - TargetPath.distances[Older]
		const Alpha = if Span > 0 then math.clamp((TargetPath.distances[Newer] - TargetDist) / Span, 0, 1) else 0
		TargetPath.knots[Knot] = TargetPath.positions[Newer]:Lerp(TargetPath.positions[Older], Alpha)
	end

	for Knot = 1, PIECES + 1 do
		local Incoming = TargetPath.knots[Knot] - TargetPath.knots[math.max(1, Knot - 1)]
		local Outgoing = TargetPath.knots[math.min(PIECES + 1, Knot + 1)] - TargetPath.knots[Knot]
		if Knot == 1 then
			Incoming = Outgoing
		elseif Knot == PIECES + 1 then
			Outgoing = Incoming
		end
		const MagA = Incoming.Magnitude
		const MagB = Outgoing.Magnitude
		const SumTangent = Incoming + Outgoing
		TargetPath.tangents[Knot] = if SumTangent.Magnitude > 0.001 then SumTangent.Unit else Vector3.xAxis
		TargetPath.handles[Knot] = if MagA > 0.001 and MagB > 0.001 and Incoming:Dot(Outgoing) / (MagA * MagB) > 0.5
			then math.min(MagA, MagB) / 3
			else 0
	end
end

--[=[
	Constructs an orthonormal world CFrame whose X axis aligns with the sampled knot tangent.
	@param Position Vector3 -- World knot position.
	@param Direction Vector3 -- Unit knot tangent vector.
	@return CFrame -- Orthonormal attachment world CFrame.
]=]
function IndexTrailsHelper.KnotFrame(Position: Vector3, Direction: Vector3): CFrame
	const Reference = if math.abs(Direction.Y) > 0.95 then Vector3.zAxis else Vector3.yAxis
	const Up = (Reference - Direction * Reference:Dot(Direction)).Unit
	return CFrame.fromMatrix(Position, Direction, Up, Direction:Cross(Up))
end

return IndexTrailsHelper
