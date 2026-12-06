---@type vim.lsp.Config
return {
  settings = {
    ansible = {
      validation = {
        enabled = true,
        lint = {
          enabled = true,
          path = "ansible-lint",
        },
      },
      completion = {
        provideRedirectModules = true,
        useFullyQualifiedCollectionNames = true,
      },
    },
  },
}
