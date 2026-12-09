--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const CAPACITY = 8192
const SAMPLE_INTERVAL = 0.25
const MAX_STRING_LENGTH = 512
const MAX_TABLE_DEPTH = 4
const MAX_TABLE_ENTRIES = 64
const REALM_SIDE = if RunService:IsServer() then "server" else "client"

-- Variables --
local Sequence = 0 :: number
local TraceSerial = 0 :: number

-- Tables --
const Records = table.create(CAPACITY) :: { any }
const Sampled = setmetatable({}, { __mode = "k" }) :: any
const RunTrace = {}

-- Local Functions --
local SerializeValue: (Value: any, Depth: number?) -> any

const TypeSerializers: { [string]: (Value: any, Level: number) -> any } = {
	number = function(Value: number): any
		if Value ~= Value then
			return "NaN"
		end
		if Value == math.huge then
			return "+Infinity"
		end
		return if Value == -math.huge then "-Infinity" else Value
	end,
	string = function(Value: string): any
		return string.sub(Value, 1, MAX_STRING_LENGTH)
	end,
	boolean = function(Value: boolean): any
		return Value
	end,
	["nil"] = function(): any
		return nil
	end,
	Vector3 = function(Value: Vector3): any
		return { x = SerializeValue(Value.X), y = SerializeValue(Value.Y), z = SerializeValue(Value.Z) }
	end,
	Vector2 = function(Value: Vector2): any
		return { x = SerializeValue(Value.X), y = SerializeValue(Value.Y) }
	end,
	CFrame = function(Value: CFrame): any
		return {
			position = SerializeValue(Value.Position),
			look = SerializeValue(Value.LookVector),
			up = SerializeValue(Value.UpVector),
		}
	end,
	Instance = function(Value: Instance): any
		return string.sub(Value:GetFullName(), 1, MAX_STRING_LENGTH)
	end,
	table = function(Value: { [any]: any }, Level: number): any
		if Level >= MAX_TABLE_DEPTH then
			return "<depth limit>"
		end
		const Result = {} :: { [string]: any }
		local Count = 0
		for Key: any, Item: any in pairs(Value) do
			Count += 1
			if Count > MAX_TABLE_ENTRIES then
				Result.truncated = true
				break
			end
			Result[string.sub(tostring(Key), 1, MAX_STRING_LENGTH)] = SerializeValue(Item, Level + 1)
		end
		return Result
	end,
}

SerializeValue = function(Value: any, Depth: number?): any
	const Level = Depth or 0
	const Serializer = TypeSerializers[typeof(Value)]
	if Serializer then
		return Serializer(Value, Level)
	end
	return string.sub(tostring(Value), 1, MAX_STRING_LENGTH)
end

const function CloneDetached(Value: any): any
	if type(Value) ~= "table" then
		return Value
	end
	const Cloned = {} :: { [any]: any }
	for Key: any, Item: any in pairs(Value) do
		Cloned[Key] = CloneDetached(Item)
	end
	return Cloned
end

-- Functions --

-- ============================================================================
-- 1. RING-BUFFER DIAGNOSTIC FLIGHT TRACING
-- ============================================================================

--[=[
	Checks whether diagnostic flight run tracing is enabled on `Workspace`.
	@return boolean -- True when `Workspace:GetAttribute("RunTraceEnabled") == true`.
]=]
function RunTrace.enabled(): boolean
	return Workspace:GetAttribute("RunTraceEnabled") == true
end

--[=[
	Appends a structured trace event into the bounded realm ring buffer (and optional console log).
	@param player Player -- Subject player for the event.
	@param event string -- Event name tag.
	@param fields any? -- Optional structured event payload.
]=]
function RunTrace.write(player: Player, event: string, fields: any?)
	if not RunTrace.enabled() then
		return
	end

	Sequence += 1
	const Payload = fields :: { [string]: any }?
	const HasContext = Payload ~= nil and Payload.traceId ~= nil
	const RawTraceId = if HasContext and Payload then Payload.traceId else player:GetAttribute("RunTraceId")
	const RawRunId = if HasContext and Payload
		then Payload.runId
		else if Payload and Payload.runId then Payload.runId else player:GetAttribute("RunTraceRunId")

	const Record = {
		time = Workspace:GetServerTimeNow(),
		jobId = game.JobId,
		placeId = game.PlaceId,
		sequence = Sequence,
		side = REALM_SIDE,
		userId = player.UserId,
		traceId = SerializeValue(if RawTraceId == false then nil else RawTraceId),
		runId = SerializeValue(if RawRunId == false then nil else RawRunId),
		event = event,
		fields = SerializeValue(Payload or {}),
	}
	Records[(Sequence - 1) % CAPACITY + 1] = Record

	if Workspace:GetAttribute("RunTraceConsole") == true then
		const Ok: boolean, Encoded: string = pcall(HttpService.JSONEncode, HttpService, Record)
		if Ok then
			print("[RunTrace] " .. Encoded)
		else
			warn(`[RunTrace] serialization failed for {event}: {Encoded}`)
		end
	end
end

--[=[
	Starts a new flight trace session on `player`, assigning a fresh `RunTraceId` attribute.
	@param player Player -- Rider starting a flight session.
]=]
function RunTrace.begin(player: Player)
	TraceSerial += 1
	player:SetAttribute("RunTraceId", TraceSerial)
	player:SetAttribute("RunTraceRunId", nil)
	Sampled[player] = nil
	RunTrace.write(player, "ride.begin")
end

--[=[
	Rate-limits high-frequency trace categories per player to `SAMPLE_INTERVAL` seconds.
	@param player Player -- Subject player.
	@param category string -- Trace category key.
	@return boolean -- True when a sample should be emitted now.
]=]
function RunTrace.sample(player: Player, category: string): boolean
	if not RunTrace.enabled() then
		return false
	end

	local PlayerTimes = Sampled[player] :: { [string]: number }?
	if not PlayerTimes then
		const NewTimes = {} :: { [string]: number }
		Sampled[player] = NewTimes
		PlayerTimes = NewTimes
	end

	const Now = os.clock()
	const TimesMap = PlayerTimes :: { [string]: number }
	if Now - (TimesMap[category] or -math.huge) < SAMPLE_INTERVAL then
		return false
	end
	TimesMap[category] = Now
	return true
end

--[=[
	Captures a diagnostic snapshot of the player's character, humanoid state, root physics, and network ownership.
	@param player Player -- Subject player.
	@param root BasePart? -- Optional explicit root part override.
	@return any -- Snapshot dictionary, or nil when tracing is disabled.
]=]
function RunTrace.snapshot(player: Player, root: BasePart?): any
	if not RunTrace.enabled() then
		return nil
	end

	const Character = player.Character
	const HumanoidInstance = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const StateSnapshot: { [string]: any } = {
		uiPhase = player:GetAttribute("UiRunPhase"),
		captureState = player:GetAttribute("NestCaptureState"),
		character = Character,
	}

	if HumanoidInstance then
		StateSnapshot.health = HumanoidInstance.Health
		StateSnapshot.humanoidState = HumanoidInstance:GetState().Name
		StateSnapshot.platformStand = HumanoidInstance.PlatformStand
		StateSnapshot.evaluateStateMachine = HumanoidInstance.EvaluateStateMachine
		StateSnapshot.floorMaterial = HumanoidInstance.FloorMaterial.Name
	end

	const CandidateRoot = root or (if Character then Character:FindFirstChild("HumanoidRootPart") else nil)
	if CandidateRoot and CandidateRoot:IsA("BasePart") then
		StateSnapshot.frame = CandidateRoot.CFrame
		StateSnapshot.velocity = CandidateRoot.AssemblyLinearVelocity
		StateSnapshot.angularVelocity = CandidateRoot.AssemblyAngularVelocity
		StateSnapshot.anchored = CandidateRoot.Anchored
		StateSnapshot.weldPresent = CandidateRoot:FindFirstChild("SledRiderWeld") ~= nil
		StateSnapshot.sessionPresent = CandidateRoot:FindFirstChild("GlideSession") ~= nil
		if REALM_SIDE == "server" and CandidateRoot:IsDescendantOf(Workspace) and not CandidateRoot.Anchored then
			const Ok: boolean, Owner: any = pcall(CandidateRoot.GetNetworkOwner, CandidateRoot)
			StateSnapshot.owner = if Ok then (if Owner then Owner.UserId else "server") else tostring(Owner)
		end
	end

	return StateSnapshot
end

--[=[
	Reads retained trace records matching optional `userId` and `traceId` filters.
	@param userId number? -- Optional player UserId filter.
	@param traceId number? -- Optional trace session ID filter.
	@return { any } -- Detached array of matching trace records.
]=]
function RunTrace.read(userId: number?, traceId: number?): { any }
	const Output = {} :: { any }
	for Index = math.max(1, Sequence - CAPACITY + 1), Sequence do
		const Record = Records[(Index - 1) % CAPACITY + 1]
		if not Record then
			continue
		end
		if (not userId or Record.userId == userId) and (not traceId or Record.traceId == traceId) then
			table.insert(Output, CloneDetached(Record))
		end
	end
	return Output
end

--[=[
	Encodes retained trace records and ring-buffer eviction metadata as a JSON string.
	@param userId number? -- Optional player UserId filter.
	@param traceId number? -- Optional trace session ID filter.
	@return string -- JSON-encoded trace dump.
]=]
function RunTrace.dump(userId: number?, traceId: number?): string
	return HttpService:JSONEncode({
		capacity = CAPACITY,
		evicted = math.max(0, Sequence - CAPACITY),
		records = RunTrace.read(userId, traceId),
	})
end

return table.freeze(RunTrace)
