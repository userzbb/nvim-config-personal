-- Language servers used for Go and DevOps work.
--
-- Per-server settings live in after/lsp/<name>.lua, following Neovim's runtime
-- LSP config convention. This module only lists the optional servers that
-- lua/lsp_conf.lua enables when their executable exists.
local M = {}

---@type table<string, { exe: string, optional: boolean }>
M.servers = {
  -- Dockerfile / compose
  dockerls = { exe = "docker-langserver", optional = true },
  docker_compose_language_service = { exe = "docker-compose-langserver", optional = true },

  -- Terraform / HCL
  terraformls = { exe = "terraform-ls", optional = true },

  -- Helm charts
  helm_ls = { exe = "helm_ls", optional = true },

  -- Ansible
  ansiblels = { exe = "ansible-language-server", optional = true },

  -- JSON / YAML / SQL configs and manifests
  jsonls = { exe = "vscode-json-language-server", optional = true },
  sqls = { exe = "sqls", optional = true },
}

return M
