local loader = {}

loader.mods = setmetatable({}, {
	__index = function(mods, id)
		for _, mod in ipairs(mods) do
			if mod.id == id then
				return mod
			end
		end
	end
})

local function setModChunkEnvironment(chunk, mod)
	local env = setmetatable({}, {
		__index = function(t, k)
			if k == "mod" then
				return mod
			end

			if k == "mods" then
				log("The mod " .. mod.id .. " is using the deprecated global 'mods' table. Use 'bbp.mods' instead!", "BBP")
				return _G.mods
			end

			return _G[k]
		end,
		__newindex = _G
	})
	return setfenv(chunk, env)
end

local function mergeLangFiles(originalLoc, modLoc)
	local selectedLanguage = savedata.options.language
	for key, value in pairs(modLoc) do
		if not originalLoc[key] then
			originalLoc[key] = {}
		end
		originalLoc[key][selectedLanguage] = value
	end
end

-- Loads and caches the config renderer state for a mod.
local function loadConfigRenderState(mod)
	local state = rawget(mod, '_configRenderState')
	if state then
		return state
	end

	local path = mod.path .. "/config.lua"
	if not love.filesystem.getInfo(path, 'file') then
		state = { status = "missing" }
	else
		local chunk, errormsg = love.filesystem.load(path)
		if not chunk then
			log("Error while loading the config renderer of " .. mod.name .. ":\n" .. debug.traceback(tostring(errormsg), 2), "BBP")
			state = { status = "error" }
		else
			state = {
				status = "ok",
				render = setModChunkEnvironment(chunk, mod),
			}
		end
	end

	rawset(mod, '_configRenderState', state)
	return state
end

-- Clears the cached config renderer state so it will be loaded again.
function loader.resetConfigRenderer(mod)
	rawset(mod, '_configRenderState', nil)
end

-- Renders a mod's config and returns "missing", "ok", or "error".
function loader.renderConfig(mod)
	local state = loadConfigRenderState(mod)
	if state.status ~= "ok" then
		return state.status
	end

	local ok, err = pcall(state.render)
	if not ok then
		log("Error while rendering the config of " .. mod.name .. ":\n" .. debug.traceback(tostring(err), 2), "BBP")
		state.status = "error"
		state.render = nil
		return "error"
	end

	return "ok"
end

function loader.setModEnabled(mod, enabled)
	if enabled == nil then
		enabled = true
	end

	local createFilePath = mod.path .. (enabled and "/.nolovelyignore" or "/.lovelyignore")
	local deleteFilePath = mod.path .. (enabled and "/.lovelyignore" or "/.nolovelyignore")
	local success = true

	if not love.filesystem.getInfo(createFilePath, 'file') then
		success = success and love.filesystem.write(createFilePath, "")
	end

	if love.filesystem.getInfo(deleteFilePath, 'file') then
		success = success and love.filesystem.remove(deleteFilePath)
	end

	if not success then
		return
	end

	rawset(mod, '_enabled', enabled)
end

function loader.deleteOldLogs()
	if not bbp.mods then
		log("mods table not found. no logs deleted", "BBP")
		return
	end

	log("deleting old log files...", "BBP_silent")

	local start = love.timer.getTime()
	local deletedCount = 0

	local function deleteHere(path, keep)
		local files = {}
		for i, item in ipairs(love.filesystem.getDirectoryItems(path)) do
			local fullPath = path.."/"..item
			local info = love.filesystem.getInfo(fullPath)
			if info.type == "file" and info.modtime then
				files[i] = {fullPath = fullPath, modtime = info.modtime}
			end
		end

		table.sort(files, function(a, b)
			return a.modtime > b.modtime
		end)

		for i, file in ipairs(files) do
			if i > keep then
				love.filesystem.remove(file.fullPath)
				log("deleted "..file.fullPath, "BBP_silent")
				deletedCount = deletedCount +1
			end
		end
	end

	local bbpConfig = bbp.mods["beatblock-plus"].config

	if bbpConfig.delete.crashreports then
		deleteHere("crashreports", bbpConfig.keep.crashreports)
	end

	if bbpConfig.delete.logs then
		deleteHere("logs", bbpConfig.keep.logs)
	end

	if bbpConfig.delete.lovelylog then
		deleteHere(bbp.utils.getModDir() .. "/lovely/log", bbpConfig.keep.lovelylog)
	end

	local duration = love.timer.getTime() - start
	log("took " .. duration .. " seconds to delete " .. deletedCount .. " old log files", "BBP_silent")
end

-- Reads and returns a mod's mod.json data, or nil if it does not exist.
function loader.readModJson(modDir)
	local path = modDir .. "/mod.json"
	if not love.filesystem.getInfo(path, "file") then
		return
	end
	return dpf.loadJson(path)
end

function loader.loadModMetadata(modDir)
	local modJson = loader.readModJson(modDir)
	if not modJson then
		return
	end

	local mod = {
		path = modDir,
		id = assert(modJson.id, ("'%s/mod.json': missing mandatory field 'id'"):format(modDir)),
		name = modJson.name or modJson.id,
		author = modJson.author or "Unknown",
		description = modJson.description or "",
		version = modJson.version or "1.0.0",
		icon = nil,
		defaultConfig = modJson.config or {},
		config = helpers.copytable(modJson.config or {}),
		depends = modJson.depends or {},
		conflicts = modJson.conflicts or {},
	}

	setmetatable(mod, {
		__index = function(t, k)
			if k == "enabled" then
				return t._enabled
			end
			return rawget(t, k)
		end,
		__newindex = function(t, k, v)
			if k == "enabled" then
				return loader.setModEnabled(t, v)
			end
			error(("Attempted to create new field '%s' on mod"):format(k))
		end
	})
	mod.enabled = love.filesystem.getInfo(mod.path .. "/.lovelyignore", 'file') == nil

	-- load mod config if it exists
	if love.filesystem.getInfo(mod.path .. "/config.json", 'file') then
		local modConfig = dpf.loadJson(mod.path .. "/config.json")
		if modConfig then
			-- a shallow copy is enough in this case
			for k, v in pairs(modConfig) do
				mod.config[k] = v
			end
		end
	end

	-- load mod icon if it exists
	if love.filesystem.getInfo(mod.path .. "/icon.png", 'file') then
		local modIcon = love.graphics.newImage(mod.path .. "/icon.png")
		local width, height = modIcon:getDimensions()
		assert(width == 73 and height == 33, ("Mod icon '%s' has invalid size. Mod icons must be 73x33."):format(mod.path .. "/icon.png"))
		rawset(mod, "icon", modIcon)
	end

	return mod
end

local function checkVersion(ver, versions) -- check if `ver` is covered by `versions`
	if versions == nil then
		return true
	end

	local function splitVersion(v)
		local r = {}
		for n in string.gmatch(v, "([^.]+)%.?") do
			table.insert(r, tonumber(n:match("%d+")))
		end
		if #r == 0 then
			log("could not split version: "..v , "BBP")
		end
		return r
	end

	local function compare(v1, v2, func, last) -- func should return true, false or nil
		v1 = type(v1) == "table" and v1 or splitVersion(v1)
		v2 = type(v2) == "table" and v2 or splitVersion(v2)
		for i = 1, math.max(#v1,#v2) do
			local c = func(v1[i] or 0, v2[i] or 0)
			if c ~= nil then return c end
		end
		return last
	end

	local function eq(v1, v2) return compare(v1, v2, function(a, b) if a == b then return nil else return false end end, true) end
	local function lt(v1, v2) return compare(v1, v2, function(a, b) if a == b then return nil else return a < b end end, false) end
	local function gt(v1, v2) return compare(v1, v2, function(a, b) if a == b then return nil else return a > b end end, false) end

	assert(type(versions) == "string", "version specifier must be a string!")

	if versions:startsWith("=") then
		local ver2 = versions:sub(2)
		return eq(ver, ver2)
	elseif versions:startsWith("<=") then
		local ver2 = versions:sub(3)
		return not gt(ver, ver2)
	elseif versions:startsWith(">=") then
		local ver2 = versions:sub(3)
		return not lt(ver, ver2)
	elseif versions:startsWith("<") then
		local ver2 = versions:sub(2)
		return lt(ver, ver2)
	elseif versions:startsWith(">") then
		local ver2 = versions:sub(2)
		return gt(ver, ver2)
	end

	error(("Invalid version specifier '%s'"):format(versions))
end

function loader.checkModDependsConflicts(mod)
	local problems = {}

	if mod.depends then
		for id,version in pairs(mod.depends) do
			local mentionedMod = loader.mods[id]
			local dep_problem = "'" .. mod.id .. "' is missing dependency "
			if not mentionedMod then
				table.insert(problems, (dep_problem.."'%s': not installed"):format(id))
			elseif not mentionedMod.enabled then
				table.insert(problems, (dep_problem.."'%s': not enabled"):format(id))
			elseif version ~= "" and not checkVersion(mentionedMod.version, version) then
				table.insert(problems, (dep_problem.."'%s': wrong version (%s), expected '%s'"):format(id, mentionedMod.version, version))
			end
		end
	end

	if mod.conflicts then
		for id,version in pairs(mod.conflicts) do
			local mentionedMod = loader.mods[id]
			if mentionedMod and mentionedMod.enabled then
				if version == "" then
					table.insert(problems, ("'%s' is incompatible with '%s'"):format(mod.id, id))
				elseif checkVersion(mentionedMod.version, version) then
					table.insert(problems, ("'%s' is incompatible with '%s' version '%s'"):format(mod.id, id, version))
				end
			end
		end
	end

	return problems
end

-- returns a (multiline) string with problems, or nil
function loader.checkDependsConflicts()
	local problems = {}
	for id, mod in pairs(loader.mods) do
		if not mod.enabled then
			goto continue
		end

		local p = loader.checkModDependsConflicts(mod)
		if #p > 0 then
			table.insert(problems, table.concat(p, "\n"))
		end

		::continue::
	end
	if bbp.utils.countTable(problems) == 0 then
		return nil
	end
	return table.concat(problems, "\n\n")
end

local function loadMod(mod)
	local phase = "assets"
	local ok, err = xpcall(function()
		local assetsPath = mod.path .. "/assets"
		if love.filesystem.getInfo(assetsPath, 'directory') then
			phase = "sprites"
			bbp.utils.loopFiles(sprites, assetsPath .. "/textures", function(tbl, path, fileName)
				log("injecting sprite " .. path .. "...", "BBP_silent")
				tbl[fileName] = love.graphics.newImage(path)
			end)

			phase = "sounds"
			bbp.utils.loopFiles(sounds, assetsPath .. "/sounds", function(tbl, path, fileName)
				log("injecting sound " .. path .. "...", "BBP_silent")
				tbl[fileName] = love.sound.newSoundData(path)
			end)

			phase = "shaders"
			bbp.utils.loopFiles(shaders, assetsPath .. "/shaders", function(tbl, path, fileName)
				log("injecting shader " .. path .. "...", "BBP_silent")
				tbl[fileName] = love.graphics.newShader(path)
			end)

			phase = "animations"
			bbp.utils.loopFiles(animations, assetsPath .. "/animations", function(tbl, path, fileName)
				if not path:endsWith(".png") then return end
				log("injecting animation " .. path .. "...", "BBP_silent")
				local data = bbp.utils.getFileParent(path) .. bbp.utils.extractFileName(path) .. ".json"
				if not love.filesystem.getInfo(data, 'file') then
					error("animation '" .. path .. "' is missing '" .. bbp.utils.extractFileName(path) .. ".json'")
				end
				tbl[fileName] = ez.newjson(path, data)
			end)

			phase = "language"
			bbp.utils.loopFiles(loc.json, assetsPath .. "/lang", function(tbl, path, fileName)
				table.insert(customLanguages, fileName)
				-- make sure we don't load english lang when owo is selected
				if fileName == savedata.options.language then
					log("injecting lang file " .. path .. "...", "BBP_silent")
					mergeLangFiles(loc.json, dpf.loadJson(path, {}))
				end
			end)
		end

		phase = "states"
		bbp.utils.loopFiles({}, mod.path .. "/states", function(_, path, fileName)
			log("injecting state " .. path .. "...", "BBP_silent")
			bs.fromPath(fileName, path)
			if not bs.states[fileName] then
				error("failed to load state '" .. path .. "'")
			end
			setModChunkEnvironment(bs.states[fileName], mod)
		end)

		phase = "entities"
		bbp.utils.loopFiles({}, mod.path .. "/entities", function(_, path, fileName)
			log("injecting entity " .. path .. "...", "BBP_silent")
			local chunk, chunkErr = love.filesystem.load(path)
			if not chunk then
				error("failed to load entity '" .. path .. "': " .. tostring(chunkErr))
			end
			em.entities[fileName] = setModChunkEnvironment(chunk, mod)()
		end)

		phase = "main"
		local mainPath = mod.path .. "/main.lua"
		if love.filesystem.getInfo(mainPath, 'file') then
			local chunk, chunkErr = love.filesystem.load(mainPath)
			if not chunk then
				error("failed to load main.lua: " .. tostring(chunkErr))
			end
			setModChunkEnvironment(chunk, mod)()
		end
	end, function(loadErr)
		return debug.traceback(tostring(loadErr))
	end)

	if not ok then
		return false, phase, err
	end
	return true
end

-- Recursively finds a directory containing mod.json and returns its path and data.
function loader.findModFolder(currentDir)
	for _, item in ipairs(love.filesystem.getDirectoryItems(currentDir)) do
		local itemDir = currentDir .. "/" .. item
		if love.filesystem.getInfo(itemDir, "directory") then
			local modFolder, modData = loader.findModFolder(itemDir)
			if modFolder then
				return modFolder, modData
			end
		elseif item == "mod.json" then
			local modData = loader.readModJson(currentDir)
			if modData then
				return currentDir, modData
			end
		end
	end
end

-- Copies a mod folder into a target directory and removes the target on failure.
function loader.copyModFolder(sourceDir, targetDir)
	love.filesystem.createDirectory(targetDir)
	local ok, err = pcall(helpers.recursiveFolderCopy, targetDir, sourceDir)
	if not ok then
		bbp.utils.deleteDirectory(targetDir)
		return false, err
	end
	return true
end

local function reportLoadFailure(mod, phase, err)
	local trace = tostring(err)
	local summary = trace:match("^[^\n]*") or trace
	local name = mod.name or mod.id or mod.path or "unknown"
	if mod.id and mod.name and mod.name ~= mod.id then
		name = name .. " (" .. mod.id .. ")"
	end

	local phaseText = {
		assets = "crashed while loading assets",
		sprites = "crashed while loading sprites",
		sounds = "crashed while loading sounds",
		shaders = "crashed while loading shaders",
		animations = "crashed while loading animations",
		language = "crashed while loading language files",
		states = "crashed while loading a state",
		entities = "crashed while loading an entity",
		main = "crashed while running main.lua",
		metadata = "crashed while reading mod.json",
		duplicate = "has a duplicate mod id",
		archive = "could not be extracted from its zip",
		archiveMove = "could not be moved to the archive folder",
	}
	local problem = phaseText[phase] or ("crashed during " .. tostring(phase))

	log(("Failed to load mod '%s' during %s (%s):\n%s"):format(
		mod.id or mod.path or "unknown", phase, mod.path or "?", trace), "BBP")

	local actionText
	if mod.noDisable then
		actionText = "Choose \"Open folder\" to remove it manually."
	else
		actionText = "Choose \"Disable\" to turn the mod off and restart automatically, or \"Open folder\" to remove it manually."
	end

	local message = ("Beatblock Plus could not load a mod, so the game will not launch.\n\n" ..
		"Mod: %s\nProblem: %s\nError: %s\n\n" ..
		"The full error was written to the log.\n%s"
	):format(name, problem, summary, actionText)

	local buttons = { "Exit" }
	local disableIndex, openFolderIndex

	if not mod.noDisable then
		table.insert(buttons, "Disable")
		disableIndex = #buttons
	end

	table.insert(buttons, "Open folder")
	openFolderIndex = #buttons
	buttons.escapebutton = 1
	buttons.enterbutton = 1

	local pressed = love.window.showMessageBox("Beatblock Plus - mod failed to load", message, buttons, "error", false)

	if pressed == disableIndex then
		loader.setModEnabled(mod, false)
		if love.filesystem.getInfo(mod.path .. "/.lovelyignore", 'file') then
			local restarted, restartErr = pcall(bbp.utils.restart)
			if restarted then
				return
			end
			log("Could not restart the game: " .. tostring(restartErr), "BBP")
		end
		log("Could not disable '" .. tostring(mod.id or mod.path) .. "' automatically.", "BBP")
	elseif pressed == openFolderIndex then
		love.system.openURL("file://" .. lovely.mod_dir)
	end

	love.event.quit()
end

function loader.addMod(mod)
	for i = #loader.mods, 1, -1 do
		if loader.mods[i].id == mod.id then
			table.remove(loader.mods, i)
		end
	end

	table.insert(loader.mods, mod)
	table.sort(loader.mods, function(a, b)
		return a.name:lower() < b.name:lower()
	end)
end

-- Collects the ids of installed folder mods by reading their mod.json files.
local function getRegisteredModIds()
	local ids = {}
	local modsPath = bbp.utils.getModDir()

	for _, item in ipairs(love.filesystem.getDirectoryItems(modsPath)) do
		local path = modsPath .. "/" .. item
		if love.filesystem.getInfo(path, "directory") then
			local ok, modData = pcall(loader.readModJson, path)
			if ok and type(modData) == "table" and modData.id then
				ids[modData.id] = path
			end
		end
	end

	return ids
end

-- Extracts a mod zip into the mod directory, archives it in bbp-unzipped, and skips it if the id or target exists.
local function extractModZip(zipPath, ids)
	local zipName = zipPath:match("[^/]+$")
	local mountPoint = "bbp-zip-temp/" .. zipName
	local modsPath = bbp.utils.getModDir()
	local mounted = false

	local function fail(err, phase)
		if mounted then
			love.filesystem.unmount(zipPath)
		end
		reportLoadFailure({ name = zipName, path = zipPath, noDisable = true }, phase or "archive", err)
		return false
	end

	if not love.filesystem.mount(zipPath, mountPoint) then
		return fail("failed to mount '" .. zipPath .. "'")
	end
	mounted = true

	local ok, modFolder, modData = pcall(loader.findModFolder, mountPoint)
	if not ok then
		return fail(modFolder)
	end
	if not modFolder then
		return fail("no mod.json found in '" .. zipPath .. "'")
	end
	if type(modData) ~= "table" or not modData.id then
		return fail(("'%s': missing mandatory field 'id'"):format(zipPath))
	end

	local id = modData.id
	local target = modsPath .. "/" .. id
	local existing = ids[id]

	if existing then
		love.filesystem.unmount(zipPath)
		reportLoadFailure({
			id = id,
			name = modData.name or id,
			path = zipPath,
			noDisable = true,
		}, "duplicate", ("mod id '%s' is already used by '%s'"):format(id, existing))
		return false
	end

	if love.filesystem.getInfo(target) then
		return fail(("cannot extract '%s': target '%s' already exists"):format(zipPath, target))
	end

	local copied, copyErr = loader.copyModFolder(modFolder, target)
	if not copied then
		return fail(copyErr)
	end

	ids[id] = target
	love.filesystem.unmount(zipPath)
	mounted = false

	local archivedPath = modsPath .. "/bbp-unzipped/" .. zipName
	love.filesystem.createDirectory(modsPath .. "/bbp-unzipped")
	local zipData = love.filesystem.read(zipPath)
	if not zipData or not love.filesystem.write(archivedPath, zipData) then
		return fail("failed to move '" .. zipPath .. "' to '" .. archivedPath .. "'", "archiveMove")
	end

	if not love.filesystem.remove(zipPath) then
		return fail("failed to remove '" .. zipPath .. "' after archiving it", "archiveMove")
	end

	return true
end

-- Extracts all root-level mod zips in the Mods directory and reports whether any were extracted.
local function extractModZips()
	local ids = getRegisteredModIds()
	local modsPath = bbp.utils.getModDir()
	local extractedAny = false

	for _, item in ipairs(love.filesystem.getDirectoryItems(modsPath)) do
		local path = modsPath .. "/" .. item
		if item:lower():match("%.zip$") and love.filesystem.getInfo(path, "file") then
			if not extractModZip(path, ids) then
				return false
			end
			extractedAny = true
		end
	end

	return true, extractedAny
end

function loader.loadMods() -- loads mod data, assets, mod icons etc.
	loader.activeMods = {}

	-- TODO: remove this later due to deprecation
	mods = loader.mods

	local modsPath = bbp.utils.getModDir()
	local success = love.filesystem.getInfo(modsPath, 'directory')

	if not success then
		error("BBP failed to find the Mods directory.")
		return
	end

	local ok, extractedZips = extractModZips()
	if not ok then
		return false
	end
	if extractedZips then
		log("Extracted zipped mods. Restarting to load them.", "BBP")
		love.window.showMessageBox("Beatblock Plus", "Unzipped mods, please restart your game.", {"OK"}, "info")

		-- FIX ME: using restart() here crashes the game, presumably because it's called before imgui is initialized
		-- I've tried literally everything to fix it, but the game hard crashes anyway
		bbp.utils.restart()
		return false
	end

	for _, modDir in ipairs(love.filesystem.getDirectoryItems(modsPath)) do
		local modPath = modsPath .. "/" .. modDir
		local ok, mod = pcall(loader.loadModMetadata, modPath)

		if not ok then
			if love.filesystem.getInfo(modPath .. "/.lovelyignore", 'file') then
				log("Ignoring invalid disabled mod '" .. modPath .. "': " .. tostring(mod), "BBP")
			else
				reportLoadFailure({ path = modPath, name = modDir }, "metadata", mod)
				return false
			end
		elseif mod then
			local existing = loader.mods[mod.id]
			if existing then
				reportLoadFailure(mod, "duplicate", ("mod id '%s' is already used by '%s' (%s). Did you install it more than once?")
					:format(mod.id, existing.name, existing.path))
				return false
			end

			loader.activeMods[mod.id] = mod.enabled or nil -- not including disabled mods
			loader.addMod(mod)
			log("Registered mod '" .. mod.name .. "' by " .. mod.author .. ".", "BBP_silent")

			if mod.enabled then
				local loaded, phase, err = loadMod(mod)
				if not loaded then
					reportLoadFailure(mod, phase, err)
					return false
				end
			end
		end
	end

	log("Finished loading all mods! :D", "BBP")

	local problems = loader.checkDependsConflicts()
	if problems then
		print("Incompatible mods!\n"..problems)

		local buttons = {
			"Exit",
			"Continue anyway",
			"Open mod menu",
			escapebutton = 1,
			enterbutton = 3,
		}
		local pressed = love.window.showMessageBox("You have incompatible mods!", problems .. "\n\nYou should resolve these issues in the mod menu before continuing.", buttons, "error", false)
		if pressed == 1 then
			love.event.quit()
		elseif pressed == 2 then
			-- do nothing
		else
			project.initState = 'Mods'
		end
	end

	if log.display.BBP_silent > 0 then
		bbp.utils.printTable(animations, "Animations:")
		bbp.utils.printTable(sprites, "Sprites:")
		bbp.utils.printTable(sounds, "Sounds:")
		bbp.utils.printTable(shaders, "Shaders:")
	end

	return true
end

return loader
