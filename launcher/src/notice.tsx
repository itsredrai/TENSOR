import { TrophyIcon } from './trophy-icons'

export interface Notice {
  title: string
  label: string
  tier: string
}

declare global {
  interface Window {
    /** Set in the small window over the game (`trophies.rs`). */
    __NOTICE__?: Notice
  }
}

export function NoticeWindow({ title, label, tier }: Notice) {
  return (
    <div className="notice flex h-full items-end justify-end gap-4 pr-10 pb-8 text-right">
      <div className="animate-in min-w-0">
        <div className="truncate text-xl font-semibold tracking-tight">{title}</div>
        <div className="text-[14px]">{label}</div>
      </div>
      <TrophyIcon name={title} tier={tier} got className="animate-in size-13 shrink-0" />
    </div>
  )
}

/** Two rising notes of our own: the console's sound is not ours to use. */
export function chime() {
  const audio = new AudioContext()
  const out = audio.createGain()
  out.gain.value = 0.16
  out.connect(audio.destination)
  for (const [at, pitch] of [[0, 587.33], [0.13, 880], [0.13, 1318.5]]) {
    const note = audio.createOscillator()
    const level = audio.createGain()
    const start = audio.currentTime + at
    note.type = 'sine'
    note.frequency.value = pitch
    level.gain.setValueAtTime(0, start)
    level.gain.linearRampToValueAtTime(1, start + 0.012)
    level.gain.exponentialRampToValueAtTime(0.001, start + 1.1)
    note.connect(level).connect(out)
    note.start(start)
    note.stop(start + 1.2)
  }
  setTimeout(() => void audio.close(), 2000)
}
