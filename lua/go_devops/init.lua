-- Go and DevOps workflow on top of this config's LSP/completion setup.
--
-- Keymap groups:
--   <leader>t  Go (run, test, build, vet, lint, imports)
--   <leader>d  Docker / compose
--   <leader>k  Kubernetes
--   <leader>o  Terraform / Helm / Ansible
--   <leader>D  Debug (nvim-dap, see lua/config/dap.lua)
local run = require("go_devops.run")

local M = {}

local function map(lhs, rhs, desc)
  vim.keymap.set("n", lhs, rhs, { silent = true, desc = desc })
end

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

  -- Go
  map("<leader>tr", run.go_run_package, "Go: run package")
  map("<leader>tf", run.go_run_file, "Go: run current file")
  map("<leader>tt", run.go_test_package, "Go: test package")
  map("<leader>tT", run.go_test_all, "Go: test all packages")
  map("<leader>tn", run.go_test_func, "Go: test function under cursor")
  map("<leader>tc", run.go_test_coverage, "Go: test with coverage")
  map("<leader>tb", run.go_build, "Go: build all packages")
  map("<leader>tv", run.go_vet, "Go: vet all packages")
  map("<leader>tl", run.go_lint, "Go: run golangci-lint")
  map("<leader>to", run.go_organize_imports, "Go: organize imports")
  map("<leader>tm", run.go_mod_tidy, "Go: go mod tidy")

  -- Docker
  map("<leader>db", run.docker_build, "Docker: build image")
  map("<leader>du", run.compose_up, "Docker: compose up -d")
  map("<leader>dD", run.compose_down, "Docker: compose down")
  map("<leader>dl", run.compose_logs, "Docker: compose logs -f")
  map("<leader>ds", run.compose_ps, "Docker: compose ps")
  map("<leader>dr", run.compose_restart, "Docker: compose restart")
  map("<leader>dx", run.compose_exec, "Docker: compose exec shell")

  -- Kubernetes
  map("<leader>ka", run.k8s_apply, "K8s: apply current file")
  map("<leader>kd", run.k8s_diff, "K8s: diff current file")
  map("<leader>kD", run.k8s_delete, "K8s: delete current file")
  map("<leader>kg", run.k8s_get, "K8s: get current file")
  map("<leader>ke", run.k8s_describe, "K8s: describe current file")
  map("<leader>kl", run.k8s_logs, "K8s: logs -f pod")
  map("<leader>kx", run.k8s_exec, "K8s: exec shell in pod")
  map("<leader>kv", run.k8s_events, "K8s: recent events")

  -- Terraform / Helm / Ansible
  map("<leader>oi", run.tf_init, "Terraform: init")
  map("<leader>op", run.tf_plan, "Terraform: plan")
  map("<leader>oa", run.tf_apply, "Terraform: apply")
  map("<leader>ov", run.tf_validate, "Terraform: validate")
  map("<leader>of", run.tf_fmt, "Terraform: fmt")
  map("<leader>oh", run.helm_lint, "Helm: lint chart")
  map("<leader>ot", run.helm_template, "Helm: template chart")
  map("<leader>on", run.ansible_run, "Ansible: run current playbook")
  map("<leader>ol", run.ansible_lint, "Ansible: lint current playbook")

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
