import { useState } from 'react'
import { ArrowDownToLine, ArrowRight, ChartNoAxesColumnIncreasing, Check, Database, Menu, ShieldCheck, Terminal, X } from 'lucide-react'
import { Button } from './components/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from './components/ui/dialog'
import release from '../public/downloads/release.json'
import HeroDemo from './components/HeroDemo'

type Panel = 'guide' | 'privacy' | 'release' | null
const download = `/downloads/${release.filename}`

function DownloadButton({ compact = false }: { compact?: boolean }) {
  return <Button asChild className={compact ? 'download-button compact' : 'download-button'}>
    <a href={download} download><ArrowDownToLine aria-hidden="true" />下载 macOS 版</a>
  </Button>
}

export default function App() {
  const [panel, setPanel] = useState<Panel>(null)
  const [menuOpen, setMenuOpen] = useState(false)
  const navigate = () => setMenuOpen(false)
  return <>
    <a className="skip-link" href="#main">跳转到主要内容</a>
    <header className="site-header container">
      <a className="brand" href="#" aria-label="AIUsage 额度观察首页"><ChartNoAxesColumnIncreasing aria-hidden="true" className="brand-mark" /><span>AIUsage</span></a>
      <nav className={menuOpen ? 'navigation is-open' : 'navigation'} aria-label="主导航" id="navigation">
        <a href="#features" onClick={navigate}>功能</a>
        <a href="#privacy" onClick={navigate}>隐私</a>
        <button onClick={() => { setPanel('guide'); navigate() }}>使用指南</button>
      </nav>
      <div className="header-actions"><DownloadButton compact /><Button variant="ghost" size="icon" className="menu-toggle" aria-label={menuOpen ? '关闭导航' : '打开导航'} aria-expanded={menuOpen} aria-controls="navigation" onClick={() => setMenuOpen(!menuOpen)}>{menuOpen ? <X /> : <Menu />}</Button></div>
    </header>

    <main id="main">
      <section className="hero container" aria-labelledby="hero-title">
        <div className="hero-copy">
          <h1 id="hero-title">额度一眼掌握，<br />专注不被打断。</h1>
          <p className="hero-description">Codex 与 Antigravity 的剩余额度、<br className="desktop-break" />活跃记录和重置提醒，都在菜单栏里。</p>
          <div className="hero-actions"><DownloadButton /><Button variant="ghost" className="help-button" onClick={() => setPanel('guide')}>安装帮助<ArrowRight aria-hidden="true" /></Button></div>
          <p className="release-meta">v{release.version}<span>·</span>Apple Silicon<span>·</span>macOS 14.5+</p>
          <button className="preview-note text-link" onClick={() => setPanel('release')}>预览版 · 查看版本说明</button>
        </div>
        <HeroDemo />
      </section>

      <section className="features container" id="features" aria-labelledby="features-title">
        <div className="section-heading"><h2 id="features-title">不用切来切去，也能心中有数。</h2></div>
        <div className="feature-grid">
          <article className="feature-card"><div className="feature-art"><img src="/images/quota-windows.png" alt="青色与紫色的分段额度条" width="2210" height="711" loading="lazy" /></div><h3>多服务额度</h3><p>同时关注 Codex 与 Antigravity 的剩余额度与恢复时间，分段进度清晰直观。</p></article>
          <article className="feature-card"><div className="feature-art"><img src="/images/activity-history.png" alt="深浅不同的绿色活跃度方块" width="2211" height="711" loading="lazy" /></div><h3>活跃记录</h3><p>用日历视图记录使用活跃度，切换查看不同 agent。把专注的日子，连成一片绿。</p></article>
          <article className="feature-card"><div className="feature-art"><img src="/images/reset-events.png" alt="珍珠白的重置卡发放记录与粉色的额度重置记录" width="2210" height="712" loading="lazy" /></div><h3>重置提醒</h3><p>关注公开重置预告与发卡公告，新事件及时通知，悬停查看原始来源。</p></article>
        </div>
      </section>

      <section className="container privacy-section" id="privacy" aria-labelledby="privacy-title">
        <div className="privacy-card"><h2 id="privacy-title">登录归官方，记录留本机。</h2><div className="privacy-copy privacy-details"><ul><li><Terminal /><div><h3>通过官方 CLI 连接</h3><p>使用 Codex 与 Antigravity 的官方 CLI，<br />登录与授权交给官方管理。</p></div></li><li><ShieldCheck /><div><h3>不读取聊天记录</h3><p>只关心额度与使用信息，<br />不读取聊天内容或项目源码。</p></div></li><li><Database /><div><h3>活跃历史本地保存</h3><p>必要的额度记录保存在你的设备上。</p></div></li></ul><button className="text-link privacy-link" onClick={() => setPanel('privacy')}>了解隐私设计<ArrowRight aria-hidden="true" /></button></div>
          <div className="connection-flow"><div className="cli-sources"><div><Terminal aria-hidden="true" /><span>Codex 官方 CLI</span><Check aria-hidden="true" /></div><div><Terminal aria-hidden="true" /><span>Antigravity 官方 CLI</span><Check aria-hidden="true" /></div></div><ArrowRight className="connection-arrow" aria-hidden="true" /><div className="connection-destination"><ChartNoAxesColumnIncreasing className="brand-mark" aria-hidden="true" /><span>额度观察</span></div></div>
        </div>
      </section>

      <section className="download-section container" id="download" aria-labelledby="download-title"><h2 id="download-title">把额度观察，放进你的菜单栏。</h2><DownloadButton /><div className="download-details"><span>v{release.version} · {(release.bytes / 1024 / 1024).toFixed(1)} MB · Apple Silicon · macOS 14.5+</span><button className="text-link" onClick={() => setPanel('guide')}>安装说明</button><a className="text-link" href="/downloads/SHA256SUMS" download>SHA-256</a></div></section>
    </main>

    <footer className="site-footer container"><a className="brand footer-brand" href="#"><ChartNoAxesColumnIncreasing className="brand-mark" aria-hidden="true" />AIUsage</a><p>为专注编程的每一天。</p><nav aria-label="页脚导航"><a href="https://github.com/LidamaoHub/AIUsage" target="_blank" rel="noopener noreferrer">GitHub</a><button onClick={() => setPanel('guide')}>使用指南</button><button onClick={() => setPanel('privacy')}>隐私说明</button><button onClick={() => setPanel('release')}>版本记录</button></nav></footer>

    <Dialog open={panel !== null} onOpenChange={open => { if (!open) setPanel(null) }}><DialogContent className="information-dialog"><DialogHeader><DialogTitle>{panel === 'guide' ? '从菜单栏开始' : panel === 'privacy' ? '隐私与连接方式' : `额度观察 v${release.version}`}</DialogTitle><DialogDescription>{panel === 'guide' ? '适用于 Apple Silicon Mac · macOS 14.5 及以上' : panel === 'privacy' ? '账号由官方管理，必要的额度历史保存在本机。' : '2026 年 12 月 1 日 · 预览版 · AGPLv3'}</DialogDescription></DialogHeader>
      {panel === 'guide' && <div className="dialog-body"><ol className="steps"><li><strong>下载并解压</strong><p>下载 ZIP，将「额度观察.app」拖入「应用程序」文件夹。</p></li><li><strong>打开菜单栏面板</strong><p>启动后，点击屏幕顶部菜单栏的额度观察图标。应用主体位于菜单栏。</p></li><li><strong>连接你的服务</strong><p>按引导检测 Codex / agy 官方 CLI，并完成官方登录。安装和登录均由你手动触发。</p></li></ol><div className="install-note"><strong>关于首次打开</strong><p>当前为开发预览版，使用临时签名，尚未经过 Apple 公证。若 macOS 阻止打开，请先确认你信任该下载，再在「系统设置 → 隐私与安全性」中选择「仍要打开」。</p><a href="https://support.apple.com/zh-cn/102445" target="_blank" rel="noopener noreferrer">查看 Apple 官方说明<ArrowRight /></a></div><DownloadButton /></div>}
      {panel === 'privacy' && <div className="dialog-body privacy-prose"><h3>账号与授权</h3><p>通过官方 Codex app-server 与 agy CLI 查询额度；登录和凭据续期由官方 CLI 负责。额度观察不直接读取官方凭据文件、钥匙串、聊天记录或项目源码。</p><h3>本地活跃记录</h3><p>每 3 分钟采样，将必要的规范化额度历史保存在本机 SQLite 中，用于展示每日活跃强度。不把额度变化换算成精确 Token 数。</p><h3>公开公告与通知</h3><p>重置记录来自公开信息源。启用通知后，应用会检查新的明确预告、完全重置和重置卡发放事件；这些公告不代表你的个人账号已到账。检查公开源不携带账号或额度数据。</p><h3>这个网站</h3><p>本站没有接入分析 SDK、广告或账号表单，不接收应用中的额度历史。页面与下载文件由 Cloudflare 托管，其基础设施可能记录常规访问日志。</p><a className="text-link" href="/THIRD_PARTY_NOTICES.txt" target="_blank" rel="noopener noreferrer">第三方组件许可证<ArrowRight /></a></div>}
      {panel === 'release' && <div className="dialog-body"><ul className="release-list"><li>Codex 与 Antigravity 额度卡片，分段展示剩余额度。</li><li>Antigravity 优先展示 Gemini 原生模型，其他模型按需展开。</li><li>本地活跃墙与公开重置记录，支持 agent 切换。</li><li>珍珠白表示重置卡发放，粉色表示额度重置；悬停查看公告来源。</li><li>新的预告与已确认事件可发送系统通知，同一事件去重，首次加载不补发旧记录。</li></ul><p className="muted">此版本面向 Apple Silicon Mac，尚未经过 Apple 公证。页面中的产品图为界面示意。</p><p className="muted">AIUsage 以 AGPLv3 许可发布，允许商业使用。<a className="text-link" href="/LICENSE.txt" target="_blank" rel="noopener noreferrer">查看许可证</a></p><a className="text-link" href="/downloads/SHA256SUMS" download>下载安装包校验值<ArrowRight /></a><DownloadButton /></div>}
    </DialogContent></Dialog>
  </>
}
