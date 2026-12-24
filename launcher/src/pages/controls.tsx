import { Plus } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { t, tr } from '../i18n'
import { autoCenterOptions, keybindGroups, promptStyleOptions, sprintModeOptions, type SegmentedOption } from '../meta'
import { useApp } from '../store'
import { Button, Confirm, Page, Row, Section, Segmented, Side, SideNav, Slider, Switch, Tag, type Option } from '../ui'

const NAMED: Record<string, string> = {
  Backspace: 'Backspace', Tab: 'Tab', Enter: 'Enter', NumpadEnter: 'Enter', ShiftLeft: 'Shift', ShiftRight: 'Shift',
  ControlLeft: 'Ctrl', ControlRight: 'Ctrl', AltLeft: 'Alt', AltRight: 'Alt', CapsLock: 'CapsLock', Space: 'Space',
  ArrowLeft: 'Left', ArrowUp: 'Up', ArrowRight: 'Right', ArrowDown: 'Down',
}
/** Windows virtual key codes, which bindings.ini takes for keys without a name. */
const CODES: Record<string, [number, string]> = {
  PageUp: [0x21, 'PgUp'], PageDown: [0x22, 'PgDn'], End: [0x23, 'End'], Home: [0x24, 'Home'], Insert: [0x2d, 'Ins'],
  Delete: [0x2e, 'Del'], Semicolon: [0xba, ';'], Equal: [0xbb, '='], Comma: [0xbc, ','], Minus: [0xbd, '-'],
  Period: [0xbe, '.'], Slash: [0xbf, '/'], Backquote: [0xc0, '`'], BracketLeft: [0xdb, '['], Backslash: [0xdc, '\\'],
  BracketRight: [0xdd, ']'], Quote: [0xde, "'"],
}

function keyToken({ code }: KeyboardEvent): string | null {
  if (/^Key[A-Z]$/.test(code)) return code.slice(3)
  if (/^Digit\d$/.test(code)) return code.slice(5)
  if (/^Numpad\d$/.test(code)) return 'Num' + code.slice(6)
  if (/^F([1-9]|1[0-2])$/.test(code)) return code
  if (CODES[code]) return '0x' + CODES[code][0].toString(16).toUpperCase()
  return NAMED[code] ?? null
}

const single = new Set(['Headlights','QuickThrow','SwitchShoulder','Dive','VehicleAim','Handbrake','AircraftYawLeft','AircraftYawRight','RightStickMouse'])
const MOUSE = ['Mouse1', 'Mouse3', 'Mouse2', 'Mouse4', 'Mouse5']

function keyName(token: string): string {
  const names: Record<string, string> = {
    Mouse1: tr('Left click', 'ЛКМ'), Mouse2: tr('Right click', 'ПКМ'), Mouse3: tr('Middle click', 'СКМ'),
    Mouse4: tr('Mouse 4', 'Мышь 4'), Mouse5: tr('Mouse 5', 'Мышь 5'), WheelUp: tr('Wheel up', 'Колесо вверх'), WheelDown: tr('Wheel down', 'Колесо вниз'),
    Space: tr('Space', 'Пробел'), Left: '←', Up: '↑', Right: '→', Down: '↓',
  }
  const code = Object.values(CODES).find(([vk]) => token.toLowerCase() === '0x' + vk.toString(16))
  return names[token] ?? code?.[1] ?? token
}

const options = (list: SegmentedOption[]): Option[] => list.map(({ value, label }) => [value, t(label)])

const ACTIONS = new Map(keybindGroups.flatMap(group => group.actions).map(action => [action.key, action]))
/** The engine's own, which bindings.ini does not know. */
const OURS: [key: string, en: string, russian: string][] = [
  ['F10', 'Game settings', 'Меню настроек в игре'],
  ['F9', 'Frame counter', 'Счётчик кадров'],
  ['F7', 'First-person view', 'Вид от первого лица'],
  ['F5', 'Keyboard driving', 'Вождение с клавиатуры'],
  ['F8', 'Camera return in vehicles', 'Возврат камеры в машине'],
  ['F6', 'Hold the mouse in the window', 'Держать мышь в окне игры'],
  ['[ ]', 'Aim sensitivity down and up', 'Чувствительность прицела меньше и больше'],
  ['Alt+Enter', 'Window or whole screen', 'Окно или весь экран'],
]
/** Every key there is, by what the player is doing. */
const KEYS: [id: string, en: string, russian: string, actions: string[]][] = [
  ['move', 'Movement', 'Движение', ['MoveUp', 'MoveDown', 'MoveLeft', 'MoveRight', 'A', 'Sprint', 'X', 'LS', 'Dive']],
  ['fight', 'Combat', 'Бой', ['RT', 'LT', 'B', 'LB', 'RB', 'QuickThrow', 'SwitchShoulder', 'Focus']],
  ['drive', 'Vehicles', 'Транспорт', ['Y', 'Handbrake', 'VehicleAim', 'Headlights']],
  ['fly', 'Aircraft', 'Самолёты и вертолёты', ['AircraftYawLeft', 'AircraftYawRight']],
  ['camera', 'Camera', 'Камера', ['View', 'RS']],
  ['phone', 'Phone and menus', 'Телефон и меню', ['DpadUp', 'DpadDown', 'DpadLeft', 'DpadRight', 'Menu']],
  ['mini', 'Minigames', 'Мини-игры', ['RightStickMouse', 'LookUp', 'LookDown', 'LookLeft', 'LookRight']],
]
const placed = new Set(KEYS.flatMap(([, , , actions]) => actions))
/** One added to the list later still shows. */
const REST = [...ACTIONS.keys()].filter(key => !placed.has(key))
const PLACES: [id: string, en: string, russian: string][] = [
  ...KEYS.map(([id, en, russian]): [string, string, string] => [id, en, russian]),
  ...(REST.length ? [['rest', 'Other', 'Остальное'] as [string, string, string]] : []),
  ['mouse', 'Mouse', 'Мышь'],
  ['behaviour', 'Behaviour', 'Поведение'],
  ['tensor', 'TENSOR keys', 'Клавиши TENSOR'],
]

export function Controls() {
  const scroller = useRef<HTMLDivElement>(null)
  const [place, setPlace] = useState(PLACES[0][0])
  // The place whose heading was last to pass the top; at the very end, the last one.
  const look = () => {
    const box = scroller.current!
    if (box.scrollTop + box.clientHeight >= box.scrollHeight - 2) return setPlace(PLACES.at(-1)![0])
    const top = box.getBoundingClientRect().top + 80
    setPlace([...PLACES].reverse().find(([id]) => (document.getElementById(`keys-${id}`)?.getBoundingClientRect().top ?? Infinity) <= top)?.[0] ?? PLACES[0][0])
  }
  const goTo = (id: string) => document.getElementById(`keys-${id}`)?.scrollIntoView({ block: 'start', behavior: 'smooth' })
  const { bindings: payload, setBindings, resetBindings, playing, config } = useApp()
  const [capture, setCapture] = useState<string | null>(null)
  const [replace, setReplace] = useState<string | null>(null)
  const [resetting, setResetting] = useState(false)
  const bindings = payload?.bindings

  useEffect(() => {
    if (!capture || !bindings || playing) return
    const add = (token: string | null) => {
      const old = bindings.keys[capture] ?? []
      if (token) {
        const next = single.has(capture) ? [token] : replace ? old.map(k => k === replace ? token : k) : [...old, token]
        setBindings({ keys: { ...bindings.keys, [capture]: [...new Set(next)] } })
      }
      setReplace(null)
      setCapture(null)
    }
    const swallow = (event: Event, token: string | null) => {
      event.preventDefault()
      event.stopPropagation()
      add(token)
    }
    const key = (e: KeyboardEvent) => (e.code === 'Escape' ? swallow(e, null) : keyToken(e) ? swallow(e, keyToken(e)) : undefined)
    const mouse = (e: MouseEvent) => {
      const block = (event: Event) => { event.preventDefault(); event.stopImmediatePropagation() }
      window.addEventListener('click', block, true)
      setTimeout(() => window.removeEventListener('click', block, true), 350)
      swallow(e, MOUSE[e.button] ?? null)
    }
    const wheel = (e: WheelEvent) => swallow(e, e.deltaY < 0 ? 'WheelUp' : 'WheelDown')
    const menu = (e: Event) => e.preventDefault()
    window.addEventListener('keydown', key, true)
    window.addEventListener('mousedown', mouse, true)
    window.addEventListener('wheel', wheel, { capture: true, passive: false })
    window.addEventListener('contextmenu', menu, true)
    return () => {
      window.removeEventListener('keydown', key, true)
      window.removeEventListener('mousedown', mouse, true)
      window.removeEventListener('wheel', wheel, true)
      // After the click's own contextmenu event, which follows its mousedown.
      setTimeout(() => window.removeEventListener('contextmenu', menu, true), 300)
    }
  }, [capture, replace, bindings, playing, setBindings])

  if (!bindings) return <Page title={tr('Controls', 'Управление')}>{null}</Page>
  const toggle = (key: 'nativeAim' | 'invertY' | 'menuMouse' | 'keyboardDriving' | 'nativeActions' | 'wheelWeaponSwitch' | 'enabled', label: string) => (
    <Switch aria-label={label} checked={bindings[key]} disabled={playing} onCheckedChange={value => setBindings({ [key]: value })} />
  )
  const row = (key: Parameters<typeof toggle>[0], label: string, hint: string) => (
    <Row title={label} hint={hint}>
      {toggle(key, label)}
    </Row>
  )

  return (
    <div className="flex h-full">
      <Side title={tr('Controls', 'Управление')}>
        <SideNav label={tr('Section', 'Раздел')} value={place} onChange={goTo} options={PLACES.map(([id, en, russian]) => [id, tr(en, russian)])} />
      </Side>
      <div className="min-w-0 flex-1">
    <Page
      scroller={scroller}
      onScroll={look}
      hint={
        playing
          ? tr('The game is running, so change these in its F10 menu.', 'Игра запущена: меняйте управление в её меню F10.')
          : tr('The Controls page of the F10 menu. Choose Classic in the game’s own controller settings, or the keys will not match.', 'Страница управления из меню F10. В настройках геймпада самой игры выберите «Классический», иначе клавиши не совпадут.')
      }
      action={
        <Button variant="outline" disabled={playing} onClick={() => setResetting(true)}>
          {tr('Reset', 'Сбросить')}
        </Button>
      }
    >
      {[...KEYS, ...(REST.length ? [['rest', 'Other', 'Остальное', REST] as (typeof KEYS)[number]] : [])].map(([id, en, russian, actions]) => (
        <Section key={id} id={`keys-${id}`} title={tr(en, russian)}>
          {actions.map(key => ACTIONS.get(key)!).map(action => (
            <Row key={action.key} title={t(action.label)} hint={t(action.description)}>
              <div className="flex max-w-80 flex-wrap justify-end gap-1.5">
                {(bindings.keys[action.key] ?? []).map(token => (
                  <span key={token} className="inline-flex items-center">
                  <button
                    type="button"
                    disabled={playing}
                    title={tr('Click to replace', 'Нажмите для замены')}
                    onClick={() => { setReplace(token); setCapture(action.key) }}
                    className="h-8 min-w-8 rounded-md border border-b-2 px-2.5 text-[13px] font-medium transition-colors hover:bg-hover disabled:opacity-40"
                  >
                    {keyName(token)}
                  </button>
                  <button type="button" disabled={playing || !!capture} className="px-1 text-muted hover:text-foreground" aria-label={tr('Remove', 'Убрать') + ' ' + keyName(token)}
                    onClick={() => setBindings({ keys: { ...bindings.keys, [action.key]: bindings.keys[action.key].filter(k => k !== token) } })}>×</button>
                  </span>
                ))}
                <Button variant={capture === action.key ? 'default' : 'ghost'} size="sm" className="px-2" disabled={playing} onClick={() => { setReplace(null); setCapture(action.key) }} aria-label={tr(`Add a key for ${action.label}`, `Добавить клавишу: ${t(action.label)}`)}>
                  {capture === action.key ? tr('Press a key, Esc cancels', 'Нажмите клавишу, Esc отменит') : single.has(action.key) && bindings.keys[action.key]?.length ? tr('Change', 'Заменить') : <Plus />}
                </Button>
              </div>
            </Row>
          ))}
        </Section>
      ))}
      <Section id="keys-mouse" title={tr('Mouse', 'Мышь')}>
        <Row title={tr('Aim sensitivity', 'Чувствительность прицела')}>
          <Slider label={tr('Aim sensitivity', 'Чувствительность прицела')} value={+(bindings.aimSensitivity * 1000).toFixed(2)} min={0.1} max={6} step={0.1} disabled={playing} onChange={value => setBindings({ aimSensitivity: value / 1000 })} />
        </Row>
        <Row title={tr('Stick sensitivity', 'Чувствительность стика')} hint={tr('For the weapon wheel, and for aiming when direct aim is off.', 'Для колеса оружия и для прицела, если прямое прицеливание выключено.')}>
          <Slider label={tr('Stick sensitivity', 'Чувствительность стика')} value={+bindings.sensitivity.toFixed(3)} min={0.02} max={0.6} step={0.005} disabled={playing} onChange={sensitivity => setBindings({ sensitivity })} />
        </Row>
        {row('nativeAim', tr('Direct aim', 'Прямое прицеливание'), tr('The mouse turns the camera itself, with no stick in between.', 'Мышь поворачивает камеру напрямую, без имитации стика.'))}
        {row('invertY', tr('Invert vertical axis', 'Инвертировать вертикаль'), tr('Mouse up looks down.', 'Мышь вверх, взгляд вниз.'))}
        {row('menuMouse', tr('Mouse in menus', 'Мышь в меню'), tr('Point, click, scroll and drag the map.', 'Наведение, клики, прокрутка и перетаскивание карты.'))}
      </Section>
      <Section id="keys-behaviour" title={tr('Behaviour', 'Поведение')}>
        {row('enabled', tr('Mouse and keyboard', 'Мышь и клавиатура'), tr('Turn off if another input mod handles them.', 'Выключите, если вводом занимается другой мод.'))}
        <Row title={tr('Sprint', 'Бег')}>
          <Segmented label={tr('Sprint', 'Бег')} value={bindings.sprintMode} options={options(sprintModeOptions)} disabled={playing} onChange={sprintMode => setBindings({ sprintMode })} />
        </Row>
        {row('keyboardDriving', tr('Smooth keyboard driving', 'Плавная езда с клавиатуры'), tr('Steering and throttle build up instead of jumping to full.', 'Руль и газ набираются постепенно, а не сразу до упора.'))}
        <Row title={tr('Camera centring in vehicles', 'Возврат камеры в машине')}>
          <Segmented label={tr('Camera centring in vehicles', 'Возврат камеры в машине')} value={bindings.vehicleAutoCenter} options={options(autoCenterOptions)} disabled={playing} onChange={vehicleAutoCenter => setBindings({ vehicleAutoCenter })} />
        </Row>
        {row('nativeActions', tr('PC actions', 'Действия для ПК'), tr('Separate keys for headlights, quick throw, shoulder swap and diving.', 'Отдельные клавиши для фар, быстрого броска, смены плеча и ныряния.'))}
        {row('wheelWeaponSwitch', tr('Switch weapons with the wheel', 'Смена оружия колесом'), tr('Scroll to the next or previous weapon.', 'Прокрутка переключает оружие.'))}
        <Row title={tr('Button prompts', 'Подсказки кнопок')}>
          <Segmented label={tr('Button prompts', 'Подсказки кнопок')} value={bindings.prompts} options={options(promptStyleOptions)} disabled={playing} onChange={prompts => setBindings({ prompts })} />
        </Row>
      </Section>
      <Section id="keys-tensor" title={tr('TENSOR keys', 'Клавиши TENSOR')} hint={tr('These always stay the same.', 'Они всегда одни и те же.')}>
        {OURS.map(([key, en, russian]) => (
          <Row key={key} title={tr(en, russian)}>
            <Tag>{key}</Tag>
          </Row>
        ))}
      </Section>
      {config.paths.gameDir && payload && <p className="text-[13px] text-faint select-text">{payload.path}</p>}
      <Confirm
        open={resetting}
        onClose={() => setResetting(false)}
        title={tr('Reset controls?', 'Сбросить управление?')}
        hint={tr('All keys and mouse settings go back to default.', 'Все клавиши и настройки мыши вернутся к стандартным.')}
        action={tr('Reset', 'Сбросить')}
        onConfirm={() => void resetBindings()}
      />
    </Page>
      </div>
    </div>
  )
}
