import { useSyncExternalStore } from 'react'
import { benchmark, lastStall, resetBench, subscribeBench, getBatches } from './metrics'
import { tr } from './i18n'
import { Section, Button } from './ui'

export function Benchmark() {
  useSyncExternalStore(subscribeBench, getBatches)
  const b = benchmark()
  const stall = lastStall()
  const fmt = (v:number|null) => v == null ? '—' : v.toFixed(1)
  return <Section title={tr('Benchmark · last minute','Бенчмарк · последняя минута')}
    action={<Button variant="outline" size="sm" onClick={resetBench}>{tr('Restart','Начать заново')}</Button>}
    hint={tr('Automatic in TENSOR. Compare the same route. External frame generation may be invisible.', 'Автоматически в TENSOR. Сравнивайте один маршрут. Внешняя генерация кадров может не определяться.')}>
    {stall && <p className="mt-3 text-sm tabular-nums">
      {tr('Longest gameplay stall since reset', 'Самый длинный игровой кадр с начала замера')} · {fmt(stall.ms)} ms
      {' · '}{tr('GPU wait', 'Ожидание GPU')} {fmt(stall.gpu)} ms
      {' · '}{tr('Preparation', 'Подготовка')} {fmt(stall.prep)} ms
      {' · '}{tr('Pipeline wait', 'Ожидание конвейера')} {fmt(stall.pipeline)} ms
    </p>}
    {!b ? <p className="py-5 text-muted">{tr('Waiting for gameplay data from the updated engine…','Ждём кадры из игры с обновлённым движком…')}</p> :
    <div className="space-y-4 py-4">
      <div className="grid grid-cols-4 gap-4 tabular-nums">
        {[[tr('Base FPS','Базовый FPS'),fmt(b.fps)],[tr('Generated / s','Сгенерировано / с'),fmt(b.generated)],['1% Low',fmt(b.low)],['VRAM · MiB',b.budget ? b.used+' / '+b.budget : '—']].map(([label,v])=>
          <div key={label}><div className="text-sm text-muted">{label}</div><strong className="text-xl">{v}</strong></div>)}
      </div>
      <div className="flex h-14 items-end gap-1">{b.series.map((v,i)=><div key={i} title={fmt(v)+' FPS'} className="flex-1 rounded-sm bg-current opacity-60" style={{height:Math.max(2,100*v/Math.max(30,...b.series))+'%'}} />)}</div>
      <p>{fmt(b.seconds)} s · {b.frames} {tr('frames','кадров')} · ≥100 ms × {b.hitches} · {tr('Longest','Максимум')} {fmt(b.worst)} ms</p>
      <p className="text-sm text-muted">{b.budget && b.used>b.budget ? tr('VRAM budget exceeded. Reduce textures and compare without FG.','Превышен бюджет VRAM. Снизьте качество текстур и сравните без генерации кадров.') : b.fps<20 ? tr('Low base FPS. Try a lower draw distance.','Низкий базовый FPS. Уменьшите дальность прорисовки.') : b.hitches ? tr('Frame spikes detected. Repeat the route after warm-up.','Есть длинные кадры. Повторите маршрут после прогрева.') : tr('No frames over 100 ms.','Кадров дольше 100 мс нет.')}</p>
    </div>}
  </Section>
}
