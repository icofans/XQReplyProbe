# XQReplyProbe

XQReplyProbe 是一个非官方的 iOS 微信 AI 回复建议插件。它按会话开启：在本机筛选已经加载的聊天，再将选中的内容发给你设置的模型。候选可点击填入空草稿；支持的文字输入场景下，长按可直接发送。插件不会自动发送微信消息。

## 使用

插件通过微信的运行时类识别宿主，不要求固定 Bundle ID。修改 Bundle ID 后仍需确认动态库实际加载；第三方签名工具和微信版本的兼容性以真机验证为准。

1. 用完整 Xcode 在 Mac 上运行 `bash build.sh --public`（另需 Python 3）。产物在 `dist/public/XQReplyProbe.dylib`，目标架构为 iOS arm64，最低构建目标为 iOS 14；不代表每个微信版本均已验证。
2. 打开聊天建议栏的设置，在「模型服务」选择「自定义」，填写 HTTPS 地址、模型、API Key 和对应的 Chat Completions 或 Responses 协议。先点「测试连接」，再保存。公开构建不内置 Key。
3. 在聊天中开启 AI 回复建议。点「上下文」可检查将发送的选段；点「换一批」可重新生成。默认「自然」风格请求 2～3 条，实际展示接口返回的有效候选。
4. 语音消息默认复用微信已经生成的转写结果。设置中可按当前会话开启「自动转写当前聊天语音」。插件只对当前页面可见、匹配会话且微信报告未缓存的语音调用微信转写入口：触发至少间隔 5 秒，同条语音在微信本次运行期间不自动重试。入口不存在或签名不匹配时请手动转写。未取得的转写不进上下文，只计入诊断；自动转写由微信处理，是否联网和留存以微信规则为准。

## 隐私

- 图片只在设备上进行文字识别。尚未识别、识别失败或没有识别到文字的图片不进入聊天上下文，也不会发给模型接口。
- 聊天内容只发往所选生成接口。开启可选的 JEV 判断后，上下文和用于排序的候选还会发往你配置的 JEV 接口。插件没有自建中转服务器。
- 插件不把聊天正文、图片识别或语音转写文字、候选写入磁盘或插件日志。用户填写的 Key 保存在 iOS Keychain；测试连接只发送固定测试文字。接口方是否留存请求以其隐私政策为准。
- 默认构建和 `--public` 都会忽略环境中的内置 Key 和私有配置文件。维护者仅在本机需要时才用 `RP_BUILTIN_CONFIG_FILE="$PWD/builtin.env" bash build.sh --private`；该模式会将 Key 写入二进制，可被提取，**不要发布私有构建**。

## 开发

- `Sources/ReplyProbe.m`：会话生命周期、设置和建议流程。
- `Sources/RPFeatures.m`：角色识别、`NLTokenizer` 本地选段和用量管理。
- `Sources/RPJevClient.m`：生成与可选 JEV 请求、候选解析和耗时诊断。
- `Sources/RPReplyBar.m`、`Sources/RPMedia.m`：建议栏与媒体文字处理。

运行 `bash Scripts/test.sh` 执行 Mac 模拟测试，不需要真实 Key，也不联系模型服务。导出待审阅的源码时运行 `bash Scripts/export_source.sh`，它会生成 `dist/XQReplyProbe-source-preview.zip`，不包含 `.git`、私有配置或构建产物。

## GitHub Actions

- **公开 CI**：推送、Pull Request 或手动运行时，在 macOS runner 上执行测试并构建无密钥的 `.dylib`。产物在对应运行的 Artifacts 中，不会自动创建 Release。
- **公开测试预发布**：在 **Settings → Environments → `public-test-build` → Environment secrets** 添加 `QINIU_TEST_API_KEY` 和 `ANTDIGITAL_TEST_API_KEY`。只填愿意公开、可轮换且限额的测试 Key。在默认分支手动运行 **Public test release**，勾选确认后创建 `v<版本>-test` 预发布，附源码包、动态库和校验值。源码不含 Key，动态库里的测试 Key 可被提取。
- **私有 Release**：在单独的私有仓库里，到 **Settings → Environments → `private-build` → Environment secrets** 添加 `QINIU_API_KEY` 和 `ANTDIGITAL_API_KEY`，不要放到普通 Variables。在默认分支手动运行 **Private release with built-in keys**，两个 Key 都必填。建议将环境限制在默认分支，并在 GitHub 套餐支持时开启审批。
- 版本号取自 `Sources/ReplyProbe.m`，同名 tag 已存在时停止，不覆盖。Release 附上 `XQReplyProbe-<版本>-source.zip`、`XQReplyProbe.dylib` 和 `RELEASE-SHA256.txt`。源码是白名单导出，不含密钥。不要把含私有 Key 的动态库转发到公开 Release。

## 参考

风格和判断协议参考 [JEV Jarvis](https://github.com/jev-chat/jev-chat-jarvis-ios)。本地筛选参考 [LaMP](https://aclanthology.org/2024.acl-long.399/) 的检索式个性化思路，没有引入外部模型权重或检索服务。
