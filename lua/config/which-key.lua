require("which-key").setup {
  preset = "modern",
  icons = {
    mappings = false,
  },
}

require("which-key").add {
  { "<leader>a", desc = "Language/context actions" },
  { "<leader>D", group = "Debug" },
}
