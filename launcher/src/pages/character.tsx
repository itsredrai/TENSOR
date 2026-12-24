import { Play } from 'lucide-react'
import { useCallback, useEffect, useState, type ReactNode } from 'react'
import { toast } from 'sonner'
import { call, type CharacterSave, type CharacterState } from '../api'
import { count, figure, FIGURES, FIGURES_OF_LOADS, HEROES, percent, PLAY_FROM, told as asShown, type Figure } from '../character'
import { tr } from '../i18n'
import { fail, useApp, useTask } from '../store'
import { Button, Confirm, Page, Progress, Row, Section, Segmented, Select } from '../ui'
import { playTime, when } from './home'

/** Before these are proven, the page says why there are none. */
const PROVEN = FIGURES.skills.some(({ proven }) => proven)

const idOf = (save: CharacterSave) => `${save.id}/${save.slot}`
const nameOf = (save: CharacterSave) => `${save.title}, ${when(save.time)}`

/** What stands under a row: the parts there are, after commas. */
const below = (...parts: (string | false | undefined)[]) => parts.filter(Boolean).join(', ') || undefined
/** Under the number of an older save the one there is now, if it reads otherwise. */
const now = (mine: string, other: string, text = other) => other !== mine && tr(`${text} now`, `сейчас ${text}`)

/** A number as it reads here. */
function text(value: number, { key, most, level, as }: Figure): string {
  if (as === 'time') return playTime(value / 1000)
  if (as === 'money') return tr(`$${count(value)}`, `${count(value)}\u00A0$`)
  return most && (level || key.startsWith('progress.')) ? `${count(value)} / ${most}` : count(value)
}

function Line({ title, hint, part, children }: { title: string; hint?: string; part?: number; children: ReactNode }) {
  return (
    <Row title={title} hint={hint}>
      {part !== undefined && (
        <div className="w-40">
          <Progress value={part * 100} />
        </div>
      )}
      <span className="min-w-20 text-right tabular-nums">{children}</span>
    </Row>
  )
}

export function Character() {
  const { config, playing, busy: running, startedAt, ready, start } = useApp()
  const { dataDir } = config.paths
  const [state, setState] = useState<CharacterState | null>(null)
  const [chosen, setChosen] = useState('')
  const [hero, setHero] = useState('')
  const [asking, setAsking] = useState(false)
  const [busy, run] = useTask('saves')

  const load = useCallback(() => {
    call<CharacterState>('character', { dataDir }).then(setState).catch(fail)
  }, [dataDir])
  useEffect(load, [load, playing])
  useEffect(() => {
    window.addEventListener('focus', load)
    const timer = playing ? setInterval(() => { if (!document.hidden) load() }, 5000) : undefined
    return () => {
      window.removeEventListener('focus', load)
      clearInterval(timer)
    }
  }, [load, playing])
  if (!state) return null

  const { saves, unread, live } = state
  const first: CharacterSave | undefined = saves[0]?.id === 'now' ? saves[0] : undefined
  const save: CharacterSave | undefined = saves.find(other => idOf(other) === chosen) ?? saves[0]
  // The engine writes the file of a save only when what it read agrees with the save's header. Until
  // there is one, what it reads in the running game is not trusted either.
  const checked = saves.some(other => other.figures)
  const game = first && playing && checked && (figure(live, 'taken') ?? 0) * 1000 >= startedAt - 5000 ? live : null

  /** A save by its header and the engine's file; the newest one as it is in the running game. */
  const read = (of: CharacterSave) => {
    const told = of === first ? game : null
    const figures = told ?? (of.figures?.from !== 'load' || FIGURES_OF_LOADS ? of.figures : null)
    const total = figure(figures, 'total')
    // The header has the total in steps of 0.8 only.
    return { figures, story: figure(told, 'story') ?? of.story, total: total ?? of.total, digits: total === null ? 0 : 1 }
  }
  const shown = save && read(save)
  const present = first && save !== first ? read(first) : undefined
  /** Two totals differ only as far as both are known. */
  const digits = Math.min(shown?.digits ?? 0, present?.digits ?? 0)

  const player = shown?.figures?.hero
  const lines = (list: Figure[], at = '') =>
    list.flatMap(item => {
      const { key, name, most, proven } = item
      const value = proven ? asShown(shown?.figures, at, item) : null
      if (value === null) return []
      // Money is that of the one who is played: another's is not compared with it.
      const owner = key.startsWith('money.') ? HEROES.find(([id]) => id === player) : undefined
      const alike = !key.startsWith('money.') || (!!owner && present?.figures?.hero === player)
      const other = alike ? asShown(present?.figures, at, item) : null
      return [
        <Line key={key} title={tr(...name)} part={most && value / most} hint={below(owner && tr(owner[1], owner[2]), other !== null && now(text(value, item), text(other, item)))}>
          {text(value, item)}
        </Line>,
      ]
    })
  const relationship = lines(FIGURES.relationship)
  const heroes = HEROES.filter(([id]) => lines(FIGURES.skills, `${id}.`).length)
  const whose = heroes.find(([id]) => id === hero) ?? heroes.find(([id]) => id === player) ?? heroes[0]

  const note = !save
    ? unread
      ? tr('These saves could not be read.', 'Эти сохранения прочитать не удалось.')
      : tr('No saves yet. They appear after you save in the game.', 'Сохранений пока нет. Появятся, когда сохранитесь в игре.')
    : !save.sound && !(save === first && game)
      ? tr('This save is damaged and cannot be played.', 'Сохранение повреждено, играть с него нельзя.')
      : save.id === 'now' && save !== first
        ? tr('This slot is among the saves you have now: pick it in the Load menu of the game.', 'Этот слот уже среди нынешних сохранений: выберите его в меню загрузки игры.')
        : !PROVEN
          ? tr('No skills here yet: the numbers have not been checked against the game.', 'Навыков здесь пока нет: числа ещё не сверены с игрой.')
          : shown?.figures
            ? ''
            : save === first
                ? tr('Money and skills come with the next save in the game.', 'Деньги и навыки появятся после следующего сохранения в игре.')
                : tr('No money or skills for this save: they are written down as the game saves.', 'Денег и навыков для этого сохранения нет: они записываются, когда игра сохраняется.')

  const play = (id: string) =>
    run(async () => {
      await call('restore_saves', { dataDir, id })
      setChosen('')
      load()
      if (ready) await start('play')
      else toast(tr('The save is in place. Start the game on the Home page.', 'Сохранение на месте. Игру запустите на Главной.'))
    })

  return (
    <Page
      title={tr('Character', 'Персонаж')}
      action={
        save && (
          <>
            {PLAY_FROM && save.id !== 'now' && save.sound && (
              // A button that is off takes no pointer, so the reason is on what is around it.
              <span title={running ? tr('Close the game first', 'Сначала закройте игру') : undefined}>
                <Button variant="outline" disabled={busy || running} onClick={() => setAsking(true)}>
                  <Play />
                  {tr('Play from this', 'Играть с этого')}
                </Button>
              </span>
            )}
            <Select
              className="w-80"
              label={tr('Save', 'Сохранение')}
              value={idOf(save)}
              onChange={id => setChosen(id === idOf(saves[0]) ? '' : id)}
              options={saves.map(other => [
                idOf(other),
                other !== first ? nameOf(other) : game ? tr('In the game now', 'Сейчас в игре') : tr(`Now, ${when(other.time)}`, `Сейчас, ${when(other.time)}`),
              ])}
            />
          </>
        )
      }
    >
      <Section title={tr('Progress', 'Прохождение')}>
        {save && shown && (
          <>
            <Line title={tr('Story', 'Сюжет')} part={shown.story / 100} hint={below(save.title, present && now(percent(shown.story), percent(present.story)))}>
              {percent(shown.story)}
            </Line>
            <Line
              title={tr('Whole game', 'Вся игра')}
              part={shown.total / 100}
              hint={below(present && now(percent(shown.total, digits), percent(present.total, digits), percent(present.total, present.digits)))}
            >
              {percent(shown.total, shown.digits)}
            </Line>
            {lines(FIGURES.progress)}
          </>
        )}
        {note && <p className="py-6 text-muted">{note}</p>}
      </Section>
      {relationship.length > 0 && <Section title={tr('Relationship', 'Отношения')}>{relationship}</Section>}
      {whose && (
        <Section
          title={tr('Skills', 'Навыки')}
          action={
            heroes.length > 1 && (
              <Segmented label={tr('Whose skills', 'Чьи навыки')} value={whose[0]} onChange={setHero} options={heroes.map(([id, en, russian]) => [id, tr(en, russian)])} />
            )
          }
        >
          {lines(FIGURES.skills, `${whose[0]}.`)}
        </Section>
      )}
      {PLAY_FROM && save && (
        <Confirm
          open={asking && save.id !== 'now'}
          onClose={() => setAsking(false)}
          title={tr('Play from this save?', 'Играть с этого сохранения?')}
          hint={[
            `${nameOf(save)}.`,
            tr('The save you have now stays among the backups and in the data folder as saves-backup. The settings inside the game go back to what they were then.', 'Нынешнее останется в копиях и в папке данных под именем saves-backup. Настройки внутри игры вернутся к тем, что были тогда.'),
            ...(save.alone ? [] : [tr('Pick this save in the Load menu of the game.', 'Это сохранение выберите в меню загрузки.')]),
          ].join(' ')}
          action={tr('Play', 'Играть')}
          onConfirm={() => void play(save.id)}
        />
      )}
    </Page>
  )
}
