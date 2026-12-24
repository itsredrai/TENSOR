import {
  Crown, Fish, Palmtree, Banknote, Sunset, Mountain, Flag, Coffee, Landmark, Users, MicVocal, Helicopter,
  Snowflake, HeartPulse, Anchor, Motorbike, Drama, Scale, FerrisWheel, Rabbit, Signpost, Flame, Dices, Target,
  Drone, CircleDollarSign, FishingRod, Joystick, Brain, PlayingCardsFan, QrCode, ListChecks, Siren, Store,
  Car, Crosshair, PlaneTakeoff, Gem, Vault, Truck, Map as MapIcon, Rat, WashingMachine, ShoppingBag, Warehouse,
  Smartphone, Martini, CarFront, Bowling, Dumbbell, Split, Spade, Orbit, Hammer, createLucideIcon, Lock,
  Trophy as Cup, type LucideIcon,
} from 'lucide-react'

/** Lucide has no tank; drawn on its grid, with its line. */
const Tank = createLucideIcon('tank', [
  ['path', { d: 'M4 14h16a2.5 2.5 0 0 1 0 5H4a2.5 2.5 0 0 1 0-5Z', key: 'track' }],
  ['path', { d: 'M6 14v-2h11v2', key: 'hull' }],
  ['path', { d: 'M8 12V8h6l1 4', key: 'turret' }],
  ['path', { d: 'M14.5 10H22', key: 'gun' }],
  ['path', { d: 'M7 16.5h.01M12 16.5h.01M17 16.5h.01', key: 'wheels' }],
])

/** Our own picture for each trophy: what it is given for, in one sign. */
const PICTURES: Record<string, LucideIcon> = {
  'Vice Got a Price!': Crown,
  'Just Like Paradise': Fish,
  'Paradise Lost': Palmtree,
  'Ts Ass Drug Money': Banknote,
  'Vice City, Baby!': Sunset,
  'Top Of The World, Ma': Mountain,
  'You Gotta Know When to Get Off': Flag,
  Trust: Coffee,
  'Break the Bank': Landmark,
  'Family Matters': Users,
  DWNFALL: MicVocal,
  'Hi-Jacked': Helicopter,
  'Snow Storm': Snowflake,
  'Road to Rehabilitation': HeartPulse,
  'This Was No Boat Accident': Anchor,
  'The Lone Rider': Motorbike,
  'Strangers & Freaks': Drama,
  'Supply & Demand': Scale,
  'Spin On This!': FerrisWheel,
  'Fair Game': Rabbit,
  'A Long Road': Signpost,
  'Cunning Stunts': Flame,
  'Master of None': Dices,
  'The Shootist': Target,
  'Top Fun': Drone,
  'Earn Cash, Not Kudos': CircleDollarSign,
  'Baited My Tackle': FishingRod,
  'Stick Fiddler': Joystick,
  'Positive Mental Attitude': Brain,
  "Don't Touch My Deck": PlayingCardsFan,
  'You WAiNKer!': QrCode,
  'One Last Thing': ListChecks,
  'Hot Together': Siren,
  'Retail Therapy': Store,
  'Whip It Good': Car,
  Gunslinger: Crosshair,
  'Catch Me If You Can': PlaneTakeoff,
  'Challenging Tank': Tank,
  Sneakthief: Gem,
  'Maximum Withdrawal': Vault,
  'A Classic Blitz Play': Truck,
  'The Goodtime State': MapIcon,
  'Pest Control': Rat,
  'Dime on the Dollar': WashingMachine,
  'Treat Yo Self': ShoppingBag,
  'Little Boxes': Warehouse,
  'On the Spot': Smartphone,
  'In The Beginning…': Martini,
  'Capital Offense': CarFront,
  "Let's Go Bowling": Bowling,
  'Personal Best': Dumbbell,
  'Actions Speak Louder': Split,
  'Bad Luck, I Guess': Spade,
  'The Truth Is Out There': Orbit,
  'Ten Pin': Hammer,
}

/** The metal a trophy is struck from: the only colours in the launcher. */
const METAL: Record<string, string> = {
  platinum: 'metal-platinum',
  gold: 'metal-gold',
  silver: 'metal-silver',
  bronze: 'metal-bronze',
}

interface Props {
  /** The trophy's name. One the game has only numbered gets the cup. */
  name: string
  tier: string
  got: boolean
  hidden?: boolean
  className?: string
}

/** A struck plate once earned, an empty place for one before that. */
export function TrophyIcon({ name, tier, got, hidden = false, className = 'size-12' }: Props) {
  const Picture = hidden ? Lock : (PICTURES[name] ?? Cup)
  return (
    <span
      aria-hidden
      className={`flex shrink-0 items-center justify-center rounded-[10px] ${got ? `metal ${METAL[tier] ?? METAL.silver}` : 'border bg-raised text-faint'} ${className}`}
    >
      <Picture className="size-1/2" strokeWidth={got ? 2 : 1.5} />
    </span>
  )
}

/** The cup of a kind of trophy, for the counts. */
export function TierCup({ tier }: { tier: string }) {
  return (
    <span aria-hidden className={`metal ${METAL[tier]} flex size-7 shrink-0 items-center justify-center rounded-md`}>
      <Cup className="size-4" />
    </span>
  )
}
