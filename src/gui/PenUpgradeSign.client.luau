--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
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
const NumberFormat = require(Utilities:WaitForChild("Economy"):WaitForChild("Core"):WaitForChild("NumberFormat"))
const EggPetPools = require(Utilities:WaitForChild("EggsPets"):WaitForChild("info"):WaitForChild("EggPetPools"))
const StationNetwork = require(Utilities:WaitForChild("Network"):WaitForChild("Controller"):WaitForChild("StationNetwork"))
const RusticAssets = require(Utilities:WaitForChild("UI"):WaitForChild("Core"):WaitForChild("RusticAssets"))
const UiAssets = require(GuiObjects:WaitForChild("UiAssets"))
const PenUpgradeSignHelper = require(GuiObjects:WaitForChild("PenUpgradeSignHelper"))

-- Configs --
type SignBinding = PenUpgradeSignHelper.SignBinding

-- Variables --
local IsStopped = false

-- Tables --
const Lifetime = Janitor.new()
const Bindings = {} :: { [Model]: SignBinding }

Lifetime:Add(function()
	IsStopped = true
	const ActiveSigns = {} :: { Model }
	for SignModel in pairs(Bindings) do
		table.insert(ActiveSigns, SignModel)
	end
	for _, SignModel: Model in ipairs(ActiveSigns) do
		PenUpgradeSignHelper.releaseBinding(Bindings, SignModel)
	end
end, true)

script.Destroying:Connect(function()
	Lifetime:Destroy()
end)

-- Local Functions --
local BindCandidate: (Candidate: Instance) -> ()
BindCandidate = function(Candidate: Instance)
	if IsStopped then
		return
	end

	const SignInstance = if Candidate.Name == "UpgradeSign" and Candidate:IsA("Model")
		then Candidate
		else Candidate:FindFirstAncestor("UpgradeSign")
	const Plate = if SignInstance then SignInstance.Parent else nil
	if
		not SignInstance
		or not SignInstance:IsA("Model")
		or Bindings[SignInstance]
		or not Plate
		or not string.match(Plate.Name, "^PlayerPlate[1-6]$")
	then
		return
	end

	const DisplayPart = SignInstance:FindFirstChild("DisplayPart")
	const SourceGui = if DisplayPart then DisplayPart:FindFirstChildOfClass("SurfaceGui") else nil
	if not DisplayPart or not DisplayPart:IsA("BasePart") or not SourceGui then
		return
	end

	const Binding = PenUpgradeSignHelper.createSignBinding(PlayerGui, Plate, DisplayPart, SourceGui)
	if not Binding then
		return
	end
	Bindings[SignInstance] = Binding

	const function UpdateSign()
		if IsStopped then
			return
		end
		const Capacity = SignInstance:GetAttribute("PenCapacity")
		const CurrentLevel = SignInstance:GetAttribute("PenLevel")
		const IsMaxed = SignInstance:GetAttribute("Maxed") == true
		const IsOwner = SignInstance:GetAttribute("OwnerUserId") == LocalPlayer.UserId
		Binding.gui.Enabled = IsOwner

		const IsLocked = Plate:GetAttribute("PetsPenned") == true
		Binding.lockButton.BackgroundColor3 = if IsLocked
			then Color3.fromRGB(245, 185, 70)
			else Color3.fromRGB(85, 115, 155)
		Binding.lockButton.Active = IsOwner
		Binding.lockButton.Selectable = IsOwner
		Binding.lockButton:SetAttribute("Locked", IsLocked)
		Binding.lockButton:SetAttribute(
			"ActionText",
			if IsLocked then "Let pets roam the station" else "Keep pets in the pen"
		)
		UiAssets.setImage(
			Binding.lockIcon,
			if IsLocked then RusticAssets.PenLock.Locked else RusticAssets.PenLock.Unlocked,
			Lifetime
		)

		const IsUpgradeEnabled = IsOwner and not IsMaxed
		Binding.titleLabel.Text = "Upgrade Pen"
		const DisplayedLevel = if type(CurrentLevel) == "number" then CurrentLevel else 1
		const UpgradeCost = SignInstance:GetAttribute("UpgradeCost")
		Binding.levelLabel.Text = if IsMaxed
			then `Level {DisplayedLevel} MAX`
			else `Level {DisplayedLevel} > Level {DisplayedLevel + 1}`
		Binding.costLabel.Text = if IsMaxed
			then "MAX"
			else "$" .. NumberFormat(if type(UpgradeCost) == "number" then UpgradeCost else 1)

		if Binding.capacityLabel and type(Capacity) == "number" and type(CurrentLevel) == "number" then
			Binding.capacityLabel.Text = if IsMaxed
				then `{Capacity} Pets`
				else `{Capacity} Pets > {EggPetPools.penCapacities[CurrentLevel + 1]} Pets`
		end

		Binding.button.Active = IsUpgradeEnabled
		Binding.button.Selectable = IsUpgradeEnabled
		Binding.button.AutoButtonColor = IsUpgradeEnabled
		if not IsUpgradeEnabled and GuiService.SelectedObject == Binding.button then
			GuiService.SelectedObject = nil
		end
	end

	UpdateSign()
	table.insert(Binding.connections, SignInstance.AttributeChanged:Connect(UpdateSign))
	table.insert(Binding.connections, Plate:GetAttributeChangedSignal("PetsPenned"):Connect(UpdateSign))
	table.insert(
		Binding.connections,
		Binding.lockButton.Activated:Connect(function()
			if
				not IsStopped
				and not PenUpgradeSignHelper.isInputBlocked(PlayerGui)
				and Bindings[SignInstance] == Binding
				and SignInstance:GetAttribute("OwnerUserId") == LocalPlayer.UserId
			then
				StationNetwork.packets.SetPetsPenned.send(Plate:GetAttribute("PetsPenned") ~= true)
			end
		end)
	)
	table.insert(
		Binding.connections,
		Binding.button.Activated:Connect(function()
			if
				not IsStopped
				and not PenUpgradeSignHelper.isInputBlocked(PlayerGui)
				and Bindings[SignInstance] == Binding
				and SignInstance:GetAttribute("OwnerUserId") == LocalPlayer.UserId
				and SignInstance:GetAttribute("Maxed") ~= true
			then
				StationNetwork.packets.UpgradePen.send(nil)
			end
		end)
	)
	table.insert(
		Binding.connections,
		SignInstance.AncestryChanged:Connect(function()
			if SignInstance.Parent ~= Plate or not SignInstance:IsDescendantOf(Workspace) then
				PenUpgradeSignHelper.releaseBinding(Bindings, SignInstance)
			end
		end)
	)
	table.insert(
		Binding.connections,
		SourceGui.AncestryChanged:Connect(function()
			if Bindings[SignInstance] == Binding and SourceGui.Parent ~= DisplayPart then
				PenUpgradeSignHelper.releaseBinding(Bindings, SignInstance)
				if SignInstance:IsDescendantOf(Workspace) then
					BindCandidate(SignInstance)
				end
			end
		end)
	)
	table.insert(
		Binding.connections,
		DisplayPart.AncestryChanged:Connect(function()
			if Bindings[SignInstance] == Binding and DisplayPart.Parent ~= SignInstance then
				PenUpgradeSignHelper.releaseBinding(Bindings, SignInstance)
				if SignInstance:IsDescendantOf(Workspace) then
					BindCandidate(SignInstance)
				end
			end
		end)
	)
end

-- Functions --

-- ============================================================================
-- 1. WORKSPACE DISCOVERY
-- ============================================================================

for _, Descendant: Instance in ipairs(Workspace:GetDescendants()) do
	BindCandidate(Descendant)
end
Lifetime:Add(Workspace.DescendantAdded:Connect(BindCandidate), "Disconnect")
