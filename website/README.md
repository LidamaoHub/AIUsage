# AIUsage · 额度观察网站

第一版网站设计的 React / Vite 实现，使用 shadcn/ui Button、Dialog 和 lucide-react。静态页面与安装包由同一个 Cloudflare Pages 项目 `quota-observer` 托管。没有账号表单、分析 SDK 或应用额度上传接口。

## 本地开发与发布

```sh
npm ci
npm run dev
```

建议 Node 24。本机有 Rosetta 与原生 Node 时，安装依赖和运行构建请使用同一个架构的 Node，避免原生可选依赖不匹配。

在 Mac 上从项目已有的 `../dist/额度观察.app` 打包：

```sh
npm run package:app
npm run build
npm run deploy
```

打包只校验并压缩现有 app，不安装、不启动、不重新签名。输出 `public/downloads/` 内的版本 ZIP、SHA256SUMS、release.json 和稳定 `/download` 跳转。当前包为 Apple Silicon、macOS 14.5+、临时签名、未经 Apple 公证的预览版。版本号来自 app 的 Info.plist，发版日期需在打包脚本更新。公开包发布后请保持版本 URL 内容不变；新包使用新版本号。

部署脚本优先读取 `CLOUDFLARE_API_TOKEN` 环境变量，否则读取网站上两级目录根部的 `.cloudflare-api-token`。可通过 `CF_TOKEN_FILE` 指定其他位置。Token 只传给部署进程，不写入网页、配置或发布包。默认要求 token 仅返回一个账号；多个账号时设置 `CLOUDFLARE_ACCOUNT_ID`。

## 通过 Git 发布

完整项目仓库为 `LidamaoHub/AIUsage`，网站位于 `website/` 子目录。仓库根 `.github/workflows/website.yml` 会在 main 的网站变更后执行 npm ci、构建与 Wrangler 部署，包含当前版本安装包。需配置 GitHub Actions secrets `CLOUDFLARE_API_TOKEN` 和 `CLOUDFLARE_ACCOUNT_ID`；未配置时明确跳过发布。该方式使用 CI 直接上传，不依赖 Pages 原生 Git 连接。

根目录工作流已设置 `working-directory: website` 与 npm cache 路径。不要提交 token、官方 CLI 登录文件或用户数据库。

## 资产与验收

`public/images/` 为已选设计方向的示意素材，不是真实账号截图。shadcn/ui 组件来源见 THIRD_PARTY_NOTICES.md。系统字体不使用外部字体服务。

首页首图现由 `src/components/HeroDemo.tsx` 与 `hero-demo.css` 实时渲染：23 秒循环演示额度下降、不同 agent 活跃墙、公开发卡／重置公告及通知示意。支持暂停／继续、内容与 agent 手动切换；键盘焦点进入面板、离开首屏或标签页进入后台时停止自动推进。系统开启减少动态时默认静止，仍可手动切换或主动播放。演示只使用本地示意数据，不查询账号、不调用系统通知，也不请求通知权限。原静态产品图保留用于分享预览。

按项目约定，未进行浏览器或 computer use 测试，视觉和交互由用户验收。构建、ZIP 校验和线上 HTTP/文件校验单独记录于 design-qa.md，不等同于视觉验收。
