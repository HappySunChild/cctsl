---@class cctsl.types.batch_result
---@field type string
---@field value any?
---@field metadata any?

---@class cctsl.types.item_move_metadata
---@field from_inventory string
---@field from_slot number
---@field to_inventory string
---@field to_slot number?
---@field amount number?

-- there is a hardcoded limit of 256 events that can be active at any point.
-- any events queued after reaching the limit will simply be dropped, with no way to detect it.
-- chunking is used to try to avoid hitting this limit. (bad things occur when you do!)
local DISPATCH_CHUNK_SIZE = 236

local network_interface = require("network_interface")
local pull_items, push_items, get_size, get_items, get_item_detail =
	network_interface.pull_items,
	network_interface.push_items,
	network_interface.get_size,
	network_interface.get_items,
	network_interface.get_item_detail
local pull_fluid, push_fluid = network_interface.pull_fluid, network_interface.push_fluid

---@class cctsl.BatchHandle
---@field queue_size number
---@field queued_operations function[]
---@field operation_results cctsl.types.batch_result[]
local BATCHHANDLE_CLASS = {
	---Dispatches all queued operations.
	---
	---Returns a sparse array of batch results. It is recommended to iterate using `next, tab` or `pairs()`.
	---@param self cctsl.BatchHandle
	---@return cctsl.types.batch_result[]
	dispatch = function(self)
		self.operation_results = {}

		local queued_operations = self.queued_operations
		local queue_size = self.queue_size

		for chunk_index = 1, queue_size, DISPATCH_CHUNK_SIZE do
			parallel.waitForAll(
				unpack(queued_operations, chunk_index, math.min(chunk_index + DISPATCH_CHUNK_SIZE, queue_size))
			)
		end

		self.queued_operations = {}
		self.queue_size = 0

		return self.operation_results
	end,

	---Clears all currently queued operations without dispatching them.
	---@param self cctsl.BatchHandle
	clear = function(self)
		self.queued_operations = {}
		self.queue_size = 0
	end,

	---Returns the number of operations currently queued.
	---@param self cctsl.BatchHandle
	---@return integer
	get_operation_count = function(self)
		return self.queue_size
	end,

	---Queues a `custom` user-defined operation. These are most useful when you want to batch perform a very specific action.
	---
	---This operation does not contribute to the batch results array, but does still increment the index,
	---meaning they cause holes to appear. Be mindful of using `ipairs()`!
	---@param self cctsl.BatchHandle
	---@param fn function
	enqueue_custom = function(self, fn)
		self.queue_size = self.queue_size + 1

		local index = self.queue_size
		self.queued_operations[index] = fn
	end,

	--------- INVENTORY METHODS ---------

	---Queues a `pull-items` operation to pull items from one inventory to another.
	---
	---Returns the associated index of this operation within the batch results array.
	---@param self cctsl.BatchHandle
	---@param from_inventory string
	---@param from_slot number
	---@param to_inventory string
	---@param amount number?
	---@param to_slot number?
	---@return number batch_result_index
	pull_items = function(self, from_inventory, from_slot, to_inventory, amount, to_slot)
		self.queue_size = self.queue_size + 1

		local index = self.queue_size
		self.queued_operations[index] = function()
			self.operation_results[index] = {
				type = "pull-items",
				value = pull_items(from_inventory, from_slot, to_inventory, amount, to_slot),
				metadata = {
					from_inventory = from_slot,
					from_slot = from_slot,
					to_inventory = to_inventory,
					to_slot = to_slot,
					amount = amount,
				},
			}
		end

		return index
	end,

	---Queues a `push-items` operation to push items from one inventory to another.
	---
	---Returns the associated index of this operation within the batch results array.
	---@param from_inventory string
	---@param from_slot number
	---@param to_inventory string
	---@param amount number?
	---@param to_slot number?
	---@return number batch_result_index
	push_items = function(self, from_inventory, from_slot, to_inventory, amount, to_slot)
		self.queue_size = self.queue_size + 1

		local index = self.queue_size
		self.queued_operations[index] = function()
			self.operation_results[index] = {
				type = "push-items",
				value = push_items(from_inventory, from_slot, to_inventory, amount, to_slot),
				metadata = {
					from_inventory = from_slot,
					from_slot = from_slot,
					to_inventory = to_inventory,
					to_slot = to_slot,
					amount = amount,
				},
			}
		end

		return index
	end,

	---Queues a `get-size` operation to retrieve the size (slot count) of an inventory.
	---
	---Returns the associated index of this operation within the batch results array.
	---@param self cctsl.BatchHandle
	---@param inventory any
	---@return number batch_result_index
	get_size = function(self, inventory)
		self.queue_size = self.queue_size + 1

		local index = self.queue_size
		self.queued_operations[index] = function()
			self.operation_results[index] = {
				type = "get-size",
				value = get_size(inventory),
				metadata = { inventory = inventory },
			}
		end

		return index
	end,

	---Queues a `get-items` operation to retrieve the items of an inventory.
	---
	---Returns the associated index of this operation within the batch results array.
	---@param self cctsl.BatchHandle
	---@param inventory string
	---@return number batch_result_index
	get_items = function(self, inventory)
		self.queue_size = self.queue_size + 1

		local index = self.queue_size
		self.queued_operations[index] = function()
			self.operation_results[index] = {
				type = "get-items",
				value = get_items(inventory),
				metadata = { inventory = inventory },
			}
		end

		return index
	end,

	---Queues a `get-item-detail` operation to retrieve detailed information of an item at the specified inventory and slot.
	---
	---Returns the associated index of this operation within the batch results array.
	---@param self cctsl.BatchHandle
	---@param inventory string
	---@param slot number
	---@return number batch_result_index
	get_item_detail = function(self, inventory, slot)
		self.queue_size = self.queue_size + 1

		local index = self.queue_size
		self.queued_operations[index] = function()
			self.operation_results[index] = {
				type = "get-item-detail",
				value = get_item_detail(inventory, slot),
				metadata = { inventory = inventory, slot = slot },
			}
		end

		return index
	end,

	--------- TANK METHODS ---------

	---Queues a `pull-fluid` operation to pull fluids from one tank into another.
	---
	---Returns the associated index of this operation within the batch results array.
	---@param self cctsl.BatchHandle
	---@param from_tank string
	---@param to_tank string
	---@param amount number?
	---@param fluid_name string?
	---@return number batch_result_index
	pull_fluid = function(self, from_tank, to_tank, amount, fluid_name)
		self.queue_size = self.queue_size + 1

		local index = self.queue_size
		self.queued_operations[index] = function()
			self.operation_results[index] = {
				type = "pull-fluid",
				value = pull_fluid(from_tank, to_tank, amount, fluid_name),
				metadata = {
					from_tank = from_tank,
					to_tank = to_tank,
					amount = amount,
					fluid_name = fluid_name,
				},
			}
		end

		return index
	end,

	---Queues a `push-fluid` operation to push fluids from one tank into another.
	---
	---Returns the associated index of this operation within the batch results array.
	---@param self cctsl.BatchHandle
	---@param from_tank string
	---@param to_tank string
	---@param amount number?
	---@param fluid_name string?
	---@return number batch_result_index
	push_fluid = function(self, from_tank, to_tank, amount, fluid_name)
		self.queue_size = self.queue_size + 1

		local index = self.queue_size
		self.queued_operations[index] = function()
			self.operation_results[index] = {
				type = "push-fluid",
				value = push_fluid(from_tank, to_tank, amount, fluid_name),
				metadata = {
					from_tank = from_tank,
					to_tank = to_tank,
					amount = amount,
					fluid_name = fluid_name,
				},
			}
		end

		return index
	end,
}
local BATCHHANDLE_METATABLE = { __index = BATCHHANDLE_CLASS }

---@return cctsl.BatchHandle
local function make_batch_handle()
	local new_batchhandle = setmetatable({
		queued_operations = {},
		queue_size = 0,
	}, BATCHHANDLE_METATABLE)

	return new_batchhandle
end

---@param fn fun(handle: cctsl.BatchHandle, ...: any?)
---@param ... any?
---@return cctsl.types.batch_result[]
local function batch(fn, ...)
	local handle = make_batch_handle()

	fn(handle, ...)

	return handle:dispatch()
end

return {
	make_batch_handle = make_batch_handle,
	batch = batch,
}
