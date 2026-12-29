---@alias cctsl.types.item_filter fun(item: cc.basic_item_stack_details, inv_name: string, slot: number): boolean
---@alias cctsl.types.fluid_filter fun(fluid: cc.types.fluid_tank_details, tank_name: string): boolean
---@alias cctsl.types.general_filter fun(item_or_fluid: { name: string }): boolean

---@type cctsl.types.general_filter
---An item filter that accepts any item stack.
local function any()
	return true
end

---Creates an item filter that only accepts item stacks with the specified name.
---@param target_name string
---@return cctsl.types.general_filter
local function with_name(target_name)
	return function(thing)
		return thing.name == target_name
	end
end

---Creates an item filter that only accepts item stacks from the specified mod.
---@param mod_id string
---@return cctsl.types.general_filter
local function from_mod(mod_id)
	return function(thing)
		return string.match(thing.name, "([^:]+):") == mod_id
	end
end

return {
	any = any,
	with_name = with_name,
	from_mod = from_mod,
}
