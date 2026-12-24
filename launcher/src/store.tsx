import { ingestBench, resetBench } from './metrics'
import { listen } from '@tauri-apps/api/event'
import { getCurrentWindow } from '@tauri-apps/api/window'
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, useSyncExternalStore, type ReactNode } from 'react'
import { toast } from 'sonner'
import {
  call,
  type Bindings,
  type BindingsPayload,
  type Bootstrap,
  type Config,
  type Hardware,
  type LaunchOptions,
  type LogLine,
  type Paths,
  type ProcessKind,
  type ProcessStatus,
  type Progress,
  type Sessions,
  type Values,
} from './api'
import { backendText } from './backend-text'
import { setLanguage, tr } from './i18n'

export const fail = (error: unknown) => {
  toast.error(backendText(String(error)))
}

// --- Log ------------------------------------------------------------------

const FPS = /\b(\d+(?:\.\d+)?)\s*fps(?:,\s*(\d+(?:\.\d+)?)\s*ms\/frame)?/i
const LIMIT = 4000
let log: LogLine[] = []
let pendingLog: LogLine[] = []
let logTimer: ReturnType<typeof setTimeout> | undefined

function flushLog() {
  logTimer = undefined
  if (!pendingLog.length) return
  log = log.slice(Math.max(0, log.length + pendingLog.length - LIMIT)).concat(pendingLog)
  pendingLog = []
  changed()
}

function enqueueLog(lines: LogLine[]) {
  for (const line of lines) pendingLog.push(line)
  if (pendingLog.length > LIMIT) pendingLog = pendingLog.slice(-LIMIT)
  if (logTimer === undefined) logTimer = setTimeout(flushLog, document.hidden ? 500 : 120)
}
let fps: number[] = []
const listeners = new Set<() => void>()
const subscribe = (listener: () => void) => {
  listeners.add(listener)
  return () => void listeners.delete(listener)
}
const changed = () => listeners.forEach(listener => listener())

export const clearLog = () => {
  log = []
  pendingLog = []
  fps = []
  changed()
}
export const useLog = () => useSyncExternalStore(subscribe, () => log)
/** The last readings of the game's frame rate, newest last. */
export const useFps = () => useSyncExternalStore(subscribe, () => fps)

// --- App state ------------------------------------------------------------

interface App {
  boot: Bootstrap
  config: Config
  hardware: Hardware | null
  nvidia: boolean
  /** GeForce cards before RTX trace rays in software. */
  softwareRt: boolean
  values: Values
  bindings: BindingsPayload | null
  process: ProcessStatus | null
  playing: boolean
  busy: boolean
  startedAt: number
  sessions: Sessions
  ready: boolean
  setPaths: (patch: Partial<Paths>) => Promise<boolean>
  setLaunch: (patch: Partial<LaunchOptions>) => void
  setConfig: (patch: Partial<Config>) => Promise<boolean>
  /** Takes a configuration the Rust side has changed and saved. */
  adoptConfig: (config: Config) => void
  setValues: (changes: Values) => Promise<boolean>
  setBindings: (patch: Partial<Bindings>) => void
  resetBindings: () => Promise<void>
  start: (kind: ProcessKind) => Promise<void>
  stop: () => void
}

/** Engines this launcher has looked at since it was opened. */

const Context = createContext<App | null>(null)
export const useApp = () => useContext(Context)!

export function AppProvider({ children }: { children: ReactNode }) {
  const [boot, setBoot] = useState<Bootstrap | null>(null)
  const [config, setConfigState] = useState<Config | null>(null)
  const [hardware, setHardware] = useState<Hardware | null>(null)
  const [values, setValuesState] = useState<Values>({})
  const [bindings, setBindingsState] = useState<BindingsPayload | null>(null)
  const [process, setProcess] = useState<ProcessStatus | null>(null)
  const [startedAt, setStartedAt] = useState(0)
  const [sessions, setSessions] = useState<Sessions>({ count: 0, seconds: 0, recent: [] })
  const current = useRef<Config | null>(null)
  current.current = config

  useEffect(() => {
    call<Bootstrap>('bootstrap')
      .then(next => {
        setLanguage(next.config.language, next.systemLanguage)
        setBoot(next)
        setConfigState(next.config)
        if (next.notice) toast.error(backendText(next.notice), { duration: 12000 })
      })
      .catch(fail)
    call<Hardware>('hardware_info').then(setHardware).catch(fail)
    call<Sessions>('sessions').then(setSessions).catch(fail)
  }, [])

  // The F10 menu and the launcher write the same two files: read them again whenever they
  // may have changed.
  const { dataDir, gameDir, bindings: bindingsPath } = config?.paths ?? { dataDir: '', gameDir: '', bindings: '' }
  const queue = useRef(Promise.resolve())
  const revision = useRef(0)
  const settingsRevision = useRef(0)
  const reload = useCallback(() => {
    if (!dataDir) return
    // In turn with the saves: an answer read before one must not undo it.
    const turn = ++settingsRevision.current
    void queue.current.then(() => call<Values>('load_settings', { dataDir }))
      .then(result => { if (turn === settingsRevision.current) setValuesState(result) }).catch(fail)
    const id = ++revision.current
    void queue.current.then(() => call<BindingsPayload>('load_bindings', { bindingsPath, gameDir }))
      .then(result => { if (id === revision.current) setBindingsState(result) }).catch(fail)
  }, [dataDir, gameDir, bindingsPath])

  const again = useRef(reload)
  again.current = reload

  const playing = process?.active === true && process.kind === 'play'
  useEffect(reload, [reload, playing])
  useEffect(() => {
    window.addEventListener('focus', reload)
    const timer = playing ? setInterval(() => { if (!document.hidden) reload() }, 3000) : undefined
    return () => {
      window.removeEventListener('focus', reload)
      clearInterval(timer)
    }
  }, [reload, playing])

  useEffect(() => {
    let active = false
    const status = listen<ProcessStatus>('process-status', ({ payload }) => {
      if (payload.active && !active) {
        resetBench()
        fps = []
        setStartedAt(Date.now())
      }
      active = payload.active
      setProcess(payload)
      if (!payload.active) {
        // What was changed in F10, once now by the effect above and once when the game has surely let go of the file.
        setTimeout(() => again.current(), 1000)
        if (payload.failed) toast.error(backendText(payload.message), { duration: 20000 })
        else toast(backendText(payload.message))
        call<Sessions>('sessions').then(setSessions).catch(fail)
      }
    })
    const lines = listen<LogLine[]>('process-log', ({ payload }) => {
      enqueueLog(payload)
      for (const { text } of payload) {
        ingestBench(text)
        const found = FPS.exec(text)
        if (found) fps = [...fps, Number(found[1])].slice(-90)
      }
    })
    return () => {
      status.then(off => off())
      lines.then(off => off())
    }
  }, [])

  const setConfig = useCallback(
    async (patch: Partial<Config>) => {
      const before = current.current!
      const next = { ...before, ...patch }
      if (patch.language) setLanguage(patch.language, boot?.systemLanguage ?? null)
      current.current = next
      setConfigState(next)
      try {
        await call('save_config', { config: next })
        return true
      } catch (error) {
        current.current = before
        setConfigState(before)
        setLanguage(before.language, boot?.systemLanguage ?? null)
        fail(error)
        return false
      }
    },
    [boot],
  )

  const value = useMemo<App | null>(() => {
    if (!boot || !config) return null
    const gpu = hardware?.gpu?.toLowerCase() ?? ''
    const nvidia = gpu.includes('nvidia')
    return {
      boot,
      config,
      hardware,
      nvidia,
      softwareRt: nvidia && !gpu.includes('rtx'),
      values,
      bindings,
      process,
      playing,
      busy: process?.active === true,
      startedAt,
      sessions,
      ready: !!config.paths.gameDir && !!config.paths.larpExe && config.launch.engine !== 'aura',
      setConfig,
      adoptConfig: next => {
        current.current = next
        setConfigState(next)
      },
      setPaths: async patch => {
        try {
          for (const [key, path] of Object.entries(patch)) if (path || key !== 'auraExe') await call('check_path', { key, path })
        } catch (error) {
          fail(error)
          return false
        }
        return setConfig({ paths: { ...current.current!.paths, ...patch } })
      },
      setLaunch: patch => void setConfig({ launch: { ...current.current!.launch, ...patch } }),
      setValues: async changes => {
        const id = ++settingsRevision.current
        const save = queue.current.then(() => call<Values>('save_settings', { dataDir: current.current!.paths.dataDir, changes }))
        // The game starts after the last of these.
        queue.current = save.then(() => {}, () => {})
        try {
          const saved = await save
          if (id === settingsRevision.current) setValuesState(saved)
          return true
        } catch (error) {
          fail(error)
          reload()
          return false
        }
      },
      setBindings: patch => {
        if (!bindings) return
        const next = { ...bindings.bindings, ...patch }
        setBindingsState({ ...bindings, bindings: next })
        const id = ++revision.current
        queue.current = queue.current.then(() => call<BindingsPayload>('save_bindings', { bindingsPath, gameDir, bindings: next }))
          .then(result => { if (id === revision.current) setBindingsState(result) })
          .catch(error => {
            fail(error)
            reload()
          })
      },
      resetBindings: async () => {
        try {
          const id = ++revision.current
          const reset = queue.current.then(() => call<BindingsPayload>('reset_bindings', { bindingsPath, gameDir }))
          queue.current = reset.then(() => {}, () => {})
          const result = await reset
          if (id === revision.current) setBindingsState(result)
          toast(tr('Controls are back to default', 'Управление сброшено'))
        } catch (error) {
          fail(error)
        }
      },
      start: async kind => {
        try {
          await queue.current
          await call('start_process', { config: current.current, kind, changes: {} })
        } catch (error) {
          fail(error)
        }
      },
      stop: () => void call('stop_process').catch(fail),
    }
  }, [boot, config, hardware, values, bindings, process, playing, startedAt, sessions, setConfig, reload, bindingsPath, gameDir])

  return value && <Context value={value}>{children}</Context>
}

// Installations outlive the page that started them, so what is running is kept here.
let tasks: Record<string, boolean> = {}
let progresses: Record<string, Progress | null> = {}
for (const event of ['engine-progress', 'optiscaler-progress', 'runtime-progress', 'update-progress']) {
  void listen<Progress>(event, ({ payload }) => {
    progresses = { ...progresses, [event]: payload }
    changed()
  })
}

/** Runs the task `name`, showing its failure as a toast. It is running for every page at once. */
export function useTask(name: string): [boolean, (action: () => Promise<unknown>) => Promise<void>] {
  const running = useSyncExternalStore(subscribe, () => tasks[name] === true)
  const run = useCallback(
    async (action: () => Promise<unknown>) => {
      tasks = { ...tasks, [name]: true }
      changed()
      try {
        await action()
      } catch (error) {
        fail(error)
      } finally {
        tasks = { ...tasks, [name]: false }
        changed()
      }
    },
    [name],
  )
  return [running, run]
}

export function useProgress(event: string): [Progress | null, (next: Progress | null) => void] {
  const progress = useSyncExternalStore(subscribe, () => progresses[event] ?? null)
  const set = useCallback(
    (next: Progress | null) => {
      progresses = { ...progresses, [event]: next }
      changed()
    },
    [event],
  )
  return [progress, set]
}

export const appWindow = getCurrentWindow()
