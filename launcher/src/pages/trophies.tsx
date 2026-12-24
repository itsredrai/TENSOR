import { listen } from '@tauri-apps/api/event'
import { useEffect, useState } from 'react'
import { call, type TrophyState } from '../api'
import { tr } from '../i18n'
import { chime } from '../notice'
import { fail } from '../store'
import { TROPHIES, trophyById, type Tier, type Trophy } from '../trophies'
import { TierCup, TrophyIcon } from '../trophy-icons'
import { Button, Page, Progress, Row, Section, Segmented, Side, Tag } from '../ui'
import { when } from './home'

const TIERS: [Tier, string, string][] = [
  ['platinum', 'Platinum', 'Платина'],
  ['gold', 'Gold', 'Золото'],
  ['silver', 'Silver', 'Серебро'],
  ['bronze', 'Bronze', 'Бронза'],
]
const tierName = (tier: string) => {
  const found = TIERS.find(([id]) => id === tier)
  return found ? tr(found[1], found[2]) : ''
}

/** Says over the game that a trophy came, for as long as the launcher runs. */
export function announce() {
  return listen<[number, number]>('trophy', ({ payload: [id, percent] }) => {
    if (percent < 100) return
    const trophy = trophyById.get(id)
    chime()
    void call('show_trophy', {
      notice: {
        title: trophy?.name ?? tr(`Trophy No. ${id}`, `Трофей № ${id}`),
        label: trophy ? tr(`${tierName(trophy.tier)} trophy`, `${tierName(trophy.tier)}, трофей получен`) : tr('Trophy earned', 'Трофей получен'),
        tier: trophy?.tier ?? 'silver',
      },
    }).catch(fail)
  })
}

export function Trophies() {
  const [state, setState] = useState<TrophyState | null>(null)
  const [filter, setFilter] = useState('all')
  const [shown, setShown] = useState<Set<string>>(new Set())
  useEffect(() => {
    const load = () => call<TrophyState>('trophies').then(setState).catch(fail)
    void load()
    const off = listen('trophy', load)
    return () => void off.then(stop => stop())
  }, [])
  if (!state) return null

  const got = (trophy: Trophy) => state.steps[trophy.id]?.percent === 100
  const unknown = Object.keys(state.steps).filter(id => !trophyById.has(Number(id)))
  const count = TROPHIES.filter(got).length
  const list = TROPHIES.filter(t => filter === 'all' || (filter === 'got') === got(t))

  return (
    <div className="flex h-full">
      <Side title={tr('Trophies', 'Трофеи')}>
        <div className="px-3">
          <div className="mb-3 text-5xl font-semibold tracking-tight tabular-nums">
            {count}
            <span className="text-faint"> / {TROPHIES.length}</span>
          </div>
          <Progress value={(count / TROPHIES.length) * 100} />
          <ul className="mt-6">
            {TIERS.map(([tier, en, russian]) => {
              const all = TROPHIES.filter(t => t.tier === tier)
              return (
                <li key={tier} className="flex items-center gap-3 border-b py-3 last:border-b-0">
                  <TierCup tier={tier} />
                  <span className="flex-1 font-medium">{tr(en, russian)}</span>
                  <span className="text-muted tabular-nums">{tr(`${all.filter(got).length} of ${all.length}`, `${all.filter(got).length} из ${all.length}`)}</span>
                </li>
              )
            })}
          </ul>
        </div>
      </Side>
      <div className="min-w-0 flex-1">
    <Page>
      <div className="sticky top-0 z-10 -mt-7 flex items-end justify-between gap-6 border-b bg-black pt-7 pb-3">
        <h2 className="text-base font-semibold">{tr('All trophies', 'Все трофеи')}</h2>
        <Segmented
          label={tr('Show', 'Показать')}
          value={filter}
          onChange={setFilter}
          options={[['all', tr('All', 'Все')], ['got', tr('Earned', 'Полученные')], ['left', tr('Left', 'Остались')]]}
        />
      </div>
      <div className="mb-10">
        {list.map(trophy => {
          const at = state.steps[trophy.id]
          const hidden = trophy.secret && !at?.percent && !shown.has(trophy.name)
          return (
            <div key={trophy.id} className="flex items-center gap-4 border-b last:border-b-0">
              <TrophyIcon name={trophy.name} tier={trophy.tier} got={got(trophy)} hidden={hidden} />
              <div className="min-w-0 flex-1">
                <Row
                  title={hidden ? tr('Hidden trophy', 'Скрытый трофей') : trophy.name}
                  hint={hidden ? tr('It may give the story away.', 'Может раскрыть сюжет.') : tr(...trophy.how)}
                  tag={<Tag>{tierName(trophy.tier)}</Tag>}
                >
                  {at && <span className="text-[13px] text-muted tabular-nums">{at.percent === 100 ? when(at.at) : `${at.percent}%`}</span>}
                  {hidden && (
                    <Button variant="outline" size="sm" onClick={() => setShown(new Set([...shown, trophy.name]))}>
                      {tr('Show', 'Показать')}
                    </Button>
                  )}
                </Row>
              </div>
            </div>
          )
        })}
        {!list.length && <p className="py-6 text-muted">{tr('Nothing here yet.', 'Пока пусто.')}</p>}
      </div>

      {unknown.length > 0 && (
        <Section title={tr('Outside the catalogue', 'Вне каталога')}>
          {unknown.map(id => (
            <Row key={id} title={tr(`Trophy No. ${id}`, `Трофей № ${id}`)} hint={state.steps[id].percent === 100 ? when(state.steps[id].at) : `${state.steps[id].percent}%`} />
          ))}
        </Section>
      )}
    </Page>
      </div>
    </div>
  )
}
