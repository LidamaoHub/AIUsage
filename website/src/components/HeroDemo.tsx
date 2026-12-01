import { useEffect, useRef, useState } from 'react'
import { ArrowUpRight, Bell, ChartNoAxesColumnIncreasing, ChevronDown, Pause, Play, RefreshCw, Settings } from 'lucide-react'
import { Button } from './ui/button'
import './hero-demo.css'

type Agent = 'Codex' | 'Antigravity'
type HistoryView = 'activity' | 'resets'
type EventKind = 'grant' | 'reset'

// Entirely illustrative: this demo never queries an account or requests notifications.
const scenes = [
  { duration: 3500, view: 'activity', agent: 'Codex', quota: [72, 41, 86, 34], event: null, label: '剩余额度' },
  { duration: 3500, view: 'activity', agent: 'Codex', quota: [64, 38, 81, 31], event: null, label: '使用活跃度' },
  { duration: 3500, view: 'activity', agent: 'Antigravity', quota: [64, 38, 81, 31], event: null, label: '切换 agent' },
  { duration: 2500, view: 'resets', agent: 'Codex', quota: [64, 38, 81, 31], event: null, label: '重置记录' },
  { duration: 5000, view: 'resets', agent: 'Codex', quota: [64, 38, 81, 31], event: 'grant', label: '重置卡发放' },
  { duration: 5000, view: 'resets', agent: 'Antigravity', quota: [64, 38, 81, 31], event: 'reset', label: '完全重置预告' },
] as const

const weekdays = ['一', '二', '三', '四', '五', '六', '日']
const cells = Array.from({ length: 26 * 7 }, (_, index) => index)
const events: Record<Agent, Readonly<Record<number, EventKind>>> = {
  Codex: { 16: 'reset', 43: 'grant', 78: 'reset', 116: 'grant', 141: 'reset', 172: 'grant' },
  Antigravity: { 29: 'grant', 65: 'reset', 98: 'reset', 127: 'grant', 154: 'reset', 172: 'reset' },
}

function QuotaWindow({ title, value, reset, tone }: { title: string; value: number; reset: string; tone: string }) {
  return <div className={`demo-window demo-tone-${tone}`}>
    <div className="demo-window-heading"><span>{title}</span><span className="demo-remaining">剩余 <strong>{value}%</strong></span></div>
    <div className="demo-window-bottom"><span>恢复 {reset}</span><div className="demo-segments" role="meter" aria-label={`${title}剩余额度（示意）`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={value}>{Array.from({ length: 24 }, (_, index) => <span key={index} data-filled={index < Math.round(value / 100 * 24)} />)}</div></div>
  </div>
}

export default function HeroDemo() {
  const [step, setStep] = useState(0)
  const [playback, setPlayback] = useState<boolean | null>(null)
  const [reducedMotion, setReducedMotion] = useState(true)
  const [inView, setInView] = useState(false)
  const [pageVisible, setPageVisible] = useState(true)
  const [focusWithin, setFocusWithin] = useState(false)
  const [hoverEvent, setHoverEvent] = useState<{ kind: EventKind; index: number } | null>(null)
  const figureRef = useRef<HTMLElement>(null)
  const scene = scenes[step]
  const wantsPlayback = playback ?? !reducedMotion
  const running = wantsPlayback && inView && pageVisible && !focusWithin && !hoverEvent
  const event = hoverEvent?.kind ?? scene.event

  useEffect(() => {
    const media = window.matchMedia('(prefers-reduced-motion: reduce)')
    const updateMotion = () => setReducedMotion(media.matches)
    const updateVisibility = () => setPageVisible(!document.hidden)
    updateMotion()
    updateVisibility()
    media.addEventListener('change', updateMotion)
    document.addEventListener('visibilitychange', updateVisibility)
    const figure = figureRef.current
    const observer = new IntersectionObserver(([entry]) => setInView(entry.isIntersecting), { threshold: 0.15 })
    if (figure) observer.observe(figure)
    return () => {
      media.removeEventListener('change', updateMotion)
      document.removeEventListener('visibilitychange', updateVisibility)
      observer.disconnect()
    }
  }, [])

  useEffect(() => {
    if (!running) return
    const timer = window.setTimeout(() => setStep(current => (current + 1) % scenes.length), scene.duration)
    return () => window.clearTimeout(timer)
  }, [running, scene.duration, step])

  function selectScene(view: HistoryView, agent: Agent = scene.agent) {
    setPlayback(false)
    setHoverEvent(null)
    const target = scenes.findIndex(item => item.view === view && item.agent === agent && !item.event)
    // Reset records for Antigravity use its explicit reset-preview scene.
    setStep(target < 0 ? 5 : target)
  }

  function restart() {
    setHoverEvent(null)
    setStep(0)
    setPlayback(true)
  }

  return <figure className="hero-preview demo-figure" ref={figureRef} aria-label="额度观察动态界面演示">
    <div className="demo-panel" data-running={running} onFocusCapture={() => setFocusWithin(true)} onBlurCapture={e => { if (!e.currentTarget.contains(e.relatedTarget)) setFocusWithin(false) }}>
      <div className="demo-topbar"><div className="demo-brand"><ChartNoAxesColumnIncreasing className="brand-mark" aria-hidden="true" /><span>额度观察</span></div><div className="demo-toolbar"><span>采样 00:12:03</span><button onClick={restart} aria-label="重新播放界面演示"><RefreshCw /></button><Settings aria-hidden="true" /></div></div>
      <div className="demo-quota-grid">
        <section className="demo-agent" aria-label="Codex 额度示意"><h3>Codex</h3><p className="demo-expiry">重置卡 12/07 23:59 到期</p><QuotaWindow title="5 小时" value={scene.quota[0]} reset="02:40" tone="cyan" /><QuotaWindow title="一周" value={scene.quota[1]} reset="12/03 18:00" tone="violet" /></section>
        <section className="demo-agent" aria-label="Antigravity 额度示意"><div className="demo-agent-heading"><h3>Antigravity</h3><ChevronDown aria-hidden="true" /></div><p className="demo-model">Gemini · 原生模型</p><QuotaWindow title="5 小时" value={scene.quota[2]} reset="02:40" tone="yellow" /><QuotaWindow title="一周" value={scene.quota[3]} reset="12/03 18:00" tone="pink" /></section>
      </div>

      <section className="demo-history" aria-label="活跃度与重置记录示意">
        <div className="demo-history-toolbar"><div className="demo-tabs" role="group" aria-label="演示内容"><button aria-pressed={scene.view === 'activity'} onClick={() => selectScene('activity')}>使用活跃度</button><button aria-pressed={scene.view === 'resets'} onClick={() => selectScene('resets')}>重置记录</button></div><div className="demo-switch" role="group" aria-label="演示 agent">{(['Codex', 'Antigravity'] as const).map(agent => <button key={agent} aria-pressed={scene.agent === agent} onClick={() => selectScene(scene.view, agent)}>{agent}</button>)}</div></div>
        <div className="demo-wall-area">
          <div className="demo-weekdays" aria-hidden="true">{weekdays.map(day => <span key={day}>{day}</span>)}</div>
          <div className="demo-wall" data-view={scene.view} data-agent={scene.agent} aria-label={scene.view === 'activity' ? `${scene.agent} 使用活跃度示意` : `${scene.agent} 公开重置事件示意`}>
            {cells.map(index => {
              const kind = events[scene.agent][index]
              const active = ((index * 13 + Math.floor(index / 7) * 3 + (scene.agent === 'Codex' ? 0 : 17)) % 23)
              const level = index < 7 ? 'empty' : active < 5 ? '0' : active < 10 ? '1' : active < 16 ? '2' : active < 21 ? '3' : '4'
              const recent = index === 179 || index === 180
              const focused = index === (hoverEvent?.index ?? 172) && !!event
              const cellClass = `demo-cell ${scene.view === 'activity' ? `demo-level-${recent && step > 0 ? '4' : level}` : kind ? `demo-event-${kind}` : 'demo-level-0'}${focused ? ' is-highlighted' : ''}`
              return kind && scene.view === 'resets' ? <button key={index} className={cellClass} aria-label={`${kind === 'grant' ? '重置卡发放' : '额度重置'}公告示意`} aria-describedby={focused ? 'demo-event-detail' : undefined} onPointerEnter={() => setHoverEvent({ kind, index })} onPointerLeave={() => setHoverEvent(null)} onFocus={() => setHoverEvent({ kind, index })} onBlur={() => setHoverEvent(null)} onClick={() => { setHoverEvent({ kind, index }); setPlayback(false) }} /> : <span key={index} className={cellClass} aria-hidden="true" />
            })}
          </div>
          <div className="demo-event-bubble" id="demo-event-detail" data-visible={scene.view === 'resets' && !!event} data-kind={event ?? 'grant'} aria-hidden={scene.view !== 'resets' || !event}>
            <div className="demo-bubble-heading"><span className={`demo-event-dot demo-event-${event ?? 'grant'}`} /><strong>{event === 'reset' ? '完全重置预告' : '重置卡发放'}</strong><span>{event === 'reset' ? '预告' : '公告'}</span></div>
            <p>{event === 'reset' ? 'Gemini 额度重置计划已公布。' : '新的重置卡发放公告已收录。'}</p><div className="demo-bubble-source"><span>公开公告 · 内容示意</span><ArrowUpRight aria-hidden="true" /></div>
          </div>
        </div>
        <div className="demo-months" aria-hidden="true"><span>6月</span><span>8月</span><span>10月</span><span>11月</span><span>12月1日</span></div>
        <div className="demo-notice" data-visible={scene.event === 'reset'} aria-hidden={scene.event !== 'reset'}><Bell aria-hidden="true" /><div><strong>发现新的重置计划</strong><span>Antigravity · 完全重置预告</span></div></div>
      </section>
    </div>
    <figcaption className="demo-caption"><span>界面演示<span className="demo-caption-divider">·</span>{scene.label}</span><Button variant="ghost" size="sm" className="demo-playback" onClick={() => { setHoverEvent(null); setPlayback(!wantsPlayback) }} aria-label={wantsPlayback ? '暂停界面演示' : '播放界面演示'}>{wantsPlayback ? <Pause aria-hidden="true" /> : <Play aria-hidden="true" />}<span>{wantsPlayback ? '暂停' : '播放'}</span></Button></figcaption>
  </figure>
}
