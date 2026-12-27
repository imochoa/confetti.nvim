local M = {}

--- Black or white, whichever is easier to read on the given background
---https://stackoverflow.com/questions/12043187/how-to-check-if-hex-color-is-too-black
---@param bg string Colour name or "#rrggbb"
---@return string fg
local readable_fg = function(bg)
  -- Resolves names ("navy") and hex strings alike; an unknown colour gives -1,
  -- which reads as white here and is rejected by nvim_set_hl right after
  local rgb = vim.api.nvim_get_color_by_name(bg)
  local r = bit.band(bit.rshift(rgb, 16), 255)
  local g = bit.band(bit.rshift(rgb, 8), 255)
  local b = bit.band(rgb, 255)
  return (r * 299 + g * 587 + b * 114) > 155000 and "#000000" or "#ffffff"
end

--- Given an array of highlights e.g. {{ guibg = "#cc241d" }, { guibg = "navy", bold = true }},
--- create new highlight groups for them and return their names
---@param highlights GuiHighlight[]
---@return string[] new_hl_groups
M.create_hl_groups = function(highlights)
  ---@type string[]
  local names = {}

  for i, c in ipairs(highlights) do
    -- Work on a copy: the default palettes are shared tables
    local opts = vim.deepcopy(c)
    opts.guibg, opts.guifg, opts.inverse = nil, nil, nil

    opts.bg = (c.guibg or "") ~= "" and c.guibg or "#ffff00" -- yellow
    opts.fg = (c.guifg or "") ~= "" and c.guifg or readable_fg(opts.bg)
    opts.reverse = c.inverse

    names[i] = "ConfettiHLGroup" .. i
    vim.api.nvim_set_hl(0, names[i], opts)
  end

  return names
end

--- Given a set of *hl_groups*, delete them
---@param hl_groups hl_group[]
---@return nil
M.remove_hl_groups = function(hl_groups)
  for _, hl_group in ipairs(hl_groups) do
    vim.cmd("highlight clear " .. hl_group)
  end
end

return M
