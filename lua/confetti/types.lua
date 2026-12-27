---@meta

---@class GuiHighlight More info with 'help: highlight', 'help: highlight-args'
---@field guifg string|nil Text color (eg. "white", "#a89984" )
---@field guibg string|nil Background color (eg. "black", "#d79921" )
---@field altfont boolean|nil Tui highlight arg
---@field bold boolean|nil  Tui highlight arg
---@field inverse boolean|nil Flips bg & fg colors
---@field italic boolean|nil  Tui highlight arg
---@field nocombine boolean|nil  Tui highlight arg
---@field standout boolean|nil  Tui highlight arg
---@field strikethrough boolean|nil  Tui highlight arg
---@field undercurl boolean|nil  Tui highlight arg
---@field underdashed boolean|nil  Tui highlight arg
---@field underdotted boolean|nil  Tui highlight arg
---@field underdouble boolean|nil  Tui highlight arg
---@field underline boolean|nil  Tui highlight arg

---@class Job A highlight that can be applied again (eg. after the text changed)
---@field fcn function what to call
---@field args any[] arguments for `fcn`

---@alias hl_group string Named highlight group
