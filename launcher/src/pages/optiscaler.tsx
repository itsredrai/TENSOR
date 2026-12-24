import { Download, Trash2 } from 'lucide-react'
import { useEffect, useState } from 'react'
import { toast } from 'sonner'
import { call, pickFile, type OptiScaler as Status } from '../api'
import { tr } from '../i18n'
import { fail, useApp, useProgress, useTask } from '../store'
import { Button, Page, Progress, Row, Section, Segmented, Select, Switch, Tag, type Option } from '../ui'
import { megabytes } from './home'

const UPSCALERS: Option[] = [['ffx', 'FSR 3.1 / FSR 4'], ['fsr22', 'FSR 2.2'], ['fsr21', 'FSR 2.1'], ['xess', 'XeSS'], ['dlss', 'DLSS'], ['FSR 4.1.1 HLX', 'FSR 4.1.1 HLX'], ['DLSS 3.7 HLX', 'DLSS 3.7 HLX'], ['DittoSR', 'DittoSR']]

export function OptiScaler() {
  const { config, setConfig, busy: running, nvidia, softwareRt } = useApp()
  const { larpExe } = config.paths
  const [status, setStatus] = useState<Status | null>(null)
  const [proxy, setProxy] = useState('d3d12.dll')
  const [asi, setAsi] = useState(false)
  const [busy, run] = useTask('optiscaler')
  const [progress, setProgress] = useProgress('optiscaler-progress')

  useEffect(() => {
    if (!larpExe || busy) return
    call<Status>('optiscaler_status', { larpExe })
      .then(next => {
        setStatus(next)
        setAsi(next.asi)
        if (next.proxy) setProxy(next.proxy)
      })
      .catch(fail)
  }, [larpExe, busy])

  const install = (archive: string | null) =>
    run(async () => {
      setProgress(null)
      setStatus(await call<Status>('optiscaler_install', { larpExe, proxy, asi, archive }))
      toast(tr('OptiScaler is installed', 'OptiScaler установлен'))
    })
  const set = (name: string, value: string) => run(async () => setStatus(await call<Status>('optiscaler_set', { larpExe, name, value })))
  const option = (name: string, label: string, options: Option[], hint?: string) => (
    <Row title={label} hint={hint}>
      <Select label={label} value={status?.options[name] ?? 'auto'} options={options} disabled={busy || running} onChange={value => void set(name, value)} />
    </Row>
  )

  const rtx = nvidia && !softwareRt
  const obtainable = !!status?.archive || status?.downloadable === true
  const choose = () => void pickFile('OptiScaler_GTA_6_ENOIS_GAMES.rar', 'RAR', ['rar']).then(file => (file ? install(file) : null)).catch(fail)
  const locked = busy || running || !larpExe
  const installed = status?.installed === true
  const pending = installed && (status.outdated || proxy !== status.proxy || asi !== status.asi)
  const auto: Option = ['auto', tr('Auto', 'Авто')]

  return (
    <Page
      title="OptiScaler"
      hint={tr(
        'Replaces the game’s upscaler and adds frame generation on any card. Press Insert in the game to open its menu.',
        'Подменяет апскейлер игры и добавляет генерацию кадров на любой видеокарте. Меню в игре открывается клавишей Insert.',
      )}
    >
      <div className="mb-10 rounded-xl border p-6">
        <div className="flex items-center justify-between gap-6">
          <div>
            <div className="flex items-center gap-2.5 text-lg font-semibold tracking-tight">
              {installed ? tr('Installed', 'Установлен') : tr('Not installed', 'Не установлен')}
              <Tag solid={installed}>{status?.outdated ? tr('old version', 'старая версия') : (status?.version ?? '10.0.0-dev')}</Tag>
            </div>
            <p className="mt-1 max-w-[52ch] text-[13px] text-muted">
              {!larpExe
                ? tr('Set up the engine on the home page first: OptiScaler goes beside tensor.exe.', 'Сначала подключите движок на главной: OptiScaler ставится рядом с tensor.exe.')
                : running
                  ? tr('Close the game to change this.', 'Чтобы что-то поменять, закройте игру.')
                  : status?.missing.length
                    ? tr(`Files are missing: ${status.missing.length}. Install again, your settings stay. If they go missing again, look in the antivirus.`, `Не хватает файлов: ${status.missing.length}. Установите заново, настройки сохранятся. Если пропадут снова, проверьте антивирус.`)
                    : status?.outdated
                      ? tr('A new version is ready. Its settings start from scratch.', 'Есть новая версия. Её настройки начнутся с нуля.')
                    : !obtainable && !installed
                      ? tr('Put OptiScaler_GTA_6_ENOIS_GAMES.rar in Downloads, or choose the file.', 'Положите OptiScaler_GTA_6_ENOIS_GAMES.rar в «Загрузки» или выберите файл.')
                    : installed
                      ? tr('Removing it puts the engine folder back as it was.', 'При удалении папка движка станет такой же, как до установки.')
                      : tr('Each file is checked before it is installed. Files it replaces are kept and come back on removal.', 'Каждый файл проверяется перед установкой. Заменённые файлы сохраняются и вернутся при удалении.')}
            </p>
          </div>
          <div className="flex shrink-0 gap-2">
            {installed && (
              <Button
                variant="outline"
                disabled={locked}
                onClick={() =>
                  void run(async () => {
                    setStatus(await call<Status>('optiscaler_remove', { larpExe }))
                    await setConfig({ autoOptiscaler: false })
                    toast(tr('OptiScaler is removed', 'OptiScaler удалён'))
                  })
                }
              >
                <Trash2 />
                {tr('Remove', 'Удалить')}
              </Button>
            )}
            {(!installed || pending || status.missing.length > 0) && (
              <Button disabled={locked} onClick={() => (obtainable ? void install(null) : choose())}>
                <Download />
                {!obtainable
                  ? tr('Choose file', 'Выбрать файл')
                  : status?.outdated
                    ? tr('Update', 'Обновить')
                    : pending
                      ? tr('Apply', 'Применить')
                      : status?.archive
                        ? tr('Install', 'Установить')
                        : tr(`Install, ${megabytes(status?.size ?? 0)}`, `Установить, ${megabytes(status?.size ?? 0)}`)}
              </Button>
            )}
          </div>
        </div>
        {busy && progress && (
          <div className="mt-5">
            <Progress value={progress.message === 'Downloading' ? (progress.bytes / (progress.total ?? 1)) * 100 : null} />
          </div>
        )}
      </div>

      {installed && (
        <Section title={tr('Settings', 'Настройки')} hint={tr('The same values as in OptiScaler.ini.', 'Те же значения, что в OptiScaler.ini.')}>
          {option('Upscalers.Dx12Upscaler', tr('Upscaler', 'Апскейлер'), [auto, ...UPSCALERS], rtx ? undefined : tr('DLSS needs an RTX card. HLX and DittoSR are unofficial and unsigned.', 'Для DLSS нужна карта RTX. HLX и DittoSR неофициальные, без цифровой подписи.'))}
          <Row
            title={tr('Frame generation', 'Генерация кадров')}
            hint={softwareRt ? tr('It takes video memory too. Measured on a GTX 1650 with 4 GB: the game runs slower with it than without.', 'Тоже занимает видеопамять. Замер на GTX 1650 с 4 ГБ: с ней игра идёт медленнее, чем без неё.') : undefined}
          >
            <Switch aria-label={tr('Frame generation', 'Генерация кадров')} disabled={busy || running} checked={status.options['FrameGen.Enabled'] === 'true'} onCheckedChange={on => void set('FrameGen.Enabled', String(on))} />
          </Row>
          {option('FrameGen.FGOutput', tr('Frame generator', 'Чем генерировать кадры'), [auto, ['fsrfg', 'FSR FG'], ['xefg', 'XeSS FG'], ...(status.asi && !softwareRt ? [['dlssg', 'DLSS FG'] as Option] : []), ['nofg', tr('Off', 'Выкл')]], tr('Turn off frame generation in Graphics when you use this one.', 'Если включаете эту, выключите генерацию кадров в «Графике».'))}
          {option('FrameGen.FGInput', tr('Frame data source', 'Откуда брать данные'), [auto, ['upscaler', tr('Upscaler', 'Апскейлер')], ['fsrfg', 'FSR FG'], ['fsrfg30', 'FSR FG 3.0'], ...(status.asi && !softwareRt ? [['dlssg', 'DLSS FG'] as Option] : []), ['nofg', tr('Off', 'Выкл')]])}
          <Row title={tr('FPS counter', 'Счётчик FPS')}>
            <Switch aria-label={tr('FPS counter', 'Счётчик FPS')} disabled={busy || running} checked={status.options['Menu.ShowFps'] === 'true'} onCheckedChange={on => void set('Menu.ShowFps', String(on))} />
          </Row>
          <Row title={tr('Message at start', 'Сообщение при запуске')}>
            <Switch aria-label={tr('Message at start', 'Сообщение при запуске')} disabled={busy || running} checked={status.options['Menu.DisableSplash'] !== 'true'} onCheckedChange={on => void set('Menu.DisableSplash', String(!on))} />
          </Row>
        </Section>
      )}

      <Section title={tr('Installation', 'Установка')}>
        <Row title={tr('Load as', 'Загружать как')} hint={tr('If the game does not start or the menu does not open, try another one.', 'Если игра не стартует или меню не открывается, попробуйте другой вариант.')}>
          <Segmented label={tr('Load as', 'Загружать как')} value={proxy} options={[['d3d12.dll', 'd3d12.dll'], ['dxgi.dll', 'dxgi.dll'], ['winmm.dll', 'winmm.dll']]} disabled={locked} onChange={setProxy} />
        </Row>
        {(rtx || asi) && (
          <Row
            title={tr('DLSS frame generation for RTX 20 to 40', 'Генерация кадров DLSS для RTX 20–40')}
            hint={tr(
              'Adds NVIDIA Streamline and MFG Unlocker. The unlocker is not part of the official OptiScaler and has no signature, so it is off unless you want it.',
              'Добавляет NVIDIA Streamline и MFG Unlocker. Его нет в официальном OptiScaler, и он без цифровой подписи, поэтому по умолчанию выключен.',
            )}
          >
            <Switch aria-label="MFG Unlocker" checked={asi} disabled={locked} onCheckedChange={setAsi} />
          </Row>
        )}
        {!installed && obtainable && (
          <Row title={tr('From another place', 'Из другого места')} hint={status?.archive ? tr(`Found: ${status.archive}`, `Найден: ${status.archive}`) : undefined}>
            <Button variant="outline" disabled={locked} onClick={choose}>
              {tr('Choose file', 'Выбрать файл')}
            </Button>
          </Row>
        )}
      </Section>
    </Page>
  )
}
