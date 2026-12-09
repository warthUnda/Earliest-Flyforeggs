--!strict
--!native
--!optimize 2

-- Libraries --
const GameUiEquipmentChromeHelper = require(script.Parent:WaitForChild("GameUiEquipmentChromeHelper"))
const GameUiEquipmentReflowHelper = require(script.Parent:WaitForChild("GameUiEquipmentReflowHelper"))

-- Configs --
export type EquipmentNodes = GameUiEquipmentChromeHelper.EquipmentNodes
export type EquipmentChrome = GameUiEquipmentReflowHelper.EquipmentChrome

-- Tables --
const GameUiEquipmentLayoutHelper = {}

-- Functions --

-- ============================================================================
-- 1. EQUIPMENT CHROME & REFLOW FACADE
-- ============================================================================

--[=[
	Builds the action button, stat bars, mobile panels, cash indicator, and responsive resize controller for WeaponsGui / GearShopGui.
	@param nodes Validated EquipmentNodes hierarchy.
	@param scope Screen Janitor.
	@param isGearShop True when binding GearShopGui rather than WeaponsGui.
	@return EquipmentChrome handle.
]=]
function GameUiEquipmentLayoutHelper.buildChrome(
	nodes: EquipmentNodes,
	scope: any,
	isGearShop: boolean
): EquipmentChrome
	const Widgets = GameUiEquipmentChromeHelper.buildChromeWidgets(nodes, scope, isGearShop)
	return GameUiEquipmentReflowHelper.attachReflow(nodes, Widgets, scope, isGearShop)
end

return GameUiEquipmentLayoutHelper
