vim.filetype.add {
  extension = {
    gotmpl = "gotmpl",
    pdc = "markdown",
    tfstate = "json",
  },
  filename = {
    Containerfile = "dockerfile",
    ["Chart.yaml"] = "helm",
    ["supervisord.conf"] = "dosini",
    [".snyk"] = "yaml",
    [".gitlab-ci.yml"] = "yaml.gitlab",
    ["docker-compose.yml"] = "yaml.docker-compose",
    ["docker-compose.yaml"] = "yaml.docker-compose",
    ["compose.yml"] = "yaml.docker-compose",
    ["compose.yaml"] = "yaml.docker-compose",
    -- Common Ansible entry points. Playbooks below playbooks/ or roles/ are
    -- detected by path instead.
    ["site.yml"] = "yaml.ansible",
    ["site.yaml"] = "yaml.ansible",
    ["playbook.yml"] = "yaml.ansible",
    ["playbook.yaml"] = "yaml.ansible",
  },
  pattern = {
    -- Generic Go templates; files inside a Helm chart are switched to `helm`
    -- by an autocmd in lua/go_devops/init.lua when Chart.yaml is found.
    [".*/templates/.*%.tpl"] = "gotmpl",
    [".*/playbooks/.*%.yml"] = "yaml.ansible",
    [".*/playbooks/.*%.yaml"] = "yaml.ansible",
    [".*/roles/.*/tasks/.*%.yml"] = "yaml.ansible",
    [".*/roles/.*/tasks/.*%.yaml"] = "yaml.ansible",
    [".*/roles/.*/handlers/.*%.yml"] = "yaml.ansible",
    [".*/roles/.*/handlers/.*%.yaml"] = "yaml.ansible",
    [".*/roles/.*/defaults/.*%.yml"] = "yaml.ansible",
    [".*/roles/.*/defaults/.*%.yaml"] = "yaml.ansible",
    [".*/roles/.*/vars/.*%.yml"] = "yaml.ansible",
    [".*/roles/.*/vars/.*%.yaml"] = "yaml.ansible",
    [".*%.dockerfile"] = "dockerfile",
  },
}
