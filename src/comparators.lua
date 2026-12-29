---@class cctsl.types.compare_object
---@field name string
---@field quantity number

---@alias cctsl.types.comparator fun(a: cctsl.types.compare_object, b: cctsl.types.compare_object): boolean

local function quantity_ascending(a, b) ---@type cctsl.types.comparator
	return a.quantity < b.quantity
end
local function quantity_descending(a, b) ---@type cctsl.types.comparator
	return a.quantity > b.quantity
end

local function alphabetical_ascending(a, b) ---@type cctsl.types.comparator
	return a.name < b.name
end
local function alphabetical_descending(a, b) ---@type cctsl.types.comparator
	return a.name > b.name
end

return {
	quantity_ascending = quantity_ascending,
	quantity_descending = quantity_descending,

	alphabetical_ascending = alphabetical_ascending,
	alphabetical_descending = alphabetical_descending,
}
