import { listen } from '@tauri-apps/api/event'
import { Command } from 'cmdk'
import { Activity, Archive, FolderOpen, Gamepad2, Gauge, Globe, House, Image, Layers, Minus, MonitorCog, Play, Puzzle, Rocket, ScanLine, Search, Settings, SlidersHorizontal, Sparkles, Square, Terminal, Trophy, X, Cpu, type LucideIcon } from 'lucide-react'
import { Dialog as D } from 'radix-ui'
import { useEffect, useState, type ComponentType } from 'react'
import { createRoot } from 'react-dom/client'
import { UpdateButton, useUpdates } from './updates'
import { Toaster } from 'sonner'
import { call, type OptiScaler as OptiScalerStatus } from './api'
import './index.css'
import { tr } from './i18n'
import { Boost } from './pages/boost'
import { Controls } from './pages/controls'
import { General } from './pages/general'
import { Advanced, Effects, Picture, Upscaling, World } from './pages/graphics'
import { Home, useTensor } from './pages/home'
import { Launch } from './pages/launch'
import { MyPc } from './pages/mypc'
import { OptiScaler } from './pages/optiscaler'
import { Console, Diagnostics, Mods, Saves } from './pages/tools'
import { announce, Trophies } from './pages/trophies'
import { NoticeWindow } from './notice'
import { AppProvider, appWindow, fail, useApp } from './store'
import { cn, Confirm, Side, SideNav } from './ui'

type Entry = [id: string, icon: LucideIcon, page: ComponentType, en: string, russian: string]

/** The dock's places. One with more pages than one lists them on the left. */
const DOCK: [icon: LucideIcon, en: string, russian: string, pages: Entry[]][] = [
  [House, 'Home', 'Главная', [['home', House, Home, 'Home', 'Главная']]],
  [Trophy, 'Trophies', 'Трофеи', [['trophies', Trophy, Trophies, 'Trophies', 'Трофеи']]],
  [
    MonitorCog,
    'Graphics',
    'Графика',
    [
      ['mypc', Cpu, MyPc, 'For my PC', 'Под мой ПК'],
      ['graphics', Image, Picture, 'Image', 'Изображение'],
      ['upscaling', ScanLine, Upscaling, 'Upscaling', 'Апскейл'],
      ['effects', Sparkles, Effects, 'Effects', 'Эффекты'],
      ['world', Globe, World, 'World', 'Мир'],
      ['advanced', SlidersHorizontal, Advanced, 'Advanced', 'Расширенные'],
      ['boost', Gauge, Boost, 'Performance', 'Оптимизация'],
      ['optiscaler', ScanLine, OptiScaler, 'OptiScaler', 'OptiScaler'],
    ],
  ],
  [Gamepad2, 'Controls', 'Управление', [['controls', Gamepad2, Controls, 'Controls', 'Управление']]],
  [
    Cpu,
    'Engine',
    'Движок',
    [
      ['launch', Rocket, Launch, 'Launch', 'Запуск'],
      ['mods', Puzzle, Mods, 'Mods', 'Моды'],
      ['diagnostics', Activity, Diagnostics, 'Diagnostics', 'Диагностика'],
      ['console', Terminal, Console, 'Console', 'Консоль'],
    ],
  ],
  [Archive, 'Saves', 'Сохранения', [['saves', Archive, Saves, 'Saves', 'Сохранения']]],
  [Settings, 'Launcher', 'Лаунчер', [['general', Settings, General, 'Launcher', 'Лаунчер']]],
]
const ALL = DOCK.flatMap(([, , , pages]) => pages)

/** OptiScaler no longer comes with the launcher: its page is there only to look after one already in the engine. */
function useShown() {
  const larpExe = useApp().config.paths.larpExe
  const [installed, setInstalled] = useState(false)
  useEffect(() => {
    setInstalled(false)
    if (!larpExe) return
    let gone = false
    call<OptiScalerStatus>('optiscaler_status', { larpExe }).then(
      now => !gone && setInstalled(now.installed),
      () => {},
    )
    return () => void (gone = true)
  }, [larpExe])
  return ([id]: Entry) => id !== 'optiscaler' || installed
}

function Palette({ open, setOpen, go }: { open: boolean; setOpen: (open: boolean) => void; go: (page: string) => void }) {
  const { ready, busy, start, stop, config } = useApp()
  const shown = useShown()
  const run = (action: () => void) => () => {
    setOpen(false)
    action()
  }
  const item = 'flex h-9 items-center gap-3 rounded-xl px-3 data-[selected=true]:bg-hover'
  const icon = 'size-4 text-faint'
  return (
    <D.Root open={open} onOpenChange={setOpen}>
      <D.Portal>
        <D.Overlay className="fixed inset-0 z-40 bg-black/45" />
        <D.Content aria-describedby={undefined} className="animate-in fixed top-[16%] left-1/2 z-50 w-[520px] -translate-x-1/2 glass-pop overflow-hidden rounded-3xl border shadow-2xl outline-none">
          <D.Title className="sr-only">{tr('Search', 'Поиск')}</D.Title>
          <Command label={tr('Search', 'Поиск')}>
            <Command.Input autoFocus placeholder={tr('Where to or what to do', 'Куда перейти или что сделать')} className="h-12 w-full border-b bg-transparent px-5 outline-none placeholder:text-faint" />
            <Command.List className="max-h-80 overflow-y-auto p-2">
              <Command.Empty className="px-3 py-6 text-muted">{tr('Nothing found', 'Ничего не нашлось')}</Command.Empty>
              {busy ? (
                <Command.Item className={item} onSelect={run(stop)}><Square className={icon} />{tr('Stop', 'Остановить')}</Command.Item>
              ) : (
                ready && (
                  <>
                    <Command.Item className={item} onSelect={run(() => void start('play'))}><Play className={icon} />{tr('Play', 'Играть')}</Command.Item>
                    <Command.Item className={item} onSelect={run(() => void start('shaders'))}><Layers className={icon} />{tr('Prepare shaders', 'Собрать шейдеры')}</Command.Item>
                  </>
                )
              )}
              {ALL.filter(shown).map(([id, Icon, , en, russian]) => (
                <Command.Item key={id} value={`${en} ${russian}`} className={item} onSelect={run(() => go(id))}>
                  <Icon className={icon} />
                  {tr(en, russian)}
                </Command.Item>
              ))}
              <Command.Item className={item} onSelect={run(() => void call('open_folder', { name: 'logs', paths: config.paths }).catch(fail))}>
                <FolderOpen className={icon} />
                {tr('Open log files', 'Открыть файлы логов')}
              </Command.Item>
            </Command.List>
          </Command>
        </D.Content>
      </D.Portal>
    </D.Root>
  )
}

function Shell() {
  const { playing, busy } = useApp()
  const shown = useShown()
  useUpdates()
  useTensor()
  const [page, setPage] = useState('home')
  const [searching, setSearching] = useState(false)
  const [closing, setClosing] = useState(false)

  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (e.ctrlKey && e.code === 'KeyK') {
        e.preventDefault()
        setSearching(open => !open)
      }
    }
    window.addEventListener('keydown', key)
    const off = listen('close-requested', () => setClosing(true))
    const trophies = announce()
    return () => {
      window.removeEventListener('keydown', key)
      void off.then(stop => stop())
      void trophies.then(stop => stop())
    }
  }, [])

  const Current = ALL.find(([id]) => id === page)![2]
  const [, en, russian, pages] = DOCK.find(([, , , pages]) => pages.some(([id]) => id === page))!
  const places = pages.filter(shown)
  const home = page === 'home'
  const control = 'flex h-full w-11 items-center justify-center text-muted transition-colors hover:bg-hover hover:text-foreground'

  return (
    <div className={cn('flex h-full flex-col', home ? 'sunset' : 'on-black bg-black')}>
      <div data-tauri-drag-region className="flex h-12 shrink-0 items-center">
        <span className="pointer-events-none pl-7 font-display text-[17px] font-bold">TENSOR</span>
        <div data-tauri-drag-region className="h-full flex-1" />
        <UpdateButton />
        {home ? (
          <span className="w-2" />
        ) : (
          <button type="button" className="mr-2 ml-1 flex h-8 items-center gap-2 rounded-full px-3 text-[13px] transition-colors hover:bg-hover" onClick={() => setSearching(true)} title="Ctrl K">
            <Search className="size-4" />
            {tr('Search', 'Поиск')}
          </button>
        )}
        <button type="button" className={control} aria-label={tr('Minimize', 'Свернуть')} onClick={() => void appWindow.minimize()}>
          <Minus className="size-4" />
        </button>
        <button type="button" className={control} aria-label={tr('Maximize', 'Развернуть')} onClick={() => void appWindow.toggleMaximize()}>
          <Square className="size-3" />
        </button>
        <button type="button" className={cn(control, 'hover:bg-foreground hover:text-background')} aria-label={tr('Close', 'Закрыть')} onClick={() => void appWindow.close()}>
          <X className="size-4" />
        </button>
      </div>
      <main className="min-h-0 flex-1 px-6 pt-2 pb-3">
        {home ? (
          <Current />
        ) : (
          <div className="mx-auto flex h-full max-w-[1120px]">
            {places.length > 1 && (
              <Side title={tr(en, russian)}>
                <SideNav label={tr('Section', 'Раздел')} value={page} onChange={setPage} options={places.map(([id, , , en, russian]) => [id, tr(en, russian)])} />
              </Side>
            )}
            <div className="min-w-0 flex-1" key={page}>
              <Current />
            </div>
          </div>
        )}
      </main>
      <nav className={cn('mx-auto mb-6 flex shrink-0 gap-1 rounded-[26px] p-2', home ? 'glass-dock' : 'bg-[#1a1a1a]')}>
        {DOCK.map(([Icon, en, russian, pages]) => {
          const here = pages.some(([id]) => id === page)
          return (
            <button
              key={en}
              type="button"
              aria-current={here ? 'page' : undefined}
              onClick={() => here || setPage(pages[0][0])}
              className={cn('flex w-[98px] flex-col items-center gap-1.5 rounded-[18px] pt-2.5 pb-2 text-[13px] transition-colors', here ? cn('bg-white font-semibold', home ? 'text-[#5b1c4a]' : 'text-black') : 'hover:bg-hover')}
            >
              <Icon className="size-[22px]" strokeWidth={1.9} />
              {tr(en, russian)}
            </button>
          )
        })}
      </nav>
      <Palette open={searching} setOpen={setSearching} go={setPage} />
      <Confirm
        open={closing && busy}
        onClose={() => setClosing(false)}
        title={playing ? tr('Close the game too?', 'Закрыть вместе с игрой?') : tr('Stop and close?', 'Остановить и закрыть?')}
        hint={playing ? tr('The game runs through the launcher. Progress since your last save will be lost.', 'Игра работает через лаунчер. Всё после последнего сохранения пропадёт.') : tr('Finished shaders are kept.', 'Уже собранные шейдеры сохранятся.')}
        action={tr('Close', 'Закрыть')}
        onConfirm={() => void call('quit').catch(fail)}
      />
      <Toaster
        theme="dark"
        position="top-center"
        offset={48} closeButton visibleToasts={3}
        toastOptions={{ className: 'glass-pop', style: { background: 'rgb(26 22 28 / 0.78)', color: 'var(--foreground)', borderColor: 'var(--border)', borderRadius: 18, fontFamily: 'var(--font-sans)' } }}
      />
    </div>
  )
}

createRoot(document.getElementById('root')!).render(
  window.__NOTICE__ ? (
    <NoticeWindow {...window.__NOTICE__} />
  ) : (
    <AppProvider>
      <Shell />
    </AppProvider>
  ),
)
