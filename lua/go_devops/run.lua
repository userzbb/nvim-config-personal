-- Run Go and DevOps commands from Neovim.
--
-- One-shot commands go to the quickfix list so their errors are navigable.
-- Long-running commands (logs, port-forwards, servers, apply) open a terminal.
local M = {}

local api = vim.api

local function notify(msg, level)
  vim.notify("[go-devops] " .. msg, level or vim.log.levels.INFO)
end

function M.has(exe)
  return vim.fn.executable(exe) == 1
end

function M.buf_dir(bufnr)
  bufnr = bufnr or 0
  local name = api.nvim_buf_get_name(bufnr)
  if name == "" then
    return vim.fn.getcwd()
  end
  return vim.fs.dirname(name)
end

local ROOT_MARKERS = {
  "go.mod",
  "go.work",
  ".git",
  "Chart.yaml",
  ".terraform",
  "ansible.cfg",
  "docker-compose.yml",
  "docker-compose.yaml",
  "compose.yml",
  "compose.yaml",
}

--- Closest directory that looks like a project root.
function M.root(bufnr)
  local start = M.buf_dir(bufnr)
  return vim.fs.root(start, ROOT_MARKERS) or start
end

--- Directory of the Terraform module that owns the current file.
function M.tf_root(bufnr)
  local start = M.buf_dir(bufnr)
  local found = vim.fs.find(function(name)
    return name:match("%.tf$") ~= nil
  end, { upward = true, path = start, type = "file" })

  if #found > 0 then
    return vim.fs.dirname(found[1])
  end
  return M.root(bufnr)
end

--- Directory of the Helm chart that owns the current file.
function M.chart_root(bufnr)
  local found = vim.fs.find("Chart.yaml", {
    upward = true,
    path = M.buf_dir(bufnr),
    type = "file",
  })
  if #found > 0 then
    return vim.fs.dirname(found[1])
  end
  return nil
end

function M.compose_file(bufnr)
  local found = vim.fs.find({
    "compose.yml",
    "compose.yaml",
    "docker-compose.yml",
    "docker-compose.yaml",
  }, {
    upward = true,
    path = M.buf_dir(bufnr),
    type = "file",
  })
  return found[1]
end

local function cmd_to_string(cmd)
  if type(cmd) == "table" then
    local parts = {}
    for _, part in ipairs(cmd) do
      table.insert(parts, vim.fn.shellescape(part))
    end
    return table.concat(parts, " ")
  end
  return cmd
end

local function has_go()
  if not M.has("go") then
    notify("'go' not found in PATH", vim.log.levels.ERROR)
    return false
  end
  return true
end

--- Build a shell invocation that works on Unix and Windows.
local function shell_cmd(cmd)
  local command = cmd_to_string(cmd)
  if vim.g.is_win then
    return { vim.o.shell, "/c", command }
  end
  return { vim.o.shell, "-lc", command }
end

--- Pipe the current buffer through a stdin/stdout formatter.
-- The buffer is only replaced when the formatter succeeds and prints output,
-- so a broken formatter cannot wipe the file.
function M.filter_buffer(cmd)
  local input = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n") .. "\n"
  local result = vim.system(cmd, { stdin = input, text = true }):wait()

  if result.code ~= 0 then
    notify(string.format("%s failed: %s", cmd[1], result.stderr or ""), vim.log.levels.WARN)
    return false
  end
  if not result.stdout or result.stdout == "" then
    return false
  end

  local lines = vim.split(result.stdout, "\n", { plain = true })
  if lines[#lines] == "" then
    table.remove(lines)
  end
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  return true
end

--- Run a command in a split terminal. Useful for servers, logs and apply.
function M.term(cmd, opts)
  opts = opts or {}
  local cwd = opts.cwd or M.root()
  local height = opts.height or 14
  local command = cmd_to_string(cmd)

  vim.cmd(("botright %dsplit"):format(height))
  vim.cmd("enew")
  local job_id = vim.fn.termopen(shell_cmd(cmd), { cwd = cwd })
  if job_id <= 0 then
    notify("Failed to start: " .. command, vim.log.levels.ERROR)
  end
end

local function is_absolute(path)
  if vim.fs.isabs then
    return vim.fs.isabs(path)
  end
  return path:match("^[/\\]") ~= nil or path:match("^%a:[/\\]") ~= nil
end

local function parse_qf_line(line, cwd)
  -- `file:line:col: message` (Go compiler, most linters).
  local file, lnum, col, text = line:match("^(.-):(%d+):(%d+):%s*(.*)$")
  if not file then
    -- `file:line: message` (Go test failures).
    file, lnum, text = line:match("^(.-):(%d+):%s*(.*)$")
  end

  if file and file ~= "" then
    if not is_absolute(file) then
      file = vim.fs.joinpath(cwd, file)
    end
    return {
      filename = file,
      lnum = tonumber(lnum),
      col = tonumber(col) or 1,
      text = text,
    }
  end
  return { text = line }
end

--- Run a command and put its combined output in the quickfix list.
function M.qf(cmd, opts)
  opts = opts or {}
  local cwd = opts.cwd or M.root()
  local command = cmd_to_string(cmd)
  local stdout, stderr = {}, {}

  local function collect(target)
    return function(_, data)
      for _, line in ipairs(data) do
        if line ~= "" then
          table.insert(target, line)
        end
      end
    end
  end

  notify("Running: " .. command)

  local job_id = vim.fn.jobstart(shell_cmd(cmd), {
    cwd = cwd,
    stdout_buffered = true,
    stderr_buffered = true,
    on_stdout = collect(stdout),
    on_stderr = collect(stderr),
    on_exit = function(_, code)
      vim.schedule(function()
        local lines = {}
        vim.list_extend(lines, stdout)
        vim.list_extend(lines, stderr)

        local items = {}
        for _, line in ipairs(lines) do
          table.insert(items, parse_qf_line(line, cwd))
        end

        vim.fn.setqflist({}, " ", { title = opts.title or command, items = items })

        if code ~= 0 or opts.open then
          vim.cmd("copen")
        else
          notify((opts.title or command) .. ": success")
        end
      end)
    end,
  })

  if job_id <= 0 then
    notify("Failed to start: " .. command, vim.log.levels.ERROR)
  end
end

--- Name of the Go test function enclosing the cursor, if any.
function M.current_test_name()
  local lines = api.nvim_buf_get_lines(0, 0, -1, false)
  local row = api.nvim_win_get_cursor(0)[1]

  for i = row, 1, -1 do
    local name = lines[i]:match("^func%s+([%w_]+)%s*%(")
    if name and name:match("^Test") then
      return name
    end
    if name then
      return nil
    end
  end
  return nil
end

function M.go_run_package()
  if not has_go() then
    return
  end
  M.term({ "go", "run", "." }, { cwd = M.buf_dir() })
end

function M.go_run_file()
  if not has_go() then
    return
  end
  local file = api.nvim_buf_get_name(0)
  if file == "" then
    notify("Save the file before running it", vim.log.levels.WARN)
    return
  end
  M.term({ "go", "run", file }, { cwd = M.buf_dir() })
end

function M.go_test_package()
  if not has_go() then
    return
  end
  M.qf({ "go", "test", "." }, { cwd = M.buf_dir(), title = "go test ." })
end

function M.go_test_all()
  if not has_go() then
    return
  end
  M.qf({ "go", "test", "./..." }, { cwd = M.root(), title = "go test ./..." })
end

function M.go_test_func()
  if not has_go() then
    return
  end
  local name = M.current_test_name()
  if not name then
    notify("Cursor is not inside a Test function", vim.log.levels.WARN)
    return
  end
  M.qf({ "go", "test", "-run", "^" .. name .. "$", "." }, {
    cwd = M.buf_dir(),
    title = "go test -run " .. name,
  })
end

function M.go_test_coverage()
  if not has_go() then
    return
  end
  M.qf({ "go", "test", "-cover", "." }, {
    cwd = M.buf_dir(),
    title = "go test -cover",
  })
end

function M.go_build()
  if not has_go() then
    return
  end
  M.qf({ "go", "build", "./..." }, { cwd = M.root(), title = "go build ./..." })
end

function M.go_vet()
  if not has_go() then
    return
  end
  M.qf({ "go", "vet", "./..." }, { cwd = M.root(), title = "go vet ./..." })
end

function M.go_lint()
  if not M.has("golangci-lint") then
    notify("'golangci-lint' not found in PATH", vim.log.levels.WARN)
    return
  end
  M.qf({ "golangci-lint", "run" }, { cwd = M.root(), title = "golangci-lint run" })
end

function M.go_mod_tidy()
  if not has_go() then
    return
  end
  M.qf({ "go", "mod", "tidy" }, { cwd = M.root(), title = "go mod tidy" })
end

function M.go_organize_imports()
  local clients = vim.lsp.get_clients { bufnr = 0, name = "gopls" }
  if #clients == 0 then
    notify("gopls is not attached to this buffer", vim.log.levels.WARN)
    return
  end
  vim.lsp.buf.code_action {
    context = { only = { "source.organizeImports" }, diagnostics = {} },
    apply = true,
  }
end

function M.docker_build()
  if not M.has("docker") then
    notify("'docker' not found in PATH", vim.log.levels.ERROR)
    return
  end
  local default = api.nvim_buf_get_name(0) ~= "" and vim.fs.basename(M.root()) or "app"
  vim.ui.input({ prompt = "Image tag: ", default = default .. ":dev" }, function(tag)
    if not tag or tag == "" then
      return
    end
    M.term({ "docker", "build", "-t", tag, "." }, { cwd = M.root() })
  end)
end

local function compose_command(args)
  if not M.has("docker") then
    notify("'docker' not found in PATH", vim.log.levels.ERROR)
    return nil
  end
  local file = M.compose_file()
  if not file then
    notify("No compose file found (compose.yml / docker-compose.yml)", vim.log.levels.WARN)
    return nil
  end
  local cmd = { "docker", "compose", "-f", file }
  vim.list_extend(cmd, args)
  return cmd, vim.fs.dirname(file)
end

function M.compose_up()
  local cmd, cwd = compose_command { "up", "-d" }
  if cmd then
    M.term(cmd, { cwd = cwd })
  end
end

function M.compose_down()
  local cmd, cwd = compose_command { "down" }
  if cmd then
    M.term(cmd, { cwd = cwd })
  end
end

function M.compose_logs()
  local cmd, cwd = compose_command { "logs", "-f", "--tail=200" }
  if cmd then
    M.term(cmd, { cwd = cwd })
  end
end

function M.compose_ps()
  local cmd, cwd = compose_command { "ps" }
  if cmd then
    M.term(cmd, { cwd = cwd })
  end
end

function M.compose_restart()
  local cmd, cwd = compose_command { "restart" }
  if cmd then
    M.term(cmd, { cwd = cwd })
  end
end

function M.compose_exec()
  local cmd, cwd = compose_command { "exec" }
  if not cmd then
    return
  end
  vim.ui.input({ prompt = "Service: " }, function(service)
    if not service or service == "" then
      return
    end
    local full_cmd = vim.list_extend(vim.deepcopy(cmd), { service, "sh" })
    M.term(full_cmd, { cwd = cwd })
  end)
end

local function current_file()
  local file = api.nvim_buf_get_name(0)
  if file == "" then
    notify("Current buffer is not a file", vim.log.levels.WARN)
    return nil
  end
  return file
end

local function k8s_file_command(args)
  if not M.has("kubectl") then
    notify("'kubectl' not found in PATH", vim.log.levels.ERROR)
    return nil
  end
  local file = current_file()
  if not file then
    return nil
  end
  local cmd = { "kubectl" }
  vim.list_extend(cmd, args)
  vim.list_extend(cmd, { "-f", file })
  return cmd
end

function M.k8s_apply()
  local cmd = k8s_file_command { "apply" }
  if cmd then
    M.term(cmd, { cwd = M.buf_dir() })
  end
end

function M.k8s_diff()
  local cmd = k8s_file_command { "diff" }
  if cmd then
    M.term(cmd, { cwd = M.buf_dir() })
  end
end

function M.k8s_get()
  local cmd = k8s_file_command { "get" }
  if cmd then
    M.term(cmd, { cwd = M.buf_dir() })
  end
end

function M.k8s_describe()
  local cmd = k8s_file_command { "describe" }
  if cmd then
    M.term(cmd, { cwd = M.buf_dir() })
  end
end

function M.k8s_delete()
  local cmd = k8s_file_command { "delete" }
  if not cmd then
    return
  end
  if vim.fn.confirm("kubectl delete -f " .. cmd[#cmd] .. "?", "&Yes\n&No", 2) ~= 1 then
    return
  end
  M.term(cmd, { cwd = M.buf_dir() })
end

function M.k8s_logs()
  if not M.has("kubectl") then
    notify("'kubectl' not found in PATH", vim.log.levels.ERROR)
    return
  end
  vim.ui.input({ prompt = "Pod (or deployment/name): " }, function(pod)
    if not pod or pod == "" then
      return
    end
    M.term({ "kubectl", "logs", "-f", "--tail=200", pod }, { cwd = M.root() })
  end)
end

function M.k8s_exec()
  if not M.has("kubectl") then
    notify("'kubectl' not found in PATH", vim.log.levels.ERROR)
    return
  end
  vim.ui.input({ prompt = "Pod: " }, function(pod)
    if not pod or pod == "" then
      return
    end
    M.term({ "kubectl", "exec", "-it", pod, "--", "sh" }, { cwd = M.root() })
  end)
end

function M.k8s_events()
  if not M.has("kubectl") then
    notify("'kubectl' not found in PATH", vim.log.levels.ERROR)
    return
  end
  M.term({ "kubectl", "get", "events", "--sort-by=.lastTimestamp" }, { cwd = M.root() })
end

local function terraform_command(args)
  if not M.has("terraform") then
    notify("'terraform' not found in PATH", vim.log.levels.ERROR)
    return nil
  end
  local cmd = { "terraform" }
  vim.list_extend(cmd, args)
  return cmd, M.tf_root()
end

function M.tf_init()
  local cmd, cwd = terraform_command { "init" }
  if cmd then
    M.term(cmd, { cwd = cwd })
  end
end

function M.tf_plan()
  local cmd, cwd = terraform_command { "plan" }
  if cmd then
    M.term(cmd, { cwd = cwd })
  end
end

function M.tf_apply()
  local cmd, cwd = terraform_command { "apply" }
  if not cmd then
    return
  end
  if vim.fn.confirm("Run terraform apply in " .. cwd .. "?", "&Yes\n&No", 2) ~= 1 then
    return
  end
  M.term(cmd, { cwd = cwd })
end

function M.tf_validate()
  local cmd, cwd = terraform_command { "validate" }
  if cmd then
    M.term(cmd, { cwd = cwd })
  end
end

function M.tf_fmt()
  local cmd, cwd = terraform_command { "fmt" }
  if cmd then
    M.term(cmd, { cwd = cwd })
  end
end

function M.helm_lint()
  local chart = M.chart_root()
  if not chart then
    notify("No Chart.yaml found", vim.log.levels.WARN)
    return
  end
  if not M.has("helm") then
    notify("'helm' not found in PATH", vim.log.levels.ERROR)
    return
  end
  M.term({ "helm", "lint", "." }, { cwd = chart })
end

function M.helm_template()
  local chart = M.chart_root()
  if not chart then
    notify("No Chart.yaml found", vim.log.levels.WARN)
    return
  end
  if not M.has("helm") then
    notify("'helm' not found in PATH", vim.log.levels.ERROR)
    return
  end
  M.term({ "helm", "template", "." }, { cwd = chart })
end

function M.ansible_run()
  if not M.has("ansible-playbook") then
    notify("'ansible-playbook' not found in PATH", vim.log.levels.ERROR)
    return
  end
  local file = current_file()
  if not file then
    return
  end
  M.term({ "ansible-playbook", file }, { cwd = M.root() })
end

function M.ansible_lint()
  if not M.has("ansible-lint") then
    notify("'ansible-lint' not found in PATH", vim.log.levels.WARN)
    return
  end
  local file = current_file()
  if not file then
    return
  end
  M.qf({ "ansible-lint", file }, { cwd = M.root(), title = "ansible-lint" })
end

return M
