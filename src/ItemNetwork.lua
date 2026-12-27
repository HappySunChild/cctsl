---@alias cctsl.types.ItemFilter fun(item: cc.types.items.BasicItemStackDetails, inv_name: string, slot: number): boolean
---@alias cctsl.types.ItemSorter fun(a: cc.types.items.BasicItemStackDetails, b: cc.types.items.BasicItemStackDetails): boolean

---@class cctsl.types.Inventory
---@field name string
---@field remote cc.peripheral.Inventory
---@field items cc.types.items.BasicItemStackDetails[]
---@field slot_count integer

local UNKNOWN_INVENTORY = 'Unable to find inventory "%s", is it being tracked?'
local UNKNOWN_PERIPHERAL = 'Unable to find peripheral "%s"'
local INVALID_INVENTORY = 'Peripheral "%s" is not a valid inventory!'

local internal_get_inventory ---@type fun(inv_name: string): cc.peripheral.Inventory

if turtle ~= nil then
	local LOCAL_NETWORK_NAME = assert(peripheral.find("modem")).getNameLocal()

	---@type cc.peripheral.Inventory
	local TURTLE_COMPAT = {
		---@return table<integer, cc.types.items.BasicItemStackDetails?>
		list = function()
			local items = {}

			for slot = 1, 16 do
				items[slot] = turtle.getItemDetail(slot)
			end

			return items
		end,
		---@return integer
		size = function()
			return 16
		end,
		---@param slot integer
		---@return integer
		getItemLimit = function(slot)
			return turtle.getItemSpace(slot) + turtle.getItemCount(slot)
		end,
		getItemDetail = turtle.getItemDetail,
	}

	internal_get_inventory = function(inv_name)
		if inv_name == LOCAL_NETWORK_NAME then
			return TURTLE_COMPAT
		end

		local wrapped_inv = peripheral.wrap(inv_name)

		if wrapped_inv == nil then
			error(UNKNOWN_PERIPHERAL:format(inv_name), 2)
		elseif wrapped_inv.list == nil or wrapped_inv.size == nil then
			error(INVALID_INVENTORY:format(inv_name), 2)
		end

		return wrapped_inv
	end
else
	internal_get_inventory = function(inv_name)
		local wrapped_inv = peripheral.wrap(inv_name)

		if wrapped_inv == nil then
			error(UNKNOWN_PERIPHERAL:format(inv_name), 2)
		elseif wrapped_inv.list == nil or wrapped_inv.size == nil then
			error(INVALID_INVENTORY:format(inv_name), 2)
		end

		return wrapped_inv
	end
end

---@type cctsl.types.ItemSorter
local function default_item_sort(a, b)
	return a.count > b.count
end

---An object that tracks inventories and handles inventory syncing, item logistics and querying.
---@class cctsl.ItemNetwork
---@field tracked_inventories table<string, cctsl.types.Inventory>
local CLASS = {
	---Adds an inventory into the network.
	---@param self cctsl.ItemNetwork
	---@param inv_name string name of the peripheral to track
	add_inventory = function(self, inv_name)
		self.tracked_inventories[inv_name] = {
			name = inv_name,
			remote = internal_get_inventory(inv_name),
			items = {},
			slot_count = 0,
		}
	end,
	---Adds multiple inventories to the network at once.
	---@param self cctsl.ItemNetwork
	---@param inv_names string[] names of peripherals to track
	---@see cctsl.ItemNetwork.add_inventory
	add_inventories = function(self, inv_names)
		for _, inv_name in next, inv_names do
			self.tracked_inventories[inv_name] = {
				name = inv_name,
				remote = internal_get_inventory(inv_name),
				items = {},
				slot_count = 0,
			}
		end
	end,
	---Removes an inventory from the network.
	---@param self cctsl.ItemNetwork
	---@param inv_name string name of the peripheral to stop tracking
	remove_inventory = function(self, inv_name)
		self.tracked_inventories[inv_name] = nil
	end,
	---Removes multiple inventories from the network at once.
	---@param self cctsl.ItemNetwork
	---@param inv_names string[] names of peripherals to stop tracking
	remove_inventories = function(self, inv_names)
		for _, inv_name in next, inv_names do
			self.tracked_inventories[inv_name] = nil
		end
	end,
	---Returns an array of all the inventories currently being tracked by the network.
	---@param self cctsl.ItemNetwork
	---@return cctsl.types.Inventory[] inventories
	get_inventories = function(self)
		local inventories = {}

		for _, inv in next, self.tracked_inventories do
			table.insert(inventories, inv)
		end

		return inventories
	end,

	--------- SYNCING METHODS ---------

	---Syncs all inventories being tracked by the network all at once.
	---
	---Use [`resync_these`](lua://cctsl.ItemNetwork.resync_these) to sync a set of inventories.<br/>
	---Use [`resync_single`](lua://cctsl.ItemNetwork.resync_single) to sync on inventory.
	---@param self cctsl.ItemNetwork
	resync_all = function(self)
		local tasks = {}

		for _, inventory in next, self.tracked_inventories do
			local remote = inventory.remote

			table.insert(tasks, function()
				inventory.items = remote.list()
			end)
			table.insert(tasks, function()
				inventory.slot_count = remote.size()
			end)
		end

		parallel.waitForAll(table.unpack(tasks))
	end,
	---Syncs only the specified inventories all at once.
	---
	---Use [`resync_all`](lua://cctsl.ItemNetwork.resync_all) to sync all tracked inventories.<br/>
	---Use [`resync_single`](lua://cctsl.ItemNetwork.resync_single) to sync one inventory.
	---@param self cctsl.ItemNetwork
	---@param inv_names string[]
	resync_these = function(self, inv_names)
		local tasks = {}

		for _, name in next, inv_names do
			local inv = self.tracked_inventories[name]

			if inv == nil then
				error(UNKNOWN_INVENTORY:format(name))
			end

			local remote = inv.remote

			table.insert(tasks, function()
				inv.items = remote.list()
			end)
			table.insert(tasks, function()
				inv.slot_count = remote.size()
			end)
		end

		parallel.waitForAll(table.unpack(tasks))
	end,
	---Syncs the specified inventory.
	---@param self cctsl.ItemNetwork
	---@param inv_name string
	resync_single = function(self, inv_name)
		local inv = self.tracked_inventories[inv_name]

		if inv == nil then
			error(UNKNOWN_INVENTORY:format(inv_name), 2)
		end

		local remote = inv.remote
		inv.items = remote.list()
		inv.slot_count = remote.size()
	end,

	--------- QUERYING METHODS ---------

	---Returns the total size (slots) of the network.
	---@param self cctsl.ItemNetwork
	---@return integer total_size
	get_network_size = function(self)
		local size = 0

		for _, inventory in next, self.tracked_inventories do
			size = size + inventory.slot_count
		end

		return size
	end,
	---Returns a table of every item in the network and it's network count.
	---@param self cctsl.ItemNetwork
	---@return table<string, integer> network_items
	get_network_items = function(self)
		local output = {}

		for _, inventory in next, self.tracked_inventories do
			for _, item in next, inventory.items do
				local name = item.name
				local count = item.count

				output[name] = (output[name] or 0) + count
			end
		end

		return output
	end,
	---Returns a _sorted_ array of all the items in the network.
	---
	---You can specify your own sorter callback.
	---@param self cctsl.ItemNetwork
	---@param sorter? cctsl.types.ItemSorter function to determine sort order
	---@return cc.types.items.BasicItemStackDetails[]
	get_network_items_sorted = function(self, sorter)
		local sorted_output = {}

		for name, count in next, self:get_network_items() do
			table.insert(sorted_output, {
				name = name,
				count = count,
			})
		end

		table.sort(sorted_output, sorter or default_item_sort)

		return sorted_output
	end,
	---Returns an iterator for each occurance of an item in the network.
	---
	---## Example
	---```lua
	----- using a custom filter
	---for inv, slot, item in net:iter_items(function(item) return item.name == "minecraft:torch" end) do
	---	print(inv, slot, item.count)
	---end
	----- using a provided filter constructor
	---for inv, slot, item in net:iter_items(filters.with_name("minecraft:torch")) do
	---	print(inv, slot, item.count)
	---end
	---```
	---@param self cctsl.ItemNetwork
	---@param filter cctsl.types.ItemFilter function to determine what items are yielded
	---@return fun(): string?, integer?, cc.types.items.BasicItemStackDetails?
	iter_items = function(self, filter)
		local cur_inv = nil
		local cur_slot = nil

		return function()
			for inv_name, inv in next, self.tracked_inventories, cur_inv do
				for slot, item in next, inv.items, cur_slot do
					cur_slot = slot

					if filter(item, inv_name, slot) then
						return inv_name, slot, item
					end
				end

				-- advancing to next inventory
				cur_inv = inv_name
				cur_slot = nil -- reset slot
			end

			return nil, nil, nil
		end
	end,

	--------- LOGISTICS METHODS ---------

	---Pulls items from one inventory into another.
	---@param self cctsl.ItemNetwork
	---@param inv_from string name of inventory to pull from
	---@param slot_from integer slot index to pull from
	---@param inv_to string name of inventory to pull to
	---@param slot_to? integer slot index to pull to
	---@param count? integer number of items to push
	---@return integer transferred
	pull_from_to = function(self, inv_from, slot_from, inv_to, slot_to, count)
		local to_inventory = self.tracked_inventories[inv_to] ---@type cctsl.types.Inventory?

		if to_inventory == nil then
			error(UNKNOWN_INVENTORY:format(inv_to), 2)
		end

		return to_inventory.remote.pullItems(inv_from, slot_from, count, slot_to)
	end,
	---Pushs items from one inventory into another.
	---@param self cctsl.ItemNetwork
	---@param inv_from string name of inventory to push from
	---@param slot_from integer slot index to push from
	---@param inv_to string name of inventory to push to
	---@param slot_to? integer slot index to push to
	---@param count? integer number of items to push
	---@return integer transferred
	push_from_to = function(self, inv_from, slot_from, inv_to, slot_to, count)
		local from_inventory = self.tracked_inventories[inv_from] ---@type cctsl.types.Inventory?

		if from_inventory == nil then
			error(UNKNOWN_INVENTORY:format(inv_from), 2)
		end

		return from_inventory.remote.pushItems(inv_to, slot_from, count, slot_to)
	end,
	---Imports an item stack into the network from an external inventory, at the specified slot.
	---@param self cctsl.ItemNetwork
	---@param inv_from string name of external inventory to pull from
	---@param slot_from integer slot index of item stack to pull
	---@param count? integer number of items to pull from the item stack
	---@return integer total_transferred
	import_from_slot = function(self, inv_from, slot_from, count)
		local current_inv = next(self.tracked_inventories)

		-- this would mean that our network had zero inventories in it, i guess it's technically correct
		-- though i feel like this should throw an error
		if current_inv == nil then
			return 0
		end

		local total_transferred = 0

		while true do
			local remaining = count ~= nil and count - total_transferred or nil
			local transferred = self:pull_from_to(inv_from, slot_from, current_inv, nil, remaining)

			total_transferred = total_transferred + transferred

			if count ~= nil and total_transferred >= count then
				break
			end

			if transferred == 0 then -- cycle to next inventory, current inventory might be full
				current_inv = next(self.tracked_inventories, current_inv)

				-- ran out of inventories in the network, abort import
				if current_inv == nil then
					break
				end
			elseif count == nil then
				break
			end
		end

		return total_transferred
	end,
	---Imports all items into the network from an external inventory that pass the specified filter.
	---@param self cctsl.ItemNetwork
	---@param inv_from string name of external inventory to import from
	---@param filter cctsl.types.ItemFilter function to determine what items are imported
	---@param count number? number of items to pull from the inventory
	---@return integer total_transferred
	import_from = function(self, inv_from, filter, count)
		local total_transferred = 0

		local external_inv = internal_get_inventory(inv_from)

		for slot, item in next, external_inv.list() do
			if filter(item, inv_from, slot) then
				local remaining = count ~= nil and count - total_transferred or item.count
				local transferred = self:import_from_slot(inv_from, slot, math.min(remaining, item.count))

				total_transferred = total_transferred + transferred
			end
		end

		return total_transferred
	end,
	---Exports the specified item from the system into an external inventory.
	---@param self cctsl.ItemNetwork
	---@param inv_to string name of external inventory to export to
	---@param filter cctsl.types.ItemFilter function to determine what items are exported
	---@param slot_to? integer slot index of item stack to export to
	---@param count? integer number of items to export from the network
	---@return integer total_transferred
	export_to = function(self, inv_to, filter, slot_to, count)
		local total_transferred = 0

		for inv, slot in self:iter_items(filter) do
			local remaining = count ~= nil and count - total_transferred or nil
			local transferred = self:push_from_to(inv, slot, inv_to, slot_to, remaining)

			total_transferred = total_transferred + transferred

			if count == nil or total_transferred >= count then
				break
			end
		end

		return total_transferred
	end,
}
local METATABLE = { __index = CLASS }

---@param initial_inventories? string[]
---@return cctsl.ItemNetwork
local function ItemNetwork(initial_inventories)
	local new_storagesystem = setmetatable({
		tracked_inventories = {},
	}, METATABLE)

	if initial_inventories ~= nil then
		new_storagesystem:add_inventories(initial_inventories)
	end

	return new_storagesystem
end

return ItemNetwork
