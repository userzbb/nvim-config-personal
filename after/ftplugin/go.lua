local run = require("go_devops.run")
local opt = vim.opt

-- General tab settings
opt.tabstop = 4 -- Number of visual spaces per TAB
opt.softtabstop = 4 -- Number of spaces in tab when editing
opt.shiftwidth = 4 -- Number of spaces to use for autoindent
opt.expandtab = false -- Go uses tabs for indentation

-- Add/remove imports and format the file. goimports runs first, then gopls'
-- gofumpt formatting, so gofumpt's stricter rules win.
local function update_imports()
  local file = vim.api.nvim_buf_get_name(0)
  if file == "" or not run.has("goimports") then
    return
  end

  -- goimports resolves imports from the file on disk.
  vim.cmd("silent! write")

  local result = vim
    .system({ "goimports", file }, {
      text = true,
      cwd = vim.fs.dirname(file),
    })
    :wait()
  if result.code ~= 0 then
    vim.notify("[go-devops] goimports failed: " .. (result.stderr or ""), vim.log.levels.WARN)
    return
  end
  if not result.stdout or result.stdout == "" then
    return
  end

  local lines = vim.split(result.stdout, "\n", { plain = true })
  if lines[#lines] == "" then
    table.remove(lines)
  end
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
end

local function format_go()
  local file = vim.api.nvim_buf_get_name(0)
  if file == "" then
    vim.notify("[go-devops] save the buffer before formatting", vim.log.levels.WARN)
    return
  end

  update_imports()

  if #vim.lsp.get_clients { bufnr = 0, name = "gopls" } > 0 then
    vim.lsp.buf.format {
      async = false,
      filter = function(client)
        return client.name == "gopls"
      end,
    }
  else
    -- gopls is not attached: fall back to an external formatter.
    local formatter = nil
    if run.has("gofumpt") then
      formatter = "gofumpt"
    elseif run.has("gofmt") then
      formatter = "gofmt"
    end

    if formatter then
      run.filter_buffer { formatter }
    else
      vim.notify("[go-devops] gopls/gofumpt/gofmt not available", vim.log.levels.WARN)
    end
  end

  vim.cmd("silent! update")
end

vim.keymap.set("n", "<Space>f", format_go, {
  desc = "format file",
  buffer = true,
  silent = true,
})

vim.keymap.set("n", "<F9>", run.go_run_file, {
  desc = "run current file",
  buffer = true,
  silent = true,
})
