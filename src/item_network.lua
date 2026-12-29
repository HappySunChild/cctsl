---@class cctsl.types.inventory
---@field name string
---@field remote cc.peripheral.inventory
---@field items cc.basic_item_stack_details[]
---@field slot_count number

local UNKNOWN_INVENTORY = 'Unable to find inventory "%s", is it being tracked?'

local batching = require("batching")
local make_batch_handle = batching.make_batch_handle

local comparators = require("comparators")
local default_item_comparator = comparators.quantity_descending

local network_interface = require("network_interface")
local get_inventory = network_interface.get_inventory

---An object that tracks inventories and handles inventory syncing, item logistics and querying.
---@class cctsl.ItemNetwork
---@field tracked_inventories table<string, cctsl.types.inventory>
---@field package cached_batch_handle cctsl.BatchHandle
local CLASS = {
	--------- TRACKING METHODS ---------

	---Adds an inventory into the network.
	---@param self cctsl.ItemNetwork
	---@param inventory_name string name of the peripheral to track
	track_inventory = function(self, inventory_name)
		self.tracked_inventories[inventory_name] = {
			name = inventory_name,
			remote = get_inventory(inventory_name),
			items = {},
			slot_count = 0,
		}
	end,
	---Adds multiple inventories to the network at once.
	---@param self cctsl.ItemNetwork
	---@param inventory_names string[] names of peripherals to track
	---@see cctsl.ItemNetwork.add_inventory
	track_inventories = function(self, inventory_names)
		for _, inv_name in next, inventory_names do
			self.tracked_inventories[inv_name] = {
				name = inv_name,
				remote = get_inventory(inv_name),
				items = {},
				slot_count = 0,
			}
		end
	end,
	---Removes an inventory from the network.
	---@param self cctsl.ItemNetwork
	---@param inventory_name string name of the peripheral to stop tracking
	untrack_inventory = function(self, inventory_name)
		self.tracked_inventories[inventory_name] = nil
	end,
	---Removes multiple inventories from the network at once.
	---@param self cctsl.ItemNetwork
	---@param inventory_names string[] names of peripherals to stop tracking
	untrack_inventories = function(self, inventory_names)
		for _, inv_name in next, inventory_names do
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
	---@param inventory_names string[]
	sync_inventories = function(self, inventory_names)
		local sync_tasks = {}

		for _, name in next, inventory_names do
			local inventory = self.tracked_inventories[name]

			if inventory == nil then
				error(UNKNOWN_INVENTORY:format(name))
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
			table.insert(sorted_output, { name = name, count = count })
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
	---@param filter cctsl.types.item_filter function to determine what items are yielded
	---@return fun(): string?, number?, cc.basic_item_stack_details?
	iterate_all_items = function(self, filter)
		local previous_inventory = nil
		local previous_slot = nil

		return function()
			for inv_name, inv in next, self.tracked_inventories, previous_inventory do
				for slot, item in next, inv.items, previous_slot do
					previous_slot = slot

					if filter(item, inv_name, slot) then
						return inv_name, slot, item
					end
				end

				-- advancing to next inventory
				previous_inventory = inv_name
				previous_slot = nil -- reset slot
			end

			return nil, nil, nil
		end
	end,
	---Returns an iterator for reach occurance of an item in an inventory.
	---@param self cctsl.ItemNetwork
	---@param inventory_name string
	---@param filter cctsl.types.item_filter
	---@return fun(): number?, cc.basic_item_stack_details?
	iterate_inventory_items = function(self, inventory_name, filter)
		local inventory = self.tracked_inventories[inventory_name]
		local previous_slot = nil

		return function()
			for slot, item in next, inventory.items, previous_slot do
				previous_slot = slot

				if filter(item, inventory.name, slot) then
					return slot, item
				end
			end

			return nil, nil
		end
	end,
}
local METATABLE = { __index = CLASS }

---Constructs a new `ItemNetwork`, optionally with some initial inventories.
---@param initial_inventories? string[]
---@return cctsl.ItemNetwork
local function ItemNetwork(initial_inventories)
	local new_storagesystem = setmetatable({
		cached_batch_handle = make_batch_handle(),
		tracked_inventories = {},
	}, METATABLE)

	if initial_inventories ~= nil then
		new_storagesystem:track_inventories(initial_inventories)
	end

	return new_storagesystem
end

return ItemNetwork
