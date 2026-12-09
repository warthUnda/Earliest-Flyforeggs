--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerStorage = game:GetService("ServerStorage") :: ServerStorage
const StarterGui = game:GetService("StarterGui") :: StarterGui
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const ObjectsFolder = script.Parent:WaitForChild("Objects") :: Folder

const StationFolder = ObjectsFolder:WaitForChild("Station") :: Folder
const StationControllerFolder = StationFolder:WaitForChild("Controller") :: Folder

const FlightFolder = ObjectsFolder:WaitForChild("Flight") :: Folder
const FlightCoreFolder = FlightFolder:WaitForChild("Core") :: Folder
const FlightControllerFolder = FlightFolder:WaitForChild("Controller") :: Folder

const EggsPetsFolder = ObjectsFolder:WaitForChild("EggsPets") :: Folder
const EggsPetsControllerFolder = EggsPetsFolder:WaitForChild("Controller") :: Folder

const ProgressionFolder = ObjectsFolder:WaitForChild("Progression") :: Folder
const ProgressionControllerFolder = ProgressionFolder:WaitForChild("Controller") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))

const GliderEquipment = require(FlightControllerFolder:WaitForChild("GliderEquipment"))
const SledEquipment = require(FlightControllerFolder:WaitForChild("SledEquipment"))
const BoosterEquipment = require(FlightControllerFolder:WaitForChild("BoosterEquipment"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))
const Berths = require(StationControllerFolder:WaitForChild("Berths"))
const OfflineEarnings = require(StationControllerFolder:WaitForChild("OfflineEarnings"))
const GearShop = require(ProgressionControllerFolder:WaitForChild("GearShop"))
const RampStages = require(StationControllerFolder:WaitForChild("RampStages"))
const LipStages = require(StationControllerFolder:WaitForChild("LipStages"))
const DashPanels = require(StationControllerFolder:WaitForChild("DashPanels"))
const Ride = require(FlightControllerFolder:WaitForChild("Ride"))
const FlightStreaming = require(FlightControllerFolder:WaitForChild("FlightStreaming"))
const DistantScenery = require(FlightControllerFolder:WaitForChild("DistantScenery"))
const SledUpgrades = require(StationControllerFolder:WaitForChild("SledUpgrades"))
const SpawnerUser = require(EggsPetsControllerFolder:WaitForChild("SpawnerUser"))
const NestCapture = require(EggsPetsControllerFolder:WaitForChild("NestCapture"))
const EggPets = require(EggsPetsControllerFolder:WaitForChild("EggPets"))
const FuseMachine = require(EggsPetsControllerFolder:WaitForChild("Rewards"):WaitForChild("FuseMachine"))
const Commerce = require(ProgressionControllerFolder:WaitForChild("Commerce"))
const PenUpgrades = require(StationControllerFolder:WaitForChild("PenUpgrades"))
const Onboarding = require(StationControllerFolder:WaitForChild("Onboarding"))
const Stations = require(StationControllerFolder:WaitForChild("Stations"))
const CommunityReward = require(StationControllerFolder:WaitForChild("CommunityReward"))
const ApexBirds = require(EggsPetsControllerFolder:WaitForChild("ApexBirds"))
const SpawnOccupancy = require(FlightCoreFolder:WaitForChild("SpawnOccupancy"))
const SpringPlatforms = require(FlightControllerFolder:WaitForChild("SpringPlatforms"))
const RingPlatforms = require(FlightControllerFolder:WaitForChild("RingPlatforms"))

-- Configs --
const BOSSES_ENABLED = SystemsConfigs.CourseLayout.BossesEnabled

-- Functions --
-- ============================================================================
-- 1. ASSET WARMUP METADATA & OPTIONAL BOSS COURSE MOUNTING
-- ============================================================================

const function StampAssetWarmupCounts()
	for _, BankName: string in ipairs({ "RideSleds", "Gliders", "BoosterTemplates" }) do
		const BankFolder = ReplicatedStorage:FindFirstChild(BankName)
		if BankFolder then
			for _, Template: Instance in ipairs(BankFolder:GetChildren()) do
				Template:SetAttribute("FlightWarmupDescendantCount", #Template:GetDescendants())
			end
		end
	end

	const EggsFolder = ReplicatedStorage:FindFirstChild("Eggs")
	if EggsFolder then
		for _, RarityFolder: Instance in ipairs(EggsFolder:GetChildren()) do
			for _, Template: Instance in ipairs(RarityFolder:GetChildren()) do
				if Template:IsA("Model") or Template:IsA("BasePart") then
					Template:SetAttribute("FlightWarmupDescendantCount", #Template:GetDescendants())
				end
			end
		end
	end

	const BirdTemplates = SharedFolder:FindFirstChild("ApexBirdTemplates")
	if BirdTemplates then
		for _, Template: Instance in ipairs(BirdTemplates:GetChildren()) do
			if Template:IsA("Model") then
				Template:SetAttribute("FlightWarmupDescendantCount", #Template:GetDescendants())
			end
		end
	end

	const EquipmentUi = StarterGui:FindFirstChild("WeaponsGui")
	if EquipmentUi then
		ReplicatedStorage:SetAttribute("EquipmentUiDescendantCount", #EquipmentUi:GetDescendants())
	end
end

const function ConfigureBossCourse()
	const BossCourse = Workspace:FindFirstChild("BossCourse") or ServerStorage:FindFirstChild("BossCourse")
	if BossCourse then
		BossCourse.Parent = if BOSSES_ENABLED then Workspace else ServerStorage
	end
end

-- ============================================================================
-- 2. CHARACTER CLIMBING POLICY & SUBSYSTEM BOOTSTRAP
-- ============================================================================

const function UpdateCharacterClimbing(Character: Model)
	const Humanoid = Character:FindFirstChildOfClass("Humanoid") or Character:WaitForChild("Humanoid", 10)
	const OwnerPlayer = Players:GetPlayerFromCharacter(Character)
	if OwnerPlayer and OwnerPlayer.Character == Character and Humanoid and Humanoid:IsA("Humanoid") then
		const IsNestWalking = OwnerPlayer:GetAttribute("NestCaptureState") == "Walking"
		Humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, IsNestWalking)
	end
end

const function WatchPlayer(TargetPlayer: Player)
	TargetPlayer.CharacterAdded:Connect(UpdateCharacterClimbing)
	if TargetPlayer.Character then
		UpdateCharacterClimbing(TargetPlayer.Character)
	end
end

StampAssetWarmupCounts()
ConfigureBossCourse()

Players.PlayerAdded:Connect(WatchPlayer)
for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
	WatchPlayer(PresentPlayer)
end

GliderEquipment.start()
SledEquipment.start()
BoosterEquipment.start()
BossProgress.start()
Berths.start()
OfflineEarnings.start()
GearShop.start()
RampStages.start()
LipStages.start()
DashPanels.start()
Ride.start()
FlightStreaming.start()
DistantScenery.start()
SledUpgrades.start()
if BOSSES_ENABLED then
	const Bosses = require(ProgressionControllerFolder:WaitForChild("Bosses"))
	Bosses.start()
end
SpawnerUser.Start()
NestCapture.start()
EggPets.start()
FuseMachine.start()
Commerce.start()
PenUpgrades.start()
Onboarding.start()
Stations.start()
CommunityReward.start()
ApexBirds.CheckRangeAndApply()

const CourseOccupancy = SpawnOccupancy.new()
SpringPlatforms.start(CourseOccupancy)
RingPlatforms.start(CourseOccupancy, SpringPlatforms.streamBounds)
