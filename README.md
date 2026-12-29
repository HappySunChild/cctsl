<img src="./gh-assets/logo-dark.png#gh-dark-mode-only" alt="cctsl">
<img src="./gh-assets/logo-light.png#gh-light-mode-only" alt="cctsl">

`cctsl` (CC:Tweaked Storage Library) is a library for [CC:Tweaked](https://tweaked.cc/) that attempts to simplify managing inventories and autocrafting.

This library was originally for my [okstorage](https://github.com/HappySunChild/okstorage) program, but I've decided to rip out the actual library part and make it it's own project (though development will still be pretty interlinked).

> [!NOTE]
> All inventory peripherals must be connected via `Wired Modems` and `Networking Cables`, using `Ender Modems` does not work!

> [!WARNING] 
> Adjacent peripherals (peripherals connected to / placed next to a `Computer` without a modem) are _**NOT**_ valid peripherals that can be used in a network. Your networks must entirely consist of peripherals connected by Wired Modems.

## Example Usage

Here's a small example of using the `ItemNetwork` object to iterate over every instance of `"minecraft:charcoal"` in some chests.
```lua
local cctsl = require("cctsl")
local filters = cctsl.filters

local network = cctsl.ItemNetwork({ "minecraft:chest_11", "minecraft:chest_12", "minecraft:chest_13" })
network:sync_all()

for inv, slot, item in network:iter_items(filters.with_name("minecraft:charcoal")) do
	print(inv, slot, item.count)
end

```