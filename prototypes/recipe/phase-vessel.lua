---------------------------------------------------------------------------
-- Phase vessel parts. Prototype: enabled from the start, no technologies yet.
---------------------------------------------------------------------------

local function recipe(name, time, ingredients, count)
  local list = {}
  for _, i in pairs(ingredients) do list[#list + 1] = { type = "item", name = i[1], amount = i[2] } end
  return {
    type = "recipe", name = name, enabled = true, energy_required = time,
    ingredients = list, results = { { type = "item", name = name, amount = count or 1 } },
  }
end

data:extend({
  recipe("wpr-hull-plating", 2, { { "steel-plate", 1 }, { "wpr-dusk-plate", 1 } }, 4),
  recipe("wpr-polychromatic-wall", 1, { { "stone-brick", 5 }, { "wpr-dusk-plate", 1 } }),
  recipe("wpr-harmonic-stabilizer", 10, { { "processing-unit", 10 }, { "wpr-dusk-plate", 20 }, { "wpr-duskdust", 20 } }),
  recipe("wpr-polychromatic-gate", 1, { { "wpr-polychromatic-wall", 1 }, { "steel-plate", 2 }, { "electronic-circuit", 2 } }),
  recipe("wpr-repair-tower", 10, { { "steel-plate", 10 }, { "advanced-circuit", 5 }, { "repair-pack", 10 }, { "wpr-dusk-frame", 2 } }),
  recipe("wpr-ship-console", 5, { { "advanced-circuit", 10 }, { "steel-plate", 5 } }),
  recipe("wpr-harmonic-anchor", 10, { { "steel-plate", 20 }, { "wpr-dusk-plate", 10 }, { "concrete", 20 } }),
})
