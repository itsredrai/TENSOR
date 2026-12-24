import { ArrowDownToLine, Check as CheckIcon, Copy, FolderOpen, Info, Plus, RefreshCw, RotateCcw, Trash2, TriangleAlert, X } from 'lucide-react'
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react'
import { toast } from 'sonner'
import { call, pickFiles, pickFolder, type Check, type Mod, type Runtime, type Saves as SavesState, type SaveSource } from '../api'
import { backendText } from '../backend-text'
import { percent } from '../character'
import { plural, t, tr } from '../i18n'
import { clearLog, fail, useApp, useLog, useProgress, useTask } from '../store'
import { Button, Confirm, Page, Progress, Row, Section, Segmented, Switch, Tag } from '../ui'
import { megabytes, when } from './home'

export function useFolder() {
  const { config } = useApp()
  return (name: string) => void call('open_folder', { name, paths: config.paths }).catch(fail)
}

const slots = (n: number) => plural(n, ['save', 'saves'], ['сохранение', 'сохранения', 'сохранений'])

/** A backup by its newest save, or by how many it holds when that does not read. */
const about = ({ mission, story, slots: n }: SavesState['backups'][number]) =>
  mission === null || story === null
    ? slots(n)
    : `${mission}, ${tr('story', 'сюжет')} ${percent(story)}${n > 1 ? `, ${slots(n)}` : ''}`

export function Mods() {
  const { config, busy } = useApp()
  const { larpExe } = config.paths
  const [mods, setMods] = useState<Mod[]>([])
  const open = useFolder()
  useEffect(() => {
    if (larpExe) call<Mod[]>('list_mods', { larpExe }).then(setMods).catch(fail)
  }, [larpExe])
  const add = async () => {
    try {
      const files = await pickFiles(tr('Choose mods', 'Выберите моды'), tr('Mods', 'Моды'), ['asi', 'dll'])
      if (files?.length) setMods(await call<Mod[]>('add_mods', { larpExe, files }))
    } catch (error) {
      fail(error)
    }
  }
  return (
    <Page
      title={tr('Mods', 'Моды')}
      hint={tr('The engine loads .asi and .dll files at start. They run with full access to your PC, so add only those you trust.', 'Движок загружает файлы .asi и .dll при старте. У них полный доступ к компьютеру, поэтому добавляйте только те, которым доверяете.')}
      action={
        <>
          <Button variant="outline" disabled={!larpExe} onClick={() => open('mods')}>
            <FolderOpen />
            {tr('Open folder', 'Открыть папку')}
          </Button>
          <Button disabled={!larpExe || busy} onClick={() => void add()}>
            <Plus />
            {tr('Add', 'Добавить')}
          </Button>
        </>
      }
    >
      <div className="border-t">
        {mods.map(mod => (
          <Row key={mod.name} title={mod.name} hint={`${(mod.size / 1048576).toFixed(1)} ${tr('MB', 'МБ')}`}>
            <Switch aria-label={mod.name} checked={mod.enabled} disabled={busy} onCheckedChange={enabled => void call<Mod[]>('set_mod', { larpExe, name: mod.name, enabled }).then(setMods).catch(fail)} />
          </Row>
        ))}
        {!mods.length && (
          <p className="py-10 text-muted">
            {larpExe ? tr('No mods yet. Add .asi or .dll files.', 'Модов пока нет. Добавьте файлы .asi или .dll.') : tr('Set up the engine on the home page first.', 'Сначала подключите движок на главной.')}
          </p>
        )}
      </div>
    </Page>
  )
}

export function Saves() {
  const { config, busy: running } = useApp()
  const { dataDir } = config.paths
  const [state, setState] = useState<SavesState | null>(null)
  const [sources, setSources] = useState<SaveSource[]>([])
  const [restoring, setRestoring] = useState<string | null>(null)
  const [deleting, setDeleting] = useState<string | null>(null)
  const [busy, run] = useTask('saves')
  const open = useFolder()

  const refresh = useCallback(() => {
    call<SavesState>('list_saves', { dataDir }).then(setState).catch(fail)
    call<SaveSource[]>('find_saves', { dataDir, extra: null }).then(setSources).catch(fail)
  }, [dataDir])
  useEffect(refresh, [refresh, running])

  const act = (command: string, args: object, done: string) =>
    run(async () => {
      setState(await call<SavesState>(command, { dataDir, ...args }))
      toast(done)
    })
  const importFrom = (source: string) =>
    run(async () => {
      toast(backendText(await call<string>('import_saves', { source, dataDir })))
      refresh()
    })
  const locked = busy || running

  const backups = (
    <Section title={tr('Backups', 'Копии')}>
      {state?.backups.map(backup => (
        <Row key={backup.id} title={when(backup.created)} hint={about(backup)} tag={backup.auto && <Tag>{tr('automatic', 'автоматическая')}</Tag>}>
          <Button variant="outline" size="sm" disabled={locked} onClick={() => setRestoring(backup.id)}>
            <RotateCcw />
            {tr('Restore', 'Вернуть')}
          </Button>
          <Button variant="ghost" size="icon" disabled={locked} aria-label={tr('Delete backup', 'Удалить копию')} onClick={() => setDeleting(backup.id)}>
            <Trash2 />
          </Button>
        </Row>
      ))}
      {!state?.backups.length && <p className="py-6 text-muted">{tr('No backups. One is made before each start if the saves have changed.', 'Копий нет. Они делаются перед каждым запуском, если сохранения изменились.')}</p>}
    </Section>
  )
  const bring = (
    <Section
      title={tr('Bring saves over', 'Перенести сохранения')}
      hint={tr('From AURA, VODKA, LarpCity and other launchers. They stay there too, and the saves you have here are kept as a copy.', 'Из AURA, VODKA, LarpCity и других лаунчеров. Там они тоже останутся, а ваши нынешние сохранятся копией.')}
      action={
        <Button
          variant="outline"
          size="sm"
          disabled={locked}
          onClick={() =>
            void run(async () => {
              const folder = await pickFolder(tr('The folder of the other launcher, or of its saves', 'Папка другого лаунчера или его сохранений'))
              if (!folder) return
              const found = await call<SaveSource[]>('find_saves', { dataDir, extra: folder })
              if (found.length) setSources(found)
              else toast.error(tr('No saves in this folder', 'В этой папке нет сохранений'))
            })
          }
        >
          {tr('Choose folder', 'Выбрать папку')}
        </Button>
      }
    >
      {sources.map(source => (
        <Row key={source.dataDir} title={t(source.label)} hint={`${slots(source.slots)}, ${tr('the newest', 'последнее')}: ${when(source.newest)}. ${source.dataDir}`}>
          <Button variant="outline" size="sm" disabled={locked} onClick={() => void importFrom(source.dataDir)}>
            {tr('Bring over', 'Перенести')}
          </Button>
        </Row>
      ))}
      {!sources.length && (
        <p className="py-6 text-muted">{tr('No other saves found. Choose the folder of the other launcher.', 'Других сохранений не нашлось. Выберите папку другого лаунчера.')}</p>
      )}
    </Section>
  )

  return (
    <Page
      title={tr('Saves', 'Сохранения')}
      hint={state?.slots ? tr(`${slots(state.slots)} now, the newest from ${when(state.newest)}.`, `Сейчас ${slots(state.slots)}, последнее: ${when(state.newest)}.`) : tr('No saves yet. They appear after you save in the game.', 'Сохранений пока нет. Появятся, когда сохранитесь в игре.')}
      action={
        <>
          <Button variant="outline" onClick={() => open('data')}>
            <FolderOpen />
            {tr('Open folder', 'Открыть папку')}
          </Button>
          <Button disabled={locked || !state?.slots} onClick={() => void act('backup_saves', {}, tr('Backup made', 'Копия сделана'))}>
            {tr('Back up now', 'Сделать копию')}
          </Button>
        </>
      }
    >
      {state?.slots ? <>{backups}{bring}</> : <>{bring}{backups}</>}
      <Confirm
        open={!!restoring}
        onClose={() => setRestoring(null)}
        title={tr('Restore this backup?', 'Вернуть эту копию?')}
        hint={tr('The saves you have now stay among the backups and in the data folder as saves-backup.', 'Нынешние сохранения останутся среди копий и в папке данных под именем saves-backup.')}
        action={tr('Restore', 'Вернуть')}
        onConfirm={() => void act('restore_saves', { id: restoring }, tr('Saves restored', 'Сохранения возвращены'))}
      />
      <Confirm
        open={!!deleting}
        onClose={() => setDeleting(null)}
        title={tr('Delete this backup?', 'Удалить эту копию?')}
        hint={tr('It cannot be brought back.', 'Вернуть её будет нельзя.')}
        action={tr('Delete', 'Удалить')}
        onConfirm={() => void act('delete_backup', { id: deleting }, tr('Backup deleted', 'Копия удалена'))}
      />
    </Page>
  )
}

const ICONS = { ok: CheckIcon, warn: TriangleAlert, bad: X, info: Info }

export function Diagnostics() {
  const { config, values, setValues, setLaunch, busy: running, start, nvidia } = useApp()
  const { larpExe } = config.paths
  const [checks, setChecks] = useState<Check[] | null>(null)
  const [runtimes, setRuntimes] = useState<Runtime[]>([])
  const [busy, run] = useTask('diagnostics')
  const [progress, setProgress] = useProgress('runtime-progress')
  const texture = values.texture_detail ?? 'default'

  const check = useCallback(() => {
    void run(async () => {
      const [pc, parts] = await Promise.all([
        call<Check[]>('pc_checks', { config, console: config.launch.console, texture }),
        call<Runtime[]>('runtime_status', { larpExe }),
      ])
      setChecks(pc)
      setRuntimes(parts)
    })
  }, [config, texture, larpExe, run])
  useEffect(check, [check])

  const fix = (item: Check) =>
    run(async () => {
      if (item.id === 'driver') return call('open_link', { name: 'nvidia-driver' })
      if (item.id === 'vramguard') {
        setLaunch({ vramGuard: true })
        return
      }
      if (item.id === 'preset') {
        setLaunch({ console: 'series-s' })
        if (item.detail.includes('Texture Detail')) await setValues({ texture_detail: '2 levels down' })
        return
      }
      toast(backendText(await call<string>('pc_fix', { config, id: item.id })))
      setChecks(await call<Check[]>('pc_checks', { config, console: config.launch.console, texture }))
    })
  const install = (id: string | null) =>
    run(async () => {
      setProgress(null)
      setRuntimes(await call<Runtime[]>('install_runtimes', { larpExe, id }))
      toast(tr('Components are ready', 'Компоненты готовы'))
    })
  const problems = checks?.filter(c => c.status === 'bad' || c.status === 'warn').length ?? 0

  return (
    <Page
      title={tr('Diagnostics', 'Диагностика')}
      hint={!checks ? tr('Checking your PC', 'Проверяю компьютер') : problems ? plural(problems, ['thing needs a look.', 'things need a look.'], ['пункт стоит проверить.', 'пункта стоит проверить.', 'пунктов стоит проверить.']) : tr('Everything looks fine.', 'Всё в порядке.')}
      action={
        <Button variant="outline" disabled={busy} onClick={check}>
          <RefreshCw className={busy ? 'animate-spin' : ''} />
          {tr('Check again', 'Проверить снова')}
        </Button>
      }
    >
      <Section title={tr('Computer', 'Компьютер')}>
        {checks?.map(item => {
          const Icon = ICONS[item.status]
          return (
            <Row
              key={item.id + item.title}
              title={
                <span className="flex items-center gap-2.5">
                  <Icon className={item.status === 'ok' || item.status === 'info' ? 'size-4 text-faint' : 'size-4'} />
                  {t(item.title)}
                </span>
              }
              hint={<span className="block pl-[26px] select-text">{backendText(item.detail)}</span>}
            >
              {item.fix && (
                <Button size="sm" variant={item.status === 'bad' ? 'default' : 'outline'} disabled={busy || running} onClick={() => void fix(item)} title={item.admin ? tr('Asks for administrator rights', 'Попросит права администратора') : undefined}>
                  {t(item.fix)}
                </Button>
              )}
            </Row>
          )
        })}
      </Section>
      <Section
        title={tr('Components', 'Компоненты')}
        hint={tr('The libraries the engine uses. They come with it: download only what is missing.', 'Библиотеки, которыми пользуется движок. Идут вместе с ним, докачивать нужно только недостающее.')}
        action={
          runtimes.some(r => r.status === 'missing') && larpExe ? (
            <Button size="sm" disabled={busy || running} onClick={() => void install(null)}>
              {tr('Download all', 'Скачать все')}
            </Button>
          ) : undefined
        }
      >
        {busy && progress && (
          <div className="py-4">
            <Progress value={progress.total ? (progress.bytes / progress.total) * 100 : null} />
            <div className="mt-2 text-[13px] text-muted">{backendText(progress.message)}</div>
          </div>
        )}
        {runtimes.map(runtime => (
          <Row
            key={runtime.id}
            title={runtime.title}
            hint={t(runtime.detail)}
            tag={runtime.status === 'installed' && <Tag>{tr('another version', 'другая версия')}</Tag>}
          >
            {runtime.status === 'missing' ? (
              <Button variant="outline" size="sm" disabled={busy || running || !larpExe} onClick={() => void install(runtime.id)}>
                <ArrowDownToLine />
                {tr('Download', 'Скачать')}
              </Button>
            ) : (
              <CheckIcon className="size-4 text-muted" aria-label={tr('Installed', 'Установлено')} />
            )}
          </Row>
        ))}
      </Section>
      {nvidia && (
        <Section title={tr('NVIDIA driver', 'Драйвер NVIDIA')}>
          <Row title={tr('Shader cache profile', 'Профиль кэша шейдеров')} hint={tr('Raises the driver’s shader memory for tensor.exe. Windows asks for administrator rights.', 'Увеличивает память драйвера под шейдеры для tensor.exe. Windows попросит права администратора.')}>
            <Button variant="outline" size="sm" disabled={running || !larpExe} onClick={() => void start('profile')}>
              {tr('Apply', 'Применить')}
            </Button>
          </Row>
        </Section>
      )}
    </Page>
  )
}

export function Console() {
  const lines = useLog()
  const [filter, setFilter] = useState('all')
  const view = useRef<HTMLDivElement>(null)
  const pinned = useRef(true)
  const open = useFolder()
  const shown = filter === 'all' ? lines : lines.filter(line => (filter === 'errors' ? /error|warn|panic|fail|exception/i.test(line.text) : line.source === 'launcher'))
  useLayoutEffect(() => {
    if (pinned.current && view.current) view.current.scrollTop = view.current.scrollHeight
  }, [shown])
  return (
    <div className="flex h-full flex-col px-9 pt-7 pb-7">
      <header className="mb-5 flex flex-wrap items-center justify-between gap-x-6 gap-y-4">
        <h1 className="text-[28px] leading-tight font-semibold tracking-[-0.025em]">{tr('Console', 'Консоль')}</h1>
        <div className="flex gap-2">
          <Segmented label={tr('Show', 'Показать')} value={filter} onChange={setFilter} options={[['all', tr('All', 'Всё')], ['errors', tr('Problems', 'Проблемы')], ['launcher', tr('Launcher', 'Лаунчер')]]} />
          <Button
            variant="outline"
            disabled={!shown.length}
            onClick={() => void navigator.clipboard.writeText(shown.map(line => line.text).join('\n')).then(() => toast(tr('Log copied', 'Лог скопирован'))).catch(fail)}
          >
            <Copy />
            {tr('Copy', 'Скопировать')}
          </Button>
          <Button variant="outline" onClick={() => open('logs')}>
            <FolderOpen />
            {tr('Log files', 'Файлы логов')}
          </Button>
          <Button variant="ghost" disabled={!lines.length} onClick={clearLog}>
            {tr('Clear', 'Очистить')}
          </Button>
        </div>
      </header>
      <div
        ref={view}
        onScroll={e => {
          const { scrollTop, scrollHeight, clientHeight } = e.currentTarget
          pinned.current = scrollHeight - scrollTop - clientHeight < 40
        }}
        className="min-h-0 flex-1 overflow-auto rounded-2xl bg-raised p-4 font-mono text-xs leading-5 whitespace-pre-wrap wrap-anywhere select-text"
      >
        {shown.slice(-1500).map((line, i) => (
          <div key={i} className={line.source === 'launcher' ? 'text-foreground' : 'text-muted'}>
            {line.source === 'launcher' ? backendText(line.text) : line.text}
          </div>
        ))}
        {!shown.length && <span className="font-sans text-sm text-muted">{tr('The engine’s output appears here once the game starts.', 'Здесь появится вывод движка, когда запустится игра.')}</span>}
      </div>
    </div>
  )
}

export { megabytes }
