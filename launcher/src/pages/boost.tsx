import { Benchmark } from '../benchmark'
import { Undo2 } from 'lucide-react'
import { useCallback, useEffect, useState } from 'react'
import { toast } from 'sonner'
import { call, type LaunchOptions, type Session, type Values, type VideoMemory } from '../api'
import { tr } from '../i18n'
import { cardProfiles, consoleProfile, defaultProfile, goodProfile, gtxProfiles, gtxRays, shownRays, validValues, type Profile } from '../profiles'
import { fail, useApp } from '../store'
import { Button, Page, Progress, Row, Section, Segmented, Switch, Tag } from '../ui'
import { choiceLabel } from './graphics'
import { megabytes, when } from './home'

const BEFORE = 'tensor-before-profile'
interface Before {
  values: Values
  launch: Partial<LaunchOptions>
}

function Profiles() {
  const { boot, config, values, setValues, setLaunch, playing, hardware, nvidia, softwareRt } = useApp()
  const [before, setBefore] = useState<Before | null>(() => JSON.parse(localStorage.getItem(BEFORE) ?? 'null'))
  const gb = (hardware?.vramBytes ?? 0) / 1073741824
  const upscaler = nvidia ? 'dlss' : 'fsr'
  const profiles = [
    defaultProfile(boot.definitions, gb, softwareRt, nvidia && !softwareRt),
    goodProfile(gb, !softwareRt),
    consoleProfile(boot.definitions, !softwareRt),
    ...(softwareRt ? gtxProfiles(gb) : cardProfiles(upscaler)),
  ]
  /** The ray mode the game runs with (`ray_mode` in src-tauri/src/process.rs). */
  const rays = (mode: unknown) => (softwareRt && mode !== 'full' ? 'safe' : mode)

  const active = (profile: Profile) =>
    Object.entries(validValues(profile, boot.definitions)).every(([key, value]) => (values[key] ?? 'default') === value) &&
    Object.entries(profile.launch).every(([key, value]) =>
      key === 'rayTracing' ? rays(config.launch.rayTracing) === rays(value) : config.launch[key as keyof LaunchOptions] === value)

  const on = (profile: Profile) => tr(`${profile.name} is on`, `Включено: ${profile.name}`)
  const apply = async (profile: Profile) => {
    const next = validValues(profile, boot.definitions)
    // Going from one profile to another keeps the way back to the player's own settings.
    const saved: Before = {
      values: { ...Object.fromEntries(Object.keys(next).map(key => [key, values[key] ?? 'default'])), ...(before?.values ?? {}) },
      launch: { ...Object.fromEntries(Object.keys(profile.launch).map(key => [key, config.launch[key as keyof LaunchOptions]])), ...(before?.launch ?? {}) },
    }
    if (!(await setValues(next))) return
    setLaunch(profile.launch)
    localStorage.setItem(BEFORE, JSON.stringify(saved))
    setBefore(saved)
    toast(on(profile))
  }
  const undo = async () => {
    if (!before || !(await setValues(before.values))) return
    setLaunch(before.launch)
    localStorage.removeItem(BEFORE)
    setBefore(null)
    toast(tr('Your settings are back', 'Ваши настройки возвращены'))
  }

  return (
    <Section
      title={tr('Profiles', 'Профили')}
      hint={tr('Each one sets graphics and launch options together.', 'Каждый меняет сразу и графику, и параметры запуска.')}
      action={
        before && (
          <Button variant="outline" size="sm" disabled={playing} onClick={() => void undo()}>
            <Undo2 />
            {tr('Back to mine', 'Вернуть мои настройки')}
          </Button>
        )
      }
    >
      <Row title={tr('Auto tune', 'Автоподбор')} hint={hardware?.gpu ?? 'GPU'}>
        <Button disabled={playing || !hardware?.gpu} onClick={() => {
          if (!active(profiles[0])) void apply(profiles[0])
          else toast(on(profiles[0]))
        }}>{tr('Apply for my GPU', 'Подобрать для моей карты')}</Button>
      </Row>
      {profiles.map(profile => (
        <Row key={profile.id} title={profile.name} hint={profile.hint} tag={active(profile) && <Tag solid>{tr('on', 'включён')}</Tag>}>
          <Button variant={active(profile) ? 'ghost' : 'outline'} size="sm" disabled={playing || active(profile)} onClick={() => void apply(profile)}>
            {tr('Turn on', 'Включить')}
          </Button>
        </Row>
      ))}
    </Section>
  )
}

function Memory() {
  const { hardware, playing } = useApp()
  const [memory, setMemory] = useState<VideoMemory | null>(null)
  const [closing, setClosing] = useState<string | null>(null)
  const refresh = useCallback(() => call<VideoMemory>('video_memory').then(setMemory), [])
  useEffect(() => {
    // A PC without these counters has no list; the rest of the page works.
    refresh().catch(() => {})
    const timer = setInterval(() => {
      if (!document.hidden) refresh().catch(() => {})
    }, 4000)
    return () => clearInterval(timer)
  }, [refresh])
  if (!memory || !hardware?.vramBytes) return null

  const close = async (name: string) => {
    setClosing(name)
    try {
      await call('close_app', { name })
      for (let i = 0; i < 10; i++) {
        await new Promise(done => setTimeout(done, 400))
        const next = await call<VideoMemory>('video_memory')
        setMemory(next)
        if (!next.apps.some(app => app.name === name)) return
      }
      toast(tr(`${name} is still running. It may have gone to the tray: quit it there.`, `${name} ещё работает. Возможно, окно свернулось в трей, закройте его там.`))
    } catch (error) {
      fail(error)
    } finally {
      setClosing(null)
    }
  }

  return (
    <Section
      title={tr('Video memory', 'Видеопамять')}
      hint={
        playing
          ? tr('In use now, with the game.', 'Занято сейчас вместе с игрой.')
          : tr('What other programs hold, the game does not get. On a small card it stutters sooner.', 'Что заняли другие программы, игре не достанется. На карте с малой памятью от этого начинаются рывки.')
      }
    >
      <div className="border-b py-5">
        <div className="mb-3 flex justify-between tabular-nums">
          <span className="font-medium">{tr(`${megabytes(memory.used)} in use`, `Занято ${megabytes(memory.used)}`)}</span>
          <span className="text-muted">{tr(`of ${megabytes(hardware.vramBytes)}`, `из ${megabytes(hardware.vramBytes)}`)}</span>
        </div>
        <Progress value={Math.min(100, (memory.used / hardware.vramBytes) * 100)} />
      </div>
      {memory.apps.slice(0, 8).map(app => (
        <Row key={app.name} title={app.name} hint={megabytes(app.bytes)}>
          <Button variant="outline" size="sm" disabled={closing !== null} onClick={() => void close(app.name)}>
            {tr('Close', 'Закрыть')}
          </Button>
        </Row>
      ))}
    </Section>
  )
}

function Tuning() {
  const { config, setLaunch, playing, softwareRt } = useApp()
  const { launch } = config
  const toggle = (key: 'smoothGtx' | 'vramGuard' | 'highPower' | 'submitAhead', label: string, hint: string, tag?: string) => (
    <Row title={label} hint={hint} tag={tag && <Tag>{tag}</Tag>}>
      <Switch aria-label={label} checked={launch[key]} disabled={playing} onCheckedChange={value => setLaunch({ [key]: value })} />
    </Row>
  )
  const detail = tr('Hold this FPS', 'Держать FPS')
  const light = tr('Traced light', 'Трассировка')
  return (
    <Section title={tr('Fine tuning', 'Тонкая настройка')}>
      {config.launch.engine === 'tensor' && softwareRt && toggle('smoothGtx',
        tr('GTX · frame pacing', 'GTX · плавность'),
        tr('Smaller texture heaps and background shader compilation with fewer workers. Restart the game to compare.', 'Меньшие блоки памяти для текстур и ограничение фоновой компиляции. Для сравнения перезапустите игру.'),
        tr('experimental', 'эксперимент'))}
      <Row title={detail} hint={tr('Slower than this, distant detail drops. Faster, the spare frames go back into detail, so do not set it low.', 'Ниже этой цифры дальние детали упрощаются. Выше неё запас кадров уходит обратно в детали, поэтому не ставьте мало.')}>
        <Segmented
          label={detail}
          disabled={playing}
          value={launch.autoDetail ? String(launch.detailTarget) : 'off'}
          onChange={value => setLaunch(value === 'off' ? { autoDetail: false } : { autoDetail: true, detailTarget: Number(value) })}
          options={[['off', tr('Off', 'Выкл')], ['17', '17'], ['20', '20'], ['25', '25'], ['30', '30'], ['40', '40'], ['60', '60']]}
        />
      </Row>
      <Row
        title={light}
        hint={tr(
          'Auto uses the RT cores, on a GTX it is RT Off. Full costs a GTX the most: the engine’s authors measured 17 FPS on a GTX 1660.',
          'Авто берёт RT-ядра, на GTX это RT Off. Полная для GTX самая тяжёлая: авторы движка намерили на GTX 1660 17 FPS.',
        )}
      >
        <Segmented
          label={light}
          disabled={playing}
          value={shownRays(launch.rayTracing, softwareRt)}
          onChange={rayTracing => setLaunch({ rayTracing })}
          options={softwareRt ? gtxRays() : [['auto', tr('Auto', 'Авто')], ['safe', 'GTX · RT Off'], ['light', tr('Light', 'Лёгкая')], ['full', tr('Full', 'Полная')], ['hardware', tr('RT cores', 'RT-ядра')]]}
        />
      </Row>
      {toggle('vramGuard', tr('Save video memory', 'Беречь видеопамять'), tr('Near textures get simpler too when the card is full. Softer picture, fewer long stutters.', 'Когда память кончается, упрощаются и ближние текстуры. Картинка мягче, долгих рывков меньше.'))}
      {toggle('highPower', tr('High performance while playing', 'Высокая производительность в игре'), tr('Switches the Windows power plan and puts yours back after the game.', 'Переключает схему питания Windows, а после игры возвращает вашу.'))}
      {toggle('submitAhead', tr('Separate thread for the card', 'Отдельный поток для видеокарты'), tr('May help when the processor is the limit. If the game crashes, turn it off.', 'Может помочь, если упирается процессор. Если игра вылетает, выключите.'), tr('experimental', 'эксперимент'))}
    </Section>
  )
}

const LIGHTS: Record<string, [string, string]> = {
  auto: ['auto light', 'трассировка авто'],
  safe: ['GTX · RT Off', 'GTX · RT Off'],
  light: ['light', 'лёгкая трассировка'],
  full: ['full light', 'полная трассировка'],
  hardware: ['RT cores', 'RT-ядра'],
}

function Results() {
  const { sessions } = useApp()
  const measured = sessions.recent.filter(session => session.fps != null).slice(0, 8)
  const played = (s: Session) =>
    [
      s.resolution && choiceLabel(s.resolution),
      s.upscaler && [choiceLabel(s.upscaler), s.upscalerMode && choiceLabel(s.upscalerMode).toLowerCase()].filter(Boolean).join(' '),
      LIGHTS[s.rayTracing] && tr(...LIGHTS[s.rayTracing]),
    ]
      .filter(Boolean)
      .join(', ')
  return (
    <Section title={tr('What it gave', 'Что получилось')} hint={tr('The frame rate of your last games, without menus and loading.', 'FPS в последних играх, без меню и загрузок.')}>
      {measured.map(session => (
        <Row key={session.started} title={when(session.started)} hint={played(session)}>
          <div className="flex gap-8 text-right tabular-nums">
            <div>
              <div className="text-lg font-semibold">{Math.round(session.fps!)}</div>
              <div className="text-[13px] text-muted">{tr('average', 'в среднем')}</div>
            </div>
            <div>
              <div className="text-lg font-semibold">{Math.round(session.low!)}</div>
              <div className="text-[13px] text-muted">{tr('in dips', 'в просадках')}</div>
            </div>
          </div>
        </Row>
      ))}
      {!measured.length && (
        <p className="py-6 text-muted">{tr('Play for a couple of minutes with each profile, and they can be compared here.', 'Поиграйте пару минут с каждым профилем, и здесь их можно будет сравнить.')}</p>
      )}
    </Section>
  )
}

export function Boost() {
  const { hardware, playing } = useApp()
  return (
    <Page
      title={tr('Performance', 'Оптимизация')}
      hint={playing ? tr('The game is running. Close it to change these.', 'Игра запущена. Чтобы что-то поменять, закройте её.') : hardware?.gpu ? tr(`For your ${hardware.gpu}.`, `Под вашу ${hardware.gpu}.`) : undefined}
    >
      <Benchmark />
      <Profiles />
      <Memory />
      <Tuning />
      <Results />
    </Page>
  )
}
