local dap = require("dap")
local dapui = require("dapui")

dapui.setup()

-- Go debugging through delve. Install it with:
--   go install github.com/go-delve/delve/cmd/dlv@latest
require("dap-go").setup()

dap.listeners.after.event_initialized["dapui"] = function()
  dapui.open()
end
dap.listeners.before.event_terminated["dapui"] = function()
  dapui.close()
end
dap.listeners.before.event_exited["dapui"] = function()
  dapui.close()
end

local function map(lhs, rhs, desc)
  vim.keymap.set("n", lhs, rhs, { silent = true, desc = desc })
end

map("<F5>", dap.continue, "Debug: continue")
map("<leader>Dc", dap.continue, "Debug: continue")
map("<leader>Db", dap.toggle_breakpoint, "Debug: toggle breakpoint")
map("<leader>DB", function()
  vim.ui.input({ prompt = "Breakpoint condition: " }, function(condition)
    if condition and condition ~= "" then
      dap.set_breakpoint(condition)
    end
  end)
end, "Debug: conditional breakpoint")
map("<leader>Di", dap.step_into, "Debug: step into")
map("<leader>Do", dap.step_over, "Debug: step over")
map("<leader>Dx", dap.step_out, "Debug: step out")
map("<leader>Dr", dap.restart, "Debug: restart")
map("<leader>Dt", dap.terminate, "Debug: terminate")
map("<leader>Dl", dap.run_last, "Debug: run last configuration")
map("<leader>De", function()
  dapui.eval(vim.fn.expand("<cexpr>"))
end, "Debug: evaluate expression")
map("<leader>Du", dapui.toggle, "Debug: toggle UI")
map("<leader>Dgt", function()
  require("dap-go").debug_test()
end, "Debug: Go test under cursor")
map("<leader>Dgl", function()
  require("dap-go").debug_last_test()
end, "Debug: last Go test")
