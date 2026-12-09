--!strict
--!native
--!optimize 2

-- Libraries --
const GameUiWidgetsHelper = require(script.Parent:WaitForChild("GameUiWidgetsHelper"))
const GameUiSidebarHelper = require(script.Parent:WaitForChild("GameUiSidebarHelper"))

-- Configs --
export type Category = GameUiWidgetsHelper.Category
export type Equipment = GameUiWidgetsHelper.Equipment
export type Product = GameUiWidgetsHelper.Product
export type Boost = GameUiWidgetsHelper.Boost
export type Config = GameUiWidgetsHelper.Config
export type ActionButton = GameUiWidgetsHelper.ActionButton
export type StatRowUi = GameUiWidgetsHelper.StatRowUi
export type CardRecord = GameUiWidgetsHelper.CardRecord

-- Tables --
const GameUiCommonHelper = {
	findAt = GameUiWidgetsHelper.findAt,
	createText = GameUiWidgetsHelper.createText,
	createButton = GameUiWidgetsHelper.createButton,
	promptProduct = GameUiWidgetsHelper.promptProduct,
	createNavigationButton = GameUiWidgetsHelper.createNavigationButton,
	mountNavigationSidebar = GameUiSidebarHelper.mountNavigationSidebar,
}

return GameUiCommonHelper
