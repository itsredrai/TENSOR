import { FolderOpen } from 'lucide-react'
import { useEffect, useState } from 'react'
import { call, pickFile, type LaunchOptions } from '../api'
import { t, tr } from '../i18n'
import { launchFields, type LaunchFieldMeta } from '../meta'
import { gtxRays, shownRays } from '../profiles'
import { fail, useApp } from '../store'
import { Button, NumberInput, Page, Row, Section, Segmented, Select, Switch, type Option } from '../ui'
import { useFolder } from './tools'

type Field = LaunchFieldMeta | (Omit<LaunchFieldMeta, 'label' | 'description'> & { text: [string, string]; hint: [string, string] })

/** Options TENSOR adds to the engine it is built on. */
const own: Field[] = [
  {
    key: 'rayTracing',
    control: 'select',
    text: ['Ray tracing', 'Трассировка лучей'],
    hint: ['Auto uses the RT cores of RTX and RX cards. On a GTX it turns ray tracing off.', 'Авто берёт RT-ядра на RTX и RX, а на GTX выключает трассировку.'],
  },
  { key: 'interiorLight', control: 'toggle', text: ['Interior light', 'Свет в помещениях'], hint: ['Fills rooms with light when rays are not traced by the card.', 'Подсвечивает комнаты, когда лучи считает не видеокарта.'] },
  { key: 'keepSmall', control: 'toggle', text: ['Protect people and small objects', 'Беречь людей и мелочи'], hint: ['A small streaming budget then cuts large objects only, so faces stay detailed.', 'Если памяти мало, урезаются только крупные объекты, и лица остаются чёткими.'] },
  { key: 'backupSaves', control: 'toggle', text: ['Back up saves before playing', 'Копия сохранений перед запуском'], hint: ['Keeps the last ten. See Saves.', 'Хранятся десять последних, они в разделе «Сохранения».'] },
]

const all: Field[] = [...launchFields, ...own]

const sections: [en: string, russian: string, keys: (keyof LaunchOptions)[]][] = [
  ['Console and light', 'Консоль и свет', ['console', 'rayTracing', 'interiorLight', 'keepSmall']],
  ['Screen', 'Экран', ['ultrawide', 'vsync', 'allowTearing', 'perfOverlay', 'hidePipelineBanner']],
  ['Memory', 'Память', ['streamBudget', 'cardBudget', 'keptMipsMb', 'dstorageCacheGb', 'mipBias']],
  ['DLSS and frame generation', 'DLSS и генерация кадров', ['useMfgUnlocker', 'mfgUnlocker', 'dlssPreset', 'dlssInt8']],
  ['Game', 'Игра', ['gameLanguage', 'skipIntro', 'ultimateEdition', 'viceCityPack', 'weatherFix']],
  ['DualSense', 'DualSense', ['dsTriggers', 'dsTriggerStrength', 'dsLightbar', 'dsHaptics']],
  ['Engine', 'Движок', ['asyncCompute', 'lazyPipelines', 'subrenderWorkers']],
  ['Launcher', 'Лаунчер', ['backupSaves', 'autoMinimize']],
]

const rayTracing = (gtx: boolean): Option[] => gtx ? gtxRays() : [
  ['auto', tr('Auto', 'Авто')],
  ['safe', tr('GTX · no hardware RT', 'GTX · без аппаратного RT')],
  ['hardware', tr('Hardware', 'Аппаратная')],
  ['full', tr('Software, full', 'Программная, полная')],
  ['light', tr('Software, light', 'Программная, лёгкая')],
]

function Control({ field, label }: { field: Field; label: string }) {
  const { config, setLaunch, playing, softwareRt } = useApp()
  const value = field.key === 'rayTracing' ? shownRays(config.launch.rayTracing, softwareRt) : config.launch[field.key]
  const set = (next: unknown) => setLaunch({ [field.key]: next })
  const choices: Option[] = field.key === 'rayTracing' ? rayTracing(softwareRt) : (field.choices ?? []).map(([id, text]) => [id, t(text)])
  const common = { label, disabled: playing }
  switch (field.control) {
    case 'toggle':
      return <Switch aria-label={label} checked={value as boolean} disabled={playing} onCheckedChange={set} />
    case 'segmented':
      return <Segmented {...common} value={String(value)} options={choices} onChange={set} />
    case 'select':
      return <Select {...common} value={String(value)} options={choices} onChange={next => set(typeof value === 'number' ? Number(next) : next)} />
    case 'integer':
    case 'decimal':
      return <NumberInput {...common} value={value as number | null} onChange={set} unit={field.unit && t(field.unit)} min={field.min} decimal={field.control === 'decimal'} placeholder={t(field.placeholder ?? 'Auto')} />
    case 'dll':
      return (
        <Button
          variant="outline"
          disabled={playing}
          onClick={() =>
            void pickFile(label, 'DLL', ['dll'])
              .then(file => file && set(file))
              .catch(fail)
          }
        >
          <span className="max-w-44 truncate">{String(value).split('\\').pop() || tr('Choose file', 'Выбрать файл')}</span>
        </Button>
      )
  }
}

export function Launch() {
  const { config, boot, setLaunch, playing } = useApp()
  const open = useFolder()
  const [version, setVersion] = useState<string | null>()
  useEffect(() => {
    call<string | null>('tensor_version').then(setVersion).catch(fail)
  }, [])
  return (
    <Page title={tr('Launch', 'Запуск')} hint={tr('What the engine is started with. Takes effect the next time you press Play.', 'С чем стартует движок. Применяется при следующем нажатии «Играть».')}>
      <Section title="TENSOR">
        <Row
          title={version ? tr(`Engine ${version}`, `Движок ${version}`) : tr('Engine', 'Движок')}
          hint={version === null ? tr('Not found: put the folder “TENSOR Engine” beside the launcher.', 'Не найден: положите папку «TENSOR Engine» рядом с лаунчером.') : tr('Comes with the launcher and is updated with it.', 'Идёт вместе с лаунчером и обновляется вместе с ним.')}
        >
          {config.paths.larpExe && (
            <Button variant="outline" size="sm" onClick={() => open('engine')}>
              <FolderOpen />
              {tr('Open folder', 'Открыть папку')}
            </Button>
          )}
        </Row>
      </Section>
      {sections.map(([en, russian, keys]) => (
        <Section key={en} title={tr(en, russian)}>
          {/* The TENSOR core shares out the streaming budget its own way. */}
          {keys.map(key => {
            const field = all.find(f => f.key === key)!
            const label = 'text' in field ? tr(...field.text) : t(field.label)
            const standard = boot.defaultLaunch[key]
            return (
              <Row
                key={key}
                title={label}
                hint={'hint' in field ? tr(...field.hint) : t(field.description)}
                onReset={!playing && config.launch[key] !== standard ? () => setLaunch({ [key]: standard }) : undefined}
              >
                <Control field={field} label={label} />
              </Row>
            )
          })}
        </Section>
      ))}
    </Page>
  )
}
