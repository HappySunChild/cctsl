---@class cctsl.types.pattern
---@field results table<string, number> dictionary of result items and their counts
---@field input_slots { [1]: number, [2]: string }[] slots to input items into
---@field output_slots number[] slots to periodically pull into the system
---@field poll_rate number how many times the processor checks the output per second
---@field label string display name of pattern

---Returns a dictionary of ingredients needed to produce a pattern.
---@param pattern cctsl.types.pattern
---@param iterations number
---@return table<string, number>
local function get_pattern_ingredients(pattern, iterations)
	local requirements = {}

	for _, ingredient in next, pattern.input_slots do
		local ingr_count, ingr_name = ingredient[1], ingredient[2]

		requirements[ingr_name] = (requirements[ingr_name] or 0) + (ingr_count * iterations)
	end

	return requirements
end

---@param pattern cctsl.types.pattern
---@return number total_count
local function get_pattern_output_count(pattern)
	local total_count = 0

	for _, count in next, pattern.results do
		total_count = total_count + count
	end

	return total_count
end

---Returns whether a pattern outputs the specified item.
---@param pattern cctsl.types.pattern
---@param item string
---@return boolean
local function has_item_result(pattern, item)
	return pattern.results[item] ~= nil
end

return {
	get_pattern_ingredients = get_pattern_ingredients,
	get_pattern_output_count = get_pattern_output_count,
	has_item_result = has_item_result,
}
