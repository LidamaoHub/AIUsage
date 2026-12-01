AIUsage（额度观察）是一个原生 macOS 菜单栏额度工具，支持 Codex 与 Antigravity。

0.3.1：采用 AIUsage 英文名称，以 GNU AGPLv3（AGPL-3.0-only）发布源码；安装包包含许可证与版权说明，设置中提供许可证和源码入口。本版兼容原有 Bundle ID 与本地数据目录。

- 分段额度卡片，展示官方 CLI 返回的窗口与恢复时间。
- Antigravity 优先显示 Gemini，其他模型按需展开。
- 每 3 分钟采样，以本地历史生成活跃墙。
- 珍珠白标记重置卡发放，粉色标记额度重置，公告气泡可打开来源。
- 明确预告与确认公告的系统通知，首次加载建立基线，同一事件去重。

适用于 Apple Silicon、macOS 14.5 及以上。本发行版使用临时签名，尚未经过 Apple 公证。下载 ZIP 后解压，将「额度观察.app」移入应用程序；首次打开按引导连接官方 CLI。

公开重置公告不代表个人账号已经到账。活跃强度不是精确 Token 用量。安装包校验值见 SHA256SUMS。

官网：https://quota-observer.pages.dev/
源码：https://github.com/LidamaoHub/AIUsage
