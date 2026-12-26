import ru from './ru'
import type { Language } from './api'

/** Messages of the launcher's own Rust modules, beside the generated table in `ru.ts`. */
const extra: Record<string, string> = {
  'The game is running: change this in its F10 menu, or close the game first.':
    'Игра запущена: поменяйте это в её меню F10 или сначала закройте игру.',
  'Close the game first': 'Сначала закройте игру',
  'Updates are not connected yet': 'Обновления ещё не подключены: не задан адрес на GitHub',
  'Checking for updates': 'Не удалось проверить обновления',
  'Downloading the update': 'Не удалось скачать обновление',
  'Opening the update': 'Не удалось открыть обновление',
  'Update in progress': 'Обновление уже идёт',
  'Invalid launcher checksum': 'Обновление скачалось с ошибкой. Попробуйте ещё раз.',
  'Invalid TENSOR update signature': 'У обновления чужая подпись, оно не установлено',
  'The update is incomplete': 'В обновлении не хватает файлов, оно не установлено',
  'Close the other TENSOR window first': 'Сначала закройте второе окно TENSOR',
  'An installation is already in progress': 'Установка уже идёт',
  'Unknown engine version': 'Неизвестная версия движка',
  'The AURA engine is no longer where it was. Select aura.exe again.': 'Движка AURA нет на прежнем месте. Выберите aura.exe заново.',
  'The TENSOR engine is missing. Put its folder "TENSOR Engine" beside the launcher.': 'Движок TENSOR не найден. Положите папку «TENSOR Engine» рядом с лаунчером.',
  'Select the AURA engine first: TENSOR takes its libraries from there': 'Сначала подключите движок AURA: TENSOR берёт из него библиотеки',
  'Select the engine: tensor.exe or aura.exe': 'Выберите движок: tensor.exe или aura.exe',
  'That is a launcher, not the engine. Select tensor.exe instead.': 'Это лаунчер, а не движок. Выберите tensor.exe.',
  'OptiScaler is not installed': 'OptiScaler не установлен',
  'Downloading OptiScaler': 'Не удалось скачать OptiScaler',
  'This is not the expected OptiScaler archive (SHA-256 mismatch)':
    'Это не тот архив OptiScaler: контрольная сумма не совпала',
  'The OptiScaler install record is damaged': 'Запись об установке OptiScaler повреждена',
  'DLSS frame generation is on in OptiScaler. This card cannot do it: expect 1 to 2 FPS.':
    'В OptiScaler включена генерация кадров DLSS. Эта карта её не умеет: будет 1–2 FPS.',
  'Writing to the engine folder': 'Нет доступа на запись в папку движка',
  'Checking GitHub for the engine': 'Не удалось связаться с GitHub',
  'No engine release for this graphics card': 'Нет сборки движка для этой видеокарты',
  'Downloading the engine': 'Не удалось скачать движок',
  'The engine download is damaged (SHA-256 mismatch)': 'Файл движка повреждён: контрольная сумма не совпала',
  'There are no saves to back up yet': 'Сохранений пока нет',
  'A backup was made just now': 'Копия только что сделана',
  'This backup no longer exists': 'Этой копии больше нет',
  'A save in this backup is damaged or of another version of the game. Nothing was changed.': 'Сохранение в этой копии повреждено или от другой версии игры. Ничего не изменилось.',
  'Windows did not say which programs are running, so the saves were not touched. Try again.': 'Windows не сообщила, какие программы запущены, поэтому сохранения не тронуты. Попробуйте ещё раз.',
  'The last swap of the saves was cut short. Those from before it are back.': 'Прошлая замена сохранений оборвалась. Прежние сохранения снова на месте.',
  'Choose .dll or .asi files': 'Выберите файлы .dll или .asi',
  Downloading: 'Загрузка',
  Installing: 'Установка',
}

let language: 'en' | 'ru' = 'en'

export function setLanguage(choice: Language, system: string | null): void {
  const wanted = choice === 'auto' ? (system ?? navigator.language) : choice
  language = wanted.toLowerCase().startsWith('ru') ? 'ru' : 'en'
  document.documentElement.lang = language
}

export const getLanguage = () => language

/** A text of this interface, in both its languages. */
export const tr = (en: string, russian: string) => (language === 'ru' ? russian : en)

/** A text that comes from the engine or the Rust side, looked up by its English. */
export function t(source: string, ...args: (string | number)[]): string {
  const table = ru as Record<string, string>
  const text = language === 'ru' ? (extra[source] ?? table[source] ?? source) : source
  return args.length ? text.replace(/\{(\d+)\}/g, (key, i) => String(args[Number(i)] ?? key)) : text
}

export const locale = () => (language === 'ru' ? 'ru-RU' : 'en-GB')

export function plural(n: number, en: [string, string], russian: [string, string, string]): string {
  if (language === 'en') return `${n} ${n === 1 ? en[0] : en[1]}`
  const form = { one: 0, few: 1 }[new Intl.PluralRules('ru').select(n) as 'one' | 'few'] ?? 2
  return `${n} ${russian[form]}`
}
