---@alias cctsl.types.item_filter fun(item: cc.basic_item_stack_details, inventory: string, slot: number): boolean
---@alias cctsl.types.detailed_item_filter fun(item: cc.item_stack_details, inventory: string, slot: number): boolean
---@alias cctsl.types.fluid_filter fun(fluid: cc.types.fluid_tank_details, tank_name: string): boolean
---@alias cctsl.types.general_filter fun(item_or_fluid: { name: string }): boolean

---Creates a new filter that only accepts items/fluids that match any of the given subfilters.
---@param ... fun(...: any): boolean
---@return fun(...: any): boolean
local function any(...)
	local subfilters = { ... }

	return function(...)
		for i, subfilter in ipairs(subfilters) do
			if subfilter(...) then
				return true
			end
		end

		return false
	end
end

---Creates a new filter that only accepts items/fluids that match all of the given subfilters.
---@param ... fun(...: any): boolean
---@return fun(...: any): boolean
local function all(...)
	local subfilters = { ... }

	return function(...)
		for i, subfilter in ipairs(subfilters) do
			if not subfilter(...) then
				return false
			end
		end

		return true
	end
end

---Creates a new filter that only accepts items/fluids that do not match the given subfilter.
---@param filter fun(...: any): boolean
---@return fun(...: any): boolean
local function inverse(filter)
	return function(...)
		return not filter(...)
	end
end

---Creates a general filter that only accepts items/fluids with the specified name.
---@param target_name string
---@return cctsl.types.general_filter
local function with_name(target_name)
	return function(thing)
		return thing.name == target_name
	end
end

---Creates a general filter that only accepts item/fluids from the specified mod.
---@param mod_id string
---@return cctsl.types.general_filter
local function from_mod(mod_id)
	return function(thing)
		return string.match(thing.name, "([^:]+):") == mod_id
	end
end

---Creates an item filter that only accepts item stacks with the specified tag.
---@param target_tag string
---@return cctsl.types.detailed_item_filter
local function with_tag(target_tag)
	return function(item)
		return item.tags ~= nil and item.tags[target_tag] == true
	end
end

return {
	any = any,
	all = all,
	inverse = inverse,

	with_name = with_name,
	from_mod = from_mod,

	with_tag = with_tag,
}
