# Go / DevOps 配置说明

这份配置是在原有 Neovim 配置之上做的 Go 与 DevOps 定制，入口仍然是 `init.lua`。
目标只有一句话：**Go 代码写得快，YAML / Terraform / Helm / Docker / K8s 文件改得稳**。

## 为什么是这套结构

以下几点决定了我现在使用的插件和配置方式。

- **能用异步就用异步。** 插件如果有 async 版本，优先用 async 版本。
  文件树从 nerdtree 换到 nvim-tree 就是这个原因：用 Vim 打开 Linux kernel 这种大项目时，
  nerdtree 会让光标移动明显卡顿，`htop` 里能看到 Vim 的 CPU 占用很高。
  nerdtree 的同步模型在大型仓库里代价太大。
- **Treesitter 是基于语法分析的，不是词法匹配。** 所以它能区分函数、成员、类、宏，
  高亮比纯正则精确；`nvim-treesitter-textobjects` 让 `[m` / `]m` 之类跳转不再依赖 `{` 的排版，
  总能找到真正的函数边界；拼写检查也可以只检查注释，而不是把函数名、缩写全部标红。
  再进一步，Treesitter 还能支撑结构化重构，而不只是高亮。
- **使用 Neovim 原生 LSP。** coc.nvim 的宗旨曾经是 "full language server protocol support as VSCode"，
  在 Neovim 还没有内置 LSP 的年代确实是最好的选择；但到 2023 年前后，原生 LSP 的易用程度
  已经和 coc 很接近，社区也基本转向原生 LSP。本配置使用原生 LSP +
  `nvim-lspconfig` + `blink.cmp` 补全，没有引入 coc，配置内容全部是 Lua，行为可控。
- **Neovim 而不是 Vim。** Lua 配置、内置 LSP、Treesitter、异步 job、终端和浮窗 API，
  让上面这些事情可以在一个进程里完成；本配置里的 Go/DevOps 命令也全部走
  `jobstart` / `termopen`，而不是阻塞式的 `:!cmd`。

因此本配置里：长任务走 `jobstart` / `termopen`（异步），解析和跳转走 Treesitter 与 LSP，
文件树使用 nvim-tree。只有格式化这类必须在返回前完成、且耗时极短的操作使用同步
`vim.system`（`goimports`、`terraform fmt -`、`shfmt`），并且失败时不会改动 buffer。

## 依赖安装

Neovim 本身的要求见仓库根目录的 README（当前要求 0.12.7）。

### 一键安装（完整配置）

根目录的 `install.sh` 会把 Neovim 和这套配置一起装好：

```bash
sudo bash install.sh
```

它会按顺序完成：

1. 安装基础依赖（curl、git、ripgrep、Python venv、编译工具等）
2. 安装 Neovim 0.12.7 到 `${PREFIX}/opt/nvim`，软链到 `${PREFIX}/bin/nvim`
3. 把当前仓库软链到 `~/.config/nvim`（已有配置先备份）
4. 把 `omp/lsp.json` 软链到 `~/.omp/agent/lsp.json`
5. 创建 `~/.config/nvim/.venv` 并安装 `pynvim`
6. 调用 `docs/install-go-devops-tools.sh` 安装 Go/DevOps 工具与 LSP
7. 用 `:Lazy install` 安装插件
8. 用 `nvim-treesitter` 同步安装所有配置里列出的 parser

可用环境变量跳过某一步：

```bash
SKIP_TOOLS=1 SKIP_PLUGINS=1 SKIP_PARSERS=1 sudo bash install.sh
NVIM_VERSION=0.12.7 PREFIX=/usr/local sudo bash install.sh
```

脚本可重复执行：Neovim 版本足够、配置软链正确、插件和 parser 已存在时会跳过。

支持范围：

- Linux x86_64 / arm64
- Debian/Ubuntu 会自动安装缺失的系统依赖
- 其他发行版需要预先安装 `curl git rg gcc make python3 python3-venv`
- 需要网络访问 GitHub、npm、Go 模块和 HashiCorp releases

### 只安装工具/LSP

如果只想安装 Go/DevOps 工具，不碰 Neovim 配置：

```bash
sudo bash docs/install-go-devops-tools.sh
UPGRADE=1 sudo bash docs/install-go-devops-tools.sh
```

该脚本也是幂等的。

### 官方推荐方式

下面是脚本背后对应的官方安装方式。想手动安装时按这个来。

| 工具 | 官方推荐 | 说明 |
|---|---|---|
| Go | [go.dev/dl](https://go.dev/dl/) 的官方压缩包 | 解压到 `/usr/local/go`，把 `bin` 加进 `PATH`；不建议用发行版里过旧的 Go |
| gopls | `go install golang.org/x/tools/gopls@latest` | [gopls 文档](https://go.dev/gopls/) |
| goimports | `go install golang.org/x/tools/cmd/goimports@latest` | 标准 `x/tools` 工具 |
| gofumpt | `go install mvdan.cc/gofumpt@latest` | 项目 README |
| delve | `go install github.com/go-delve/delve/cmd/dlv@latest` | 用于 DAP |
| golangci-lint | `curl -sSfL https://golangci-lint.run/install.sh \| sh -s -- -b <bin>` | **官方明确建议用二进制安装，而不是 `go install`** |
| golangci-lint-langserver | `go install github.com/nametake/golangci-lint-langserver@latest` | 项目 README |
| sqls | `go install github.com/sqls-server/sqls@latest` | 项目 README |
| helm-ls | `go install github.com/mrjosh/helm-ls@latest` | 也可用 `brew install helm-ls` |
| shfmt | `go install mvdan.cc/sh/v3/cmd/shfmt@latest` | 项目 README |
| Node | [nodejs.org](https://nodejs.org/) 的 LTS 压缩包 | 需要 Node 20+；`npm` 全局安装语言服务器 |
| yaml-language-server | `npm install -g yaml-language-server` | Red Hat 官方 |
| vscode-langservers-extracted | `npm install -g vscode-langservers-extracted` | 提供 `vscode-json-language-server` 等 |
| dockerfile-language-server | `npm install -g dockerfile-language-server-nodejs` | 提供 `docker-langserver` |
| compose language server | `npm install -g @microsoft/compose-language-service` | 提供 `docker-compose-langserver` |
| ansible-language-server | `npm install -g @ansible/ansible-language-server` | Ansible 官方 |
| bash-language-server | `npm install -g bash-language-server` | 项目 README |
| lua-language-server | [LuaLS releases](https://github.com/LuaLS/lua-language-server/releases) 的官方压缩包 | Neovim 配置和 OMP 内置 Lua LSP 共用 |
| pyright | `npm install -g pyright` | 提供 `pyright-langserver`，Neovim 的 Python LSP |
| tree-sitter CLI | `npm install -g tree-sitter-cli` | nvim-treesitter 编译 parser 需要 |
| terraform | HashiCorp APT 仓库或 [官方二进制包](https://developer.hashicorp.com/terraform/install) | 脚本使用官方二进制包，避免改系统 APT 源 |
| terraform-ls | [HashiCorp releases](https://releases.hashicorp.com/terraform-ls/) 的二进制包 | 脚本从官方 release 下载 |
| Helm | 官方安装脚本 `get-helm-4` 或 [release 二进制](https://helm.sh/docs/intro/install/) | 脚本在 `/usr/local` 下优先用官方脚本 |
| kubectl | [Kubernetes 官方二进制安装](https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/) | `curl` stable 版本并 `chmod +x` |
| docker compose | Docker 官方插件安装，或 release 二进制放到 `cli-plugins` | 脚本检查 `docker compose version` |
| Ansible | `pipx install --include-deps ansible` | [官方安装文档](https://docs.ansible.com/ansible/latest/installation_guide/intro_installation.html) 首选 pipx；也支持 `pip install --user` / 系统包管理器 |
| ansible-lint | `pipx install ansible-lint` | 官方安装文档 |

所有 DevOps LSP 都是**可选**的：可执行文件存在就启用，不存在就静默跳过，
不会因为没装 `terraform-ls` 而影响 Go 开发。`gopls` 除外。

## OMP LSP 配置

OMP 的 LSP 配置也纳入 git：源文件是 `omp/lsp.json`，通过软链接挂到 OMP 的用户配置目录。

```bash
mkdir -p ~/.omp/agent
ln -sfn "$PWD/omp/lsp.json" ~/.omp/agent/lsp.json
```

`omp/lsp.json` 只声明 OMP 内置清单里没有的 4 个服务器：

- `ansiblels`
- `sqls`
- `docker_compose_language_service`
- `golangci_lint_ls`

`gopls`、`yamlls`、`terraformls`、`dockerls`、`helm-ls`、`bashls` 等使用 OMP 内置定义，
不需要重复声明。修改后执行 `lsp reload` 重新读取配置。

## LSP 配置结构

Neovim 0.11+ 会按服务器名加载 `lsp/<name>.lua`。本配置的覆盖放在 `after/lsp/<name>.lua`，
它们在 nvim-lspconfig 默认配置之后合并，因此只需要写差异：

- `after/lsp/gopls.lua`：Go 设置
- `after/lsp/yamlls.lua`：YAML schema
- `after/lsp/ansiblels.lua`：ansible-lint
- `after/lsp/jsonls.lua`：JSON 校验
- `after/lsp/pyright.lua`、`lua_ls.lua` 等：原有配置

`lua/go_devops/lsp.lua` 只列可选的 DevOps 服务器；`lua/lsp_conf.lua` 负责检查可执行文件并
调用 `vim.lsp.enable()`。新增服务器时优先加一个 `after/lsp/<name>.lua`，不要再写
`vim.lsp.config()`。

## 新增文件

| 文件 | 作用 |
|---|---|
| `lua/go_devops/lsp.lua` | gopls / yamlls / ansiblels / jsonls 设置，以及 DevOps LSP 列表 |
| `lua/go_devops/run.lua` | Go、Docker、K8s、Terraform、Helm、Ansible 命令执行封装 |
| `lua/go_devops/init.lua` | 键位、用户命令、Terraform/Shell 格式化、Treesitter 复合文件类型注册 |
| `lua/config/dap.lua` | Go 调试（`nvim-dap` + `dap-go` + `dap-ui`） |
| `omp/lsp.json` | OMP 的 Ansible / SQL / Compose / golangci-lint LSP 配置 |
| `docs/install-go-devops-tools.sh` | 一键安装 Go/DevOps 工具 |
| `docs/go-devops.md` | 本说明 |

加载顺序：

```text
init.lua
  └─ plugin_specs.lua      插件
  └─ lsp_conf.lua          合并 go_devops.lsp 的服务器
  └─ go_devops.setup()     键位、命令、autocmd
  └─ diagnostic-conf.lua
```

## 键位

`<leader>` 在 `lua/globals.lua` 中设置为 `,`。

### Go

| 键位 | 作用 |
|---|---|
| `<leader>tr` | `go run .`（当前包，终端） |
| `<leader>tf` | `go run <当前文件>`（终端） |
| `<F9>` | 同 `<leader>tf`（Go buffer 内） |
| `<leader>tt` | `go test .`（当前包，quickfix） |
| `<leader>tT` | `go test ./...`（模块根目录，quickfix） |
| `<leader>tn` | 测试光标所在 / 最近的 `TestXxx` 函数 |
| `<leader>tc` | `go test -cover .` |
| `<leader>tb` | `go build ./...` |
| `<leader>tv` | `go vet ./...` |
| `<leader>tl` | `golangci-lint run` |
| `<leader>to` | gopls 整理 imports（`source.organizeImports`） |
| `<leader>tm` | `go mod tidy` |
| `<space>f` | Go buffer 格式化：goimports → gopls/gofumpt |

### 调试

| 键位 | 作用 |
|---|---|
| `<F5>` / `<leader>Dc` | 继续 / 开始调试 |
| `<leader>Db` | 切换断点 |
| `<leader>DB` | 条件断点 |
| `<leader>Di` / `<leader>Do` / `<leader>Dx` | step into / over / out |
| `<leader>Dr` / `<leader>Dt` | 重启 / 终止 |
| `<leader>Dl` | 重复上一次调试配置 |
| `<leader>De` | 求值光标下的表达式 |
| `<leader>Du` | 打开 / 关闭 dap-ui |
| `<leader>Dgt` | 调试最近的 Go 测试（dap-go） |
| `<leader>Dgl` | 调试上一次 Go 测试（dap-go） |

### Docker

| 键位 | 作用 |
|---|---|
| `<leader>db` | `docker build -t <tag> .`（会询问 tag） |
| `<leader>du` | `docker compose up -d` |
| `<leader>dD` | `docker compose down` |
| `<leader>dl` | `docker compose logs -f --tail=200` |
| `<leader>ds` | `docker compose ps` |
| `<leader>dr` | `docker compose restart` |
| `<leader>dx` | `docker compose exec <service> sh`（询问 service） |

### Kubernetes

| 键位 | 作用 |
|---|---|
| `<leader>ka` | `kubectl apply -f <当前文件>` |
| `<leader>kd` | `kubectl diff -f <当前文件>` |
| `<leader>kD` | `kubectl delete -f <当前文件>`（有确认） |
| `<leader>kg` | `kubectl get -f <当前文件>` |
| `<leader>ke` | `kubectl describe -f <当前文件>` |
| `<leader>kl` | `kubectl logs -f <pod>`（询问 pod） |
| `<leader>kx` | `kubectl exec -it <pod> -- sh`（询问 pod） |
| `<leader>kv` | `kubectl get events --sort-by=.lastTimestamp` |

### Terraform / Helm / Ansible

| 键位 | 作用 |
|---|---|
| `<leader>oi` | `terraform init` |
| `<leader>op` | `terraform plan` |
| `<leader>oa` | `terraform apply`（有确认） |
| `<leader>ov` | `terraform validate` |
| `<leader>of` | `terraform fmt` |
| `<leader>oh` | `helm lint .`（从当前文件向上找 `Chart.yaml`） |
| `<leader>ot` | `helm template .` |
| `<leader>on` | `ansible-playbook <当前文件>` |
| `<leader>ol` | `ansible-lint <当前文件>` |

### LazyGit

系统已安装 `lazygit`，Neovim 通过 `kdheepak/lazygit.nvim` 集成，按需加载。

| 键位 | 作用 |
|---|---|
| `<leader>gg` | 在当前工作目录打开 LazyGit 浮窗 |
| `<leader>gG` | 在当前文件所属仓库根目录打开 |

浮窗内按 `q` 退出。当前设置为 `g:lazygit_use_neovim_remote = 0`，
提交信息编辑器使用 lazygit 自己的配置。

### 文件格式化

| 文件类型 | `<space>f` 行为 |
|---|---|
| Go | goimports → gopls（已开启 gofumpt）；没有 gopls 时用 gofumpt/gofmt |
| Terraform / HCL | terraformls；没有时用 `terraform fmt -` 过滤 buffer |
| sh / bash / zsh | `shfmt` |

其他文件类型保留原有行为（例如 Lua 用 stylua，Python 用 black）。

## 用户命令

所有命令都支持追加参数，例如 `:GoTest -run TestFoo ./...`。

| 命令 | 说明 |
|---|---|
| `:GoRun [args]` | 默认 `go run .` |
| `:GoTest [args]` | 默认 `go test .` |
| `:GoBuild [args]` | 默认 `go build ./...` |
| `:GoVet [args]` | 默认 `go vet ./...` |
| `:GoLint [args]` | `golangci-lint run` |
| `:Docker <args>` | `docker ...` |
| `:Compose <args>` | `docker compose ...` |
| `:Kubectl <args>` | `kubectl ...` |
| `:Terraform <args>` | 在 Terraform 模块目录运行 |
| `:Helm <args>` | 在 chart 目录运行 |
| `:Ansible <args>` | `ansible-playbook ...` |
| `:AnsibleLint <args>` | `ansible-lint ...` |

已有的 `:LspAttached`、`:LspInfo`、`:LspLog`、`:LspRestart` 仍然可用。

## 语言服务器与文件类型

| 文件类型 / 场景 | 服务器 | 可执行文件 |
|---|---|---|
| Go | gopls | `gopls` |
| Go lint | golangci_lint_ls | `golangci-lint-langserver` |
| Dockerfile | dockerls | `docker-langserver` |
| compose 文件 | docker_compose_language_service | `docker-compose-langserver` |
| Terraform | terraformls | `terraform-ls` |
| Helm | helm_ls | `helm_ls` |
| Ansible | ansiblels | `ansible-language-server` |
| YAML | yamlls | `yaml-language-server` |
| JSON | jsonls | `vscode-json-language-server` |
| SQL | sqls | `sqls` |
| Shell | bashls | `bash-language-server` |

### 文件类型识别

`filetype.lua` 增加了这些规则：

- `Chart.yaml` → `helm`
- chart 内（向上能找到 `Chart.yaml`）的 `templates/*.yaml`、`templates/*.tpl` → `helm`
- chart 根目录的 `values.yaml` → `yaml.helm-values`
- `docker-compose.y(a)ml`、`compose.y(a)ml` → `yaml.docker-compose`
- `.gitlab-ci.yml` → `yaml.gitlab`
- `playbooks/**`、`roles/*/{tasks,handlers,defaults,vars}/**`、`site.yml` 等 → `yaml.ansible`

这样 helm-ls、compose LS、ansiblels 才能挂到正确的 buffer 上。
复合文件类型（如 `yaml.ansible`）在 `go_devops.setup()` 里注册为 YAML Treesitter 语言，
所以高亮不会丢。

## YAML schema

`yamlls` 默认启用了 SchemaStore，并额外添加：

- GitHub Actions：`/.github/workflows/*.{yml,yaml}`
- Docker Compose：`docker-compose*.{yml,yaml}`、`compose*.{yml,yaml}`
- GitLab CI：`/.gitlab-ci.yml`
- Kubernetes：`{k8s,kubernetes,manifests,deploy}/**/*.{yml,yaml}` 等

Kubernetes schema 固定在 `lua/go_devops/lsp.lua` 的 `K8S_SCHEMA`，
默认是 v1.31 的 `all.json`。升级集群后改这一处即可。离线环境可以把它换成
本地 schema 文件路径，或关闭 `schemaStore.enable`。

**Helm 例外**：chart 里 `templates/` 下的文件被识别为 `helm`，不挂 yamlls。
因为模板里有 `{{ ... }}`，按 YAML 校验只会产生噪音；helm-ls 会处理这些文件。
chart 根目录的 `values.yaml` 仍然是 YAML（`yaml.helm-values`），正常参与校验。
检测 Helm 是否依赖 `Chart.yaml`，所以普通的 `templates/` 目录不会误伤。

## 调试

1. 安装 `dlv`：
   ```bash
   go install github.com/go-delve/delve/cmd/dlv@latest
   ```
2. 打开 Go 文件，按 `<F5>` 或 `<leader>Dc`，选择调试配置。
3. 光标放在 `TestXxx` 里按 `<leader>Dgt`，直接用 delve 调试该测试。

`dap-go` 负责生成 Go 调试配置，`dap-ui` 负责变量、调用栈、断点和 REPL 面板。
如果 `dlv` 不在 `PATH`，`<F5>` 会报错退出；先用 `:checkhealth` 或终端确认。

## 自定义

- **换键位前缀**：编辑 `lua/go_devops/init.lua` 的 `map(...)` 调用。
  `<leader>t`、`<leader>d`、`<leader>k`、`<leader>o`、`<leader>D` 是本配置新增的分组。
- **加语言服务器**：在 `lua/go_devops/lsp.lua` 的 `M.servers` 里加一项，
  需要自定义参数时同时加 `vim.lsp.config("<name>", { ... })`。
- **关掉 staticcheck**：把 `gopls.staticcheck` 改为 `false`。大仓库里 staticcheck 首次索引会慢。
- **改 Go 格式化**：`after/ftplugin/go.lua` 的 `format_go()`。
  gopls 的 `gofumpt = true` 在 `lua/go_devops/lsp.lua`。
- **改 Kubernetes schema 版本**：只改 `K8S_SCHEMA`。
- **加 YAML schema**：在 `vim.lsp.config("yamlls", ...)` 的 `yaml.schemas` 里添加
  `[schema_url_or_path] = "glob"`。

## 排错

```vim
:checkhealth vim.lsp
:LspAttached
:LspInfo
:LspLog
:messages
```

常见情况：

- **某服务器没启动**：先在终端执行对应的可执行文件；DevOps 服务器缺失不会提示，这是刻意设计。
- **YAML 没有校验**：确认文件类型（`:set filetype?`）和 glob 是否匹配；Helm 模板没有 YAML 校验是预期行为。
- **K8s schema 报错但文件明明合法**：检查 `K8S_SCHEMA` 的版本是否落后于集群。
- **Go 没有补全**：确认 `gopls` 在 `PATH`，并且项目根目录有 `go.mod`。
- **DAP 没反应**：确认 `dlv` 可执行；`event = "VeryLazy"` 的插件在启动后极短时间内加载完毕。
- **命令失败**：`:messages` 里有 `[go-devops]` 前缀的报错，终端窗口里保留了原始输出。

## 版本管理

配置本身用 Git 管理。插件由 lazy.nvim 安装，`lazy-lock.json` 当前在 `.gitignore` 中，
所以提交的是配置代码而不是插件快照：

```bash
git add .
git commit -m "feat: customize nvim for Go and DevOps"
```

新增的配置文件都在 `lua/go_devops/`、`lua/config/dap.lua`、`filetype.lua`、
`after/ftplugin/go.lua` 和本说明中。
