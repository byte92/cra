# CraDev Max 的同步与更新

[下载当前版本](https://github.com/byte92/cra/releases/latest/download/CraDev.zip) · [运行记录和手动重试](https://github.com/byte92/cra/actions/workflows/max-updates.yml)

仅适用于 Apple Silicon、macOS 14 及以上版本。首次从没有更新源的开发版升级时，先退出正在使用的 CraDev，将新包解压到可写位置，再打开 CraDev.app。请保留原来的应用数据。应用标识仍是 `dk.kildahl.cra.dev`。个人版采用临时本机代码签名，没有 Apple Developer ID 或公证。Sparkle 使用独立的 EdDSA 密钥验证更新，macOS 的首次打开检查仍然适用。

Max 版在「设置 → 关于」显示更新频道 `byte92/cra`。默认每小时检查一次，支持手动检查。系统休眠、网络、用户原有更新偏好和浏览器退出时间都会影响安装时机。普通开发版仍然关闭更新。请勿用官方包覆盖这个版本。

## 工作流

1. `main` 专门跟踪 `crabrowser/cra:main`。默认分支 `feat/max-openai-compatible` 包含个人改动和工作流。GitHub 只从默认分支运行定时任务，修改默认分支时要同步调整工作流和部署环境。
2. [Max updates](../.github/workflows/max-updates.yml) 在每小时第 2、7、12 分钟等时刻检查更新，也接受 Max 分支推送和手动运行。GitHub 可能延迟定时任务。每次同步独立运行。[打包任务](../.github/workflows/max-release.yml) 排队时仍能同步，轮到它时会重新核对最新提交和版本。公开仓库长时间没有活动时 GitHub 可能暂停定时任务，届时在 Actions 页面重新启用。
3. 同步器拒绝覆盖已分叉的主分支。镜像更新后，GitHub 合并 API 把它合入 Max。冲突、令牌无法修改上游工作流或测试失败时，Actions 标红，已发布版本继续可用。通知方式取决于 GitHub 个人 Actions 通知设置。若 GitHub 要求额外工作流权限，先在本地审查差异，再使用有权限的账号同步，不要强推或在仓库中存放个人令牌。
4. 只读构建任务在 Mac mini 上检出合并后的确切提交，运行 Max 和更新相关测试，编译、验证并压缩应用。已经发布过的提交不会重打包。若 Mac mini 工具链检查失败，下次调度会自动再试。相同提交的编译、测试或签名错误在定时运行中跳过，可修复后推送，或在 Actions 选择 Run workflow 重试。
5. 两个任务使用同一台专用 Mac mini，通过工作区旁的临时目录交接安装包。发布任务核对构建任务传递的 SHA-256，只从触发版本读取签名脚本，单独下载并校验 Sparkle 工具。发布成功后删除交接副本。它先检查压缩包内的标识、版本、更新源和公钥，再签名及复核 zip 和 appcast.xml，发布到 `max-v1.0.N`。保留签名密钥和已发布的版本号。不要手工发布另一个 Latest 版本覆盖更新入口。

## Mac mini 运行器

[专用 runner](https://github.com/byte92/cra/settings/actions/runners) 名为 `mac-mini-cra-max`，只注册在这个仓库，只有 `cra-max-mini` 标签。GitHub 托管的 Linux 任务做同步、版本规划和状态回报，Mac mini 负责测试、编译、签名与上传。关机或用户退出登录时，构建可能排队或超时，同步仍由 GitHub 调度。更新后 macOS 要保持用户登录，锁屏不影响运行器。运行器工作目录为 `~/actions-runner/cra-max`，通过用户 LaunchAgent 启动，专用 Xcode 位于 `~/actions-runner/cra-max-tools/Xcode.app`。

这是公开仓库。保留所有外部贡献者的工作流审批要求。不要批准未经审查、能访问这台机器的工作流，不要让 PR 事件指定这个标签。专用 HOME 和 GitHub CLI 配置能隔开普通设置，无法隔离同一个系统用户拥有的文件。合并上游代码代表信任它的构建脚本。签名密钥由 GitHub 在发布步骤注入，不写入工作区。

## 维护

签名密钥保存在本机钥匙串的 `byte92-cra-max` 账户，GitHub 使用限 Max 分支的 `max-updates` 环境下的 `MAX_SPARKLE_PRIVATE_KEY`。只在发布步骤注入私钥。不要把浏览器的 OpenAI API 密钥放到 CI。更换签名密钥前需要规划旧版本信任链。

发生冲突时，在干净工作区执行以下命令，并在合并冲突处暂停。确认差异、解决冲突并完成合并提交后，运行测试再推送 Max 分支。

```bash
git fetch origin
git switch feat/max-openai-compatible
git pull --ff-only origin feat/max-openai-compatible
git merge origin/main
python3 scripts/max-update/test_sync.py
swift test --package-path Packages/CraCore
scripts/test-max-remote.sh
scripts/test-max-remote-actions.sh
scripts/test-ask-on-page-lifecycle.sh
scripts/test-package-max.sh
git push origin feat/max-openai-compatible
```

自动化只更新 GitHub 上的仓库和发行包，不会改写本地源码工作区。
