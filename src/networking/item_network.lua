---@class cctsl.types.inventory
---@field name string
---@field remote cc.peripheral.inventory
---@field items cc.basic_item_stack_details[]
---@field detailed_items cc.item_stack_details[]
---@field slot_count number

local UNKNOWN_INVENTORY = 'Unable to find inventory "%s", is it being tracked?'

local comparators = require("comparators")
local default_item_comparator = comparators.quantity_descending

local batching = require("batching")
local make_batch_handle = batching.make_batch_handle

local interface = require("networking.interface")
local get_inventory, get_items, get_item_detail, pull_items =
	interface.get_inventory, interface.get_items, interface.get_item_detail, interface.pull_items

---An object that tracks inventories and handles inventory syncing, item logistics and querying.
---@class cctsl.ItemNetwork
---@field tracked_inventories table<string, cctsl.types.inventory>
local CLASS = {
	--------- TRACKING METHODS ---------

	---Adds an inventory into the network.
	---@param self cctsl.ItemNetwork
	---@param inventory_id string name of the peripheral to track
	track_inventory = function(self, inventory_id)
		self.tracked_inventories[inventory_id] = {
			name = inventory_id,
			remote = get_inventory(inventory_id),
			items = {},
			detailed_items = {},
			slot_count = 0,
		}
	end,
	---Adds multiple inventories to the network at once.
	---@param self cctsl.ItemNetwork
	---@param inventory_ids string[] names of peripherals to track
	---@see cctsl.ItemNetwork.add_inventory
	track_inventories = function(self, inventory_ids)
		for _, inv_name in next, inventory_ids do
			self.tracked_inventories[inv_name] = {
				name = inv_name,
				remote = get_inventory(inv_name),
				items = {},
				detailed_items = {},
				slot_count = 0,
			}
		end
	end,
	---Removes an inventory from the network.
	---@param self cctsl.ItemNetwork
	---@param inventory_id string name of the peripheral to stop tracking
	untrack_inventory = function(self, inventory_id)
		self.tracked_inventories[inventory_id] = nil
	end,
	---Removes multiple inventories from the network at once.
	---@param self cctsl.ItemNetwork
	---@param inventory_id string[] names of peripherals to stop tracking
	untrack_inventories = function(self, inventory_id)
		for _, inv_name in next, inventory_id do
			self.tracked_inventories[inv_name] = nil
		end
	end,
	---Returns an array of all the inventories currently being tracked by the network.
	---@param self cctsl.ItemNetwork
	---@return cctsl.types.inventory[] inventories
	get_inventories = function(self)
		local inventories = {}

		for _, inventory in next, self.tracked_inventories do
			table.insert(inventories, inventory)
		end

		return inventories
	end,

	--------- SYNCING METHODS ---------

	---Syncs all inventories being tracked by the network all at once.
	---
	---Use [`sync_inventories`](lua://cctsl.ItemNetwork.sync_inventories) to sync a set of inventories.<br/>
	---Use [`sync_inventory`](lua://cctsl.ItemNetwork.sync_inventory) to sync an inventory.
	---@param self cctsl.ItemNetwork
	sync_all = function(self)
		local sync_tasks = {}

		for _, inventory in next, self.tracked_inventories do
			local remote = inventory.remote

			table.insert(sync_tasks, function()
				inventory.items = remote.list()
				inventory.slot_count = remote.size()
			end)
		end

		parallel.waitForAll(unpack(sync_tasks))
	end,
	---Syncs only the specified inventories all at once.
	---
	---Use [`sync_all`](lua://cctsl.ItemNetwork.sync_all) to sync all tracked inventories.<br/>
	---Use [`sync_inventory`](lua://cctsl.ItemNetwork.sync_inventory) to sync one inventory.
	---@param self cctsl.ItemNetwork
	---@param inventory_ids string[]
	sync_inventories = function(self, inventory_ids)
		local sync_tasks = {}

		for _, id in ipairs(inventory_ids) do
			local inventory = self.tracked_inventories[id]

			if inventory == nil then
				error(UNKNOWN_INVENTORY:format(id))
			end

			local remote = inventory.remote

			table.insert(sync_tasks, function()
				inventory.items = remote.list()
				inventory.slot_count = remote.size()
			end)
		end

		parallel.waitForAll(unpack(sync_tasks))
	end,
	---Syncs the specified inventory.
	---@param self cctsl.ItemNetwork
	---@param inventory_name string
	sync_inventory = function(self, inventory_name)
		local inventory = self.tracked_inventories[inventory_name]

		if inventory == nil then
			error(UNKNOWN_INVENTORY:format(inventory_name), 2)
		end

		local remote = inventory.remote
		inventory.items = remote.list()
		inventory.slot_count = remote.size()
	end,
	---Syncs the detailed information of items within all inventories being tracked by the network at once.
	---@param self cctsl.ItemNetwork
	sync_all_detailed = function(self)
		self:sync_all()

		local handle = make_batch_handle()

		for name, inventory in next, self.tracked_inventories do
			local detailed_items = {}
			inventory.detailed_items = detailed_items

			for slot in next, inventory.items do
				handle:enqueue_custom(function()
					detailed_items[slot] = get_item_detail(name, slot)
				end)
			end
		end

		handle:dispatch()
	end,
	---Syncs the detailed information of items within only the specified inventories all at once.
	---
	---Use [`sync_all_detailed`](lua://cctsl.ItemNetwork.sync_all_detailed) to sync all tracked inventories.<br/>
	---Use [`sync_inventory_detailed`](lua://cctsl.ItemNetwork.sync_inventory_detailed) to sync one inventory.
	---@param self cctsl.ItemNetwork
	---@param inventory_names string[]
	sync_inventories_detailed = function(self, inventory_names)
		self:sync_inventories(inventory_names)

		local handle = make_batch_handle()

		for _, name in ipairs(inventory_names) do
			local detailed_items = {}

			local inventory = self.tracked_inventories[name]
			inventory.detailed_items = detailed_items

			for slot in next, inventory.items do
				handle:enqueue_custom(function()
					detailed_items[slot] = get_item_detail(name, slot)
				end)
			end
		end

		handle:dispatch()
	end,
	---Syncs the detailed information of items within the specified inventory.
	---@param self cctsl.ItemNetwork
	---@param inventory_name string
	sync_inventory_detailed = function(self, inventory_name)
		self:sync_inventory(inventory_name)

		local handle = make_batch_handle()

		local detailed_items = {}

		local inventory = self.tracked_inventories[inventory_name]
		inventory.detailed_items = detailed_items

		for slot in next, inventory.items do
			handle:enqueue_custom(function()
				detailed_items[slot] = get_item_detail(inventory_name, slot)
			end)
		end

		handle:dispatch()
	end,

	--------- QUERYING METHODS ---------

	---Returns the total size (slot count) of the network.
	---@param self cctsl.ItemNetwork
	---@return number total_size
	get_total_slots = function(self)
		local size = 0

		for _, inventory in next, self.tracked_inventories do
			size = size + inventory.slot_count
		end

		return size
	end,
	---Returns a table of every item in the network and it's network count, optionally with a filter.
	---@param self cctsl.ItemNetwork
	---@param filter cctsl.types.item_filter?
	---@return table<string, number> network_items
	get_item_counts = function(self, filter)
		local output = {}

		for inventory_name, inventory in next, self.tracked_inventories do
			for slot, item in next, inventory.items do
				if filter == nil or filter(item, inventory_name, slot) then
					local name = item.name
					local count = item.count

					output[name] = (output[name] or 0) + count
				end
			end
		end

		return output
	end,
	---Returns a _sorted_ array of all the items in the network, optionally with a filter.
	---@param self cctsl.ItemNetwork
	---@param filter cctsl.types.item_filter?
	---@param comparator cctsl.types.comparator? function to determine sort order
	---@return cc.basic_item_stack_details[]
	get_item_counts_sorted = function(self, filter, comparator)
		local sorted_output = {}

		for name, count in next, self:get_item_counts(filter) do
			table.insert(sorted_output, { name = name, quantity = count })
		end

		table.sort(sorted_output, comparator or default_item_comparator)

		return sorted_output
	end,
	---Returns an iterator for each occurance of an item in the network.
	---
	---## Example
	---```lua
	----- using a custom filter
	---for inv, slot, item in net:iterate_all_items(function(item) return item.name == "minecraft:torch" end) do
	---	print(inv, slot, item.count)
	---end
	----- using a provided filter constructor
	---for inv, slot, item in net:iterate_all_items(filters.with_name("minecraft:torch")) do
	---	print(inv, slot, item.count)
	---end
	---```
	---@param self cctsl.ItemNetwork
	---@param filter cctsl.types.item_filter?
	---@return fun(): string?, number?, cc.basic_item_stack_details?
	iterate_all_items = function(self, filter)
		local previous_inventory = nil
		local previous_slot = nil

		return function()
			for inventory_id, inventory in next, self.tracked_inventories, previous_inventory do
				for slot, stack in next, inventory.items, previous_slot do
					previous_slot = slot

					if filter == nil or filter(stack, inventory_id, slot) then
						return inventory_id, slot, stack
					end
				end

				-- advancing to next inventory
				previous_inventory = inventory_id
				previous_slot = nil -- reset slot
			end

			return nil, nil, nil
		end
	end,
	---Returns an iterator for each occurance of a detailed item in the network. This allows for more advanced filtering.
	---
	---## Example
	---```lua
	----- using a custom filter
	---for inv, slot, item in net:iterate_all_items_detailed(function(item) return item.tags["minecraft:logs"] == true end) do
	---	print(inv, slot, item.count)
	---end
	----- using a provided filter constructor
	---for inv, slot, item in net:iterate_all_items_detailed(filters.with_tag("minecraft:logs")) do
	---	print(inv, slot, item.count)
	---end
	---```
	---@param self cctsl.ItemNetwork
	---@param filter cctsl.types.detailed_item_filter?
	---@return fun(): string?, number?, cc.item_stack_details?
	iterate_all_items_detailed = function(self, filter)
		local previous_inventory = nil
		local previous_slot = nil

		return function()
			for name, inventory in next, self.tracked_inventories, previous_inventory do
				for slot, stack in next, inventory.detailed_items, previous_slot do
					previous_slot = slot

					if filter == nil or filter(stack, name, slot) then
						return name, slot, stack
					end
				end

				previous_inventory = name
				previous_slot = nil
			end

			return nil, nil, nil
		end
	end,
	---Returns an iterator for reach occurance of an item in an inventory.
	---@param self cctsl.ItemNetwork
	---@param inventory_id string
	---@param filter cctsl.types.item_filter?
	---@return fun(): number?, cc.basic_item_stack_details?
	iterate_inventory_items = function(self, inventory_id, filter)
		local inventory = self.tracked_inventories[inventory_id]
		local previous_slot = nil

		return function()
			for slot, stack in next, inventory.items, previous_slot do
				previous_slot = slot

				if filter == nil or filter(stack, inventory_id, slot) then
					return slot, stack
				end
			end

			return nil, nil
		end
	end,
	---Returns an iterator for each occurance of a detailed item in an inventory. This allows for more advanced filtering.
	---@param self cctsl.ItemNetwork
	---@param inventory_id string
	---@param filter cctsl.types.detailed_item_filter?
	---@return fun(): number?, cc.item_stack_details?
	iterate_inventory_items_detailed = function(self, inventory_id, filter)
		local inventory = self.tracked_inventories[inventory_id]
		local previous_slot = nil

		return function()
			for slot, stack in next, inventory.detailed_items, previous_slot do
				previous_slot = slot

				if filter == nil or filter(stack, inventory_id, slot) then
					return slot, stack
				end
			end

			return nil, nil
		end
	end,
	---Returns a list of inventories that contain an item stack that matches the filter.
	---@param self cctsl.ItemNetwork
	---@param filter cctsl.types.item_filter?
	---@return string[]
	get_inventories_with_item = function(self, filter)
		local inventory_ids = {}

		for id, inventory in next, self.tracked_inventories do
			for slot, stack in next, inventory.items do
				if filter == nil or filter(stack, id, slot) then
					table.insert(inventory_ids, id)
					break
				end
			end
		end

		return inventory_ids
	end,

	--------- LOGISTICS METHODS ---------

	---Exports items from the network into the specified inventory.
	---@param self cctsl.ItemNetwork
	---@param to_inventory string
	---@param filter cctsl.types.item_filter?
	---@param amount number
	---@param to_slot number?
	---@return number total_transferred
	export_to = function(self, to_inventory, filter, amount, to_slot)
		local estimate_total_transferred = 0

		local handle = make_batch_handle()

		for inventory, slot, stack in self:iterate_all_items(filter) do
			local remaining_count = amount - estimate_total_transferred
			local should_push_amount = math.min(stack.count, remaining_count)

			estimate_total_transferred = estimate_total_transferred + should_push_amount

			handle:push_items(inventory, slot, to_inventory, should_push_amount, to_slot)

			if estimate_total_transferred >= amount then
				break
			end
		end

		local results = handle:dispatch()

		local sum = 0

		for _, operation_result in ipairs(results) do
			sum = sum + operation_result.value
		end

		return sum
	end,
	---Imports items from an external inventory into the network.
	---@param self cctsl.ItemNetwork
	---@param from_inventory string
	---@param filter cctsl.types.item_filter?
	---@param amount number?
	---@return number total_transferred
	import_from_inventory = function(self, from_inventory, filter, amount)
		local actual_amount = amount or math.huge

		local handle = make_batch_handle()

		local actual_total_transferred = 0
		local estimate_total_transferred = 0

		local item_stacks = get_items(from_inventory)

		for inventory_id in next, self.tracked_inventories do
			estimate_total_transferred = actual_total_transferred

			for slot, stack in next, item_stacks do
				if filter == nil or filter(stack, from_inventory, slot) then
					local remaining_count = actual_amount - estimate_total_transferred
					local should_pull_amount = math.min(stack.count, remaining_count)
					estimate_total_transferred = estimate_total_transferred + should_pull_amount

					handle:pull_items(from_inventory, slot, inventory_id, should_pull_amount)
				end
			end

			for _, operation_result in ipairs(handle:dispatch()) do
				actual_total_transferred = actual_total_transferred + operation_result.value
			end

			if actual_total_transferred >= actual_amount then
				break
			end
		end

		return actual_total_transferred
	end,
	---Imports items from the specified external inventory and slot into the network.
	---@param self cctsl.ItemNetwork
	---@param from_inventory string
	---@param from_slot number
	---@param amount number?
	import_from_slot = function(self, from_inventory, from_slot, amount)
		local actual_amount = amount or math.huge

		local slot_stack = get_item_detail(from_inventory, from_slot)

		if slot_stack == nil then
			return 0
		end

		local actual_total_transferred = 0

		for inventory_id in next, self.tracked_inventories do
			local should_pull_amount = math.min(slot_stack.count, actual_amount - actual_total_transferred)

			actual_total_transferred = actual_total_transferred
				+ pull_items(from_inventory, from_slot, inventory_id, should_pull_amount)

			if actual_total_transferred >= actual_amount then
				break
			end
		end

		return actual_total_transferred
	end,
}
local METATABLE = { __index = CLASS }

---Constructs a new `ItemNetwork`, optionally with some initial inventories.
---@param initial_inventories? string[]
---@return cctsl.ItemNetwork
local function make_item_network(initial_inventories)
	local new_storagesystem = setmetatable({
		tracked_inventories = {},
	}, METATABLE)

	if initial_inventories ~= nil then
		new_storagesystem:track_inventories(initial_inventories)
	end

	return new_storagesystem
end

return make_item_network
