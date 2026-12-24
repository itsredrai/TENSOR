import type { Figures } from './api'
import { locale } from './i18n'

/** A number the TENSOR engine reads in the running game and leaves beside the saves
 *  (`larp-hle`, `character.rs`). */
export interface Figure {
  /** Where it stands in the engine's file; that of a skill, within its hero. */
  key: string
  name: [en: string, russian: string]
  /** The most it can be: with it a bar is drawn. */
  most?: number
  /** A level the game counts from none and shows from one: 2 is its "level 3/4". */
  level?: boolean
  /** How its number reads, if not as it is: a sum, or a time, which comes in milliseconds. */
  as?: 'money' | 'time'
  /** Whether it was compared with what the game itself shows. Until then it is not shown here. */
  proven: boolean
}

/** Whether there is a button to play from a backup. Not before a trial shows that the game takes an older
 *  save in the place of a newer one. */
export const PLAY_FROM: boolean = false

/** Whether figures are shown that the engine took after a load (`from: "load"`). Not before a trial shows
 *  that the game reads the data of a save only to load it: otherwise they may be another save's. */
export const FIGURES_OF_LOADS: boolean = false

/** All the page can show besides the percents of the saves themselves, by its sections. */
export const FIGURES: Record<'progress' | 'relationship' | 'skills', Figure[]> = {
  progress: [
    { key: 'counters.played', name: ['Time played', 'Время игры'], as: 'time', proven: true },
    // Of the one who is played. So far compared with the game at 0 $ only.
    { key: 'money.cash', name: ['Cash', 'Наличные'], as: 'money', proven: true },
    { key: 'money.all', name: ['All money', 'Всего денег'], as: 'money', proven: false },
    { key: 'progress.challenges', name: ['Challenges', 'Испытания'], most: 80, proven: false },
    { key: 'progress.collected', name: ['Collected', 'Собрано'], most: 45, proven: false },
    { key: 'progress.animals', name: ['Animals studied', 'Изучено животных'], most: 225, proven: false },
    { key: 'progress.vehicles', name: ['Vehicles studied', 'Изучено машин'], most: 336, proven: false },
    { key: 'progress.weapons', name: ['Weapons studied', 'Изучено оружия'], most: 67, proven: false },
  ],
  relationship: [{ key: 'relationship', name: ['Jason and Lucia', 'Джейсон и Лусия'], most: 100, proven: false }],
  // How far these go, and what the game calls them in Russian, is seen in its own menu.
  skills: [
    { key: 'muscle', name: ['Strength', 'Сила'], most: 4, level: true, proven: true },
    { key: 'cardio', name: ['Cardio', 'Кардио'], most: 4, level: true, proven: true },
    { key: 'focus', name: ['Focus', 'Концентрация'], most: 4, level: true, proven: true },
    { key: 'weight', name: ['Weight', 'Вес'], proven: false },
    { key: 'health', name: ['Health', 'Здоровье'], proven: false },
    { key: 'stamina', name: ['Stamina', 'Выносливость'], proven: false },
    { key: 'melee', name: ['Melee', 'Ближний бой'], proven: false },
    { key: 'special', name: ['Special ability', 'Особая способность'], proven: false },
    { key: 'workouts', name: ['Workouts', 'Тренировок'], proven: false },
    { key: 'played', name: ['Time played', 'Время игры'], as: 'time', proven: true },
  ],
}

export const HEROES: [id: string, en: string, russian: string][] = [
  ['jason', 'Jason', 'Джейсон'],
  ['lucia', 'Lucia', 'Лусия'],
]

/** A number of the engine's file, or null when the game gave none. */
export function figure(figures: Figures | null | undefined, key: string): number | null {
  const value = key.split('.').reduce<unknown>((at, name) => (at as Figures | null | undefined)?.[name], figures)
  return typeof value === 'number' ? value : null
}

/** That number as the game shows it. */
export function told(figures: Figures | null | undefined, at: string, { key, level }: Figure): number | null {
  const value = figure(figures, at + key)
  return value !== null && level ? value + 1 : value
}

export const count = (value: number, digits = 1) => value.toLocaleString(locale(), { maximumFractionDigits: digits })
export const percent = (value: number, digits = 1) => `${count(value, digits)}%`
