--!strict
--!native
--!optimize 2

-- Functions --
-- ============================================================================
-- 1. SCRIPT-SAFE GEOMETRY CLONING
-- ============================================================================

--[=[
	Clones a geometry hierarchy while temporarily marking embedded scripts non-archivable
	so Studio's marshalled writer never stalls destroying unexecuted script clones.
	@param Source Instance -- Source model or part hierarchy to clone.
	@return Instance -- Cloned geometry hierarchy free of embedded scripts.
]=]
const function CloneGeometry(Source: Instance): Instance
	const ExcludedScripts = {} :: { LuaSourceContainer }
	for _, Descendant: Instance in ipairs(Source:GetDescendants()) do
		if Descendant:IsA("LuaSourceContainer") and Descendant.Archivable then
			Descendant.Archivable = false
			table.insert(ExcludedScripts, Descendant)
		end
	end

	const ClonedOk: boolean, ClonedResult: any = pcall(Source.Clone, Source)
	for _, ScriptDescendant: LuaSourceContainer in ipairs(ExcludedScripts) do
		ScriptDescendant.Archivable = true
	end

	assert(ClonedOk, ClonedResult)
	assert(ClonedResult ~= nil, "Geometry source must be archivable")
	return ClonedResult :: Instance
end

return CloneGeometry
