---@class cctsl.types.FluidTank
---@field name string
---@field remote cc.peripheral.fluid_storage
---@field fluids cc.types.fluid_tank_details[]

local UNKNOWN_TANK = 'Unable to find tank "%s", is it being tacked?'

local comparators = require("comparators")
local default_fluid_comparator = comparators.quantity_descending

local network_interface = require("network_interface")
local get_tank = network_interface.get_tank

---@class cctsl.FluidNetwork
---@field tracked_tanks table<string, cctsl.types.FluidTank>
local CLASS = {
	--------- TRACKING METHODS ---------

	---Adds a tank into the network.
	---@param self cctsl.FluidNetwork
	---@param tank_name string
	track_tank = function(self, tank_name)
		self.tracked_tanks[tank_name] = {
			name = tank_name,
			remote = get_tank(tank_name),
			fluids = {},
		}
	end,
	---Adds multiple tanks to the network at once.
	---@param self cctsl.FluidNetwork
	---@param tank_names string[]
	track_tanks = function(self, tank_names)
		for _, tank_name in next, tank_names do
			self.tracked_tanks[tank_name] = {
				name = tank_name,
				remote = get_tank(tank_name),
				fluids = {},
			}
		end
	end,
	---Removes a tank from the network.
	---@param self cctsl.FluidNetwork
	---@param tank_name string
	untrack_tank = function(self, tank_name)
		self.tracked_tanks[tank_name] = nil
	end,
	---Removes multiple tanks from the network at once.
	---@param self cctsl.FluidNetwork
	---@param tank_names string[]
	untrack_tanks = function(self, tank_names)
		for _, tank_name in next, tank_names do
			self.tracked_tanks[tank_name] = nil
		end
	end,
	---Returns an array of all tanks currently being tracked by the network.
	---@param self cctsl.FluidNetwork
	---@return cctsl.types.FluidTank[] tanks
	get_tanks = function(self)
		local tanks = {}

		for _, tank in next, self.tracked_tanks do
			table.insert(tanks, tank)
		end

		return tanks
	end,

	---Syncs all tanks connected to the network.
	---@param self cctsl.FluidNetwork
	sync_all = function(self)
		local sync_tasks = {}

		for _, tank in next, self.tracked_tanks do
			table.insert(sync_tasks, function()
				tank.fluids = tank.remote.tanks()
			end)
		end

		parallel.waitForAll(unpack(sync_tasks))
	end,
	---Syncs only the specified inventories all at once.
	---@param self cctsl.FluidNetwork
	---@param tank_names string[]
	sync_tanks = function(self, tank_names)
		local sync_tasks = {}

		for _, name in next, tank_names do
			local tank = self.tracked_tanks[name]

			if tank == nil then
				error(UNKNOWN_TANK:format(name))
			end

			table.insert(sync_tasks, function()
				tank.fluids = tank.remote.tanks()
			end)
		end

		parallel.waitForAll(unpack(sync_tasks))
	end,
	---Syncs the specified tank.
	---@param self cctsl.FluidNetwork
	---@param tank_name string
	sync_tank = function(self, tank_name)
		local tank = self.tracked_tanks[tank_name]

		if tank == nil then
			error(UNKNOWN_TANK:format(tank_name), 2)
		end

		tank.fluids = tank.remote.tanks()
	end,

	--------- QUERYING METHODS ---------

	---Returns a table of every fluid in the network and it's network amount, optionally with a filter.
	---@param self cctsl.FluidNetwork
	---@param filter cctsl.types.fluid_filter?
	---@return table<string, number> network_fluids
	get_fluid_counts = function(self, filter)
		local output = {}

		for tank_name, tank in next, self.tracked_tanks do
			for _, fluid in next, tank.fluids do
				if filter == nil or filter(fluid, tank_name) then
					local name = fluid.name
					local amount = fluid.amount

					output[name] = (output[name] or 0) + amount
				end
			end
		end

		return output
	end,
	---Returns a _sorted_ array of all the fluids in the network, optionally with a filter.
	---@param self cctsl.FluidNetwork
	---@param filter cctsl.types.fluid_filter?
	---@param comparator cctsl.types.comparator?
	get_fluid_counts_sorted = function(self, filter, comparator)
		local sorted_output = {}

		for name, quantity in next, self:get_fluid_counts(filter) do
			table.insert(sorted_output, { name = name, quantity = quantity })
		end

		table.sort(sorted_output, comparator or default_fluid_comparator)

		return sorted_output
	end,
	---Returns an iterator for each occurnace of a fluid in the network.
	---@param self cctsl.FluidNetwork
	---@param filter cctsl.types.fluid_filter
	---@return fun(): string?, cc.types.fluid_tank_details?, number?
	iterate_all_fluids = function(self, filter)
		local cur_tank = nil
		local cur_fluid = nil

		return function()
			for tank_name, tank in next, self.tracked_tanks, cur_tank do
				for subtank_slot, fluid in next, tank.fluids, cur_fluid do
					cur_fluid = subtank_slot

					if filter(fluid, tank_name) then
						return tank_name, fluid, subtank_slot
					end
				end

				cur_tank = tank_name
				cur_fluid = nil
			end

			return nil, nil, nil
		end
	end,
	---Returns an iterator for each occurance of a fluid in a tank.
	---@param self cctsl.FluidNetwork
	---@param tank_name string
	---@param filter cctsl.types.fluid_filter
	---@return fun(): cc.types.fluid_tank_details?, number?
	iterate_tank_fluids = function(self, tank_name, filter)
		local tank = self.tracked_tanks[tank_name]
		local previous_subtank_slot = nil

		return function()
			for subtank_slot, fluid in next, tank.fluids, previous_subtank_slot do
				previous_subtank_slot = subtank_slot

				if filter(fluid, tank_name) then
					return fluid, subtank_slot
				end
			end

			return nil, nil
		end
	end,
}
local METATABLE = { __index = CLASS }

---Constructs a new FluidNetwork, optionally with some initial tanks.
---@param initial_tanks string[]?
---@return cctsl.FluidNetwork
local function FluidNetwork(initial_tanks)
	local new_fluidnetwork = setmetatable({
		tracked_tanks = {},
	}, METATABLE)

	if initial_tanks ~= nil then
		new_fluidnetwork:track_tanks(initial_tanks)
	end

	return new_fluidnetwork
end

return FluidNetwork
