--!strict
--!native
--!optimize 2

-- Libraries --
const RusticGearAssets = require(script.Parent:WaitForChild("RusticGearAssets"))
const RusticPetAssets = require(script.Parent:WaitForChild("RusticPetAssets"))

-- Configs --
export type GearAsset = RusticGearAssets.GearAsset
export type PetAsset = RusticPetAssets.PetAsset

-- Tables --
const MergedAssets = table.clone(RusticGearAssets :: { [string]: any })
MergedAssets.Pets = RusticPetAssets

const RusticAssets = table.freeze(MergedAssets :: typeof(RusticGearAssets) & {
	Pets: typeof(RusticPetAssets),
})

return RusticAssets
