-- Go and DevOps workflow on top of this config's LSP/completion setup.
--
-- Keymap groups:
--   <leader>D  Debug (nvim-dap, see lua/config/dap.lua)
--
-- Go / Docker / Kubernetes / Terraform / Helm / Ansible actions are exposed
-- through the generic action menu in lang_actions.lua.
local run = require("go_devops.run")

local M = {}

local function format_with_lsp(server)
  local clients = vim.lsp.get_clients { bufnr = 0, name = server }
  if #clients == 0 then
    return false
  end

  vim.lsp.buf.format {
    async = false,
    filter = function(client)
      return client.name == server
    end,
  }
  return true
end

M.format_terraform = function()
  if not format_with_lsp("terraformls") then
    if run.has("terraform") then
      run.filter_buffer { "terraform", "fmt", "-" }
    else
      vim.notify("[go-devops] terraform not found in PATH", vim.log.levels.WARN)
    end
  end
  vim.cmd("silent! update")
end

M.format_shell = function()
  if run.has("shfmt") then
    run.filter_buffer { "shfmt" }
  else
    vim.notify("[go-devops] shfmt not found in PATH", vim.log.levels.WARN)
  end
  vim.cmd("silent! update")
end

M.setup = function()
  -- Let the YAML parser handle Neovim's compound filetypes (ansible, compose, etc.).
  for _, filetype in ipairs {
    "yaml.ansible",
    "yaml.docker-compose",
    "yaml.gitlab",
    "yaml.helm-values",
  } do
    vim.treesitter.language.register("yaml", filetype)
  end

  -- Formatting for files that do not go through the Go ftplugin.
  local ft_group = vim.api.nvim_create_augroup("go_devops_ft", { clear = true })

  -- Helm detection needs to look for Chart.yaml, which a filename pattern cannot do.
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
    group = ft_group,
    pattern = { "*.yaml", "*.yml", "*.tpl" },
    callback = function(event)
      local name = vim.api.nvim_buf_get_name(event.buf)
      local chart = run.chart_root(event.buf)
      if name == "" or not chart then
        return
      end

      local relative = name:sub(#chart + 2)
      if relative:match("^templates/") then
        vim.bo[event.buf].filetype = "helm"
      elseif relative:match("^values%.yml$") or relative:match("^values%.yaml$") then
        vim.bo[event.buf].filetype = "yaml.helm-values"
      end
    end,
  })

  vim.api.nvim_create_autocmd("FileType", {
    group = ft_group,
    pattern = { "terraform", "terraform-vars", "hcl" },
    callback = function(event)
      vim.keymap.set("n", "<space>f", M.format_terraform, {
        buffer = event.buf,
        silent = true,
        desc = "format file",
      })
    end,
  })

  vim.api.nvim_create_autocmd("FileType", {
    group = ft_group,
    pattern = { "sh", "bash", "zsh" },
    callback = function(event)
      vim.keymap.set("n", "<space>f", M.format_shell, {
        buffer = event.buf,
        silent = true,
        desc = "format file",
      })
    end,
  })

  -- User commands forward extra arguments to the underlying CLI.
  local function define(name, fn, opts)
    vim.api.nvim_create_user_command(name, fn, opts)
  end

  define("GoRun", function(context)
    local args = context.args ~= "" and context.args or "."
    run.term("go run " .. args, { cwd = run.buf_dir() })
  end, { nargs = "*", desc = "go run (default: current package)" })

  define("GoTest", function(context)
    local args = context.args ~= "" and context.args or "."
    run.qf("go test " .. args, { cwd = run.buf_dir(), title = "go test " .. args })
  end, { nargs = "*", desc = "go test (default: current package)" })

  define("GoBuild", function(context)
    local args = context.args ~= "" and context.args or "./..."
    run.qf("go build " .. args, { cwd = run.root(), title = "go build " .. args })
  end, { nargs = "*", desc = "go build (default: ./...)" })

  define("GoVet", function(context)
    local args = context.args ~= "" and context.args or "./..."
    run.qf("go vet " .. args, { cwd = run.root(), title = "go vet " .. args })
  end, { nargs = "*", desc = "go vet (default: ./...)" })

  define("GoLint", function(context)
    local args = context.args
    run.qf("golangci-lint run " .. args, { cwd = run.root(), title = "golangci-lint run" })
  end, { nargs = "*", desc = "golangci-lint run" })

  define("Docker", function(context)
    run.term("docker " .. context.args, { cwd = run.root() })
  end, { nargs = "*", desc = "docker <args>" })

  define("Compose", function(context)
    run.term("docker compose " .. context.args, { cwd = run.root() })
  end, { nargs = "*", desc = "docker compose <args>" })

  define("Kubectl", function(context)
    run.term("kubectl " .. context.args, { cwd = run.root() })
  end, { nargs = "*", desc = "kubectl <args>" })

  define("Terraform", function(context)
    run.term("terraform " .. context.args, { cwd = run.tf_root() })
  end, { nargs = "*", desc = "terraform <args>" })

  define("Helm", function(context)
    run.term("helm " .. context.args, { cwd = run.chart_root() or run.root() })
  end, { nargs = "*", desc = "helm <args>" })

  define("Ansible", function(context)
    run.term("ansible-playbook " .. context.args, { cwd = run.root() })
  end, { nargs = "*", desc = "ansible-playbook <args>" })

  define("AnsibleLint", function(context)
    run.qf("ansible-lint " .. context.args, { cwd = run.root(), title = "ansible-lint" })
  end, { nargs = "*", desc = "ansible-lint <args>" })
end

return M
