import { Check, Download, FolderOpen, Play, Square } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { toast } from 'sonner'
import { call, pickFolder, type Config, type EngineInfo, type Paths, type Saves, type SaveSource } from '../api'
import { backendText } from '../backend-text'
import { locale, plural, tr } from '../i18n'
import { fail, useApp, useFps, useProgress, useTask } from '../store'
import { Button, Progress } from '../ui'

export const megabytes = (bytes: number) => `${Math.round(bytes / 1048576)} ${tr('MB', 'МБ')}`

export function playTime(seconds: number): string {
  const minutes = Math.round(seconds / 60)
  if (minutes < 1) return tr('under a minute', 'меньше минуты')
  if (minutes < 60) return tr(`${minutes} min`, `${minutes} мин`)
  return tr(`${Math.floor(minutes / 60)} h ${minutes % 60} min`, `${Math.floor(minutes / 60)} ч ${minutes % 60} мин`)
}

export const when = (unix: number) =>
  new Date(unix * 1000).toLocaleString(locale(), { day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' })

/** Settings made before TENSOR was the one engine move over to it, once, as the launcher opens. */
export function useTensor() {
  const { config, adoptConfig, busy } = useApp()
  const asked = useRef(false)
  useEffect(() => {
    if (asked.current || busy) return
    asked.current = true
    if (config.launch.engine === 'aura' && config.paths.larpExe) call<Config>('use_tensor', { config }).then(adoptConfig).catch(fail)
  })
}

/** Downloads the libraries TENSOR needs. */
function useEngine() {
  const { config, setPaths, adoptConfig } = useApp()
  const [busy, run] = useTask('engine')
  const [progress, setProgress] = useProgress('engine-progress')

  const take = async (patch: Partial<Paths>) => {
    if (!(await setPaths(patch))) return false
    adoptConfig(await call<Config>('use_tensor', { config: { ...config, paths: { ...config.paths, ...patch } } }))
    return true
  }
  return {
    busy,
    progress: busy ? progress : null,
    install: () =>
      run(async () => {
        setProgress(null)
        const larpExe = await call<string>('install_engine', { larpExe: config.paths.larpExe })
        if (await take({ larpExe })) toast(tr('The engine is installed', 'Движок установлен'))
      }),
  }
}

export function useGameFolder() {
  const { setPaths } = useApp()
  const [, run] = useTask('game-folder')
  return () =>
    run(async () => {
      const gameDir = await pickFolder(tr('Folder with game_scarlett_master.exe', 'Папка с game_scarlett_master.exe'))
      if (gameDir) await setPaths({ gameDir })
    })
}

function Step({ done, title, hint, children }: { done: boolean; title: string; hint: string; children: React.ReactNode }) {
  return (
    <li className="flex items-start gap-3.5 border-t py-4">
      <span className={`mt-px flex size-5 shrink-0 items-center justify-center rounded-full border ${done ? 'border-foreground bg-foreground text-background' : 'border-strong'}`}>
        {done && <Check className="size-3" strokeWidth={3} />}
      </span>
      <div className="min-w-0 flex-1">
        <div className={done ? 'text-muted' : 'font-medium'}>{title}</div>
        {!done && <div className="mt-0.5 text-[13px] text-muted">{hint}</div>}
        {!done && <div className="mt-3 flex flex-wrap gap-2">{children}</div>}
      </div>
    </li>
  )
}

function Setup() {
  const { config } = useApp()
  const engine = useEngine()
  const chooseGame = useGameFolder()
  const [info, setInfo] = useState<EngineInfo | null>(null)
  const missing = !config.paths.larpExe || config.launch.engine === 'aura'
  // Nothing to choose here, so it begins by itself; the button is for another try.
  const begun = useRef(false)
  useEffect(() => {
    if (!missing || begun.current) return
    begun.current = true
    void engine.install()
  })
  useEffect(() => {
    if (missing) call<EngineInfo>('engine_info', { larpExe: '' }).then(setInfo).catch(() => {})
  }, [missing])

  return (
    <ul className="mt-8 border-b">
      <Step
        done={!missing}
        title={tr('Engine', 'Движок')}
        hint={tr('Downloads by itself, once.', 'Скачивается сам, один раз.')}
      >
        {engine.busy && engine.progress ? (
          <div className="w-full max-w-72">
            <Progress value={engine.progress.total ? (engine.progress.bytes / engine.progress.total) * 100 : null} />
            <div className="mt-2 text-[13px] text-muted tabular-nums">
              {engine.progress.message === 'Installing'
                ? tr('Installing', 'Установка')
                : tr(`${megabytes(engine.progress.bytes)} of ${megabytes(engine.progress.total ?? 0)}`, `${megabytes(engine.progress.bytes)} из ${megabytes(engine.progress.total ?? 0)}`)}
            </div>
          </div>
        ) : (
          <Button size="sm" disabled={engine.busy} onClick={engine.install}>
            <Download />
            {tr('Download', 'Скачать')}
            {info && ` (${megabytes(info.size)})`}
          </Button>
        )}
      </Step>
      <Step
        done={!!config.paths.gameDir}
        title={tr('Game folder', 'Папка с игрой')}
        hint={tr('The one with game_scarlett_master.exe.', 'Та, где лежит game_scarlett_master.exe.')}
      >
        <Button size="sm" variant={missing ? 'outline' : 'default'} onClick={chooseGame}>
          <FolderOpen />
          {tr('Choose folder', 'Выбрать папку')}
        </Button>
      </Step>
    </ul>
  )
}

function Elapsed({ since }: { since: number }) {
  const [now, setNow] = useState(Date.now())
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 1000)
    return () => clearInterval(timer)
  }, [])
  const s = Math.max(0, Math.floor((now - since) / 1000))
  const two = (n: number) => String(n).padStart(2, '0')
  return <>{`${Math.floor(s / 3600)}:${two(Math.floor(s / 60) % 60)}:${two(s % 60)}`}</>
}

/** What stands under the button while the game runs or gets ready, on the dock's glass. */
function Strip({ children }: { children: React.ReactNode }) {
  return <div className="mt-4 flex h-11 shrink-0 items-center gap-6 rounded-full glass-dock px-6 text-[14px] text-foreground tabular-nums">{children}</div>
}

function Running() {
  const { startedAt } = useApp()
  const fps = useFps()
  return (
    <Strip>
      <span>
        <b className="mr-1.5 text-[17px] font-semibold text-foreground">{fps.length ? Math.round(fps.at(-1)!) : '–'}</b>
        {tr('frames a second', 'кадров в секунду')}
      </span>
      <span>
        <b className="mr-1.5 text-[17px] font-semibold text-foreground">
          <Elapsed since={startedAt} />
        </b>
        {tr('in the game', 'в игре')}
      </span>
    </Strip>
  )
}

/** Progress made in another launcher, when it is newer than what is here. */
function OtherSaves() {
  const { config } = useApp()
  const { dataDir } = config.paths
  const [source, setSource] = useState<SaveSource | null>(null)
  const [busy, run] = useTask('saves')
  useEffect(() => {
    let gone = false
    setSource(null)
    void Promise.all([call<Saves>('list_saves', { dataDir }), call<SaveSource[]>('find_saves', { dataDir, extra: null })])
      .then(([own, [newest]]) => !gone && setSource(newest && (!own.slots || newest.newest > own.newest) ? newest : null))
      .catch(() => {})
    return () => {
      gone = true
    }
  }, [dataDir])
  if (!source) return null
  return (
    <div className="glass mt-4 flex w-[560px] items-center gap-4 rounded-2xl px-5 py-3.5 text-left">
      <div className="min-w-0 flex-1">
        <div className="font-medium">{tr(`Your progress from ${source.label}`, `Ваш прогресс из ${source.label}`)}</div>
        <div className="mt-0.5 text-[13px] text-muted">
          {plural(source.slots, ['save', 'saves'], ['сохранение', 'сохранения', 'сохранений'])}
          {tr(`, the newest from ${when(source.newest)}.`, `, последнее: ${when(source.newest)}.`)}
        </div>
      </div>
      <Button
        variant="outline"
        size="sm"
        disabled={busy}
        onClick={() =>
          void run(async () => {
            await call<string>('import_saves', { source: source.dataDir, dataDir })
            setSource(null)
            toast(tr('Saves brought over. In the game choose Load.', 'Сохранения перенесены. В игре выберите загрузку.'))
          })
        }
      >
        {tr('Bring over', 'Перенести')}
      </Button>
    </div>
  )
}

const BIG =
  'flex h-16 shrink-0 items-center gap-4 rounded-full bg-white px-12 font-display text-[22px] font-bold text-[#7c1c58] shadow-[0_18px_44px_rgb(60_0_40/0.35)] transition-colors hover:bg-[#ffe9dd]'

export function Home() {
  const { config, ready, playing, busy, process, sessions, start, stop } = useApp()
  const last = sessions.recent[0]
  const percent = process?.done != null && process.total ? (process.done / process.total) * 100 : null

  if (busy)
    return (
      <div className="flex h-full flex-col items-center justify-end overflow-y-auto text-center">
        <button type="button" onClick={stop} className={BIG}>
          <Square className="size-5 fill-current" />
          {playing ? tr('Stop the game', 'Остановить игру') : tr('Cancel', 'Отмена')}
        </button>
        {playing ? (
          <Running />
        ) : (
          <Strip>
            <span className="max-w-[560px] truncate">{backendText(process!.message)}</span>
            <div className="w-40">
              <Progress value={percent} />
            </div>
          </Strip>
        )}
      </div>
    )

  // The picture's own mark stands over the button; anything longer than a button gets a pane of glass instead.
  if (ready)
    return (
      <div className="flex h-full flex-col items-center justify-end overflow-y-auto text-center">
        <button
          type="button"
          onClick={() => start('play')}
          className={BIG}
        >
          <Play className="size-5 fill-current" />
          {tr('Play', 'Играть')}
        </button>
        {/* The sun is right behind these. */}
        <div className="glass mt-4 flex shrink-0 items-center gap-2 rounded-full py-1.5 pr-1.5 pl-5">
          <p className="text-[14px]">
            {last
              ? tr(`Played ${playTime(sessions.seconds)}. Last time ${when(last.started)}`, `Наиграно ${playTime(sessions.seconds)}. Последний раз ${when(last.started)}`)
              : tr('The first start compiles shaders and takes longer than the next ones.', 'Первый запуск дольше обычного: собираются шейдеры.')}
          </p>
          <Button variant="ghost" size="sm" className="rounded-full" onClick={() => start('shaders')}>
            {tr('Prepare shaders', 'Собрать шейдеры')}
          </Button>
        </div>
        <OtherSaves />
      </div>
    )

  const title =
    (config.paths.larpExe && config.launch.engine !== 'aura') || config.paths.gameDir
      ? tr('One step left', 'Остался один шаг')
      : tr('Two steps to the first start', 'Два шага до запуска')
  return (
    <div className="flex h-full items-center justify-center overflow-y-auto">
      <div className="glass w-[620px] rounded-[30px] px-10 py-9">
        <h1 className="font-display text-[26px] leading-tight font-bold">{title}</h1>
        <Setup />
      </div>
    </div>
  )
}
