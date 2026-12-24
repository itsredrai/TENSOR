import { ExternalLink } from 'lucide-react'
import { call, pickFile, pickFolder, type Language, type Paths } from '../api'
import { tr } from '../i18n'
import { fail, useApp } from '../store'
import { Button, Page, Row, Section, Segmented } from '../ui'
import { useGameFolder } from './home'

export function General() {
  const { boot, config, setConfig, setPaths, hardware, busy } = useApp()
  const chooseGame = useGameFolder()

  const folder = (key: 'dataDir' | 'cacheDir' | 'shaderReplace', title: string) => () =>
    void pickFolder(title).then(path => (path ? setPaths({ [key]: path }) : null)).catch(fail)
  const path = (key: keyof Paths, title: string, hint: string, choose: () => void, optional = false) => (
    <Row
      title={title}
      hint={<span className="block truncate select-text" title={config.paths[key]}>{config.paths[key] || hint}</span>}
      onReset={optional && config.paths[key] && !busy ? () => void setPaths({ [key]: '' }) : undefined}
    >
      <Button variant="outline" size="sm" disabled={busy} onClick={choose}>
        {tr('Change', 'Изменить')}
      </Button>
    </Row>
  )
  const link = (name: string, label: string) => (
    <Button variant="outline" size="sm" onClick={() => void call('open_link', { name }).catch(fail)}>
      {label}
      <ExternalLink />
    </Button>
  )

  return (
    <Page title={tr('Launcher', 'Лаунчер')}>
      <Section title={tr('General', 'Общее')}>
        <Row title={tr('Launcher language', 'Язык лаунчера')}>
          <Segmented
            label={tr('Language', 'Язык')}
            value={config.language}
            onChange={language => void setConfig({ language: language as Language })}
            options={[['auto', tr('As in Windows', 'Как в Windows')], ['ru', 'Русский'], ['en', 'English']]}
          />
        </Row>
      </Section>
      <Section title={tr('Folders', 'Папки')}>
        {path('gameDir', tr('Game', 'Игра'), tr('Not chosen', 'Не выбрана'), chooseGame)}
        {path('dataDir', tr('Saves and settings', 'Сохранения и настройки'), '', folder('dataDir', tr('Saves and settings', 'Сохранения и настройки')))}
        {path('cacheDir', tr('Shader cache', 'Кэш шейдеров'), '', folder('cacheDir', tr('Shader cache', 'Кэш шейдеров')))}
        {path(
          'bindings',
          tr('Key bindings file', 'Файл управления'),
          tr('bindings.ini in the game folder', 'bindings.ini в папке игры'),
          () => void pickFile('bindings.ini', 'INI', ['ini']).then(file => (file ? setPaths({ bindings: file }) : null)).catch(fail),
          true,
        )}
        {path('shaderReplace', tr('Replacement shaders', 'Замена шейдеров'), tr('The ones that come with the engine', 'Те, что идут с движком'), folder('shaderReplace', tr('Replacement shaders', 'Замена шейдеров')), true)}
      </Section>
      <Section title={tr('About', 'О программе')}>
        <Row
          title={`TENSOR Launcher ${boot.appVersion}`}
          hint={tr(
            'Free software under GPL-3.0. The TENSOR engine and launcher grew out of AURA, which grew out of VODKA and larp. Not affiliated with Rockstar Games, Take-Two or Microsoft.',
            'Свободная программа по лицензии GPL-3.0. Движок и лаунчер TENSOR выросли из AURA, а она из VODKA и larp. Не связана с Rockstar Games, Take-Two и Microsoft.',
          )}
        >
          {link('aura', 'AURA')}
          {link('vodka', 'VODKA')}
        </Row>
        {hardware && (
          <Row
            title={hardware.gpu ?? tr('Graphics card not found', 'Видеокарта не найдена')}
            hint={tr(
              `${((hardware.vramBytes ?? 0) / 1073741824).toFixed(0)} GB of video memory, ${hardware.logicalCores} CPU threads, ${hardware.os.split(' ·')[0]}`,
              `${((hardware.vramBytes ?? 0) / 1073741824).toFixed(0)} ГБ видеопамяти, ${hardware.logicalCores} потоков процессора, ${hardware.os.split(' ·')[0]}`,
            )}
          />
        )}
      </Section>
    </Page>
  )
}
