# Oru 的同步与更新

[下载当前版本](https://github.com/byte92/cra/releases/latest/download/Oru.zip) · [运行记录和手动重试](https://github.com/byte92/cra/actions/workflows/max-updates.yml)

仅适用于 Apple Silicon、macOS 14 及以上版本。首次安装或从没有更新源的开发版迁移时，请先退出旧版，将 `Oru.zip` 解压到可写位置，再打开 `Oru.app`。个人版采用临时本机代码签名，没有 Apple Developer ID 或公证。Sparkle 使用独立的 EdDSA 密钥验证更新，macOS 的首次打开检查仍然适用。

原来的 CraDev Max 可通过同一更新源自动升级到 Oru。应用标识仍为 `dk.kildahl.cra.dev`，沿用原来的 CraDev 数据目录和钥匙串条目。自动升级后 Finder 中可能仍显示原文件名 `CraDev.app`。

Oru 在「设置 → 关于」显示更新频道 `byte92/cra`。默认每小时检查一次，支持手动检查。系统休眠、网络、用户原有更新偏好和浏览器退出时间都会影响安装时机。普通开发版仍然关闭更新。请勿用官方包覆盖这个版本。

## 工作流

1. `main` 专门跟踪 `crabrowser/cra:main`。默认分支 `feat/max-openai-compatible` 包含个人改动和工作流。修改默认分支时要同步调整工作流、部署环境和 Mac mini 上的检查脚本。
2. Mac mini 在用户登录后立即检查，此后每 300 秒比对上游、镜像、Max 和已发布版本。有待同步或待发布的提交时，通过 `workflow_dispatch` 调用 [Max updates](../.github/workflows/max-updates.yml)，并传入 `automatic=true`。没有变化时不会产生 Actions 运行记录。Max 分支推送和手动运行仍然有效。[打包任务](../.github/workflows/max-release.yml) 排队时仍能同步，轮到它时会重新核对最新提交和版本。
3. 同步器拒绝覆盖已分叉的主分支。镜像更新后，GitHub 合并 API 把它合入 Max。自动合并的提交以 `[max-sync]` 开头，推送时跳过重复触发，由原任务继续发布。冲突、令牌失效或测试失败时，Actions 标红，已发布版本继续可用。通知方式取决于 GitHub 个人 Actions 通知设置。
4. 只读构建任务在 Mac mini 上检出合并后的确切提交，先检查内核，再运行 Max 和更新相关测试，编译并压缩应用。打包后再次核对 ZIP 中的内核来源、修订号、Current 链接和框架版本。已经发布过的提交不会重打包。工具链或安全数据暂时不可用时，下次调度会再试。同一提交因明确的内核落后、测试、编译或签名错误而失败时，修复后推送或在 Actions 选择 Run workflow 重试。
5. 两个任务使用同一台专用 Mac mini，通过工作区旁的临时目录交接安装包。发布任务核对构建任务传递的 SHA-256，只从触发版本读取签名和发布脚本，单独下载并校验 Sparkle 工具。它检查包内的标识、版本、更新源和公钥，签名及复核 ZIP 和 appcast.xml，发布到 `max-v1.0.N`。成功后删除交接副本。保留签名密钥和已发布的版本号。不要手工发布另一个 Latest 版本覆盖更新入口。

## 内核监控与发布保护

Mac mini 的 `com.byte92.cra.max-engine` 登录时运行，此后每小时检查一次。它核对 Latest 的标签、提交和三个附件，再只读取该提交的内核清单与补丁。即使同步冲突或打包失败，监控仍能检查用户拿到的版本。它不启动浏览器，也不运行发行标签里的代码。

- [Max 检查策略](../scripts/max-update/engine_policy.py) 复用 [Cra 检查器](../scripts/engine-security.py)，比对 Chrome Mac 稳定版推送比例、桌面版安全公告、Chromium 分支记录和 Cra 已移植的补丁。已知缺失、修复无法核实或数据不可用时，发现即告警。高危、严重和已遭利用的缺失修复优先标为 critical。
- 普通版本落后满 24 小时告警。Chrome 优先用广泛推送起始时间，缺失时用首次观察时间。单独的 Cra 修订号落后从首次观察计时。持续相同的告警每天最多提醒一次，新风险立即提醒。24 小时只用于提醒，构建检查发现落后于广泛推送的 Chrome 或有未确认修复就会阻止发布。它不会自行替换上游签入的内核或校验值。
- 告警显示在 Mac mini 通知中心，并触发只读的 [Max engine watch](https://github.com/byte92/cra/actions/workflows/max-engine.yml) 复查。告警触发的运行标红，摘要显示独立复查结果。个人通知取决于 macOS 和 GitHub Actions 通知设置。GitHub 暂时不可用时，下个周期重试。手动选择 manual 只复查，不触发构建。
- [发布器](../scripts/max-update/publish.py) 遇到网络中断、限流或服务端临时故障，依次等待 5、15、45 秒重试。每次核对标签、目标提交和草稿，跳过完全一致的附件，只清理空的 starter 占位。三个文件的长度和 SHA-256 都匹配才设为 Latest。内容冲突或用尽重试次数会停止，保留旧版和暂存包。可在原工作流重跑失败的发布任务以复用暂存包。

更新监控脚本或上游检查器后，在 Mac mini 从审阅过的 Max 工作区重新运行安装脚本。它先在线预检，再更新独立的用户服务。该服务与五分钟同步任务各自保存状态。只读预检和查看记录可使用以下命令。

```bash
/usr/bin/python3 -I scripts/max-update/engine_watch.py --check-only
# 安装或更新时执行
scripts/max-update/install-engine-timer.sh
launchctl print "gui/$(id -u)/com.byte92.cra.max-engine"
tail -20 "$HOME/Library/Application Support/OruEngineWatch/watch.log"
```

## Mac mini 运行器

[专用 runner](https://github.com/byte92/cra/settings/actions/runners) 名为 `mac-mini-cra-max`，只注册在这个仓库，只有 `cra-max-mini` 标签。GitHub 托管的 Linux 任务做同步、版本规划和状态回报，Mac mini 负责定时检查、测试、编译、签名与上传。Mac mini 需要保持开机、联网且用户已登录。休眠或退出登录会暂停检查，锁屏不影响运行。运行器工作目录为 `~/actions-runner/cra-max`，通过用户 LaunchAgent 启动，专用 Xcode 位于 `~/actions-runner/cra-max-tools/Xcode.app`。

定时检查使用独立的用户服务 `com.byte92.cra.max-sync` 和当前用户的 GitHub CLI 登录。检查脚本安装在 `~/Library/Application Support/CraMaxSync/`，不会从 runner 的工作目录加载代码。更新时，在 Mac mini 上审阅并运行 [install-timer.sh](../scripts/max-update/install-timer.sh) 和同目录的 [poll.py](../scripts/max-update/poll.py)。安装器先做只读检查，再更新服务。仅查看状态可运行以下命令。

```bash
launchctl print "gui/$(id -u)/com.byte92.cra.max-sync"
tail -20 "$HOME/Library/Application Support/CraMaxSync/poll.log"
/usr/bin/python3 -I "$HOME/Library/Application Support/CraMaxSync/poll.py"
```

发起同步后，若同一组上游与 Max 提交仍待合并，最多每小时重试一次，任一方有新提交立即恢复正常检查。网络请求失败且未确认触发时，下一个周期再检查。手动重试时保留 `automatic` 未勾选。GitHub 上的 CI 仅保留 main 推送和 PR 触发。此 fork 在 Actions 中停用了 Nightly、Engine updates、Discord iPhone release post、Draft housekeeping 和 Ideas housekeeping。上游的镜像分支保留原始文件。

这是公开仓库。保留所有外部贡献者的工作流审批要求。不要批准未经审查、能访问这台机器的工作流，不要让 PR 事件指定这个标签。专用 HOME 和 GitHub CLI 配置能隔开普通设置，无法隔离同一个系统用户拥有的文件。合并上游代码代表信任它的构建脚本。签名密钥由 GitHub 在发布步骤注入，不写入工作区。

## 维护

同步默认使用 GitHub 内置令牌。只有更新镜像或合并分支因缺少 Workflows 权限被明确拒绝时，才改用 `max-updates` 环境的 `CRA_SYNC_TOKEN` 重试一次。该细粒度令牌只需授权 `byte92/cra` 的 Contents 和 Workflows 写权限。到期时，在同一环境更新密钥后手动运行 Max updates，保留 `automatic` 未勾选。手动检查会验证令牌能否登录 GitHub，实际写权限在遇到工作流变更时验证。不要把令牌写进代码、日志或 Mac mini 的定时脚本。

签名密钥保存在本机钥匙串的 `byte92-cra-max` 账户，GitHub 使用限 Max 分支的 `max-updates` 环境下的 `MAX_SPARKLE_PRIVATE_KEY`。只在发布步骤注入私钥。不要把浏览器的 OpenAI API 密钥放到 CI。更换签名密钥前需要规划旧版本信任链。

发生冲突时，在干净工作区执行以下命令，并在合并冲突处暂停。确认差异、解决冲突并完成合并提交后，运行测试再推送 Max 分支。

```bash
git fetch origin
git switch feat/max-openai-compatible
git pull --ff-only origin feat/max-openai-compatible
git merge origin/main
python3 -m unittest discover -s scripts/max-update
swift test --package-path Packages/CraCore
scripts/test-max-remote.sh
scripts/test-max-remote-actions.sh
scripts/test-ask-on-page-lifecycle.sh
scripts/test-package-max.sh
git push origin feat/max-openai-compatible
```

自动化只更新 GitHub 上的仓库和发行包，不会改写本地源码工作区。
