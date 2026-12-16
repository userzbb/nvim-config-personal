-- Generic action menu for the current filetype / context.
--
-- Pressing M.keymap shows only the actions that apply to the current buffer:
-- language actions (Go, C/C++, Python, Lua, shell) plus filetype/context
-- actions (Kubernetes, Helm, Terraform, Ansible, Docker/Compose).
local M = {}

---@class LangAction
---@field label string
---@field run fun()

-- Change this to any unused leader mapping to move the action menu.
---@type string
M.keymap = "<leader>a"

---@type table<string, LangAction[]>
M.actions = {}

---@param filetypes string|string[]
---@param actions LangAction[]
function M.register(filetypes, actions)
  if type(filetypes) == "string" then
    filetypes = { filetypes }
  end
  for _, ft in ipairs(filetypes) do
    M.actions[ft] = M.actions[ft] or {}
    vim.list_extend(M.actions[ft], actions)
  end
end

local function notify(msg, level)
  vim.notify("[actions] " .. msg, level or vim.log.levels.INFO)
end

local function has_exe(name)
  return vim.fn.executable(name) == 1
end

local function current_file()
  local file = vim.api.nvim_buf_get_name(0)
  if file == "" then
    notify("Save the file first", vim.log.levels.WARN)
    return nil
  end
  return file
end

local function term(args, cwd)
  vim.cmd("botright 14split")
  vim.cmd("enew")
  local job_id = vim.fn.termopen(args, { cwd = cwd })
  if job_id <= 0 then
    notify("Failed to start: " .. vim.inspect(args), vim.log.levels.ERROR)
  end
end

local function run_compiled(kind)
  local file = current_file()
  if not file then
    return
  end
  vim.cmd("silent! update")

  local compiler, std
  if kind == "c" then
    compiler = has_exe("clang") and "clang" or (has_exe("gcc") and "gcc" or nil)
    std = "-std=c11"
  else
    compiler = has_exe("clang++") and "clang++" or (has_exe("g++") and "g++" or nil)
    std = "-std=c++11"
  end
  if not compiler then
    notify("No " .. (kind == "c" and "C" or "C++") .. " compiler found in PATH", vim.log.levels.ERROR)
    return
  end

  local cwd = vim.fs.dirname(file)
  local suffix = vim.fn.has("win32") == 1 and ".exe" or ""
  local exe = vim.fn.fnamemodify(file, ":r") .. suffix
  local cmd = { compiler, "-Wall", "-Wextra", std, "-O2", file, "-o", exe }

  vim.system(cmd, { cwd = cwd, text = true }, function(result)
    vim.schedule(function()
      if result.code ~= 0 then
        local output = vim.trim((result.stderr or "") .. "\n" .. (result.stdout or ""))
        notify("Compile failed:\n" .. output, vim.log.levels.ERROR)
        return
      end
      term({ exe }, cwd)
    end)
  end)
end

local function run_python()
  local file = current_file()
  if not file then
    return
  end
  local py_cmd = require("utils").get_py_cmd()
  if not py_cmd then
    notify("Cannot find python to run this file", vim.log.levels.ERROR)
    return
  end
  vim.cmd("silent! update")
  local args = vim.split(py_cmd, "%s+", { trimempty = true })
  vim.list_extend(args, { "-u", file })
  term(args, vim.fs.dirname(file))
end

local function run_lua()
  local file = current_file()
  if not file then
    return
  end
  vim.cmd("silent! update")
  vim.cmd("luafile " .. vim.fn.fnameescape(file))
end

local function run_shell(kind)
  local file = current_file()
  if not file then
    return
  end
  local shell = kind == "zsh" and "zsh" or (kind == "bash" and "bash" or "sh")
  if not has_exe(shell) then
    notify("'" .. shell .. "' not found in PATH", vim.log.levels.ERROR)
    return
  end
  vim.cmd("silent! update")
  term({ shell, file }, vim.fs.dirname(file))
end

local function is_k8s_manifest()
  local has_api, has_kind = false, false
  for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, 80, false)) do
    if line:match("^apiVersion:%s") then
      has_api = true
    elseif line:match("^kind:%s") then
      has_kind = true
    end
  end
  return has_api and has_kind
end

local run = require("go_devops.run")

M.register("go", {
  { label = "Run package (go run .)", run = run.go_run_package },
  { label = "Run current file (go run <file>)", run = run.go_run_file },
  { label = "Test package (go test .)", run = run.go_test_package },
  { label = "Test all packages (go test ./...)", run = run.go_test_all },
  { label = "Test function under cursor", run = run.go_test_func },
  { label = "Test coverage (go test -cover .)", run = run.go_test_coverage },
  { label = "Build all packages (go build ./...)", run = run.go_build },
  { label = "Vet all packages (go vet ./...)", run = run.go_vet },
  { label = "Lint (golangci-lint run)", run = run.go_lint },
  { label = "Organize imports", run = run.go_organize_imports },
  { label = "Tidy modules (go mod tidy)", run = run.go_mod_tidy },
})

M.register("c", {
  { label = "Compile & run current file", run = function() run_compiled("c") end },
})

M.register("cpp", {
  { label = "Compile & run current file", run = function() run_compiled("cpp") end },
})

M.register("python", {
  { label = "Run current file (python -u)", run = run_python },
})

M.register("lua", {
  { label = "Run current file (luafile)", run = run_lua },
})

M.register({ "sh", "bash", "zsh" }, {
  { label = "Run current file", run = function() run_shell(vim.bo.filetype) end },
})

M.register({ "terraform", "terraform-vars", "hcl" }, {
  { label = "terraform init", run = run.tf_init },
  { label = "terraform plan", run = run.tf_plan },
  { label = "terraform apply", run = run.tf_apply },
  { label = "terraform validate", run = run.tf_validate },
  { label = "terraform fmt", run = run.tf_fmt },
})

M.register({ "helm", "yaml.helm-values" }, {
  { label = "helm lint", run = run.helm_lint },
  { label = "helm template", run = run.helm_template },
})

M.register("yaml.ansible", {
  { label = "ansible-playbook current file", run = run.ansible_run },
  { label = "ansible-lint current file", run = run.ansible_lint },
})

M.register("yaml.docker-compose", {
  { label = "docker compose up -d", run = run.compose_up },
  { label = "docker compose down", run = run.compose_down },
  { label = "docker compose logs -f --tail=200", run = run.compose_logs },
  { label = "docker compose ps", run = run.compose_ps },
  { label = "docker compose restart", run = run.compose_restart },
  { label = "docker compose exec shell", run = run.compose_exec },
})

M.register("dockerfile", {
  { label = "docker build image", run = run.docker_build },
})

local k8s_actions = {
  { label = "apply current file (kubectl apply -f)", run = run.k8s_apply },
  { label = "diff current file (kubectl diff -f)", run = run.k8s_diff },
  { label = "get current file (kubectl get -f)", run = run.k8s_get },
  { label = "describe current file (kubectl describe -f)", run = run.k8s_describe },
  { label = "delete current file (kubectl delete -f)", run = run.k8s_delete },
  { label = "logs -f pod", run = run.k8s_logs },
  { label = "exec shell in pod", run = run.k8s_exec },
  { label = "recent events", run = run.k8s_events },
}

---@return LangAction[]
function M.get_actions()
  local ft = vim.bo.filetype
  local actions = {}
  vim.list_extend(actions, M.actions[ft] or {})
  if ft == "yaml" and is_k8s_manifest() then
    vim.list_extend(actions, k8s_actions)
  end
  return actions
end

function M.pick()
  local ft = vim.bo.filetype
  local actions = M.get_actions()
  if #actions == 0 then
    notify(string.format("No actions available for filetype '%s'", ft ~= "" and ft or "none"))
    return
  end
  vim.ui.select(actions, {
    prompt = string.format("Actions (%s)", ft ~= "" and ft or "unknown"),
    format_item = function(item)
      return item.label
    end,
  }, function(item)
    if item then
      item.run()
    end
  end)
end

function M.setup()
  vim.keymap.set("n", M.keymap, M.pick, {
    silent = true,
    desc = "Language/context actions",
  })
end

return M
