import { Search } from 'lucide-react'
import { useState } from 'react'
import type { Definition } from '../api'
import { t, tr } from '../i18n'
import { advancedGroup, advancedGroups, friendlyDescriptions, renderDimensions } from '../meta'
import { startingValues } from '../profiles'
import { useApp } from '../store'
import { Button, Confirm, Input, Page, Row, Section, Segmented, Select, Tag, type Option } from '../ui'

const TABS = {
  image: ['display_mode', 'resolution', 'hdr', 'frame_rate', 'texture_detail', 'gamma', 'taa', 'scaling_mode', 'sync_interval'],
  upscale: ['upscaler', 'upscaler_mode', 'upscaler_sharpening', 'upscaler_sharpener', 'ray_reconstruction', 'frame_generation', 'frame_generator', 'reflex'],
  effects: ['motion_blur', 'motion_blur_scale', 'motion_blur_limit', 'depth_of_field', 'vignette', 'aim_vignette', 'dark_edges', 'heat_haze'],
  world: ['draw_scale', 'crowd_density', 'traffic_density', 'first_person'],
}
type Tab = keyof typeof TABS | 'advanced'

const placed = new Set(Object.values(TABS).flat())

/** The tab an F10 option is on. One this launcher does not know yet still shows, under Image. */
const tabOf = (def: Definition): Tab =>
  def.advanced ? 'advanced' : ((Object.keys(TABS) as (keyof typeof TABS)[]).find(tab => TABS[tab].includes(def.key)) ?? 'image')

const LABELS: Record<string, [string, string]> = {
  off: ['Off', 'Выкл'],
  on: ['On', 'Вкл'],
  boost: ['Boost', 'Усиленный'],
  low: ['Low', 'Низкое'],
  medium: ['Medium', 'Среднее'],
  high: ['High', 'Высокое'],
  ultra: ['Ultra', 'Ультра'],
  full: ['Full', 'Полная'],
  '1 level down': ['1 level down', 'На уровень ниже'],
  '2 levels down': ['2 levels down', 'На 2 уровня ниже'],
  borderless: ['Borderless', 'Без рамки'],
  windowed: ['Windowed', 'В окне'],
  native: ['Native', 'Нативное'],
  'ultra quality': ['Ultra quality', 'Ультракачество'],
  quality: ['Quality', 'Качество'],
  balanced: ['Balanced', 'Баланс'],
  performance: ['Performance', 'Скорость'],
  'ultra performance': ['Ultra performance', 'Макс. скорость'],
  dlss: ['DLSS', 'DLSS'],
  fsr: ['FSR', 'FSR'],
  xess: ['XeSS', 'XeSS'],
  tensor: ['TENSOR', 'TENSOR'],
  rcas: ['RCAS', 'RCAS'],
  cas: ['CAS', 'CAS'],
}

export const choiceLabel = (text: string) => {
  const known = LABELS[text]
  if (known) return tr(...known)
  return /^\d+x\d+$/.test(text) ? text.replace('x', ' × ') : /^[234]x$/.test(text) ? text.replace('x', '×') : text
}

/** The label of an F10 option and its choices, the game's own value first. */
export function choiceOptions(def: Definition): [string, Option[]] {
  const own = def.defaultDetail
  const standard = own && own.length < 18 ? tr(`Default (${choiceLabel(own)})`, `Стандарт (${/[а-я]/.test(choiceLabel(own)) ? choiceLabel(own).toLowerCase() : choiceLabel(own)})`) : tr('Default', 'Стандарт')
  return [t(def.label), [['default', standard], ...def.choices.map((choice): Option => [choice, choiceLabel(choice)])]]
}

export function Setting({ def }: { def: Definition }) {
  const { values, setValues, playing, config, nvidia, softwareRt } = useApp()
  const [label, options] = choiceOptions(def)
  const value = values[def.key] ?? 'default'
  const set = (next: string) => void setValues({ [def.key]: next })
  const props = { label, value, options, onChange: set, disabled: playing || def.overridden }

  let hint = t(friendlyDescriptions[def.key] ?? def.description)
  if (def.key === 'upscaler_mode') {
    const size = renderDimensions(config.launch.console, values.resolution ?? 'default', value, values.upscaler ?? 'default', nvidia)
    if (size) hint += ' ' + tr(`Renders at ${size}.`, `Рендер в ${size}.`)
  }
  if (def.key === 'frame_generation' && softwareRt && values.frame_generator === 'tensor') {
    hint = tr('TENSOR draws one (2x) to five (6x) pictures between the real ones. A 60 Hz screen shows 60 a second: at 20 real FPS that is 3x, more only takes speed. The controls answer as before or a little later. Turn any other frame generation off.', 'TENSOR дорисовывает от одного (2x) до пяти (6x) кадров между настоящими. Экран на 60 Гц покажет 60 в секунду: при 20 своих FPS это 3x, больше только отнимет скорость. Управление отвечает как раньше или чуть позже. Другую генерацию кадров, если она есть, выключите.')
  } else if (def.key === 'frame_generation' && softwareRt) {
    hint = tr('It takes video memory too. Measured on a GTX 1650 with 4 GB: the game runs slower with it than without. For weak cards pick TENSOR as the frame generator.', 'Тоже занимает видеопамять. Замер на GTX 1650 с 4 ГБ: с ней игра идёт медленнее, чем без неё. Для слабых карт есть TENSOR в «Чем дорисовывать».')
  }
  if (def.key === 'draw_scale' && config.launch.autoDetail) {
    hint = tr('“Hold this FPS” in Performance controls this now. Turn it off there to set it by hand.', 'Сейчас этим управляет «Держать FPS» в разделе «Оптимизация». Выключите там, чтобы задать вручную.')
  }
  if (def.overridden) hint = tr('Set by a Windows environment variable, which wins over this.', 'Задано переменной среды Windows, она важнее этой настройки.')
  return (
    <Row
      title={label}
      hint={hint}
      tag={def.when === 'start' && <Tag>{tr('after a restart', 'после перезапуска')}</Tag>}
      onReset={value !== 'default' && !props.disabled ? () => set('default') : undefined}
    >
      {options.length <= 4 && options.map(([, text]) => text).join('').length <= 36 ? <Segmented {...props} /> : <Select {...props} />}
    </Row>
  )
}

const NAMES: Record<Tab, [string, string]> = {
  image: ['Image', 'Изображение'],
  upscale: ['Upscaling', 'Апскейл'],
  effects: ['Effects', 'Эффекты'],
  world: ['World', 'Мир'],
  advanced: ['Advanced', 'Расширенные'],
}

function Graphics({ tab }: { tab: Tab }) {
  const { boot, values, setValues, playing, nvidia, softwareRt } = useApp()
  const [query, setQuery] = useState('')
  const [onlyChanged, setOnlyChanged] = useState(false)
  const [resetting, setResetting] = useState(false)

  const changed = boot.definitions.filter(def => values[def.key]).length
  const needle = query.trim().toLowerCase()
  const filtering = !!needle || onlyChanged
  const order = [...placed]
  const shown = boot.definitions
    .filter(def =>
      filtering
        ? (!onlyChanged || values[def.key]) && (!needle || [def.key, def.label, t(def.label), t(def.description)].some(text => text.toLowerCase().includes(needle)))
        : tabOf(def) === tab,
    )
    .sort((a, b) => (order.indexOf(a.key) + 1 || 999) - (order.indexOf(b.key) + 1 || 999))

  const rows = shown.map(def => <Setting key={def.key} def={def} />)
  return (
    <Page
      title={filtering ? tr('Found in all sections', 'Найдено во всех разделах') : tr(...NAMES[tab])}
      hint={tr('Everything from the in-game F10 menu. Changes save at once and show up in both places.', 'Всё, что есть в меню F10 внутри игры. Сохраняется сразу и видно и здесь, и там.')}
      action={
        <>
          {changed > 0 && (
            <Button variant={onlyChanged ? 'default' : 'ghost'} onClick={() => setOnlyChanged(!onlyChanged)} aria-pressed={onlyChanged}>
              {tr(`Changed ${changed}`, `Изменено ${changed}`)}
            </Button>
          )}
          <label className="relative">
            <Search className="absolute top-2.5 left-3 size-4 text-faint" />
            <Input className="w-40 pl-9" placeholder={tr('Search', 'Поиск')} aria-label={tr('Search settings', 'Поиск по настройкам')} value={query} onChange={e => setQuery(e.target.value)} />
          </label>
        <Button variant="outline" disabled={playing} onClick={() => setResetting(true)}>
          {tr('Reset', 'Сбросить')}
        </Button>
        </>
      }
    >
      {playing && (
        <p className="mb-6 rounded-md bg-raised px-4 py-3">
          {tr('The game is running, so change these in its F10 menu. They appear here as you do.', 'Игра запущена: меняйте настройки в её меню F10, здесь они обновятся сами.')}
        </p>
      )}
      {tab === 'advanced' && !filtering ? (
        <>
          <p className="mb-8 max-w-[68ch] text-muted">
            {tr(
              'The engine’s authors have not tested these: some do nothing, some may break the picture. If it goes wrong, reset them here.',
              'Авторы движка эти параметры не проверяли: часть ни на что не влияет, часть может испортить картинку. Если что-то сломалось, сбросьте их здесь.',
            )}
          </p>
          {advancedGroups.map(group => (
            <Section key={group} title={t(group)}>
              {shown.filter(def => advancedGroup(def) === group).map(def => <Setting key={def.key} def={def} />)}
            </Section>
          ))}
        </>
      ) : rows.length ? (
        rows
      ) : (
        <p className="py-10 text-muted">{tr('Nothing found. Try a shorter word.', 'Ничего не нашлось. Попробуйте слово короче.')}</p>
      )}

      <Confirm
        open={resetting}
        onClose={() => setResetting(false)}
        title={tr('Reset graphics?', 'Сбросить графику?')}
        hint={tr('Back to the settings TENSOR starts with: 1080p, our upscaler (Balanced) and our frame generator (6x). What you set yourself is lost.', 'Вернутся настройки, с которых TENSOR начинает: 1080p, наш апскейлер («Баланс») и наш генератор кадров (6x). Свои настройки пропадут.')}
        action={tr('Reset', 'Сбросить')}
        onConfirm={() => void setValues(startingValues(boot.definitions, nvidia && !softwareRt))}
      />
    </Page>
  )
}

export const Picture = () => <Graphics tab="image" />
export const Upscaling = () => <Graphics tab="upscale" />
export const Effects = () => <Graphics tab="effects" />
export const World = () => <Graphics tab="world" />
export const Advanced = () => <Graphics tab="advanced" />
