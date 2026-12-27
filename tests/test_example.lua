local expect, eq = MiniTest.expect, MiniTest.expect.equality

-- Create (but not start) child Neovim object
local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "-u", "scripts/init.lua" })
      child.lua([[M = require('confetti')]])
    end,
    post_once = child.stop,
  },
})

-- Test setup functionality
T["setup"] = MiniTest.new_set()

T["setup"]["works without config"] = function()
  -- Should not error when called without arguments
  child.lua([[M.setup()]])
  -- Check that usable_hl_groups were created
  local result = child.lua_get([[vim.fn.hlexists('ConfettiHLGroup1')]])
  eq(result, 1) -- highlight group should exist
end

T["setup"]["creates default highlight groups"] = function()
  child.lua([[M.setup()]])
  -- Check that multiple highlight groups were created
  local count = 0
  for i = 1, 20 do
    local exists = child.lua_get(string.format([[vim.fn.hlexists('ConfettiHLGroup%d')]], i))
    if exists == 1 then
      count = count + 1
    end
  end
  expect.no_equality(count, 0) -- At least some groups should exist
end

T["setup"]["accepts custom colors"] = function()
  child.lua([[
    M.setup({
      colors = {
        { guifg = "black", guibg = "red" },
        { guifg = "white", guibg = "blue" }
      }
    })
  ]])
  -- Should create 2 highlight groups
  local exists1 = child.lua_get([[vim.fn.hlexists('ConfettiHLGroup1')]])
  local exists2 = child.lua_get([[vim.fn.hlexists('ConfettiHLGroup2')]])
  eq(exists1, 1)
  eq(exists2, 1)
end

T["setup"]["can be re-run with fewer colors"] = function()
  child.lua([[
    M.setup()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'a test'})
    vim.api.nvim_win_set_cursor(0, {1, 2})
    for _ = 1, 5 do M.highlight_at_cursor() end
    M.setup({ colors = { { guibg = '#ff0000' }, { guibg = '#00ff00' } } })
    M.clear_highlights()
    M.highlight_at_cursor()
  ]])
  eq(
    child.lua_get(
      [[vim.api.nvim_buf_get_extmarks(0, require('confetti.constants').ns_id, 0, -1, {details = true})[1][4].hl_group]]
    ),
    "ConfettiHLGroup1"
  )
end

T["setup"]["switches default palette on ColorScheme"] = function()
  child.lua([[
    vim.o.background = 'dark'
    M.setup({})
    vim.o.background = 'light'
    vim.cmd('doautocmd ColorScheme')
  ]])
  local light_bg = child.lua_get([[require('confetti.constants').light_theme_colors[1].guibg]])
  eq(child.lua_get([[string.format('#%06x', vim.api.nvim_get_hl(0, { name = 'ConfettiHLGroup1' }).bg)]]), light_bg)
end

T["setup"]["reuses highlight groups defined after require"] = function()
  child.lua([[
    vim.api.nvim_set_hl(0, 'MyLateGroup', { bg = '#123456' })
    M.setup({ reused_hlgroups = { 'MyLateGroup' } })
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'a test'})
    vim.api.nvim_win_set_cursor(0, {1, 2})
    M.highlight_at_cursor()
  ]])
  eq(
    child.lua_get(
      [[vim.api.nvim_buf_get_extmarks(0, require('confetti.constants').ns_id, 0, -1, {details = true})[1][4].hl_group]]
    ),
    "MyLateGroup"
  )
end

-- Test highlight_at_cursor functionality
T["highlight_at_cursor"] = MiniTest.new_set()

T["highlight_at_cursor"]["runs without error on word"] = function()
  child.lua([[
    M.setup()
    -- Create a buffer with some text
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'test word test', 'another test line'})
    vim.api.nvim_win_set_cursor(0, {1, 0})
  ]])

  -- Should not error
  child.lua([[M.highlight_at_cursor()]])
  -- If we got here, no error occurred
  eq(1, 1)
end

T["highlight_at_cursor"]["highlights cword"] = function()
  child.lua([[
    M.setup()
    -- Create a buffer with repeated word
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'test word test', 'test again'})
    vim.api.nvim_win_set_cursor(0, {1, 0}) -- cursor on 'test'
    M.highlight_at_cursor()
  ]])

  -- Check that highlights were added
  child.lua([[
    _G.ns_id = require('confetti.constants').ns_id
    _G.marks = vim.api.nvim_buf_get_extmarks(0, _G.ns_id, 0, -1, {})
  ]])
  local mark_count = child.lua_get([[#_G.marks]])
  expect.no_equality(mark_count, 0) -- Should have highlights
end

T["highlight_at_cursor"]["matches a visual selection literally"] = function()
  child.lua([=[
    M.setup()
    vim.keymap.set('v', '<F2>', function() M.highlight_at_cursor() end)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'a.b axb a.b'})
    vim.api.nvim_win_set_cursor(0, {1, 0})
    vim.api.nvim_feedkeys(vim.keycode('vll<F2><Esc>'), 'x', false)
    local ns_id = require('confetti.constants').ns_id
    local seen = {}
    for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns_id, 0, -1, {})) do
      seen[m[3]] = true
    end
    _G.cols = vim.tbl_keys(seen)
    table.sort(_G.cols)
  ]=])
  -- 'a.b' at columns 0 and 8, but not 'axb' at column 4
  eq(child.lua_get([[_G.cols]]), { 0, 8 })
end

T["highlight_at_cursor"]["highlights cword at column 0 on every line"] = function()
  child.lua([[
    M.setup()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'foo bar', 'a foo', 'foo'})
    vim.api.nvim_win_set_cursor(0, {1, 0})
    require('confetti.hllogic').cword('ConfettiHLGroup1')
    local ns_id = require('confetti.constants').ns_id
    _G.positions = {}
    for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns_id, 0, -1, {})) do
      table.insert(_G.positions, { m[2], m[3] })
    end
  ]])
  eq(child.lua_get([[_G.positions]]), { { 0, 0 }, { 1, 2 }, { 2, 0 } })
end

-- Test clear_highlights functionality
T["clear_highlights"] = MiniTest.new_set()

T["clear_highlights"]["clears highlights"] = function()
  child.lua([[
    M.setup()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'test word test', 'another line'})
    vim.api.nvim_win_set_cursor(0, {1, 0})
    M.highlight_at_cursor()
  ]])

  -- Now clear
  child.lua([[M.clear_highlights()]])

  -- Check that highlights were removed
  child.lua([[
    _G.ns_id = require('confetti.constants').ns_id
    _G.marks = vim.api.nvim_buf_get_extmarks(0, _G.ns_id, 0, -1, {})
  ]])
  local mark_count = child.lua_get([[#_G.marks]])
  eq(mark_count, 0)
end

-- Test module structure
T["module structure"] = MiniTest.new_set()

T["module structure"]["exports setup function"] = function()
  local has_setup = child.lua_get([[type(M.setup)]])
  eq(has_setup, "function")
end

T["module structure"]["exports highlight_at_cursor function"] = function()
  local has_fn = child.lua_get([[type(M.highlight_at_cursor)]])
  eq(has_fn, "function")
end

T["module structure"]["exports clear_highlights function"] = function()
  local has_fn = child.lua_get([[type(M.clear_highlights)]])
  eq(has_fn, "function")
end

T["module structure"]["exports reload function"] = function()
  local has_fn = child.lua_get([[type(M.reload)]])
  eq(has_fn, "function")
end

-- Test utility functions
T["utils module"] = MiniTest.new_set()

T["utils module"]["can be required"] = function()
  child.lua([[_G.utils = require('confetti.utils')]])
  local can_require = child.lua_get([[_G.utils ~= nil]])
  eq(can_require, true)
end

T["utils module"]["create_hl_groups function exists"] = function()
  child.lua([[_G.utils = require('confetti.utils')]])
  local has_fn = child.lua_get([[type(_G.utils.create_hl_groups)]])
  eq(has_fn, "function")
end

T["utils module"]["create_hl_groups creates groups"] = function()
  child.lua([[
    _G.utils = require('confetti.utils')
    _G.groups = _G.utils.create_hl_groups({{ guifg = "black", guibg = "red" }})
  ]])
  local group_count = child.lua_get([[#_G.groups]])
  local exists = child.lua_get([[vim.fn.hlexists(_G.groups[1])]])
  expect.no_equality(group_count, 0) -- Should have groups
  eq(exists, 1)
end

-- Test constants module
T["constants module"] = MiniTest.new_set()

T["constants module"]["has namespace id"] = function()
  child.lua([[_G.constants = require('confetti.constants')]])
  local has_ns = child.lua_get([[type(_G.constants.ns_id)]])
  eq(has_ns, "number")
end

T["constants module"]["has default colors for dark and light themes"] = function()
  child.lua([[_G.constants = require('confetti.constants')]])
  -- Dark theme colors
  local has_dark = child.lua_get([[type(_G.constants.dark_theme_colors)]])
  local dark_count = child.lua_get([[#_G.constants.dark_theme_colors]])
  eq(has_dark, "table")
  expect.no_equality(dark_count, 0)
  -- Light theme colors
  local has_light = child.lua_get([[type(_G.constants.light_theme_colors)]])
  local light_count = child.lua_get([[#_G.constants.light_theme_colors]])
  eq(has_light, "table")
  expect.no_equality(light_count, 0)
  -- get_default_colors() returns a table
  local has_fn = child.lua_get([[type(_G.constants.get_default_colors)]])
  eq(has_fn, "function")
  local default_count = child.lua_get([[#_G.constants.get_default_colors()]])
  expect.no_equality(default_count, 0)
end

-- Test hllogic module
T["hllogic module"] = MiniTest.new_set()

T["hllogic module"]["cword function exists"] = function()
  child.lua([[_G.hllogic = require('confetti.hllogic')]])
  local has_fn = child.lua_get([[type(_G.hllogic.cword)]])
  eq(has_fn, "function")
end

T["hllogic module"]["treesitter function exists"] = function()
  child.lua([[_G.hllogic = require('confetti.hllogic')]])
  local has_fn = child.lua_get([[type(_G.hllogic.treesitter)]])
  eq(has_fn, "function")
end

T["hllogic module"]["visual_selection function exists"] = function()
  child.lua([[_G.hllogic = require('confetti.hllogic')]])
  local has_fn = child.lua_get([[type(_G.hllogic.visual_selection)]])
  eq(has_fn, "function")
end

-- Test treesitter with Lua code
T["treesitter functionality"] = MiniTest.new_set()

T["treesitter functionality"]["highlights matching identifiers only"] = function()
  child.lua([=[
    M.setup()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'local foo = 1', 'print(foo)', '-- foo'})
    vim.bo.filetype = 'lua'
    vim.api.nvim_win_set_cursor(0, {1, 7}) -- cursor on 'foo'
    _G.job = require('confetti.hllogic').treesitter('ConfettiHLGroup1')
    local ns_id = require('confetti.constants').ns_id
    _G.positions = {}
    for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns_id, 0, -1, {})) do
      table.insert(_G.positions, { m[2], m[3] })
    end
  ]=])
  eq(child.lua_get([[_G.job ~= nil]]), true)
  -- Both identifiers, but not the word inside the comment
  eq(child.lua_get([[_G.positions]]), { { 0, 6 }, { 1, 6 } })
end

T["treesitter functionality"]["handles lua file with function keyword"] = function()
  child.lua([[
    M.setup()
    -- Create a Lua buffer with 'function' keyword
    vim.api.nvim_buf_set_option(0, 'filetype', 'lua')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {
      'local function test()',
      '  return true',
      'end'
    })
    vim.api.nvim_win_set_cursor(0, {1, 15}) -- cursor on 'test'
    _G.test_result = pcall(M.highlight_at_cursor)
  ]])

  -- Should not error with special keyword
  local ok = child.lua_get([[_G.test_result]])
  eq(ok, true)
end

T["treesitter functionality"]["handles identifiers with special chars in context"] = function()
  child.lua([[
    M.setup()
    vim.api.nvim_buf_set_option(0, 'filetype', 'lua')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {
      'local value = "quoted string"',
      'local value = 123'
    })
    vim.api.nvim_win_set_cursor(0, {1, 6}) -- cursor on 'value'
    _G.test_result = pcall(M.highlight_at_cursor)
  ]])

  local ok = child.lua_get([[_G.test_result]])
  eq(ok, true)
end

T["treesitter functionality"]["handles code with parentheses"] = function()
  child.lua([[
    M.setup()
    vim.api.nvim_buf_set_option(0, 'filetype', 'lua')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {
      'print("hello")',
      'print(123)'
    })
    vim.api.nvim_win_set_cursor(0, {1, 0}) -- cursor on 'print'
    _G.test_result = pcall(M.highlight_at_cursor)
  ]])

  local ok = child.lua_get([[_G.test_result]])
  eq(ok, true)
end

T["treesitter functionality"]["gracefully fails without treesitter parser"] = function()
  child.lua([[
    M.setup()
    -- Use a filetype that likely doesn't have a parser
    vim.api.nvim_buf_set_option(0, 'filetype', 'unknownfiletype999')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'test word test'})
    vim.api.nvim_win_set_cursor(0, {1, 0})
    _G.test_result = pcall(M.highlight_at_cursor)
  ]])

  -- Should not crash, just fall back to cword
  local ok = child.lua_get([[_G.test_result]])
  eq(ok, true)
end

-- Test edge cases
T["edge cases"] = MiniTest.new_set()

T["edge cases"]["handles empty buffer"] = function()
  child.lua([[
    M.setup()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {})
    vim.api.nvim_win_set_cursor(0, {1, 0})
    _G.test_result = pcall(function() M.highlight_at_cursor() end)
  ]])

  -- Should not crash
  local ok = child.lua_get([[_G.test_result]])
  eq(ok, true)
end

T["edge cases"]["handles single line buffer"] = function()
  child.lua([[
    M.setup()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'single'})
    vim.api.nvim_win_set_cursor(0, {1, 0})
  ]])

  -- Should not crash
  child.lua([[M.highlight_at_cursor()]])
  eq(1, 1)
end

T["edge cases"]["handles buffer with no word under cursor"] = function()
  child.lua([[
    M.setup()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'   ', 'spaces only'})
    vim.api.nvim_win_set_cursor(0, {1, 0})
    _G.test_result = pcall(function() M.highlight_at_cursor() end)
  ]])

  -- Should not crash even if no word
  local ok = child.lua_get([[_G.test_result]])
  eq(ok, true)
end

T["edge cases"]["handles last line highlighting"] = function()
  child.lua([[
    M.setup()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {'first', 'last'})
    vim.api.nvim_win_set_cursor(0, {2, 0}) -- cursor on last line
    _G.test_result = pcall(M.highlight_at_cursor)
  ]])

  -- Should not crash (this was the original bug)
  local ok = child.lua_get([[_G.test_result]])
  eq(ok, true)
end

-- Test new highlight display functions
T["highlight display"] = MiniTest.new_set()

T["highlight display"]["show_highlights runs without error"] = function()
  child.lua([[
    M.setup()
    _G.test_result = pcall(M.show_highlights)
  ]])

  local ok = child.lua_get([[_G.test_result]])
  eq(ok, true)
end

T["highlight display"]["test_highlights creates buffer"] = function()
  child.lua([[
    M.setup()
    local buf_before = vim.api.nvim_get_current_buf()
    M.test_highlights()
    local buf_after = vim.api.nvim_get_current_buf()
    _G.created_new_buffer = buf_before ~= buf_after
  ]])

  -- Should have created a new buffer
  local created = child.lua_get([[_G.created_new_buffer]])
  eq(created, true)
end

T["highlight display"]["test_highlights buffer is read-only"] = function()
  child.lua([[
    M.setup()
    M.test_highlights()
    _G.is_modifiable = vim.api.nvim_buf_get_option(0, 'modifiable')
  ]])

  local modifiable = child.lua_get([[_G.is_modifiable]])
  eq(modifiable, false)
end

T["highlight display"]["test_highlights buffer has content"] = function()
  child.lua([[
    M.setup()
    M.test_highlights()
    _G.line_count = vim.api.nvim_buf_line_count(0)
  ]])

  -- Should have multiple lines (header + groups + footer)
  local line_count = child.lua_get([[_G.line_count]])
  expect.no_equality(line_count, 0)
end

-- Test that the treesitter path really applies highlights to similar nodes
T["treesitter matching"] = MiniTest.new_set()

--- Highlight at cursor in a freshly parsed lua buffer and report the extmarks
local setup_lua_buffer = [[
  local lines, cursor = ...
  M.setup({ log_level = vim.log.levels.OFF })
  vim.bo.filetype = 'lua'
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.treesitter.get_parser(0, 'lua'):parse()
  vim.api.nvim_win_set_cursor(0, cursor)
  M.highlight_at_cursor()
  local ns_id = require('confetti.constants').ns_id
  local texts = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns_id, 0, -1, { details = true })) do
    local row, col, details = mark[2], mark[3], mark[4]
    local line = vim.api.nvim_buf_get_lines(0, row, row + 1, false)[1] or ''
    table.insert(texts, line:sub(col + 1, details.end_col))
  end
  return texts
]]

T["treesitter matching"]["highlights every occurrence of the identifier at the cursor"] = function()
  local texts = child.lua(setup_lua_buffer, {
    { "local test = 1", "local other = 2", "print(test, test, other)" },
    { 1, 6 },
  })

  eq(texts, { "test", "test", "test" })
end

T["treesitter matching"]["skips occurrences that are not the same node type"] = function()
  -- The 'test' inside the comment is not an identifier, so treesitter must
  -- leave it alone (this is what sets it apart from the cword fallback)
  local texts = child.lua(setup_lua_buffer, {
    { "local test = 1", "-- test in a comment", "print(test)" },
    { 1, 6 },
  })

  eq(texts, { "test", "test" })
end

T["treesitter matching"]["matches node types other than identifiers"] = function()
  -- 'hello' also exists as an identifier here, which the cword fallback would
  -- happily match too
  local texts = child.lua(setup_lua_buffer, {
    { "local hello = 1", 'local a = "hello"', 'local b = "hello"' },
    { 2, 12 },
  })

  eq(texts, { "hello", "hello" })
end

T["treesitter matching"]["falls back to cword on a blank line"] = function()
  -- The node at the cursor is the whole chunk there: highlighting every
  -- similar one would paint the entire buffer
  local job = child.lua([[
    M.setup({ log_level = vim.log.levels.OFF })
    vim.bo.filetype = 'lua'
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'local x = 1', '', 'local y = 2' })
    vim.treesitter.get_parser(0, 'lua'):parse()
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    return require('confetti.hllogic').treesitter('ConfettiHLGroup1')
  ]])

  eq(job, vim.NIL)
end

-- Test the regex fallback used when treesitter has nothing to offer
T["cword matching"] = MiniTest.new_set()

--- Highlight the word under the cursor and report the resulting extmarks
local run_cword = [[
  local lines, cursor = ...
  M.setup({ log_level = vim.log.levels.OFF })
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, cursor)
  require('confetti.hllogic').cword('ConfettiHLGroup1')
  local ns_id = require('confetti.constants').ns_id
  local marks = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns_id, 0, -1, { details = true })) do
    table.insert(marks, { mark[2], mark[3], mark[4].end_col })
  end
  return marks
]]

T["cword matching"]["highlights each occurrence exactly once"] = function()
  local marks = child.lua(run_cword, {
    { "local test = 1", "local other = 2", "print(test, test, other)" },
    { 3, 6 },
  })

  eq(marks, { { 0, 6, 10 }, { 2, 6, 10 }, { 2, 12, 16 } })
end

T["cword matching"]["does not highlight a buffer twice when it is split"] = function()
  local marks = child.lua([[
    M.setup({ log_level = vim.log.levels.OFF })
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'local test = 1', 'print(test)' })
    vim.cmd('split')
    vim.api.nvim_win_set_cursor(0, { 1, 6 })
    require('confetti.hllogic').cword('ConfettiHLGroup1')
    local ns_id = require('confetti.constants').ns_id
    local marks = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns_id, 0, -1, { details = true })) do
      table.insert(marks, { mark[2], mark[3], mark[4].end_col })
    end
    return marks
  ]])

  eq(marks, { { 0, 6, 10 }, { 1, 6, 10 } })
end

T["cword matching"]["leaves the cursor where it was"] = function()
  local cursor = child.lua([[
    M.setup({ log_level = vim.log.levels.OFF })
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'local test = 1', 'print(test, test)' })
    vim.api.nvim_win_set_cursor(0, { 2, 12 })
    require('confetti.hllogic').cword('ConfettiHLGroup1')
    return vim.api.nvim_win_get_cursor(0)
  ]])

  eq(cursor, { 2, 12 })
end

return T
