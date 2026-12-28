# 在 macOS 上为 Cra Max 配置 OpenAI 兼容接口

这个分支保留 Apple 智能作为默认选项。即使系统没有向第三方应用提供 Apple 模型，你也可以为下列四项功能指定自己的 Chat Completions 接口。其他依赖 Apple 智能的功能维持原来的条件。

## 构建独立应用

在安装了 Xcode 的 Apple 芯片 Mac 上运行下列命令。

```sh
git clone --branch feat/max-openai-compatible https://github.com/byte92/cra.git
cd cra
scripts/dev.sh --bundle
```

从 Finder 启动 `build/CraDev.app`。它使用独立的 CraDev 数据目录，不会取代已安装的 Cra。上游 README 中的 DMG 下载链接仍指向官方原版。

**请用测试数据试用。** 开发版采用临时签名，新浏览器配置使用模拟加密密钥，无法像正式版一样保护浏览器保存的密码和 Cookie。请勿复制日常浏览器配置或导入真实登录凭据。开发版没有官方自动更新。详见[上游开发说明](development.md#running-a-test-instance)。

## 连接模型

1. 打开 **设置 → AI → Max → OpenAI 兼容接口…**。
2. 填写接口地址、模型 ID 和服务商提供的 API 密钥。密钥字段只填密钥本身，应用会加上 `Bearer`。免鉴权的服务可留空。建议使用单独、限额的测试密钥。
3. 点击 **测试连接**。测试只发送一条简短消息。成功表示能收到 Chat Completions 文本响应，具体模型还要能按提示返回 JSON。网页问答与预览会请求流式输出，客户端也接受普通 JSON 回包。
4. 点击 **保存并使用**，再分别开启希望交给该接口的功能。更换地址、模型或密钥会清空这些授权。改地址时需要重新填写密钥。
5. **改用 Apple 智能** 会停用远程请求并保留接口配置。**清除配置** 会同时删除钥匙串里的配置和密钥。

| 填入的接口地址 | 请求路径 |
| --- | --- |
| `https://api.example.com` | `/v1/chat/completions` |
| `https://gateway.example.com/team/v1` | `/team/v1/chat/completions` |
| `https://gateway.example.com/team/chat/completions` | `/team/chat/completions` |
| `http://127.0.0.1:1234/v1` | `/v1/chat/completions` |

远程地址须使用 HTTPS。本机回环地址允许 HTTP。请填写最终接口地址，客户端拒绝重定向、内嵌账号密码、查询参数和片段。接口配置、密钥与远程授权保存在此 Mac 对应该数据目录的钥匙串条目中，不随 Cra 设置同步。浏览器原有的功能开关仍按原规则保存。

## 哪些数据会发往接口

| 功能 | 触发方式 | 会发送的数据 |
| --- | --- | --- |
| 网页问答 | 在普通网页按 ⌘F 提问 | 当前问题、保留的对话历史、网页标题、协议与域名、部分页面正文 |
| 整理标签页 | 当“今天”有足够的未整理标签页时点击扫帚图标 | 标签页标题、标题缺失时的域名、已有组名 |
| 标签页标题重命名 | 固定一个尚未手动改名的标签页 | 标题和站点域名 |
| 5 秒预览 | 按住 Shift 悬停于链接，部分网站可直接悬停 | 目标网页的标题、协议与域名、描述和部分正文 |

**开启链接预览后，悬停就可能产生请求和费用。** 无痕页面不参与这四项远程功能。请求不携带浏览器 Cookie，不在网址字段中附带路径、查询参数或片段。预览不额外发送搜索词。标题、组名、正文和对话仍可能包含敏感信息，开启前请确认所选服务可以接收这些内容。已经发送的数据不会因关闭开关而从服务商处删除。

## 验证

```sh
swift test --package-path Packages/CraCore --filter MaxRemote
scripts/test-max-remote.sh
```

第二条命令在本机启动临时模拟接口，用虚构数据验证四个服务在 Apple 模型不可用时的请求、流式回答、引用、重试和取消授权。无需真实密钥。

实现参考了 [gwsbhqt 的上游 PR #1143](https://github.com/crabrowser/cra/pull/1143)。该提案只接受本机接口。本分支允许用户明确选择远程 HTTPS 服务。
