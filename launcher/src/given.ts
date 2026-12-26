import { useState } from 'react'
import { toast } from 'sonner'
import type { LaunchOptions, Values } from './api'
import { tr } from './i18n'
import { validValues, type Profile } from './profiles'
import { useApp } from './store'

const BEFORE = 'tensor-before-profile'
interface Before {
  values: Values
  launch: Partial<LaunchOptions>
}
type Option = keyof LaunchOptions

/** Puts a profile in place of the player's settings and brings those back. */
export function useProfile() {
  const { boot, config, values, setValues, setLaunch, softwareRt } = useApp()
  const [before, setBefore] = useState<Before | null>(() => JSON.parse(localStorage.getItem(BEFORE) ?? 'null'))
  /** The ray mode the game runs with (`ray_mode` in src-tauri/src/process.rs). */
  const rays = (mode: unknown) => (softwareRt && mode !== 'full' ? 'safe' : mode)

  /** What of a profile is not so yet: the game's settings and the options of the start, by their keys. */
  const changes = (profile: Profile) => ({
    values: Object.entries(validValues(profile, boot.definitions)).flatMap(([key, value]) => ((values[key] ?? 'default') === value ? [] : [key])),
    launch: (Object.keys(profile.launch) as Option[]).filter(key =>
      key === 'rayTracing' ? rays(config.launch.rayTracing) !== rays(profile.launch.rayTracing) : config.launch[key] !== profile.launch[key]),
  })
  const active = (profile: Profile) => {
    const { values, launch } = changes(profile)
    return values.length + launch.length === 0
  }

  const apply = async (profile: Profile) => {
    const next = validValues(profile, boot.definitions)
    // Going from one profile to another keeps the way back to the player's own settings.
    const saved: Before = {
      values: { ...Object.fromEntries(Object.keys(next).map(key => [key, values[key] ?? 'default'])), ...(before?.values ?? {}) },
      launch: { ...Object.fromEntries(Object.keys(profile.launch).map(key => [key, config.launch[key as Option]])), ...(before?.launch ?? {}) },
    }
    if (!(await setValues(next))) return
    setLaunch(profile.launch)
    localStorage.setItem(BEFORE, JSON.stringify(saved))
    setBefore(saved)
    toast(tr(`${profile.name} is on`, `Включено: ${profile.name}`))
  }
  const undo = async () => {
    if (!before || !(await setValues(before.values))) return
    setLaunch(before.launch)
    localStorage.removeItem(BEFORE)
    setBefore(null)
    toast(tr('Your settings are back', 'Ваши настройки возвращены'))
  }
  return { before, changes, active, apply, undo }
}
