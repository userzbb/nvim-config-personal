-- Kubernetes schema pinned to a released version. Bump it when you upgrade clusters.
local K8S_SCHEMA =
  "https://raw.githubusercontent.com/yannh/kubernetes-json-schema/master/v1.31.0-standalone-strict/all.json"

---@type vim.lsp.Config
return {
  settings = {
    redhat = { telemetry = { enabled = false } },
    yaml = {
      validate = true,
      hover = true,
      completion = true,
      -- Do not format YAML automatically; Helm templates and long manifests
      -- are safer to format by hand.
      format = { enable = false },
      schemaStore = {
        enable = true,
        url = "https://www.schemastore.org/api/json/catalog.json",
      },
      schemas = {
        ["https://json.schemastore.org/github-workflow.json"] = "/.github/workflows/*.{yml,yaml}",
        ["https://json.schemastore.org/docker-compose.json"] = {
          "docker-compose*.{yml,yaml}",
          "compose*.{yml,yaml}",
        },
        ["https://json.schemastore.org/gitlab-ci.json"] = "/.gitlab-ci.yml",
        [K8S_SCHEMA] = {
          "{k8s,kubernetes,manifests,deploy}/**/*.{yml,yaml}",
          "**/deployment*.{yml,yaml}",
          "**/service*.{yml,yaml}",
          "**/ingress*.{yml,yaml}",
        },
      },
    },
  },
}
