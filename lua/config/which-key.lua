require("which-key").setup {
  preset = "modern",
  icons = {
    mappings = false,
  },
}

require("which-key").add {
  { "<leader>t", group = "Go" },
  { "<leader>d", group = "Docker" },
  { "<leader>k", group = "Kubernetes" },
  { "<leader>o", group = "Terraform/Helm/Ansible" },
  { "<leader>D", group = "Debug" },
}
