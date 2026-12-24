import preset from '../src-tauri/src/preset.ini?raw'
import type { Definition, LaunchOptions, Values } from './api'
import { tr } from './i18n'

export interface Profile {
  id: string
  name: string
  hint: string
  values: Values
  launch: Partial<LaunchOptions>
}

/** The expensive passes turned down, after the settings AURA ships for cards without RT cores. */
const LIGHT: Values = {
  motion_blur: 'off', depth_of_field: 'off', heat_haze: 'off', texture_quality: 'low',
  rt_directional_shadows: 'low', rt_local_shadows: 'low', rt_lod_light_shadows: 'off', rt_dynamic_shadows: 'off', bvh_quality: 'low',
  directional_shadow_quality: 'low', local_shadow_quality: 'low', shadow_soft_shadows: 'low', shadow_grass_shadows: 'low',
  shadow_particle_shadows: 'off', shadow_long_shadows: 'off',
  global_illumination_quality: 'low', lighting_quality: 'low', reflection_quality: 'low', mirror_quality: 'low',
  volumetrics_quality: 'low', volumetrics_lighting_quality: 'low', ssro_sample_count: '1',
  water_quality: 'low', water_lighting_quality: 'low', water_simulation_quality: 'low',
  subsurface_scatter_quality: 'medium', particle_quality: 'low', decal_quality: 'low',
  grass_lod: '0.25', tree_quality: 'low', imposter_quality: 'low', small_cull_threshold: '4', vehicle_hd_count: '1',
  max_tex_upgrades_per_frame: '20',
}

/** `settings-recomendado.ini` and `options.ini` of AURA 1.1.2, what it leaves alone set back. */
const AUTHOR: Values = {
  ...LIGHT,
  resolution: 'default', upscaler: 'fsr', upscaler_mode: 'performance', upscaler_sharpening: 'default', frame_rate: '60',
  frame_generation: 'off', frame_generator: 'xess', taa: '2', motion_blur_limit: '4', depth_of_field: 'default', heat_haze: 'default',
  gamma: 'default', texture_detail: '1 level down', reflex: 'default', lod_scale: '0.5',
  draw_scale: 'default', crowd_density: 'default', traffic_density: 'default',
}

/** The three passes that show the most, given back. */
const NICER: Values = { ...LIGHT, texture_quality: 'medium', directional_shadow_quality: 'medium', lighting_quality: 'medium', reflection_quality: 'medium', grass_lod: '0.5', vehicle_hd_count: '2' }

/** For GeForce cards without RT cores: GTX 16 and 10. `gb` is the card's memory. */
export function gtxProfiles(gb: number): Profile[] {
  const small = gb < 5
  const textures = small ? '2 levels down' : '1 level down'
  const launch: Partial<LaunchOptions> = {
    console: 'series-s', interiorLight: true, autoDetail: true, keepSmall: true, asyncCompute: true,
    // 1700 MB of streaming does not fit in the 3 GB Windows leaves the game on a 4 GB card.
    streamBudget: small ? 1024 : gb < 7 ? 1700 : null, keptMipsMb: gb < 7 ? 64 : null, vramGuard: small, highPower: true, smoothGtx: true,
  }
  return [
    {
      id: 'gtx-stable',
      name: tr('GTX · Base FPS', 'GTX · Базовый FPS'),
      hint: tr('720p, 30 FPS cap, medium directional shadows. Disable external frame generation separately for comparison.', '720p, лимит 30 FPS, средние направленные тени. Для сравнения отключите внешнюю генерацию кадров отдельно.'),
      values: { ...LIGHT, resolution: '1280x720', frame_rate: '30', frame_generation: 'off', upscaler: 'fsr', upscaler_mode: 'performance',
        texture_detail: textures, directional_shadow_quality: 'medium', draw_scale: '50%', crowd_density: '40%', traffic_density: '40%', async_compute_enabled: 'off' },
      launch: { ...launch, highPower: false, asyncCompute: false, rayTracing: 'safe', lazyPipelines: false, perfOverlay: true, vramGuard: true, detailTarget: 30, streamBudget: small ? 1024 : gb < 7 ? 1536 : 2048, submitAhead: false },
    },
    {
      id: 'gtx-map',
      name: tr('Map · reduced load', 'Карта · облегчённый режим'),
      hint: tr('Disable map MSAA and precompile pipelines. Compare repeated opens and closes.', 'Отключает MSAA карты и отложенную сборку конвейеров. Сравните несколько открытий и закрытий карты.'),
      values: { map_msaa: 'off' },
      launch: { lazyPipelines: false },
    },
    {
      id: 'gtx-water',
      name: tr('Water · reflection test', 'Вода · проверка отражений'),
      hint: tr('Disable screen-space water reflections. Some lights may disappear. Restart the game.', 'Отключает экранные отражения воды. Часть отражений огней может исчезнуть. Перезапустите игру.'),
      values: {
        water_reflection_ssr: 'off',
        water_quality: 'medium',
        water_lighting_quality: 'medium',
        water_reflection_res_x: '512',
        water_reflection_res_y: '256',
      },
      launch: {},
    },
    ...(gb >= 5 && gb < 7 ? [{
      id: 'gtx-city',
      name: tr('City · 6 GB', 'Город · 6 ГБ'),
      hint: tr('Keep 128 MiB of texture cache and limit texture upgrades to 20 per frame with 50% draw distance.', 'Кэш текстур 128 МиБ, до 20 обновлений за кадр, дальность 50%.'),
      values: { max_tex_upgrades_per_frame: '20', draw_scale: '50%' },
      launch: { keptMipsMb: 128, streamBudget: 1536, keepSmall: true, vramGuard: true },
    }] : []),
    {
      id: 'speed',
      name: tr('Most FPS', 'Максимум FPS'),
      hint: tr('720p, light ray tracing, fewer people and cars.', '720p, лёгкая трассировка, меньше людей и машин.'),
      values: { ...LIGHT, resolution: '1280x720', frame_rate: '60', upscaler: 'fsr', upscaler_mode: 'performance', upscaler_sharpening: '0.4', texture_detail: textures, draw_scale: '50%', crowd_density: '40%', traffic_density: '40%' },
      launch: { ...launch, rayTracing: 'light', detailTarget: 40 },
    },
    {
      id: 'balance',
      name: tr('Balanced', 'Баланс'),
      hint: small
        ? tr('720p with a sharper upscale, streets stay busy.', '720p с более чётким апскейлом, улицы живые.')
        : tr('1080p from a small render, streets stay busy.', '1080p из уменьшенного рендера, улицы живые.'),
      values: { ...LIGHT, resolution: small ? '1280x720' : '1920x1080', frame_rate: '40', upscaler: 'fsr', upscaler_mode: small ? 'balanced' : 'performance', upscaler_sharpening: '0.3', texture_detail: '1 level down', draw_scale: '60%', crowd_density: '65%', traffic_density: '65%' },
      launch: { ...launch, rayTracing: 'light', detailTarget: 30 },
    },
    {
      id: 'picture',
      name: tr('Picture', 'Картинка'),
      hint: tr('1080p, traced shadows in software, 30 FPS at best.', '1080p, тени с программной трассировкой, в лучшем случае 30 FPS.'),
      values: { ...NICER, resolution: '1920x1080', frame_rate: '30', upscaler: 'fsr', upscaler_mode: 'performance', upscaler_sharpening: '0.3', texture_detail: '1 level down', draw_scale: '70%', crowd_density: '85%', traffic_density: '85%' },
      launch: { ...launch, rayTracing: 'full', detailTarget: 30 },
    },
    {
      id: 'aura',
      name: tr('GTX with 6 GB', 'GTX с 6 ГБ'),
      hint: tr('Fuller shadows and light. Tuned on a GTX 1660.', 'Тени и свет полнее. Подобрано на GTX 1660.'),
      values: AUTHOR,
      launch: { console: 'series-s', rayTracing: 'full', interiorLight: true, autoDetail: true, detailTarget: 17, keepSmall: true, asyncCompute: true, streamBudget: 1700, keptMipsMb: 64, vramGuard: false, submitAhead: false, smoothGtx: false },
    },
  ]
}

export function cardProfiles(upscaler: string): Profile[] {
  const common = { upscaler, motion_blur: 'off' }
  return [
    {
      id: 'speed',
      name: tr('Most FPS', 'Максимум FPS'),
      hint: tr('Cards with 4 to 6 GB, 720p.', 'Карты на 4–6 ГБ, 720p.'),
      values: { ...common, resolution: '1280x720', upscaler_mode: 'performance', upscaler_sharpening: '0.4', texture_detail: '2 levels down', depth_of_field: 'off', heat_haze: 'off', draw_scale: '60%', crowd_density: '50%', traffic_density: '50%' },
      launch: {},
    },
    {
      id: 'balance',
      name: tr('Balanced', 'Баланс'),
      hint: tr('6 to 8 GB, 1080p.', 'От 6 до 8 ГБ, 1080p.'),
      values: { ...common, resolution: '1920x1080', upscaler_mode: 'balanced', upscaler_sharpening: '0.3', texture_detail: '1 level down', depth_of_field: 'default', heat_haze: 'default', draw_scale: '80%', crowd_density: '75%', traffic_density: '75%' },
      launch: {},
    },
    {
      id: 'picture',
      name: tr('Picture', 'Картинка'),
      hint: tr('12 GB and more, 1440p.', 'От 12 ГБ, 1440p.'),
      values: { upscaler, motion_blur: 'default', resolution: '2560x1440', upscaler_mode: 'quality', upscaler_sharpening: '0.2', texture_detail: 'full', depth_of_field: 'default', heat_haze: 'default', draw_scale: 'default', crowd_density: 'default', traffic_density: 'default' },
      launch: {},
    },
    {
      id: 'ps5-pro',
      name: 'PS5 Pro',
      hint: tr('Series X with the detail of the Pro. Needs 12 GB.', 'Series X с деталями, как на Pro. Нужно 12 ГБ.'),
      values: PRO,
      launch: { console: 'series-x' },
    },
  ]
}

/** VODKA 0.8.1's "PS5 Pro" (from recompdev/tequila, GPL-3.0): Series X with the detail of the Pro. */
const PRO: Values = {
  bvh_quality: 'ultra', rt_directional_shadows: 'low', rt_lod_light_shadows: 'on', rt_dynamic_shadows: 'on', global_illumination_quality: 'high',
  reflection_quality: 'high', mirror_quality: 'high', directional_shadow_quality: 'high', local_shadow_quality: 'high', shadow_soft_shadows: 'high',
  directional_screen_space_shadow_quality: '2', lighting_quality: 'high', particle_quality: 'high', subsurface_scatter_quality: 'high', tessellation: 'high',
  texture_quality: 'high', volumetrics_quality: 'medium', water_quality: 'high', async_compute_enabled: 'on', damage_models_enabled: 'on', decal_quality: 'high',
  decoration_resolution_shift: '0', deepsurface_quality: 'high', fur_display_quality: 'high', hair_gpu_memory_budget: 'high', hair_simulation_quality: 'high',
  texture_streaming_quality: 'medium', ped_max_texture_quality: 'high', ped_prop_max_texture_quality: 'high', pom_quality: 'high', shadow_alpha_shadow_quality: 'high',
  shadow_alpha_tinted_shadows: 'on', shadow_grass_shadows: 'high', shadow_long_shadows: 'on', shadow_particle_shadows: 'on', tree_tessellation_enabled: 'off',
  vehicle_max_texture_quality: 'ultra', vehicle_hd_count: '2', volumetrics_lighting_quality: 'medium', volumetrics_raymarch_resolution_unclamped: 'on',
  water_lighting_quality: 'high', water_simulation_quality: 'high', water_surface_wave_sim_quality: 'high', weapon_max_texture_quality: 'medium',
  map_msaa: 'on', vrs_enabled: 'on', timecycle_quality: 'medium',
}

/** Our own upscaler and frame generator, together. */
const OURS: Values = { upscaler: 'tensor', upscaler_mode: 'balanced', frame_generation: '2x', frame_generator: 'tensor' }

/** What a new installation starts with, and what "Reset" goes back to: the same file. */
export function startingValues(definitions: Definition[]): Values {
  const given = Object.fromEntries(
    preset.split(/\r?\n/).filter(line => /^[a-z]/.test(line)).map(line => line.split('=').map(part => part.trim()) as [string, string]),
  )
  return Object.fromEntries(definitions.map(def => [def.key, given[def.key] ?? 'default']))
}

/** Good shadows, light and water at 1080p. Without cores for rays and with 4 GB they are what a new installation starts
    with (`src-tauri/src/preset.ini`). `traces`: the card has cores for rays. */
export function goodProfile(gb: number, traces: boolean): Profile {
  const small = gb < 5
  const values: Values = traces
    ? { ...OURS, resolution: '1920x1080', texture_detail: gb < 7 ? '1 level down' : 'full' }
    : {
        resolution: '1920x1080', frame_rate: '60', ...OURS, upscaler_sharpening: '0.3',
        texture_detail: small ? '1 level down' : 'full', texture_quality: small ? 'medium' : 'high',
        directional_shadow_quality: 'high', local_shadow_quality: 'medium', shadow_soft_shadows: 'medium', shadow_grass_shadows: 'medium',
        shadow_particle_shadows: 'on', shadow_long_shadows: 'on', rt_directional_shadows: 'low', rt_local_shadows: 'low', bvh_quality: 'low',
        global_illumination_quality: 'medium', lighting_quality: 'high', reflection_quality: 'medium', mirror_quality: 'medium',
        volumetrics_quality: 'medium', volumetrics_lighting_quality: 'medium', water_quality: 'medium', water_lighting_quality: 'medium',
        water_simulation_quality: 'medium', subsurface_scatter_quality: 'medium', particle_quality: 'medium', decal_quality: 'medium',
        tree_quality: 'medium', imposter_quality: 'medium', grass_lod: '0.5', vehicle_hd_count: '2', max_tex_upgrades_per_frame: '20',
        motion_blur: 'off', draw_scale: '80%', crowd_density: '85%', traffic_density: '85%',
      }
  return {
    id: 'good',
    name: tr('Good picture', 'Хорошая графика'),
    hint: traces
      ? tr('1080p with the game\'s own shadows and light.', '1080p, тени и свет как задумано в игре.')
      : tr('1080p, good shadows, light and water. On by itself in a new installation.', '1080p, хорошие тени, свет и вода. В новой установке включена сразу.'),
    values,
    launch: traces ? {} : {
      console: 'series-s', rayTracing: 'safe', interiorLight: true, autoDetail: true, detailTarget: 30, keepSmall: true,
      streamBudget: small ? 1024 : gb < 7 ? 1700 : null, keptMipsMb: gb < 7 ? 64 : null, vramGuard: small, smoothGtx: true,
    },
  }
}

/** Not the picture: the player's own, whatever console the game is to look like. */
const PERSONAL = ['resolution', 'display_mode', 'hdr', 'gamma', 'first_person', 'reflex', 'frame_warp', 'sync_interval', 'scaling_mode']

/** The console's: every option of the picture as the game itself sets it for a big console, 30 frames, nothing of ours over it. */
export function consoleProfile(definitions: Definition[], traces: boolean): Profile {
  const own = definitions.filter(d => !PERSONAL.includes(d.key)).map(d => [d.key, 'default'])
  return {
    id: 'ps5',
    name: tr('As on PS5', 'Как на PS5'),
    hint: tr(
      'The game\'s own console settings: full effects, 30 FPS, no upscaler of ours and no generated frames. Needs a strong card; a weak one will be very slow.',
      'Родные консольные настройки игры: полные эффекты, 30 FPS, без нашего апскейлера и генерации кадров. Нужна мощная карта, на слабой будет очень медленно.',
    ),
    values: { ...Object.fromEntries(own), frame_rate: '30', frame_generation: 'off', upscaler: 'off', texture_detail: 'full' },
    launch: { console: 'series-x', autoDetail: false, ...(traces ? { rayTracing: 'auto' } : { rayTracing: 'full', interiorLight: true }) },
  }
}

/** What of a profile this engine takes: an option or a choice may be gone in another version. */
export const validValues = (profile: Profile, definitions: Definition[]): Values =>
  Object.fromEntries(
    Object.entries(profile.values).filter(([key, value]) => definitions.some(d => d.key === key && (value === 'default' || d.choices.includes(value)))),
  )
