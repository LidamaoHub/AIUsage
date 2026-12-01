# AIUsage · 额度观察

Your AI quotas, at a glance.

原生 macOS 菜单栏工具，在一个紧凑面板中查看 **Codex** 与 **Antigravity** 的剩余额度、使用活跃度和公开重置公告。

[官网与下载](https://quota-observer.pages.dev/) · [发行版本](https://github.com/LidamaoHub/AIUsage/releases) · [问题反馈](https://github.com/LidamaoHub/AIUsage/issues)

![AIUsage 界面示意](website/public/images/app-preview.png)

> 图片与官网动画为界面示意。实际额度由官方 CLI 返回，活跃历史从启用采样后积累。

## 功能

- **额度卡片**：彩色分段条显示官方返回的短时、每周窗口和恢复时间，缺失数据不补成 0。
- **多模型分组**：Antigravity 优先展示 Gemini 原生组，Claude / GPT 等其他组按需展开。
- **使用活跃度**：每 3 分钟采样，本地 SQLite 记录必要的规范化额度历史，按 agent 展示每日活跃墙。
- **重置记录**：珍珠白表示重置卡发放，粉色表示额度重置；悬停或点击查看公告与来源。
- **重置提醒**：新明确预告和确认公告可发送系统通知；同一事件去重，首次加载不补发历史。
- **连接引导**：检测官方 CLI，由用户触发安装与官方登录，再验证连接。

公开公告不代表个人账号已到账。活跃强度根据额度变化估算，不是精确 Token 数或计费记录。

## 下载与使用

当前预览版面向 **Apple Silicon / macOS 14.5+**，使用临时签名，尚未经过 Apple 公证。

1. 从[官网](https://quota-observer.pages.dev/)或 [Releases](https://github.com/LidamaoHub/AIUsage/releases) 下载 ZIP，并解压。
2. 将「额度观察.app」移入应用程序，打开后点击屏幕顶部菜单栏图标。
3. 按引导连接 Codex 或 agy 官方 CLI。安装、登录均需手动触发，两个服务可分别连接。

如 macOS 阻止打开，先确认下载来源可信，再参考 [Apple 官方说明](https://support.apple.com/zh-cn/102445)。本项目不提供关闭 Gatekeeper 的绕过命令。

「额度观察」是当前 App 的中文名称，AIUsage 是项目英文名称。内部 Bundle ID 与本地数据目录保留，以兼容已有安装。

## 隐私

- Codex 通过官方 `codex app-server --stdio` JSON-RPC 查询；Antigravity 通过官方 `agy /usage` 查询。
- 登录凭据与续期由官方 CLI 管理。本 App 不直接读取官方凭据文件、钥匙串、官方数据库、聊天记录或项目源码。
- 不启动模型对话，不调用私有额度接口，不通过日志、CDP 或注入获取令牌。
- 活跃历史保存在本机 `~/Library/Application Support/QuotaObserver/activity.sqlite`，不上传额度或账号数据。
- 重置提醒只请求公开公告源，不携带个人额度与账号数据。
- 设置中可分别关闭额度自动采样与公告通知。

## 本地构建

需要 macOS、Xcode 命令行工具、Swift 5.10+。App 运行不需要 Python、Node 或 Homebrew；Python 仅用于开发检查与打包。

```sh
swift test
bash scripts/build-app.sh
python3 scripts/test-terminal-helper.py .build/release/QuotaAction
```

产物为 `dist/额度观察.app`。构建不会安装官方 CLI、发起登录、启动 App 或覆盖 `/Applications`。

普通测试使用模拟协议，不查询真实账号；公开公告联网检查默认跳过，可显式运行：

```sh
QUOTA_PUBLIC_FEED_SMOKE=1 swift test --filter PublicFeedSmokeTests
```

视觉、真实 CLI 兼容性和 macOS 通知横幅由用户手动验收，详见 [验收清单](docs/ACCEPTANCE.md)。

## 网站与自动发布

网站源码在 `website/`，使用 React、Vite、shadcn/ui 与 lucide-react，部署在 Cloudflare Pages。

```sh
cd website
npm ci
npm run dev
npm run build
```

GitHub Actions：

- `Checks`：main 更新或 PR 时运行 Swift 模拟测试、App 构建和网站构建。
- `Publish website`：main 的网站变更自动部署；需在仓库 Actions Secrets 配置 `CLOUDFLARE_API_TOKEN` 与 `CLOUDFLARE_ACCOUNT_ID`。未配置时明确跳过发布。
- `Release macOS app`：推送与 App 版本一致的 `v*` 标签后，构建 Apple Silicon 预览包，发布 ZIP、SHA-256 与版本清单到 GitHub Releases。

发行流程仍采用临时签名，不代表完成 Apple 公证。令牌只放环境变量或仓库 Secrets，不提交到 Git。

## 许可与致谢

项目采用 **GNU AGPLv3（AGPL-3.0-only）**，完整条款见 [LICENSE](LICENSE)。允许个人、工作和商业使用；分发软件及修改版时须遵守对应源码提供与相同许可证要求。用修改版提供网络交互服务时，须按第 13 条向交互用户提供该修改版的对应源码。私人修改并不一律要求向公众发布。

App 为独立 SwiftUI / C 实现，没有第三方 Swift 运行包。协议与控制流参考见 [第三方说明](docs/THIRD_PARTY.txt) 与 [来源索引](docs/SOURCE_REFERENCES.json)。网站保留其第三方组件各自的授权，见 [网站第三方说明](website/THIRD_PARTY_NOTICES.md)。

AIUsage 与 OpenAI、Google 或其产品无隶属、赞助或官方背书关系。Codex、Antigravity 等名称与商标归其权利人所有。
