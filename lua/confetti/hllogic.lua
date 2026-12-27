local M = {}

local constants = require("confetti.constants")

--- Buffers that are visible in the current tabpage, each one listed once even
--- when it is open in several windows (otherwise it gets highlighted twice)
---@return number[] bufnrs
---@private
local visible_buffers = function()
  local bufnrs = {}
  local seen = {}

  for _, winid in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local bufnr = vim.api.nvim_win_get_buf(winid)
    -- Only highlight in normal buffers (skip special buffers)
    if not seen[bufnr] and vim.bo[bufnr].buftype == "" then
      seen[bufnr] = true
      table.insert(bufnrs, bufnr)
    end
  end

  return bufnrs
end

--- Default highlighting logic, should always work
--- Matches are found line by line, so a pattern never spans more than one line
---@param regexp string Regular expression for vim.fn.matchstrpos
---@param hl_group string
---@param bufnr number Buffer number to highlight in
---@return boolean matched
local hl_with_pattern_search_in_buffer = function(regexp, hl_group, bufnr)
  constants.log("Pattern: <" .. regexp .. ">")

  local matched = false
  -- Read the lines straight out of the buffer: no need to jump to its window
  -- and restore the cursor afterwards just to run a search
  for idx, line_txt in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    local offset = 0
    while offset ~= -1 do
      local _, start, final = unpack(vim.fn.matchstrpos(line_txt, regexp, offset))
      if start == -1 or final == -1 then
        break
      end
      vim.hl.range(bufnr, constants.ns_id, hl_group, { idx - 1, start }, { idx - 1, final }, {})
      -- A zero-width match highlights nothing, so it does not count
      matched = matched or final > start
      -- max() so that a zero-width match cannot spin here forever
      offset = math.max(final, start + 1)
    end
  end

  return matched
end

--- Wrapper that applies highlighting to all visible buffers
---@param regexp string Regular expression for vim.fn.matchstrpos
---@param hl_group string
---@return boolean matched
local hl_with_pattern_search = function(regexp, hl_group)
  local any_match = false

  for _, bufnr in ipairs(visible_buffers()) do
    local matched = hl_with_pattern_search_in_buffer(regexp, hl_group, bufnr)
    any_match = any_match or matched
  end

  return any_match
end

--- Visual selection
---@param hl_group hl_group
---@return Job|false|nil job `false` when the selection was rejected
M.visual_selection = function(hl_group)
  -- Characterwise, linewise or blockwise (CTRL-V) visual mode
  local mode = vim.api.nvim_get_mode().mode
  if mode ~= "v" and mode ~= "V" and mode ~= "\22" then
    -- Not in visual mode
    return nil
  end
  -- Get visual selection (see https://www.davekuhlman.org/nvim-lua-info-notes.html)
  -- CURRENT visual selection between v .
  -- Last visual selection is between < >
  -- getregion() orders the two positions itself and handles multibyte chars
  local lines = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), { type = mode })
  if #lines > 1 then
    -- Matching is done line by line, so a multi-line selection can never match
    vim.notify("Confetti: multi-line selections are not supported", vim.log.levels.WARN)
    return false
  end
  local text = table.concat(lines, "")
  if mode == "V" then
    -- A whole line: its indentation is not part of what was meant
    text = vim.trim(text)
  end
  if #text == 0 then
    return nil
  end
  constants.log("Visual selection: <" .. text .. ">")
  -- Match the selection literally: \V makes only backslash special, and \C
  -- keeps it case sensitive whatever 'ignorecase' says
  local regexp = "\\V\\C" .. vim.fn.escape(text, "\\")
  if hl_with_pattern_search(regexp, hl_group) then
    return { fcn = hl_with_pattern_search, args = { regexp, hl_group } }
  end
  return nil
end

--- default highlighting logic, should always work
--- TODO: try builtin.grep_string() Default result is current word
--- local current_word = require("telescope.builtin").grep_string()
---@param hl_group string
---@return Job?
M.cword = function(hl_group)
  ---@type string
  local current_word = vim.call("expand", "<cword>") ---@diagnostic disable-line: param-type-mismatch,assign-type-mismatch
  constants.log("Current word: <" .. current_word .. ">")
  if current_word == "" then
    return nil
  end
  -- Whole words only (\< \>), and \C keeps it case sensitive whatever
  -- 'ignorecase' says, like the treesitter path
  local regexp = "\\V\\C\\<" .. vim.fn.escape(current_word, "\\") .. "\\>"
  constants.log("regexp: <" .. regexp .. ">")
  if hl_with_pattern_search(regexp, hl_group) then
    return { fcn = hl_with_pattern_search, args = { regexp, hl_group } }
  end
  return nil
end

--- Highlight every node that looks like the one under the cursor, ie. same
--- node type *and* same text, in a single buffer
---@param node_type string Treesitter node type to match (eg. "identifier")
---@param node_text string Text a candidate node has to match exactly (no line breaks)
---@param hl_group string
---@param bufnr number Buffer number to highlight in
---@return boolean matched
local hl_with_treesitter_in_buffer = function(node_type, node_text, hl_group, bufnr)
  local ok, parser = pcall(vim.treesitter.get_parser, bufnr)
  if not ok or parser == nil then
    -- No parser for this buffer (no treesitter grammar, special buffer, ...)
    return false
  end

  -- Make sure every tree is up to date before asking it for nodes
  if not pcall(function()
    parser:parse()
  end) then
    return false
  end

  local matched = false
  -- Find the text first and only then ask treesitter what sits there: looking
  -- at every node of the tree instead is far too slow to repeat after each edit
  for idx, line_txt in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    local row, first, last = idx - 1, 0, nil
    while true do
      first, last = line_txt:find(node_text, first + 1, true)
      if not first then
        break
      end
      local range = { row, first - 1, row, last }
      -- ignore_injections = false: also look into injected languages (eg. lua inside markdown)
      local node = parser:named_node_for_range(range, { ignore_injections = false })
      -- A parent can cover exactly the same text, eg. a statement that is nothing but an identifier
      while node and vim.deep_equal({ node:range() }, range) do
        if node:type() == node_type then
          vim.hl.range(bufnr, constants.ns_id, hl_group, { row, first - 1 }, { row, last }, {})
          matched = true
          break
        end
        node = node:parent()
      end
    end
  end

  return matched
end

--- Wrapper that applies treesitter highlighting to all visible buffers
---@param node_type string Treesitter node type to match (eg. "identifier")
---@param node_text string Text a candidate node has to match exactly (no line breaks)
---@param hl_group string
---@return boolean matched
local hl_with_treesitter = function(node_type, node_text, hl_group)
  local any_success = false

  for _, bufnr in ipairs(visible_buffers()) do
    local success = hl_with_treesitter_in_buffer(node_type, node_text, hl_group, bufnr)
    any_success = any_success or success
  end

  return any_success
end

--[[
Function to bind
--]]
---@param hl_group string
---@return Job?
M.treesitter = function(hl_group)
  local ok, node = pcall(function()
    -- get_node() only sees parsed trees; parse in case nothing else has (e.g. no
    -- treesitter highlighting). Errors (no parser for this buffer) are caught by pcall.
    vim.treesitter.get_parser(0):parse()
    return vim.treesitter.get_node({})
  end)
  if not ok or node == nil then
    return nil
  end

  local got_text, node_text = pcall(vim.treesitter.get_node_text, node, 0)
  if not got_text or type(node_text) ~= "string" then
    return nil
  end

  -- Keep it to single symbols. On a blank line the node at the cursor can be a
  -- whole function body, and in prose (comments, markdown) it is the whole
  -- comment or paragraph: the word under the cursor is what was meant there
  -- shortcut: a one-word comment or paragraph still counts as a symbol, so it
  -- only matches other one-word ones; compare against <cword> if that hurts
  if node_text == "" or node_text:find("%s") then
    return nil
  end

  local node_type = node:type()
  constants.log("Treesitter node at cursor: <" .. node_text .. "> of type <" .. node_type .. ">")

  if hl_with_treesitter(node_type, node_text, hl_group) then
    return { fcn = hl_with_treesitter, args = { node_type, node_text, hl_group } }
  end
  return nil
end

return M
