import { RefreshCw, RotateCw } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { toast } from 'sonner'
import { call } from './api'
import { tr } from './i18n'
import { fail, useApp, useProgress, useTask } from './store'
import { cn } from './ui'

let ready: string | null = null

/** Looks for a newer TENSOR and puts it in place at once; it runs from the next start on. */
function useUpdate() {
  const [busy, run] = useTask('update')
  const [progress, setProgress] = useProgress('update-progress')
  const check = (manual: boolean) => {
    const look = call<string | null>('update_launcher')
      .then(version => {
        ready = version
        if (version) toast(tr(`TENSOR ${version} is in place. Restart the launcher to use it.`, `TENSOR ${version} установлен. Перезапустите лаунчер.`))
        else if (manual) toast(tr('You have the latest version.', 'У вас последняя версия.'))
      })
      .finally(() => setProgress(null))
    // Not asked for: without the internet the launcher starts as it is and says nothing.
    return run(() => (manual ? look : look.catch(() => {})))
  }
  return { busy, progress, check }
}

/** Once at the launcher's start. */
export function useUpdates() {
  const { check } = useUpdate()
  const { busy } = useApp()
  const asked = useRef(false)
  useEffect(() => {
    if (asked.current || busy) return
    asked.current = true
    void check(false)
  })
}

/** The version, and beside it the button that looks for a newer one. */
export function UpdateButton() {
  const { boot, busy: playing } = useApp()
  const { busy, progress, check } = useUpdate()
  const [restarting, setRestarting] = useState(false)
  const percent = progress?.total ? Math.floor((progress.bytes / progress.total) * 100) : null
  const text = ready
    ? tr(`Restart to use ${ready}`, `Перезапустить с ${ready}`)
    : progress
      ? tr(`Downloading ${progress.message}`, `Скачиваем ${progress.message}`) + (percent === null ? '' : `, ${percent}%`)
      : busy
        ? tr('Checking…', 'Проверяем…')
        : tr('Check for updates', 'Проверить обновления')
  const Icon = ready ? RotateCw : RefreshCw
  return (
    <div className="flex items-center gap-3 text-[13px]">
      <span className="tabular-nums">{tr(`Version ${boot.appVersion}`, `Версия ${boot.appVersion}`)}</span>
      <button
        type="button"
        disabled={busy || playing || restarting}
        onClick={() => {
          if (!ready) return void check(true)
          setRestarting(true)
          call('restart').catch(error => {
            setRestarting(false)
            fail(error)
          })
        }}
        className={cn('flex h-8 items-center gap-2 rounded-full px-3.5 tabular-nums transition-colors', ready ? 'bg-white font-semibold text-[#5b1c4a]' : 'bg-white/18 hover:bg-white/28 disabled:hover:bg-white/18')}
      >
        <Icon className={cn('size-3.5', busy && 'animate-spin')} />
        {text}
      </button>
    </div>
  )
}
