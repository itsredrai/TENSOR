import type { Definition, Hardware, LaunchOptions, Values } from './api'
import { tr } from './i18n'
import { defaultProfile, PERSONAL, type Profile } from './profiles'

/** What the player would rather have. */
export type Want = 'smooth' | 'balance' | 'picture'

/** From 1, too little for this game, to 4, plenty. */
export type Level = 1 | 2 | 3 | 4

const GB = 1073741824
const CROWD = ['40%', '65%', '85%', '100%']
const TARGETS = [25, 30, 40, 60]
const step = <T,>(ladder: T[], value: T, by: number) => ladder[Math.min(ladder.length - 1, Math.max(0, ladder.indexOf(value) + by))]

const memory = (hardware: Hardware) => (hardware.vramBytes ?? 0) / GB
/** A card not known by its name is judged by its memory. */
const power = (hardware: Hardware) => hardware.power ?? (memory(hardware) >= 12 ? 300 : memory(hardware) >= 7.5 ? 200 : 100)

/** The rays of preset-rays-full.ini and those one and two steps below. */
const RAYS: Record<'full' | 'console' | 'least', Values> = {
  full: {
    rt_directional_shadows: 'high', rt_local_shadows: 'high', bvh_quality: 'high', rt_lod_light_shadows: 'on', rt_dynamic_shadows: 'on',
    global_illumination_quality: 'high', reflection_quality: 'high',
  },
  console: {
    rt_directional_shadows: 'low', rt_local_shadows: 'low', bvh_quality: 'low', rt_lod_light_shadows: 'off', rt_dynamic_shadows: 'on',
    global_illumination_quality: 'medium',
  },
  least: { rt_dynamic_shadows: 'off', global_illumination_quality: 'low' },
}

function smoother(hardware: Hardware, start: Values): Values {
  return {
    upscaler_mode: 'performance', directional_shadow_quality: 'low', lighting_quality: 'low', reflection_quality: 'low',
    grass_lod: '0.25', vehicle_hd_count: '1', draw_scale: '60%',
    crowd_density: step(CROWD, start.crowd_density, -1), traffic_density: step(CROWD, start.traffic_density, -1),
    ...(hardware.rays === 'full' ? RAYS.console : hardware.rays === 'console' ? RAYS.least : {}),
    ...(memory(hardware) < 5 ? { texture_detail: '2 levels down' } : {}),
  }
}

function finer(hardware: Hardware, start: Values): Values {
  const [gb, strength] = [memory(hardware), power(hardware)]
  return {
    upscaler_mode: strength >= 295 ? 'ultra quality' : 'quality',
    directional_shadow_quality: 'high', local_shadow_quality: 'medium', lighting_quality: 'high',
    volumetrics_quality: 'medium', volumetrics_lighting_quality: 'medium', water_quality: 'medium', water_lighting_quality: 'medium',
    particle_quality: 'medium', decal_quality: 'medium', draw_scale: '80%',
    crowd_density: step(CROWD, start.crowd_density, 1), traffic_density: step(CROWD, start.traffic_density, 1),
    ...(gb >= 7 ? { texture_detail: 'full' } : {}),
    ...(strength >= 130 ? {
      shadow_soft_shadows: 'medium', shadow_grass_shadows: 'medium', shadow_particle_shadows: 'on', shadow_long_shadows: 'on',
      mirror_quality: 'medium', tree_quality: 'medium', imposter_quality: 'medium', grass_lod: '1', water_simulation_quality: 'medium',
      deepsurface_quality: 'medium', alpha_transmission: 'medium', heat_haze: 'default',
      water_reflection_res_x: 'default', water_reflection_res_y: 'default', water_reflection_ssr: 'default',
    } : {}),
    ...(strength >= 295 ? {
      local_shadow_quality: 'high', shadow_soft_shadows: 'high', volumetrics_quality: 'high', water_quality: 'high', water_lighting_quality: 'high',
      particle_quality: 'high', decal_quality: 'high', mirror_quality: 'high', subsurface_scatter_quality: 'high', tree_quality: 'high',
      imposter_quality: 'high', small_cull_threshold: 'default', draw_scale: 'default', map_msaa: 'default',
    } : {}),
    // (An RTX 3060 or 4060 has the time for them once the frames matter less.)
    ...(hardware.rays === 'full' || (hardware.rays === 'console' && gb >= 7 && strength >= 190) ? RAYS.full : {}),
  }
}

/** The settings for this PC. The player's own (gamma, the window, the view) stay as they are. */
export function pick(definitions: Definition[], hardware: Hardware, want: Want): Profile {
  const start = defaultProfile(definitions, hardware)
  const own = (values: Values) => Object.fromEntries(Object.entries(values).filter(([key]) => key === 'resolution' || !PERSONAL.includes(key)))
  const change = want === 'smooth' ? smoother(hardware, start.values) : want === 'picture' ? finer(hardware, start.values) : {}
  const target = step(TARGETS, start.launch.detailTarget ?? 30, want === 'smooth' ? 1 : want === 'picture' ? -1 : 0)
  // A strong card shows everything as far as the game itself does.
  const far = want === 'picture' && power(hardware) >= 295
  const launch: Partial<LaunchOptions> = { ...start.launch, detailTarget: target, autoDetail: !far }
  return { id: want, name: tr(...NAMES[want]), hint: tr(...HINTS[want]), values: { ...own(start.values), ...change }, launch }
}

const NAMES: Record<Want, [string, string]> = {
  smooth: ['Smoothness', 'Плавность'],
  balance: ['Balanced', 'Баланс'],
  picture: ['Picture', 'Картинка'],
}
const HINTS: Record<Want, [string, string]> = {
  smooth: ['More frames, a simpler picture: softer, with rougher shadows and fewer people.', 'Кадров больше, картинка проще: мягче, тени грубее, людей меньше.'],
  balance: ['The middle. TENSOR starts with this on your PC.', 'Середина. С этим TENSOR и начинает на вашем ПК.'],
  picture: ['Sharper and richer, with fewer frames.', 'Чётче и богаче, но кадров меньше.'],
}
export const WANTS = ['smooth', 'balance', 'picture'] as const
export const wantName = (want: Want) => tr(...NAMES[want])
export const wantHint = (want: Want) => tr(...HINTS[want])

export interface Part {
  id: 'card' | 'memory' | 'cpu' | 'ram'
  kind: string
  /** What stands in the PC. */
  name: string
  level: Level
  word: string
  /** What of the picture it decides. */
  hint: string
}

const level = (value: number, [little, just, enough]: [number, number, number]): Level => (value < little ? 1 : value < just ? 2 : value < enough ? 3 : 4)

/** "Intel(R) Core(TM) i5-10400F CPU @ 2.90GHz" is "Core i5-10400F" to the player. */
export const shortName = (name: string) =>
  name
    .replace(/\((R|TM)\)/gi, '')
    .replace(/^\d+th Gen /, '')
    .replace(/ (CPU )?@.*$/, '')
    .replace(/ (\S+-Core Processor|with |w\/ ).*$/, '')
    .replace(/^(Intel|AMD|NVIDIA) (?=Core|Ryzen|Radeon|GeForce|Arc|Iris|UHD)/, '')
    .replace(/\s+/g, ' ')
    .trim()

const gigabytes = (bytes: number) => tr(`${Math.round(bytes / GB)} GB`, `${Math.round(bytes / GB)} ГБ`)

/** The PC part by part: how far each goes, and what `profile` makes of it. */
export function parts(hardware: Hardware, profile: Profile): Part[] {
  const words = [tr('too little', 'мало'), tr('just enough', 'впритык'), tr('enough', 'хватает'), tr('plenty', 'с запасом')]
  const is = (key: string, value: string) => profile.values[key] === value
  const [gb, cores] = [memory(hardware), hardware.cpuPower]
  const found: Part[] = []

  if (hardware.gpu) {
    const far = level(power(hardware), [90, 175, 380])
    found.push({
      id: 'card',
      kind: tr('Graphics card', 'Видеокарта'),
      name: shortName(hardware.gpu),
      level: far,
      word: far === 1 ? tr('weak', 'слабая') : words[far - 1],
      hint: hardware.rays === 'none'
        ? tr('It has no cores for rays, so ray tracing is off.', 'RT-ядер в ней нет, поэтому трассировка выключена.')
        : is('bvh_quality', 'high')
          ? tr('Ray tracing is on, in full.', 'Трассировка включена полностью.')
          : is('rt_dynamic_shadows', 'on')
            ? tr('Ray tracing is on, as exact as on a console. In full it would take too many frames.', 'Трассировка включена, точность как на консоли. Полная забрала бы слишком много кадров.')
            : tr('Ray tracing is on at its lightest.', 'Трассировка включена в самом лёгком виде.'),
    })
  }
  if (hardware.vramBytes) {
    const far = level(gb, [5, 9.5, 15])
    found.push({
      id: 'memory',
      kind: tr('Its memory', 'Память карты'),
      name: gigabytes(hardware.vramBytes),
      level: far,
      word: words[far - 1],
      hint: is('texture_detail', 'full')
        ? tr('Textures are whole.', 'Текстуры полные.')
        : is('texture_detail', '2 levels down')
          ? tr('Textures are two levels down, so that they fit.', 'Текстуры на два уровня ниже, чтобы помещались.')
          : tr('Textures are one level down: whole ones would not fit.', 'Текстуры на уровень ниже: полные не поместятся.'),
    })
  }
  if (hardware.cpu) {
    const far = level(cores, [8, 14, 20])
    found.push({
      id: 'cpu',
      kind: tr('Processor', 'Процессор'),
      name: tr(`${shortName(hardware.cpu)}, ${hardware.logicalCores} threads`, `${shortName(hardware.cpu)}, потоков: ${hardware.logicalCores}`),
      level: far,
      word: far === 1 ? tr('weak', 'слабый') : words[far - 1],
      hint: tr(`People and cars in the streets are its work: ${profile.values.crowd_density} of them.`, `Люди и машины на улицах на нём: ставим ${profile.values.crowd_density}.`),
    })
  }
  if (hardware.ramBytes) {
    const far = level(hardware.ramBytes / GB, [12, 20, 40])
    found.push({
      id: 'ram',
      kind: tr('RAM', 'Оперативная память'),
      name: gigabytes(hardware.ramBytes),
      level: far,
      word: words[far - 1],
      hint: [
        tr('Less than the game takes: expect stutters. Close everything else.', 'Игре нужно больше, будут рывки. Закрывайте всё остальное.'),
        tr('The game takes nearly all of it. Better close the browser first.', 'Игра займёт почти всю. Браузер перед игрой лучше закрыть.'),
        tr('Enough for the game and the rest.', 'Хватит и игре, и остальному.'),
        tr('Enough for the game and the rest.', 'Хватит и игре, и остальному.'),
      ][far - 1],
    })
  }
  return found
}

/** The part that holds the others back; none where all have enough. */
export function narrowest(found: Part[]): Part | undefined {
  const [first] = [...found].sort((a, b) => a.level - b.level || Number(b.id === 'memory') - Number(a.id === 'memory'))
  return first && first.level < 3 ? first : undefined
}
