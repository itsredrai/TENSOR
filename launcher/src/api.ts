import { invoke } from '@tauri-apps/api/core'
import { open } from '@tauri-apps/plugin-dialog'

export type Values = Record<string, string>
export type Language = 'auto' | 'en' | 'ru'
export type Appearance = 'dark' | 'light' | 'system'
export type ProcessKind = 'play' | 'shaders' | 'profile'

export interface Paths {
  gameDir: string
  larpExe: string
  auraExe: string
  dataDir: string
  cacheDir: string
  bindings: string
  shaderReplace: string
}

export interface LaunchOptions {
  engine: string
  console: string
  skipIntro: boolean
  streamBudget: number | null
  cardBudget: number | null
  keptMipsMb: number | null
  ultimateEdition: boolean
  viceCityPack: boolean
  dlssPreset: string
  dlssInt8: string
  mipBias: number | null
  subrenderWorkers: number
  lazyPipelines: boolean
  perfOverlay: boolean
  hidePipelineBanner: boolean
  autoMinimize: boolean
  gameLanguage: string
  ultrawide: boolean
  allowTearing: boolean
  vsync: boolean
  asyncCompute: boolean
  weatherFix: boolean
  dsTriggers: boolean
  dsTriggerStrength: string
  dsLightbar: string
  dsHaptics: boolean
  dstorageCacheGb: number | null
  useMfgUnlocker: boolean
  mfgUnlocker: string
  rayTracing: string
  interiorLight: boolean
  autoDetail: boolean
  detailTarget: number
  vramGuard: boolean
  highPower: boolean
  submitAhead: boolean
  smoothGtx: boolean
  keepSmall: boolean
  backupSaves: boolean
}

export interface Config {
  paths: Paths
  launch: LaunchOptions
  appearance: Appearance
  language: Language
  preset: number
  autoOptiscaler: boolean
  updateUrl: string
  updateKey: string
}

/** One option of the game's F10 menu. */
export interface Definition {
  key: string
  label: string
  description: string
  choices: string[]
  auraChoices: string[]
  defaultDetail: string | null
  advanced: boolean
  when: 'now' | 'reset' | 'start'
  overridden: boolean
}

export interface Bootstrap {
  appVersion: string
  systemLanguage: string | null
  config: Config
  configPath: string
  defaultLaunch: LaunchOptions
  definitions: Definition[]
  notice: string | null
}

export interface Hardware {
  gpu: string | null
  vramBytes: number | null
  /** How fast the card draws, a GTX 1650 being 100. */
  power: number | null
  /** How exact its rays can be; none without cores for them. */
  rays: 'none' | 'console' | 'full'
  /** The processor by the name it gives itself. */
  cpu: string | null
  logicalCores: number
  /** The processor in threads of a Core i5-10400F, which has 12. */
  cpuPower: number
  ramBytes: number | null
  /** The main screen, as Windows runs it. */
  screen: Screen | null
  os: string
  /** What a new installation has on this PC. Settings not named are the game's own. */
  start: { values: Values; launch: Partial<LaunchOptions> }
}

export interface Screen {
  width: number
  height: number
  hz: number
  /** The most it does at this size. */
  mostHz: number
}

export interface Bindings {
  enabled: boolean
  sensitivity: number
  nativeAim: boolean
  aimSensitivity: number
  invertY: boolean
  menuMouse: boolean
  prompts: string
  keyboardDriving: boolean
  vehicleAutoCenter: string
  nativeActions: boolean
  wheelWeaponSwitch: boolean
  sprintMode: string
  keys: Record<string, string[]>
}

export interface BindingsPayload {
  path: string
  exists: boolean
  bindings: Bindings
}

export interface ProcessStatus {
  kind: ProcessKind
  active: boolean
  message: string
  done: number | null
  total: number | null
  failed: boolean
}

export interface LogLine {
  source: string
  text: string
}

export interface Runtime {
  id: string
  title: string
  detail: string
  folder: string
  status: 'verified' | 'installed' | 'missing'
  missing: string[]
  mismatched: string[]
}

export interface Check {
  id: string
  title: string
  status: 'ok' | 'warn' | 'bad' | 'info'
  detail: string
  fix: string | null
  admin: boolean
  reboot: boolean
}

export interface EngineInfo {
  installed: string | null
  latest: string
  updateAvailable: boolean
  size: number
}


export interface TrophyState {
  steps: Record<string, { percent: number; at: number }>
}

/** A file of the TENSOR engine as it is. What the game gave no number for is null or missing. */
export type Figures = Record<string, unknown>

/** A save in use or in a backup, by its own header. */
export interface CharacterSave {
  /** The backup it lies in; `now` is the saves in use. */
  id: string
  slot: string
  title: string
  time: number
  hash: string
  /** Percent. The total comes in steps of 0.8. */
  story: number
  total: number
  /** There is no other in its folder. With others beside it, it is picked in the Load menu of the game. */
  alone: boolean
  /** Its files agree with each other. */
  sound: boolean
  figures: Figures | null
}

export interface CharacterState {
  /** Those in use first, newest first. */
  saves: CharacterSave[]
  /** There are saves, and none of them reads. */
  unread: boolean
  /** The game as it runs, or as it last ran. */
  live: Figures | null
}

export interface OptiScaler {
  version: string
  size: number
  archive: string | null
  downloadable: boolean
  outdated: boolean
  installed: boolean
  proxy: string | null
  asi: boolean
  missing: string[]
  options: Values
}

export interface VideoMemory {
  used: number
  apps: { name: string; bytes: number }[]
}

export interface Session {
  started: number
  seconds: number
  failed: boolean
  fps: number | null
  low: number | null
  resolution: string
  upscaler: string
  upscalerMode: string
  rayTracing: string
}

export interface Sessions {
  count: number
  seconds: number
  recent: Session[]
}

export interface Saves {
  slots: number
  newest: number
  backups: { id: string; created: number; slots: number; auto: boolean; mission: string | null; story: number | null }[]
}

export interface SaveSource {
  dataDir: string
  label: string
  slots: number
  newest: number
}

export interface Mod {
  name: string
  size: number
  enabled: boolean
}

export interface Progress {
  id?: string
  message: string
  bytes: number
  total: number | null
}

export const call = <T = void>(command: string, args?: Record<string, unknown>) => invoke<T>(command, args)

export const pickFolder = async (title: string): Promise<string | null> => open({ directory: true, title })

export const pickFile = async (title: string, name: string, extensions: string[]): Promise<string | null> =>
  open({ title, filters: [{ name, extensions }] })

export const pickFiles = async (title: string, name: string, extensions: string[]): Promise<string[] | null> =>
  open({ title, multiple: true, filters: [{ name, extensions }] })
