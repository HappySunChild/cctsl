assert(
	peripheral.find("modem"),
	"No modem connected to computer! cctsl requires a wired modem to connect to external inventories!"
)

local LIB_PATH = select(2, ...)
local LIB_DIR = fs.getDir(LIB_PATH)

local PATH_FORMAT = "~;/~/?.lua;/~/?/init.lua;"
local ORIGINAL_PATH = package.path

package.path = string.gsub(PATH_FORMAT, "~", LIB_DIR) .. ORIGINAL_PATH

local network_interface = require("networking.interface")
local batching = require("batching")

local cctsl = {
	LOCAL_NETWORK_NAME = network_interface.LOCAL_NETWORK_NAME,

	make_autocrafter = require("autocrafting.autocrafter"),

	make_item_network = require("networking.item_network"),
	make_fluid_network = require("networking.fluid_network"),

	make_batch_handle = batching.make_batch_handle,
	batch = batching.batch,

	push_items = network_interface.push_items,
	pull_items = network_interface.pull_items,
	get_size = network_interface.get_size,
	get_items = network_interface.get_items,

	push_fluid = network_interface.push_fluid,
	pull_fluid = network_interface.pull_fluid,
	get_fluid_tanks = network_interface.get_fluid_tanks,

	filters = require("filters"),
	comparators = require("comparators"),
}

package.path = ORIGINAL_PATH

return cctsl
