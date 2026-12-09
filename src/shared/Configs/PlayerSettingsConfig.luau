--!strict
--!native
--!optimize 2

-- Tables --
const PlayerSettingsConfig = table.freeze({
	Defaults = table.freeze({
		music = 0.5,
		sfx = 1,
		ownPets = true,
		otherPets = true,
	} :: { [string]: any }),
})

return PlayerSettingsConfig
