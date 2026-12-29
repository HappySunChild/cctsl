local UNKNOWN_PERIPHERAL = 'Unable to find peripheral "%s"'
local INVALID_INVENTORY = 'Peripheral "%s" is not a valid inventory!'
local INVALID_TANK = 'Peripheral "%s" is not a valid tank!'

local LOCAL_NETWORK_NAME = assert(peripheral.find("modem")).getNameLocal()

-------- INVENTORY METHODS --------

---Pushes items from an inventory to another.
---
---This functions returns the number of items transferred.
---@param from_inventory string
---@param from_slot number
---@param to_inventory string
---@param amount number?
---@param to_slot number?
---@return number transfer_count
local function push_items(from_inventory, from_slot, to_inventory, amount, to_slot)
	return peripheral.call(from_inventory, "pushItems", to_inventory, from_slot, amount, to_slot)
end

---Pulls items from an inventory into another.
---
---This functions returns the number of items transferred.
---@param from_inventory string
---@param from_slot number
---@param to_inventory string
---@param amount number?
---@param to_slot number?
---@return number transfer_count
local function pull_items(from_inventory, from_slot, to_inventory, amount, to_slot)
	return peripheral.call(to_inventory, "pullItems", from_inventory, from_slot, amount, to_slot)
end

---Retrieves the size (slot count) of an inventory.
---@param inventory string
---@return number slot_count
local function get_size(inventory)
	return peripheral.call(inventory, "size")
end

---Retrieves the items of an inventory.
---@param inventory string
---@return cc.basic_item_stack_details[]
local function get_items(inventory)
	return peripheral.call(inventory, "list")
end

---Retrieves detailed information about the item in the specified inventory and slot.
---@param inventory string
---@param slot number
---@return cc.item_stack_details
local function get_item_detail(inventory, slot)
	return peripheral.call(inventory, "getItemDetail", slot)
end

local get_inventory ---@type fun(inv_name: string): cc.peripheral.inventory

if turtle ~= nil then
	---@type cc.peripheral.inventory
	local TURTLE_COMPAT = {
		---@return table<number, cc.basic_item_stack_details?>
		list = function()
			local items = {}

			for slot = 1, 16 do
				items[slot] = turtle.getItemDetail(slot)
			end

			return items
		end,
		---@return number
		size = function()
			return 16
		end,
		---@param slot number
		---@return number
		getItemLimit = function(slot)
			return turtle.getItemSpace(slot) + turtle.getItemCount(slot)
		end,
		getItemDetail = turtle.getItemDetail,
	}

	get_inventory = function(inv_name)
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
	get_inventory = function(inv_name)
		local wrapped_inv = peripheral.wrap(inv_name)

		if wrapped_inv == nil then
			error(UNKNOWN_PERIPHERAL:format(inv_name), 2)
		elseif wrapped_inv.list == nil or wrapped_inv.size == nil then
			error(INVALID_INVENTORY:format(inv_name), 2)
		end

		return wrapped_inv
	end
end

-------- TANK METHODS --------

---Pushes fluids from one tank into another.
---@param from_tank string
---@param to_tank string
---@param amount number?
---@param fluid_name string?
---@return number transfer_amount
local function push_fluid(from_tank, to_tank, amount, fluid_name)
	return peripheral.call(from_tank, "pushFluid", to_tank, amount, fluid_name)
end

---Pulls fluids from one tank into another.
---@param from_tank string
---@param to_tank string
---@param amount number?
---@param fluid_name string?
---@return number transfer_amount
local function pull_fluid(from_tank, to_tank, amount, fluid_name)
	return peripheral.call(to_tank, "pullFluid", from_tank, amount, fluid_name)
end

---Gets all fluid tanks within a tank.
---@param tank string
---@return cc.types.fluid_tank_details[]
local function get_fluid_tanks(tank)
	return peripheral.call(tank, "tanks")
end

---@param tank_name string
---@return cc.peripheral.fluid_storage
local function get_tank(tank_name)
	local tank = peripheral.wrap(tank_name)

	if tank == nil then
		error(UNKNOWN_PERIPHERAL:format(tank_name), 2)
	end

	if tank.tanks == nil then
		error(INVALID_TANK:format(tank_name), 2)
	end

	return tank
end

return {
	LOCAL_NETWORK_NAME = LOCAL_NETWORK_NAME,

	push_fluid = push_fluid,
	pull_fluid = pull_fluid,
	get_fluid_tanks = get_fluid_tanks,
	get_tank = get_tank,

	push_items = push_items,
	pull_items = pull_items,
	get_size = get_size,
	get_items = get_items,
	get_item_detail = get_item_detail,
	get_inventory = get_inventory,
}
