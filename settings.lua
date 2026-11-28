data:extend({
  {
    -- Hard mode: alignment only counts the same kind of building above
    -- (an assembler above an assembler, a furnace above a furnace).
    type = "bool-setting",
    name = "wpr-alignment-matching",
    setting_type = "runtime-global",
    default_value = false,
    order = "a",
  },
})
