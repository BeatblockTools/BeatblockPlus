local st = Gamestate:new('Mods')

-- used to automatically render a config if the mod doesn't have a config.lua file
local function generateConfig(config)
	for k, v in pairs(config) do
		if type(v) == "table" then
			imgui.Separator()
			imgui.TextWrapped(k)
			generateConfig(v)
			imgui.Separator()
		elseif type(v) == "number" then
			config[k] = helpers.InputFloat(k, v)
		elseif type(v) == "string" then
			config[k] = helpers.InputText(k, v)
		elseif type(v) == "boolean" then
			config[k] = helpers.InputBool(k, v)
		end
	end
end

-- open a popup next frame
local function openPopup(title,data)
	cs.nextPopupTitle = title
	cs.popupData = data or {}
end

local function beginPopup(title, windowWidth, windowHeight)
	local popupFlags = bit.bor(
		imgui.ImGuiWindowFlags_AlwaysAutoResize,
		imgui.ImGuiWindowFlags_NoResize,
		imgui.ImGuiWindowFlags_NoMove,
		imgui.ImGuiWindowFlags_NoSavedSettings,
		imgui.ImGuiWindowFlags_NoTitleBar
	)
	if imgui.BeginPopupModal(title, nil, popupFlags) then
		local popup_size = imgui.GetWindowSize()
		imgui.SetWindowPos_Vec2(imgui.ImVec2_Float((windowWidth - popup_size.x) / 2, (windowHeight - popup_size.y) / 2))
		if imgui.IsKeyChordPressed(imgui.ImGuiKey_MouseLeft) and not imgui.IsWindowHovered() then
			imgui.CloseCurrentPopup()
		end
		return true
	end
	return false
end

local function endPopup()
	imgui.SetItemDefaultFocus()
	imgui.EndPopup()
end

local function messagePopup(title, text, windowWidth, windowHeight)
	if beginPopup(title, windowWidth, windowHeight) then
		imgui.Text(type(text) == "function" and text() or text)
		imgui.Separator()
		if imgui.Button("OK") then
			imgui.CloseCurrentPopup()
		end
		endPopup()
	end
end

local function confirmPopup(title, text, onYes, windowWidth, windowHeight, yesLabel, noLabel)
	yesLabel = yesLabel or "Yes"
	noLabel = noLabel or "No"
	if beginPopup(title, windowWidth, windowHeight) then
		imgui.Text(type(text) == "function" and text() or text)
		imgui.Separator()
		if imgui.Button(yesLabel) then
			onYes()
		end
		imgui.SameLine()
		if imgui.Button(noLabel) then
			imgui.CloseCurrentPopup()
		end
		endPopup()
	end
end

local function renderNewModIncompatiblePopup(self, windowWidth, windowHeight)
	if beginPopup("input: new mod incompatible", windowWidth, windowHeight) then
		imgui.TextUnformatted("The new mod will be incompatible with your current mod list!\n\n"
							.. self.popupData.problems .. "\n\nYou should resolve these issues before installing the mod.")
		imgui.Separator()
		if imgui.Button("Install anyway") then
			self:try_install_mod({ check_for_update = true })
		end
		imgui.SameLine()
		if imgui.Button("Cancel") then
			imgui.CloseCurrentPopup()
		end
		endPopup()
	end
end

local function renderUpdateModPopup(self, windowWidth, windowHeight)
	if beginPopup("input: update mod", windowWidth, windowHeight) then
		local modData = self.popupData.modData
		imgui.Text("Are you sure, you want to update '" .. modData.name
				.. "' from " .. bbp.mods[modData.id].version .. " to " .. modData.version .. " ?"
				.. "\nMod path: " .. bbp.mods[modData.id].path .. "\nYour configs will be carried over. !! THIS CAN'T BE UNDONE !!")
		imgui.Separator()
		if imgui.Button("Yes") then
			self:try_install_mod({ update = true })
		end
		imgui.SameLine()
		if imgui.Button("No") then
			imgui.CloseCurrentPopup()
		end
		endPopup()
	end
end

local function renderResetConfigPopup(self, windowWidth, windowHeight)
	if beginPopup("input: reset config", windowWidth, windowHeight) then
		imgui.Text("Are you sure, you want to reset the config of '" .. self.popupData.name .. "' ?\n!! THIS CAN'T BE UNDONE !!")
		imgui.Separator()
		if imgui.Button("Yes") then
			local target = bbp.mods[self.popupData.id]
			self.popupData.configPath = self.popupData.path .. "/config.json"
			if not love.filesystem.getInfo(self.popupData.configPath, "file") then
				target.config = helpers.copy(target.defaultConfig)
				openPopup("info: successfully reset config", self.popupData)
			elseif love.filesystem.remove(self.popupData.configPath) then
				target.config = helpers.copy(target.defaultConfig)
				openPopup("info: successfully reset config", self.popupData)
			else
				openPopup("error: failed to delete config.json", self.popupData)
			end
		end
		imgui.SameLine()
		if imgui.Button("No") then
			imgui.CloseCurrentPopup()
		end
		endPopup()
	end
end

local function renderDeleteModPopup(self, windowWidth, windowHeight)
	if beginPopup("input: delete mod", windowWidth, windowHeight) then
		imgui.Text("Are you sure, you want to delete '" .. self.popupData.name
				.. "' ?\nMod path: " .. self.popupData.path .. "\n!! THIS CAN'T BE UNDONE !!")
		imgui.Separator()
		if imgui.Button("Yes") then
			bbp.utils.deleteDirectory(self.popupData.path)
			if not love.filesystem.getInfo(self.popupData.path) then
				bbp.utils.setRestartRequired()
				rawset(bbp.mods[self.popupData.id], "notSelectable", true)
				openPopup("info: successfully deleted mod", self.popupData)
			else
				openPopup("error: failed to delete mod", self.popupData)
			end
		end
		imgui.SameLine()
		if imgui.Button("No") then
			imgui.CloseCurrentPopup()
		end
		endPopup()
	end
end

local function renderIncompatibleModsPopup(self, windowWidth, windowHeight)
	if beginPopup("input: incompatible mods", windowWidth, windowHeight) then
		imgui.TextUnformatted("You have incompatible mods!\n\n"
							.. self.popupData.problems .. "\n\nYou should resolve these issues before continuing.")
		imgui.Separator()
		if imgui.Button("Stay in mod menu") then
			imgui.CloseCurrentPopup()
		end
		imgui.SameLine()
		if imgui.Button("Continue anyway") then
			imgui.CloseCurrentPopup()
			st:loadMainMenu()
		end
		imgui.SameLine()
		if imgui.Button("Close Beatblock") then
			love.event.quit()
		end
		endPopup()
	end
end

local function drawPopups(self, windowWidth, windowHeight)
	if self.nextPopupTitle then
		log("Info: opening popup '" .. self.nextPopupTitle .. "'", "BBP")
		imgui.OpenPopup_Str(self.nextPopupTitle)
		te.playOne(sounds.barely, "static", 'sfx', 1.5)
		self.nextPopupTitle = nil
	end

	messagePopup(
		"error: invalid file type dropped",
		"Could not identify the dropped file type. Make sure you're using a .zip file.\nNo mod was added.",
		windowWidth, windowHeight
	)
	messagePopup(
		"error: no mod.json found",
		"The file doesn't contain a mod.json.\nNo mod was added.",
		windowWidth, windowHeight
	)
	messagePopup(
		"error: mod already exists",
		function()
			return "A mod with the folder name '" .. self.popupData.modFolder .. "' is already present."
				.. "\nIf you're trying to update, please remove the previous version from your Mods directory.\nNo mod was added."
		end,
		windowWidth, windowHeight
	)
	messagePopup(
		"error: failed to mount",
		function()
			return "Failed to mount previously valid directory:\n" .. self.popupData.path .. "\n\nMaybe it was moved?"
		end,
		windowWidth, windowHeight
	)
	messagePopup(
		"error: failed to install mod",
		function()
			return "Failed to copy the mod files to:\n" .. self.popupData.path .. "\n\n" .. tostring(self.popupData.err)
		end,
		windowWidth, windowHeight
	)
	renderNewModIncompatiblePopup(self, windowWidth, windowHeight)
	messagePopup(
		"info: cant install mod from Mods folder",
		function()
			return "The mod at path " .. self.installable_mod.droppedPath .. "\ncan't be installed,"
				.. "because it's in the Mods folder. Please move it somewhere else and then try again."
		end,
		windowWidth, windowHeight
	)
	renderUpdateModPopup(self, windowWidth, windowHeight)
	messagePopup(
		"info: successfully updated mod",
		function()
			return "The following mod has been updated: " .. self.popupData.modData.name
				.. " (" .. self.popupData.modData.version .. ") by " .. self.popupData.modData.author .. "\nPlease restart the game."
		end,
		windowWidth, windowHeight
	)
	messagePopup(
		"info: new mod added",
		function()
			return "The following mod has been added successfully: " .. self.popupData.name
				.. " (" .. self.popupData.version .. ") by " .. self.popupData.author .. "\nRestart the game for the mod to take effect."
		end,
		windowWidth, windowHeight
	)
	renderResetConfigPopup(self, windowWidth, windowHeight)
	messagePopup(
		"error: no config.json found",
		function()
			return "No config file found at: " .. self.popupData.configPath
		end,
		windowWidth, windowHeight
	)
	messagePopup(
		"info: successfully reset config",
		function()
			return "Config of '" .. self.popupData.name .. "' has been set to default."
		end,
		windowWidth, windowHeight
	)
	messagePopup(
		"error: failed to delete config.json",
		function()
			return "Failed to delete config file: " .. self.popupData.configPath
				.. "\nMake sure that you don't have the file open in another program."
		end,
		windowWidth, windowHeight
	)
	renderDeleteModPopup(self, windowWidth, windowHeight)
	messagePopup(
		"info: successfully deleted mod",
		function()
			return "The mod '" .. self.popupData.name .. "' has been deleted.\nPlease restart the game."
		end,
		windowWidth, windowHeight
	)
	messagePopup(
		"error: failed to delete mod",
		function()
			return "Failed to delete mod folder: " .. self.popupData.path
				.. "\nMake sure that you don't have any files from the folder open in another program."
		end,
		windowWidth, windowHeight
	)
	confirmPopup(
		"input: restart game",
		"Are you sure, you want to restart the game?",
		bbp.utils.restart,
		windowWidth, windowHeight
	)
	confirmPopup(
		"input: quit with restart required",
		"You have made some changes that require a restart.\nPlease restart the game.",
		bbp.utils.restart,
		windowWidth, windowHeight,
		"Yes, restart now",
		"No, return to mod menu"
	)
	confirmPopup(
		"input: quit with changed mod list",
		"You have enabled/disabled some of your mods.\nPlease restart the game, or revert these changes.",
		bbp.utils.restart,
		windowWidth, windowHeight,
		"Yes, restart now",
		"No, return to mod menu"
	)
	renderIncompatibleModsPopup(self, windowWidth, windowHeight)
end

local function renderModConfig(self, mod)
	if mod.notSelectable then
		self.selectedModId = "beatblock-plus"
		return
	end

	imgui.TextWrapped(mod.name .. " (" .. mod.version .. ") by " .. mod.author)
	imgui.TextWrapped(mod.description)
	imgui.Separator()

	-- toggle for the mod
	if mod.id ~= "beatblock-plus" then
		mod.enabled = helpers.InputBool("Enabled (Requires Restart)", mod.enabled)
	end

	if imgui.Button("Reset Config to Default") then
		openPopup("input: reset config", {name = mod.name, path = mod.path, id = mod.id})
	end

	if mod.id ~= "beatblock-plus" then
		imgui.SameLine()
		if imgui.Button("Delete Mod") then
			openPopup("input: delete mod", {name = mod.name, path = mod.path, id = mod.id})
		end
	end

	if bbp.gui.feedbackButton("Save Changes##bbpSaveConfig", "Saved!") then
		bbp.utils.saveConfig(mod.id)
	end

	imgui.Separator()

	-- if the mod has a config.lua file, use that to render the config gui
	-- else generate it automatically
	local status = bbp.loader.renderConfig(mod)
	if status == "missing" then
		generateConfig(mod.config)
	elseif status == "error" then
		imgui.Text("Ran into an error while rendering the config.\nCheck the logs for more detail.")
	end
end

local function countMods()
	return bbp.utils.countTable(bbp.mods)
end

local function countEnabledMods()
	local count = 0
	for _, mod in pairs(bbp.mods) do
		if mod.enabled then count = count + 1 end
	end
	return count
end

local function modListChanged()
	for _, mod in pairs(bbp.mods) do
		-- convert to boolean because bbp.loader.activeMods is either true or nil
		if mod.enabled ~= (bbp.loader.activeMods[mod.id] or false) then
			return true
		end
	end
	return false
end

local function drawHeader()
	local fontSize = imgui.GetFontSize()
	imgui.PushFont(nil, fontSize * 2)
	local style = imgui.GetStyle()
	local nextText = "To install a mod, drag and drop the zip file into this menu"
	local nextPos = imgui.GetContentRegionAvail().x - imgui.CalcTextSize(nextText).x + style.ItemSpacing.x

	imgui.Text("Mods: " .. tostring(countEnabledMods()) .. " / " .. tostring(countMods()))
	imgui.SameLine(nextPos)
	imgui.Text(nextText)
	imgui.PopFont()
	imgui.Separator()

	return imgui.GetContentRegionAvail().y - imgui.GetFontSize() - 3 * style.ItemSpacing.y - 2 * style.FramePadding.y
end

local function drawModBox(self, mod, imageSizeX, imageSizeY)
	local childFlags = imgui.ImGuiChildFlags_Borders + imgui.ImGuiChildFlags_AutoResizeY;
	if imgui.BeginChild_Str("child_mod_" .. mod.id, nil, childFlags) then -- mod box: size undefined to fit table size below
		if imgui.BeginTable("table_mod_" .. mod.id, 2, imgui.ImGuiTableFlags_BordersInnerV) then
			imgui.TableSetupColumn("", imgui.ImGuiTableColumnFlags_WidthFixed)
			imgui.TableSetupColumn("", imgui.ImGuiTableColumnFlags_WidthStretch, 0)
			imgui.TableNextColumn()

			-- mod icon
			local modIcon = mod.icon or sprites.bbp.missing
			imgui.Image(imgui.love.TextureRef(modIcon), imgui.ImVec2_Float(imageSizeX, imageSizeY))

			imgui.TableNextColumn()

			local dataFlags = imgui.ImGuiWindowFlags_NoMouseInputs + imgui.ImGuiWindowFlags_NoScrollbar
			if imgui.BeginChild_Str("data_mod_" .. mod.id, imgui.ImVec2_Float(0, imageSizeY), nil, dataFlags) then
				-- mod details (name, icon, version, etc.)
				imgui.Text(mod.name .. " by " .. mod.author .. " (" .. mod.version .. ")")

				-- for mods that were just updated or deleted
				if mod.notSelectable then
					imgui.SameLine()
					imgui.Text("[please restart]")
				end

				imgui.TextWrapped(mod.description)
			end
			imgui.EndChild()

			imgui.EndTable() -- end mod box
		end
	end

	-- show config when clicked
	if imgui.IsWindowHovered() and imgui.IsMouseClicked(0) and not mod.notSelectable then -- left click
		self.selectedModId = mod.id
	end

	imgui.EndChild()
end

local function drawConfigPanel(self, maxHeight)
	imgui.TableNextColumn()

	-- start a new child for config because imgui likes to break everything otherwise
	if imgui.BeginChild_Str("mod_config_" .. self.selectedModId, imgui.ImVec2_Float(0, maxHeight)) then
		renderModConfig(self, bbp.mods[self.selectedModId])
	end
	imgui.EndChild()
end

local function drawModList(self, maxHeight)
	if imgui.BeginTable("mod_list_and_config_table", 2, imgui.ImGuiTableFlags_BordersInnerV) then
		imgui.TableSetupColumn("", imgui.ImGuiTableColumnFlags_WidthStretch, 6)
		imgui.TableSetupColumn("", imgui.ImGuiTableColumnFlags_WidthStretch, 4)
		imgui.TableNextColumn()

		-- start drawing mod boxes
		if imgui.BeginChild_Str("mod_list", imgui.ImVec2_Float(0, maxHeight)) then
			local imageSizeX = 73 * 2
			local imageSizeY = 33 * 2

			for _, mod in ipairs(bbp.mods) do
				drawModBox(self, mod, imageSizeX, imageSizeY)
			end
		end
		imgui.EndChild() -- end mod list

		drawConfigPanel(self, maxHeight)

		imgui.EndTable() -- end mod list and config
	end
end

local function drawFooter(self)
	imgui.Separator()

	if imgui.Button("Go Back") then
		self:tryExit()
	end

	imgui.SameLine()

	if imgui.Button("Restart Game") then
		openPopup("input: restart game")
	end

	imgui.SameLine()

	if imgui.Button("Open Mods Folder") then
		love.system.openURL("file://" .. lovely.mod_dir)
	end
end

st.loadMainMenu = function(self)
	cs = bs.load('Menu')
	if self.menuMusicManager then self.menuMusicManager:clearOnBeatHooks() end
	cs.menuMusicManager = self.menuMusicManager
	cs:init()

	-- return to ingame cursor if the settings say so
	if savedata.options.game.customCursorInMenu and (savedata.options.game.cursorMode ~= "default") then
		love.mouse.setVisible(false)
	end
end

function st:tryExit()
	if self._restartRequired then
		maininput:update()
		openPopup("input: quit with restart required")
		return
	end
	if modListChanged() then
		maininput:update()
		openPopup("input: quit with changed mod list")
		return
	end
	local problems = bbp.loader.checkDependsConflicts()
	if problems then
		maininput:update()
		openPopup("input: incompatible mods", { problems = problems })
		return
	end

	self:loadMainMenu()
end

-- load mod as an unselectable item for the mod boxes
local function loadUnselectableMod(modDir)
	local mod = bbp.loader.loadModMetadata(modDir)
	assert(mod, "failed to load mod metadata from path "..modDir)
	rawset(mod, "notSelectable", true)
	return mod
end

function st:try_install_mod(actions)
	actions = actions or {}

	local droppedPath = self.installable_mod.droppedPath:gsub("\\", "/")
	if droppedPath:lower():sub(1, #lovely.mod_dir) == lovely.mod_dir:lower() then
		openPopup("info: cant install mod from Mods folder")
		return
	end

	local modData = self.installable_mod.modData
	if actions.check_incompatibility then
		local problems = bbp.loader.checkModDependsConflicts(modData)
		if #problems > 0 then
			openPopup("input: new mod incompatible", { modData = modData , problems = table.concat(problems, "\n") })
			return
		end
	end

	if actions.check_for_update then
		if bbp.mods[modData.id] then
			openPopup("input: update mod", { modData = modData })
			return
		end
	end

	local success = love.filesystem.mount(self.installable_mod.droppedPath, "draganddrop")
	if not success then
		openPopup("error: failed to mount", { path = self.installable_mod.droppedPath })
		return
	end

	local modPath
	if bbp.mods[modData.id] then
		modPath = bbp.mods[modData.id].path
	else
		modPath = bbp.utils.getModDir() .. "/" .. modData.id
	end

	if actions.update then
		-- configs will be recoverable in the crashlog if something goes wrong
		self.config_temp_copy = helpers.copytable(bbp.mods[modData.id].config)

		bbp.utils.deleteDirectory(modPath)
	end

	-- no more conflicts. clean install now
	local copied, copyErr = bbp.loader.copyModFolder(self.installable_mod.mountedPath, modPath)
	love.filesystem.unmount(self.installable_mod.droppedPath)

	if not copied then
		self.installable_mod = nil
		self.config_temp_copy = nil
		log("Failed to copy mod files to '" .. modPath .. "': " .. tostring(copyErr), "BBP")
		openPopup("error: failed to install mod", { path = modPath, err = copyErr })
		return
	end

	if actions.update then
		dpf.saveJson(modPath .. "/config.json", self.config_temp_copy)
		self.config_temp_copy = nil
	end

	self.installable_mod = nil
	bbp.utils.setRestartRequired()

	bbp.loader.addMod(loadUnselectableMod(modPath))

	if actions.update then
		openPopup("info: successfully updated mod", self.popupData)
	else
		openPopup("info: new mod added", modData)
	end
end

function st:handleDroppedMod(path)
	print("dropped path:",path)
	if love.filesystem.mount(path, "draganddrop") then
		local mountedPath, modData = bbp.loader.findModFolder("draganddrop")
		love.filesystem.unmount(path)

		if not mountedPath then
			log("Error: couldn't find mod.json in " .. path, "BBP")
			openPopup("error: no mod.json found")
			return
		end

		self.installable_mod = { droppedPath = path, modData = modData, mountedPath = mountedPath }
		self:try_install_mod({ check_incompatibility = true, check_for_update = true })
	else
		log("Error: didn't mount directory: " .. path, "BBP")
		return
	end
end

function st:directorydropped(path)
	self:handleDroppedMod(path)
end

function st:filedropped(file)
	local path = file:getFilename()
	if string.sub(path, -4, -1) ~= ".zip" then
		openPopup("error: invalid file type dropped")
		return
	end
	self:handleDroppedMod(path)
end

st:setInit(function(self)
	love.keyboard.setTextInput(true)

	self.selectedModId = "beatblock-plus"

	-- ingame cursor doesn't work in the mod menu, so we always use the regular one
	love.mouse.setVisible(true)
end)

st:setUpdate(function(self, dt)
	if maininput:pressed("r") then
		-- clear config renderer cache
		bbp.loader.resetConfigRenderer(bbp.mods[self.selectedModId])
	elseif maininput:pressed("back") then
		self:tryExit()
	end
end)

st:setBgDraw(function(self)
	color()
	love.graphics.rectangle('fill', 0, 0, 600, 360)
end)

st:setFgDraw(function(self)
	local windowWidth = imgui.canvasScale and (project.res.x * imgui.canvasScale) or love.graphics.getWidth()
	local windowHeight = imgui.canvasScale and (project.res.y * imgui.canvasScale) or love.graphics.getHeight()

	helpers.SetNextWindowPos(0, 0)
	helpers.SetNextWindowSize(windowWidth, windowHeight)

	local appliedBBPTheme = false -- The following config may change mid draw call
	if mod.config.lightMode then
		bbp.gui.pushStyle()
		appliedBBPTheme = true
	end

	local modsWindowFlags = bit.bor(
		imgui.ImGuiWindowFlags_NoTitleBar,
		imgui.ImGuiWindowFlags_NoResize,
		imgui.ImGuiWindowFlags_NoMove,
		imgui.ImGuiWindowFlags_NoCollapse,
		imgui.ImGuiWindowFlags_NoSavedSettings
	)
	if imgui.Begin("Mods", true, modsWindowFlags) then
		local maxHeight = drawHeader()
		drawModList(self, maxHeight)
		drawFooter(self)
		drawPopups(self, windowWidth, windowHeight)
	end
	imgui.End()

	if appliedBBPTheme then
		bbp.gui.popStyle()
	end
end)

return st
