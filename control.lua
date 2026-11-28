-- WePlay: Realms
-- Shadow realms beneath each world, natural rifts you can cross on foot, the
-- interstice you pass through on the way, and warpgates built at rifts.

local events = require("scripts.events")

require("scripts.realms")    -- realm surfaces, shadow terrain, ichor bubbles
require("scripts.rifts")     -- natural rifts, map markers, the "enter" prompt
require("scripts.transit")   -- crossing the interstice and its threats
require("scripts.gates")     -- warpgates at rifts, belt transfer
require("scripts.splitview") -- inset view of the paired realm
require("scripts.cells")     -- the shadow realm divided into cells, open or closed
require("scripts.astral")    -- the astral realm: floating islands over a starry void
require("scripts.anchors")   -- Realm Anchors hold cells open
require("scripts.storms")    -- energy storm fronts sweeping the shadow realm
require("scripts.stability") -- shadow crafting success: alignment and Stability Pylons
require("scripts.constellations") -- astral chords: x2 / x3 productivity and star lines
require("scripts.latent")    -- latent energy: open shadow cells power themselves
require("scripts.ether")     -- ether clouds (Duskglass) and Umbral Condensers
require("scripts.sieves")    -- Star Sieves hang off astral islands and catch Starseed
require("scripts.pylons")    -- pylon coverage overlay while placing or hovering one
require("scripts.vessels")   -- phase vessels: ships that cross between realms
require("scripts.repair")    -- Repair Towers mend the ship they stand on
require("scripts.turret_swap") -- the interstice cuts laser turrets' range
require("scripts.realm_map") -- full-screen map of the realms, players and vessels

events.register()
