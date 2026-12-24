export type Tier = 'platinum' | 'gold' | 'silver' | 'bronze'

export interface Trophy {
  /** Xbox achievement number, independent of display order. */
  id: number
  name: string
  tier: Tier
  secret: boolean
  /** How to get it, in English and Russian. */
  how: [string, string]
}

/** The game's 55 trophies at its release. Names stay as the game has them. */
export const TROPHIES: Trophy[] = [
  { id: 55, name: "Vice Got a Price!", tier: 'platinum', secret: false, how: ["Unlock every other trophy.", "Получить все остальные трофеи."] },
  { id: 1, name: "Just Like Paradise", tier: 'bronze', secret: true, how: ["Complete Gone Fishing.", "Пройти миссию «Gone Fishing»."] },
  { id: 2, name: "Paradise Lost", tier: 'bronze', secret: true, how: ["Complete Chapter 1.", "Пройти первую главу."] },
  { id: 3, name: "Ts Ass Drug Money", tier: 'bronze', secret: true, how: ["Complete Chapter 2.", "Пройти вторую главу."] },
  { id: 4, name: "Vice City, Baby!", tier: 'bronze', secret: true, how: ["Complete Chapter 3.", "Пройти третью главу."] },
  { id: 5, name: "Top Of The World, Ma", tier: 'bronze', secret: true, how: ["Complete Chapter 4.", "Пройти четвёртую главу."] },
  { id: 6, name: "You Gotta Know When to Get Off", tier: 'gold', secret: true, how: ["Complete the final mission.", "Пройти последнюю миссию."] },
  { id: 7, name: "Trust", tier: 'bronze', secret: true, how: ["Complete Breakfast Run.", "Пройти миссию «Breakfast Run»."] },
  { id: 8, name: "Break the Bank", tier: 'bronze', secret: true, how: ["Complete The Cartel Heist.", "Пройти миссию «The Cartel Heist»."] },
  { id: 9, name: "Family Matters", tier: 'bronze', secret: true, how: ["Complete Child's Play.", "Пройти миссию «Child's Play»."] },
  { id: 10, name: "DWNFALL", tier: 'bronze', secret: true, how: ["Complete Headliners.", "Пройти миссию «Headliners»."] },
  { id: 11, name: "Hi-Jacked", tier: 'bronze', secret: true, how: ["Complete VCIA Takedown.", "Пройти миссию «VCIA Takedown»."] },
  { id: 12, name: "Snow Storm", tier: 'bronze', secret: true, how: ["Complete Operation Savage Glory.", "Пройти миссию «Operation Savage Glory»."] },
  { id: 21, name: "Road to Rehabilitation", tier: 'bronze', secret: true, how: ["Complete the final mission for Andy.", "Пройти последнее задание Энди."] },
  { id: 22, name: "This Was No Boat Accident", tier: 'bronze', secret: true, how: ["Complete the final mission for Kenton.", "Пройти последнее задание Кентона."] },
  { id: 23, name: "The Lone Rider", tier: 'bronze', secret: true, how: ["Complete the final mission for Billy.", "Пройти последнее задание Билли."] },
  { id: 24, name: "Strangers & Freaks", tier: 'silver', secret: false, how: ["Complete 8 mission strands for strangers across Leonida.", "Пройти 8 цепочек заданий незнакомцев."] },
  { id: 25, name: "Supply & Demand", tier: 'bronze', secret: true, how: ["Complete the final mission for Randy.", "Пройти последнее задание Рэнди."] },
  { id: 26, name: "Spin On This!", tier: 'bronze', secret: true, how: ["Complete the final mission for Tyrone.", "Пройти последнее задание Тайрона."] },
  { id: 28, name: "Fair Game", tier: 'bronze', secret: true, how: ["Hunt a unique animal for Bret.", "Добыть уникального зверя для Брета."] },
  { id: 13, name: "A Long Road", tier: 'gold', secret: false, how: ["Attain 100% completion.", "Пройти игру на 100%."] },
  { id: 14, name: "Cunning Stunts", tier: 'silver', secret: false, how: ["Complete 250 stunts.", "Выполнить 250 трюков."] },
  { id: 15, name: "Master of None", tier: 'bronze', secret: false, how: ["Try each type of activity once.", "Попробовать каждый вид развлечений."] },
  { id: 16, name: "The Shootist", tier: 'silver', secret: false, how: ["Earn a gold medal in all Shooting Range challenges.", "Взять золото во всех испытаниях в тирах."] },
  { id: 17, name: "Top Fun", tier: 'bronze', secret: false, how: ["Win a Top Fun drone race at every location.", "Выиграть гонку дронов Top Fun в каждом месте."] },
  { id: 18, name: "Earn Cash, Not Kudos", tier: 'bronze', secret: false, how: ["Win 20 different races.", "Выиграть 20 разных гонок."] },
  { id: 19, name: "Baited My Tackle", tier: 'bronze', secret: false, how: ["Beat Cal in a fishing challenge.", "Обойти Кэла в рыбалке."] },
  { id: 20, name: "Stick Fiddler", tier: 'bronze', secret: false, how: ["Complete an arcade game.", "Пройти любую аркадную игру."] },
  { id: 27, name: "Positive Mental Attitude", tier: 'bronze', secret: false, how: ["Meditate at every spot across Leonida.", "Помедитировать во всех местах Леониды."] },
  { id: 29, name: "Don't Touch My Deck", tier: 'silver', secret: false, how: ["Complete 3 Collectible Card sets.", "Собрать 3 набора карточек."] },
  { id: 30, name: "You WAiNKer!", tier: 'silver', secret: false, how: ["WAiNK It at 100 locations.", "Отсканировать WAiNK 100 мест."] },
  { id: 31, name: "One Last Thing", tier: 'bronze', secret: false, how: ["Complete 50 Challenges.", "Выполнить 50 испытаний."] },
  { id: 32, name: "Hot Together", tier: 'bronze', secret: false, how: ["Lose a 4-star Wanted Level with your partner.", "Уйти вдвоём от розыска в 4 звезды."] },
  { id: 33, name: "Retail Therapy", tier: 'bronze', secret: false, how: ["Rob 3 shops back-to-back with your partner without losing your Wanted Level.", "Ограбить вдвоём 3 магазина подряд, не сбрасывая розыск."] },
  { id: 34, name: "Whip It Good", tier: 'bronze', secret: false, how: ["Discover 100 vehicles.", "Найти 100 видов транспорта."] },
  { id: 35, name: "Gunslinger", tier: 'bronze', secret: false, how: ["Take down 5 enemies in a single use of Combat Focus.", "Убрать 5 врагов за одно применение Combat Focus."] },
  { id: 36, name: "Catch Me If You Can", tier: 'bronze', secret: true, how: ["Make an unscheduled departure at VCIA.", "Устроить незапланированный вылет из аэропорта."] },
  { id: 37, name: "Challenging Tank", tier: 'bronze', secret: true, how: ["Kinda hot in these Rhinos.", "Покататься на танке Rhino."] },
  { id: 38, name: "Sneakthief", tier: 'bronze', secret: false, how: ["Rob a jewelry store without being detected.", "Ограбить ювелирный незамеченным."] },
  { id: 39, name: "Maximum Withdrawal", tier: 'silver', secret: false, how: ["Rob 5 Bank Vaults and escape.", "Ограбить 5 банковских хранилищ и уйти."] },
  { id: 40, name: "A Classic Blitz Play", tier: 'bronze', secret: false, how: ["Rob an Armored Truck and escape.", "Ограбить инкассаторов и уйти."] },
  { id: 41, name: "The Goodtime State", tier: 'bronze', secret: false, how: ["Explore all of Leonida.", "Открыть всю карту Леониды."] },
  { id: 42, name: "Pest Control", tier: 'bronze', secret: false, how: ["Rob an Illegal Operation belonging to each gang.", "Ограбить точку каждой банды."] },
  { id: 51, name: "Dime on the Dollar", tier: 'bronze', secret: false, how: ["Earn $250,000 laundering Marked Bills.", "Заработать $250 000 на отмывании меченых купюр."] },
  { id: 52, name: "Treat Yo Self", tier: 'bronze', secret: false, how: ["Spend $100,000 across all shops.", "Потратить в магазинах $100 000."] },
  { id: 53, name: "Little Boxes", tier: 'bronze', secret: false, how: ["Purchase all garage properties.", "Купить все гаражи."] },
  { id: 54, name: "On the Spot", tier: 'bronze', secret: false, how: ["Register 10 vehicles to the Scooter Bros app.", "Оформить 10 машин в приложении Scooter Bros."] },
  { id: 43, name: "In The Beginning…", tier: 'bronze', secret: true, how: ["Enjoy a cocktail with a view on Ocean Beach.", "Выпить коктейль с видом на Ocean Beach."] },
  { id: 44, name: "Capital Offense", tier: 'bronze', secret: true, how: ["Smash your way out of a vehicle showroom in classic style.", "Выехать из автосалона через витрину."] },
  { id: 45, name: "Let's Go Bowling", tier: 'bronze', secret: true, how: ["Follow through at the Kolt & Associates' bowling alley.", "Довести дело до конца в боулинге Kolt & Associates."] },
  { id: 46, name: "Personal Best", tier: 'bronze', secret: true, how: ["A partnership with mass appeal.", "Накачать обоих героев до предела."] },
  { id: 47, name: "Actions Speak Louder", tier: 'bronze', secret: true, how: ["Choices made, for better or worse.", "Сделать много выборов, хороших и плохих."] },
  { id: 48, name: "Bad Luck, I Guess", tier: 'bronze', secret: true, how: ["Second time's the charm.", "Справиться со второй попытки."] },
  { id: 49, name: "The Truth Is Out There", tier: 'bronze', secret: true, how: ["What the hell just happened?", "Увидеть необъяснимое."] },
  { id: 50, name: "Ten Pin", tier: 'bronze', secret: true, how: ["Bowl 'em over with a melee drive-by.", "Сбить прохожих битой на ходу."] },
]

// Xbox list order: https://www.trueachievements.com/game/grand-theft-auto-vi/achievements
export const trophyById = new Map(TROPHIES.map(t => [t.id, t]))
