---@class cctsl.types.processor
---@field patterns table<string, true>
---@field in_use boolean
---@field reserve_id string?

local UNKNOWN_PERIPHERAL = 'Unable to find peripheral "%s"'
local UNKNOWN_PROCESSOR = 'Unable to find processor "%s", did you add it?'
local PATTERN_NOT_SUPPORTED = 'Processor "%s" does not support the pattern "%s"!'
local PATTERN_ALREADY_REGISTERED = 'A pattern with id "%s" is already registered!'
local PROCESSOR_BUSY = 'Processor "%s" is busy!'

local filters = require("filters")
local with_name = filters.with_name

local interface = require("networking.interface")
local push_items, pull_items, push_fluid, pull_fluid =
	interface.push_items, interface.pull_items, interface.push_fluid, interface.pull_fluid

local patterns = require("autocrafting.patterns")
local get_pattern_ingredients, get_pattern_output_count, has_item_result =
	patterns.get_pattern_ingredients, patterns.get_pattern_output_count, patterns.has_item_result

---@generic V
---@param in_tbl V[]
---@param count number
---@return fun(tbl: V[], index: number?): number?, V?, number?
---@return V[], nil
local function distribute(in_tbl, count)
	local count_per_item = math.floor(count / #in_tbl)
	local extra_items = count % #in_tbl

	---@generic K, V
	---@param tbl table<K, V>
	---@param index K?
	return function(tbl, index)
		local current_index = next(in_tbl, index)

		if current_index == nil then
			return nil
		end

		local iterations = count_per_item + (extra_items > 0 and 1 or 0)

		extra_items = extra_items - 1

		if iterations == 0 then
			return nil
		end

		return current_index, tbl[current_index], iterations
	end,
		in_tbl,
		nil
end

---An object that handles basic autocrafting.
---@class cctsl.AutoCrafter
---@field patterns table<string, cctsl.types.pattern>
---@field processors table<string, cctsl.types.processor>
---@field item_network cctsl.ItemNetwork
---@field fluid_network cctsl.FluidNetwork
local CLASS = {
	--------- PATTERN METHODS ---------

	---Registers a pattern.
	---@param self cctsl.AutoCrafter
	---@param pattern_id string
	---@param info cctsl.types.pattern
	register_pattern = function(self, pattern_id, info)
		if self.patterns[pattern_id] ~= nil then
			error(PATTERN_ALREADY_REGISTERED:format(pattern_id), 2)
		end

		self.patterns[pattern_id] = info
	end,
	---Registers multiple patterns at once.
	---@param self cctsl.AutoCrafter
	---@param pattern_map table<string, cctsl.types.pattern>
	register_patterns = function(self, pattern_map)
		for pattern_id, pattern in next, pattern_map do
			self:register_pattern(pattern_id, pattern)
		end
	end,
	---Deregisters a pattern.
	---@param self cctsl.AutoCrafter
	---@param pattern_id string
	deregister_pattern = function(self, pattern_id)
		self.patterns[pattern_id] = nil
	end,
	---Deregisters multiple patterns at once.
	---@param self cctsl.AutoCrafter
	---@param pattern_ids string[]
	deregister_patterns = function(self, pattern_ids)
		for _, pattern_id in ipairs(pattern_ids) do
			self.patterns[pattern_id] = nil
		end
	end,
	---Returns an array containing the ids of all registered patterns
	---@param self cctsl.AutoCrafter
	---@return string[]
	get_registered_patterns = function(self)
		local list = {}

		for id in next, self.patterns do
			table.insert(list, id)
		end

		return list
	end,
	---Returns an array containing the ids of all registered patterns that result in the specified item.
	---@param self cctsl.AutoCrafter
	---@param item string
	---@return string[] pattern_ids
	get_patterns_with_result = function(self, item)
		local pattern_ids = {}

		for id, pattern in next, self.patterns do
			if has_item_result(pattern, item) then
				table.insert(pattern_ids, id)
			end
		end

		return pattern_ids
	end,

	--------- PROCESSOR METHODS ---------

	---Adds a processor.
	---@param self cctsl.AutoCrafter
	---@param processor_id string
	---@param initial_patterns string[]
	add_processor = function(self, processor_id, initial_patterns)
		if not peripheral.isPresent(processor_id) then
			error(UNKNOWN_PERIPHERAL:format(processor_id), 2)
		end

		local registered_patterns = {}

		for _, pattern_id in ipairs(initial_patterns) do
			registered_patterns[pattern_id] = true
		end

		self.processors[processor_id] = {
			patterns = registered_patterns,
			in_use = false,
			reserve_id = nil,
		}
	end,
	---Adds multiple processors at once.
	---@param self cctsl.AutoCrafter
	---@param processor_map table<string, string[]>
	add_processors = function(self, processor_map)
		for id, patterns in next, processor_map do
			self:add_processor(id, patterns)
		end
	end,
	---Removes a processor.
	---@param self cctsl.AutoCrafter
	---@param processor_id string
	remove_processor = function(self, processor_id)
		self.processors[processor_id] = nil
	end,
	---Removes multiple processors at once.
	---@param self cctsl.AutoCrafter
	---@param processor_ids string[]
	remove_processors = function(self, processor_ids)
		for _, name in ipairs(processor_ids) do
			self.processors[name] = nil
		end
	end,
	---Returns an array of all tracked processors.
	---@param self cctsl.AutoCrafter
	---@return string[]
	get_processors = function(self)
		local processors = {}

		for id in next, self.processors do
			table.insert(processors, id)
		end

		table.sort(processors)

		return processors
	end,
	---Returns whether the specified processor is available.
	---@param self cctsl.AutoCrafter
	---@param processor_id string
	---@return boolean available
	is_processor_available = function(self, processor_id)
		local processor = self.processors[processor_id]

		if processor == nil then
			error(UNKNOWN_PROCESSOR:format(processor))
		end

		return not processor.in_use
	end,
	---Returns an array containing all available processors that are able to produce the specified pattern.
	---@param self cctsl.AutoCrafter
	---@param pattern_id string
	---@return string[] processors
	get_available_processors = function(self, pattern_id)
		local processor_ids = {}

		for id, processor in next, self.processors do
			if self:is_processor_available(id) and processor.patterns[pattern_id] ~= nil then
				table.insert(processor_ids, id)
			end
		end

		table.sort(processor_ids)

		return processor_ids
	end,
	---Adds a pattern to a processor.
	---@param self cctsl.AutoCrafter
	---@param processor_id string
	---@param pattern_id string
	add_pattern_to_processor = function(self, processor_id, pattern_id)
		local processor = self.processors[processor_id]

		if processor == nil then
			error(UNKNOWN_PROCESSOR:format(processor), 2)
		end

		processor.patterns[pattern_id] = true
	end,
	---Removes a pattern from a processor.
	---@param self cctsl.AutoCrafter
	---@param processor_id string
	---@param pattern_id string
	remove_pattern_from_processor = function(self, processor_id, pattern_id)
		local processor = self.processors[processor_id]

		if processor == nil then
			error(UNKNOWN_PROCESSOR:format(processor), 2)
		end

		processor.patterns[pattern_id] = nil
	end,

	--------- QUERYING METHODS ---------

	---Returns whether the [`AutoCrafter`](lua://cctsl.AutoCrafter) is currently able to craft the specified item.
	---@param self cctsl.AutoCrafter
	---@param item string
	---@param quantity number
	---@return boolean can_craft
	can_craft = function(self, item, quantity)
		local available_pattern_ids = self:get_patterns_with_result(item)

		for _, pattern_id in ipairs(available_pattern_ids) do
			if #self:get_available_processors(pattern_id) > 0 then
				local pattern = self.patterns[pattern_id]
				local iterations = math.ceil(quantity / pattern.results[item])

				local missing = self:get_missing_ingredients(pattern_id, iterations)

				if next(missing) == nil then
					return true
				end
			end
		end

		return false
	end,
	---Returns a dictionary containing all the missing ingredients and their counts for the specified pattern.
	---@param self cctsl.AutoCrafter
	---@param pattern_id string
	---@param iterations number
	---@return table<string, number> missing
	get_missing_ingredients = function(self, pattern_id, iterations)
		local network_items = self.item_network:get_item_counts()

		local missing = {}
		local ingredients = get_pattern_ingredients(self.patterns[pattern_id], iterations)

		for name, count in next, ingredients do
			local network_count = network_items[name] or 0

			if network_count < count then
				missing[name] = count - network_count
			end
		end

		return missing
	end,

	--------- CRAFTING METHODS ---------

	---Runs the specified processor with the specified pattern.
	---
	---This method asserts whether the processor is actually available and whether the pattern can
	---actually be ran (sufficient ingredients, registered to processor etc.)
	---@param self cctsl.AutoCrafter
	---@param pattern_id string
	---@param processor_id string
	---@param iterations number
	run_pattern_on_processor = function(self, pattern_id, processor_id, iterations)
		if not self:is_processor_available(processor_id) then
			error(PROCESSOR_BUSY:format(processor_id), 2)
		end

		local processor = self.processors[processor_id]

		if processor.patterns[pattern_id] == nil then
			error(PATTERN_NOT_SUPPORTED:format(processor_id, pattern_id), 2)
		end

		if next(self:get_missing_ingredients(pattern_id, iterations)) ~= nil then
			error("todo", 2)
		end

		local item_network = self.item_network

		local pattern = self.patterns[pattern_id]
		local poll_duration = 1 / pattern.poll_rate
		local output_per_iteration = get_pattern_output_count(pattern)
		local input_slots = pattern.input_slots
		local output_slots = pattern.output_slots

		processor.in_use = true

		for _ = 1, iterations do
			for input_slot, ingredient in next, input_slots do
				item_network:export_to(processor_id, with_name(ingredient[2]), ingredient[1], input_slot)
			end

			local remaining_items = output_per_iteration

			while remaining_items > 0 do
				sleep(poll_duration)

				for _, output_slot in ipairs(output_slots) do
					local transferred = item_network:import_from_slot(processor_id, output_slot)
					remaining_items = remaining_items - transferred
				end
			end
		end

		processor.in_use = false
	end,
	---Runs the specified processors with the specified pattern.
	---
	---This method asserts whether the processors are actually available and whether the pattern can
	---actually be ran (sufficient ingredients, registered to processors etc.)
	---@param self cctsl.AutoCrafter
	---@param pattern_id string
	---@param processor_ids string[]
	---@param total_iterations number
	run_pattern_on_processors = function(self, pattern_id, processor_ids, total_iterations)
		for _, processor_id in ipairs(processor_ids) do
			if not self:is_processor_available(processor_id) then
				error(PROCESSOR_BUSY:format(processor_id), 2)
			end

			local processor = self.processors[processor_id]

			if processor.patterns[pattern_id] == nil then
				error(PATTERN_NOT_SUPPORTED:format(processor_id, pattern_id), 2)
			end
		end

		local tasks = {}

		for _, processor_id, iterations in distribute(processor_ids, total_iterations) do
			table.insert(tasks, function()
				self:run_pattern_on_processor(pattern_id, processor_id, iterations)
			end)
		end

		parallel.waitForAll(unpack(tasks))

		return tasks
	end,
}
local METATABLE = { __index = CLASS }

---Constructs a new `AutoCrafter`, optionally with some initial patterns and processors.
---@param item_network cctsl.ItemNetwork
---@param fluid_network cctsl.FluidNetwork
---@param initial_patterns? table<string, cctsl.types.pattern[]>
---@param initial_processors? table<string, string[]>
---@return cctsl.AutoCrafter
local function make_autocrafter(item_network, fluid_network, initial_patterns, initial_processors)
	local new_autocrafter = setmetatable({
		item_network = item_network,
		fluid_network = fluid_network,

		patterns = {},
		processors = {},
	}, METATABLE)

	if initial_patterns ~= nil then
		new_autocrafter:register_patterns(initial_patterns)
	end

	if initial_processors ~= nil then
		for id, processor_patterns in next, initial_processors do
			new_autocrafter:add_processor(id, processor_patterns)
		end
	end

	return new_autocrafter
end

return make_autocrafter
