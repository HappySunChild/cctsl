local filters = require("filters")
local with_name = filters.with_name

local UNKNOWN_PERIPHERAL = 'Unable to find peripheral "%s"'
local UNKNOWN_PROCESSOR = 'Unable to find processor "%s", did you add it?'
local PATTERN_NOT_SUPPORTED = 'Processor "%s" does not support this pattern!'
local PROCESSOR_BUSY = 'Processor "%s" is busy!'

---@class cctsl.types.Pattern
---@field results table<string, integer> dictionary of result items and their counts
---@field input_slots { [1]: integer, [2]: string }[] slots to input items into
---@field output_slots number[] slots to constantly pull into the system
---@field poll_rate number how many times the processor checks the output per second
---@field label string display name of pattern

---@class cctsl.types.ProcessorInventory
---@field patterns string[]
---@field in_use boolean
---@field reserved boolean

---Find the index of a value in the passed table.
---@generic K
---@param haystack table<K, any>
---@param needle? any
---@return K?
local function find(haystack, needle)
	for key, value in next, haystack do
		if value == needle then
			return key
		end
	end

	return nil
end

---@generic K, V
---@param in_tbl table<K, V>
---@param count integer
---@return fun(tbl: table<K, V>, index: K?): K?, V?, integer?
---@return K, nil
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

---Returns a dictionary of ingredients needed to produce a pattern.
---@param pattern cctsl.types.Pattern
---@param iterations integer
---@return table<string, integer>
local function get_pattern_ingredients(pattern, iterations)
	local requirements = {}

	for _, ingredient in next, pattern.input_slots do
		local ingr_count, ingr_name = ingredient[1], ingredient[2]

		requirements[ingr_name] = (requirements[ingr_name] or 0) + (ingr_count * iterations)
	end

	return requirements
end

---@param pattern cctsl.types.Pattern
---@return integer count
local function get_pattern_output_count(pattern)
	local total_count = 0

	for _, count in next, pattern.results do
		total_count = total_count + count
	end

	return total_count
end

---An object that handles basic item autocrafting.
---@class cctsl.AutoCrafter
---@field patterns table<string, cctsl.types.Pattern>
---@field processors table<string, cctsl.types.ProcessorInventory>
---@field request_network cctsl.ItemNetwork
local CLASS = {
	---Registers a pattern.
	---@param self cctsl.AutoCrafter
	---@param id string id of pattern
	---@param info cctsl.types.Pattern
	register_pattern = function(self, id, info)
		self.patterns[id] = info
	end,
	---Deregisters a pattern.
	---@param self cctsl.AutoCrafter
	---@param id string id of pattern
	deregister_pattern = function(self, id)
		self.patterns[id] = nil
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

	---Tracks a processor.
	---@param self cctsl.AutoCrafter
	---@param proc_name string name of the inventory the processor uses
	---@param initial_patterns string[] array of the pattern ids to initialize this processor with
	add_processor = function(self, proc_name, initial_patterns)
		if not peripheral.isPresent(proc_name) then
			error(UNKNOWN_PERIPHERAL:format(proc_name), 2)
		end

		self.processors[proc_name] = {
			patterns = initial_patterns,
			in_use = false,
			reserved = false,
		}
	end,
	---Untracks a processor.
	---@param self cctsl.AutoCrafter
	---@param proc_name string name of the inventory the processor uses
	remove_processor = function(self, proc_name)
		self.processors[proc_name] = nil
	end,
	---Returns an array of all tracked processors.
	---@param self cctsl.AutoCrafter
	---@return string[]
	get_processors = function(self)
		local processors = {}

		for proc_name in next, self.processors do
			table.insert(processors, proc_name)
		end

		table.sort(processors)

		return processors
	end,

	---Adds a pattern to a processor.
	---@param self cctsl.AutoCrafter
	---@param proc_name string name of the processor's inventory
	---@param pattern_id string id of pattern to add
	add_pattern_to_processor = function(self, proc_name, pattern_id)
		local processor = self.processors[proc_name]

		if processor == nil then
			error(UNKNOWN_PROCESSOR:format(proc_name), 2)
		end

		if find(processor.patterns, pattern_id) then
			return
		end

		table.insert(processor.patterns, pattern_id)
	end,
	---Removes a pattern from a processor.
	---@param self cctsl.AutoCrafter
	---@param proc_name string name of the processor's inventory
	---@param pattern_id string id of pattern to remove
	remove_pattern_from_processor = function(self, proc_name, pattern_id)
		local processor = self.processors[proc_name]

		if processor == nil then
			error(UNKNOWN_PROCESSOR:format(proc_name), 2)
		end

		local index = find(processor.patterns, pattern_id)

		if index then
			table.remove(processor.patterns, index)
		end
	end,

	---Returns whether the specified processor is available.
	---@param self cctsl.AutoCrafter
	---@param proc_name string name of the processor's inventory
	---@return boolean available
	is_processor_available = function(self, proc_name)
		local processor = self.processors[proc_name]

		if processor == nil then
			error(UNKNOWN_PROCESSOR:format(proc_name))
		end

		return not processor.in_use and not processor.reserved
	end,
	---Returns an array containing all available processors that are able to produce the specified pattern.
	---@param self cctsl.AutoCrafter
	---@param pattern_id string id of pattern
	---@return string[] processors
	get_available_processors = function(self, pattern_id)
		local processors = {}

		for proc_name, processor in next, self.processors do
			if self:is_processor_available(proc_name) and find(processor.patterns, pattern_id) then
				table.insert(processors, proc_name)
			end
		end

		table.sort(processors)

		return processors
	end,
	---Returns an array containing the ids of all registered patterns that result in the specified item.
	---@param self cctsl.AutoCrafter
	---@param item string id of item
	---@return string[] pattern_ids
	get_patterns_with_result = function(self, item)
		local pattern_ids = {}

		for name, info in next, self.patterns do
			if info.results[item] ~= nil then
				table.insert(pattern_ids, name)
			end
		end

		return pattern_ids
	end,
	---Returns whether the [AutoCrafter](lua://cctsl.AutoCrafter) is currently able to craft the specified item.
	---@param self cctsl.AutoCrafter
	---@param item string id of item
	---@param item_count integer number of item
	---@return boolean can_craft
	can_craft = function(self, item, item_count)
		local patterns = self:get_patterns_with_result(item)

		for _, pattern in ipairs(patterns) do
			if #self:get_available_processors(pattern) > 0 then
				local info = self.patterns[pattern]
				local count = math.ceil(item_count / info.results[item])

				local missing = self:get_missing_ingredients(pattern, count)

				if next(missing) == nil then
					return true
				end
			end
		end

		return false
	end,

	---Returns a dictionary containing all the missing ingredients and their counts for the specified pattern.
	---@param self cctsl.AutoCrafter
	---@param pattern_id string id of pattern to check
	---@param count integer number of times the pattern is crafted (ie. crafting a pattern multiple times)
	---@return table<string, integer> missing
	get_missing_ingredients = function(self, pattern_id, count)
		local network_items = self.request_network:get_network_items()

		local missing = {}
		local ingredients = get_pattern_ingredients(self.patterns[pattern_id], count)

		for ingr_name, ingr_count in next, ingredients do
			local network_count = network_items[ingr_name] or 0

			if network_count < ingr_count then
				missing[ingr_name] = ingr_count - network_count
			end
		end

		return missing
	end,

	---Runs the specified processor using the specified pattern, blocking the current thread until it completes.
	---
	---It is recommended you use [`start_batch_process`](lua://cctsl.AutoCrafter.start_batch_process) instead for maximum efficiency.
	---@param self cctsl.AutoCrafter
	---@param proc_name string name of the processor to use
	---@param pattern_id string id of pattern to use with the processor
	---@param count integer number of times to process this pattern on this processor
	---@return boolean success
	start_single_process = function(self, proc_name, pattern_id, count)
		local processor = self.processors[proc_name]

		if processor == nil then
			error(UNKNOWN_PROCESSOR:format(proc_name), 2)
		end

		if processor.in_use then
			error(PROCESSOR_BUSY:format(proc_name), 2)
		end

		if find(processor.patterns, pattern_id) == nil then
			error(PATTERN_NOT_SUPPORTED:format(proc_name), 2)
		end

		processor.reserved = false

		local request_network = self.request_network

		local pattern = self.patterns[pattern_id]

		local poll_duration = 1 / pattern.poll_rate
		local output_per_pattern = get_pattern_output_count(pattern)

		local input_slots = pattern.input_slots
		local output_slots = pattern.output_slots

		processor.in_use = true

		for _ = 1, count do
			-- input ingredients into slots
			for input_slot, ingredient in next, input_slots do
				local ingr_count, ingr_name = ingredient[1], ingredient[2]

				request_network:export_to(proc_name, with_name(ingr_name), input_slot, ingr_count)
			end

			request_network:sync_all()

			-- wait for result items back
			local remaining = output_per_pattern

			while remaining > 0 do
				sleep(poll_duration)

				for _, output_slot in next, output_slots do
					local transferred = request_network:import_from_slot(proc_name, output_slot)

					remaining = remaining - transferred
				end
			end
		end

		processor.in_use = false

		return true
	end,
	---Runs the specified processors in parallel using the specified pattern, blocking the current thread until all processes complete.
	---All specified processors must also have the designated `pattern_id` registered to them.
	---
	---Returns `false` and a table of missing ingredients if there are not enough resources in the network, otherwise returns `true` after all processors have completed.
	---@param self cctsl.AutoCrafter
	---@param processors string[] name of processors to use
	---@param pattern_id string id of pattern to use with these processors
	---@param total_count integer total number of times to process this pattern on these processors
	---@return boolean success whether the processes completed successfully
	---@return table<string, integer>? missing_ingredients a dictionary of missing ingredients
	start_batch_process = function(self, processors, pattern_id, total_count)
		local missing = self:get_missing_ingredients(pattern_id, total_count)

		if next(missing) ~= nil then
			return false, missing
		end

		local tasks = {}

		for _, proc_name, count in distribute(processors, total_count) do
			local run_tasks = function()
				self:start_single_process(proc_name, pattern_id, count)
			end

			table.insert(tasks, run_tasks)
		end

		parallel.waitForAll(table.unpack(tasks))

		return true, nil
	end,
}
local METATABLE = { __index = CLASS }

---@param item_network cctsl.ItemNetwork
---@param initial_patterns? table<string, cctsl.types.Pattern[]>
---@param initial_processors? table<string, string[]>
---@return cctsl.AutoCrafter
local function AutoCrafter(item_network, initial_patterns, initial_processors)
	local new_autocrafter = setmetatable({
		request_network = item_network,

		patterns = {},
		processors = {},
	}, METATABLE)

	if initial_patterns ~= nil then
		for id, info in next, initial_patterns do
			new_autocrafter:register_pattern(id, info)
		end
	end

	if initial_processors ~= nil then
		for inv_name, patterns in next, initial_processors do
			new_autocrafter:add_processor(inv_name, patterns)
		end
	end

	return new_autocrafter
end

return AutoCrafter
