import { ArrowRight, Undo2 } from 'lucide-react'
import { useState } from 'react'
import { call, type LaunchOptions } from '../api'
import { useProfile } from '../given'
import { tr } from '../i18n'
import { narrowest, parts, pick, wantHint, wantName, WANTS, type Level, type Want } from '../pick'
import { cardRays, gtxRays, shownRays, type Profile } from '../profiles'
import { fail, useApp } from '../store'
import { Button, cn, Page, Row, Section, Segmented, Tag, type Option } from '../ui'
import { choiceLabel, choiceOptions } from './graphics'

/** The first ones shown of what changes: those the player sees at once. */
const FIRST = [
  'resolution', 'upscaler_mode', 'texture_detail', 'rt_dynamic_shadows', 'bvh_quality', 'directional_shadow_quality', 'lighting_quality',
  'crowd_density', 'traffic_density', 'frame_generation', 'upscaler', 'frame_generator', 'reflection_quality', 'global_illumination_quality', 'draw_scale',
]
const SHOWN = 7

/** How far a part goes, in four steps. */
function Reach({ level, word }: { level: Level; word: string }) {
  return (
    <div className="flex w-52 items-center justify-end gap-3">
      <span className={cn('text-[13px]', level < 3 ? 'text-foreground' : 'text-muted')}>{word}</span>
      <span aria-hidden className="flex gap-1">
        {[1, 2, 3, 4].map(at => (
          <i key={at} className={cn('h-4 w-1.5 rounded-full transition-colors duration-300', at <= level ? 'bg-foreground' : 'bg-strong/50')} />
        ))}
      </span>
    </div>
  )
}

const megabytes = (value: number | null) => (value === null ? tr('the game decides', 'решает игра') : tr(`${value} MB`, `${value} МБ`))
const onOff = (value: boolean) => (value ? tr('On', 'Вкл') : tr('Off', 'Выкл'))

/** An option of the start in words. `detailTarget` speaks for `autoDetail` too. */
function launchText(key: keyof LaunchOptions, options: LaunchOptions, gtx: boolean): [name: string, value: string] {
  const rays = gtx ? gtxRays() : cardRays()
  switch (key) {
    case 'autoDetail':
    case 'detailTarget':
      return [tr('Hold this FPS', 'Держать FPS'), options.autoDetail ? String(options.detailTarget) : onOff(false)]
    case 'rayTracing':
      return [tr('Ray tracing', 'Трассировка лучей'), rays.find(([id]) => id === shownRays(options.rayTracing, gtx))?.[1] ?? options.rayTracing]
    case 'streamBudget':
      return [tr('Memory for streaming', 'Память под подгрузку'), megabytes(options.streamBudget)]
    case 'keptMipsMb':
      return [tr('Textures kept in reserve', 'Запас текстур'), megabytes(options.keptMipsMb)]
    case 'vramGuard':
      return [tr('Save video memory', 'Беречь видеопамять'), onOff(options.vramGuard)]
    case 'highPower':
      return [tr('High performance while playing', 'Высокая производительность в игре'), onOff(options.highPower)]
    case 'keepSmall':
      return [tr('Protect people and small objects', 'Беречь людей и мелочи'), onOff(options.keepSmall)]
    case 'smoothGtx':
      return [tr('GTX · frame pacing', 'GTX · плавность'), onOff(options.smoothGtx)]
    case 'interiorLight':
      return [tr('Interior light', 'Свет в помещениях'), onOff(options.interiorLight)]
    case 'asyncCompute':
      return [tr('Asynchronous compute', 'Асинхронные вычисления'), onOff(options.asyncCompute)]
    case 'lazyPipelines':
      return [tr('Shaders made late', 'Отложенная сборка шейдеров'), onOff(options.lazyPipelines)]
    case 'submitAhead':
      return [tr('Separate thread for the card', 'Отдельный поток для видеокарты'), onOff(options.submitAhead)]
    case 'useMfgUnlocker':
      return ['MFG-Unlocker', onOff(options.useMfgUnlocker)]
    default:
      return [key === 'console' ? tr('Console', 'Консоль') : key, String(options[key])]
  }
}

function useChanged(profile: Profile): [name: string, now: string, next: string][] {
  const { boot, config, values, softwareRt } = useApp()
  const { changes } = useProfile()
  const changed = changes(profile)
  const place = (key: string) => FIRST.indexOf(key) + 1 || 99
  const settings = [...changed.values]
    .sort((a, b) => place(a) - place(b))
    .map((key): [string, string, string] => {
      const [label, options] = choiceOptions(boot.definitions.find(def => def.key === key)!)
      const text = (value: string) => (value === 'default' ? tr('Default', 'Стандарт') : (options.find(([id]) => id === value)?.[1] ?? choiceLabel(value)))
      return [label, text(values[key] ?? 'default'), text(profile.values[key])]
    })
  const next = { ...config.launch, ...profile.launch }
  const start = changed.launch.map((key): [string, string, string] => {
    const [name, now] = launchText(key, config.launch, softwareRt)
    return [name, now, launchText(key, next, softwareRt)[1]]
  })
  // (The two keys of "Hold this FPS" are one line, and one that reads the same is none.)
  const seen = new Set<string>()
  return [...settings.slice(0, 5), ...start, ...settings.slice(5)].filter(([name, now, then]) => now !== then && !seen.has(name) && !!seen.add(name))
}

function Changes({ profile }: { profile: Profile }) {
  const [all, setAll] = useState(false)
  const changed = useChanged(profile)
  const more = changed.length - SHOWN
  if (!changed.length) return null
  return (
    <Section title={tr('What changes', 'Что поменяется')}>
      <ul className="pt-1">
        {(all ? changed : changed.slice(0, more > 1 ? SHOWN : undefined)).map(([name, now, then]) => (
          <li key={name} className="flex items-baseline gap-4 py-1.5">
            <span className="min-w-0 flex-1">{name}</span>
            <span className="text-right text-muted">{now}</span>
            <ArrowRight className="size-3.5 shrink-0 self-center text-faint" />
            <span className="w-44 font-medium">{then}</span>
          </li>
        ))}
      </ul>
      {more > 1 && (
        <Button variant="ghost" size="sm" className="mt-2 -ml-3" onClick={() => setAll(!all)}>
          {all ? tr('Show less', 'Свернуть') : tr(`${more} more`, `Ещё ${more}`)}
        </Button>
      )}
    </Section>
  )
}

export function MyPc() {
  const { boot, hardware, playing } = useApp()
  const { before, active, apply, undo } = useProfile()
  const [chosen, setChosen] = useState<Want | null>(null)
  if (!hardware) return null

  // What is on already is what the page opens with.
  const want = chosen ?? WANTS.find(want => active(pick(boot.definitions, hardware, want))) ?? 'balance'
  const profile = pick(boot.definitions, hardware, want)
  const done = active(profile)
  const found = parts(hardware, profile)
  const narrow = narrowest(found)
  const { screen } = hardware
  const slow = !!screen && screen.mostHz > screen.hz + 3

  return (
    <Page
      title={tr('For my PC', 'Под мой ПК')}
      hint={
        playing
          ? tr('The game is running. Close it to change these.', 'Игра запущена. Чтобы что-то поменять, закройте её.')
          : done
            ? tr('These settings fit your PC and are on already.', 'Эти настройки подходят вашему ПК и уже стоят.')
            : tr('The launcher looked at what is in your PC and picked the graphics for it. Nothing changes until you apply it.', 'Лаунчер посмотрел, что стоит в компьютере, и подобрал графику. Пока не нажмёте «Применить», ничего не изменится.')
      }
      action={
        <>
          {before && (
            <Button variant="outline" disabled={playing} onClick={() => void undo()}>
              <Undo2 />
              {tr('Back to mine', 'Вернуть мои')}
            </Button>
          )}
          <Button disabled={playing || done} onClick={() => void apply(profile)}>
            {done ? tr('Applied', 'Уже стоит') : tr('Apply', 'Применить')}
          </Button>
        </>
      }
    >
      <div className="mb-8 border-y">
        <Row title={tr('What matters more', 'Что важнее')} hint={wantHint(want)}>
          <Segmented label={tr('What matters more', 'Что важнее')} value={want} onChange={next => setChosen(next as Want)} options={WANTS.map((want): Option => [want, wantName(want)])} />
        </Row>
      </div>

      <Section
        title={tr('Your PC', 'Ваш компьютер')}
        hint={
          narrow
            ? tr(`Most is held back by: ${narrow.kind.toLowerCase()}. The settings go by it first.`, `Больше всего сдерживает ${narrow.kind.toLowerCase()}, под неё и подобрано в первую очередь.`).replace('сдерживает процессор, под неё', 'сдерживает процессор, под него')
            : tr('Everything here has enough for the game.', 'Всего хватает для этой игры.')
        }
      >
        {found.map(part => (
          <Row
            key={part.id}
            title={<><span className="mr-2 font-normal text-muted">{part.kind}</span>{part.name}</>}
            hint={part.hint}
            tag={part === narrow && <Tag solid>{tr('the limit', 'узкое место')}</Tag>}
          >
            <Reach level={part.level} word={part.word} />
          </Row>
        ))}
        {screen && (
          <Row
            title={<><span className="mr-2 font-normal text-muted">{tr('Screen', 'Монитор')}</span>{screen.width} × {screen.height}, {tr(`${screen.hz} Hz`, `${screen.hz} Гц`)}</>}
            hint={
              slow
                ? tr(`It can do ${screen.mostHz} Hz, but Windows runs it at ${screen.hz}. Choose ${screen.mostHz} in its settings: movement gets smoother.`, `Умеет ${screen.mostHz} Гц, а Windows выдаёт ${screen.hz}. Выберите ${screen.mostHz} в её настройках экрана, движения станут плавнее.`)
                : screen.hz <= 75
                  ? tr(`It shows no more than ${screen.hz} frames a second, so 3x is enough for the frame generator.`, `Больше ${screen.hz} кадров в секунду он не покажет, генератору кадров хватает 3x.`)
                  : tr(`It shows up to ${screen.hz} frames a second.`, `Покажет до ${screen.hz} кадров в секунду.`)
            }
          >
            {slow && (
              <Button variant="outline" size="sm" onClick={() => void call('open_link', { name: 'windows-screen' }).catch(fail)}>
                {tr('Open Windows settings', 'Открыть настройки Windows')}
              </Button>
            )}
          </Row>
        )}
      </Section>

      <Changes key={want} profile={profile} />
      {hardware.power !== 100 && (
        <p className="max-w-[68ch] text-[13px] text-muted">
          {tr(
            'TENSOR was measured on a GTX 1650. For your card this is worked out from its speed and memory: play a few minutes and look at the FPS on the Performance page.',
            'Замеры TENSOR сделаны на GTX 1650. Под вашу карту подобрано по её скорости и памяти: поиграйте пару минут и посмотрите FPS в «Оптимизации».',
          )}
        </p>
      )}
    </Page>
  )
}
