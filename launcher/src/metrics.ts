type Batch = { us: number[], generated: number, fg: boolean, used: number, budget: number, seconds: number }
let rows: Batch[] = []
type Stall = { ms: number, gpu: number, pipeline: number, prep: number }
let longest: Stall | null = null
export const lastStall = () => longest

function recordStall(text: string) {
  const fields = new Map(Array.from(text.matchAll(/(dt_ms|gpu_wait_ms|pso_wait_ms|prep_ms|draws)=([0-9.]+)/g),
    m => [m[1], Number(m[2])] as const))
  const ms = fields.get('dt_ms') ?? 0
  if (ms < 100 || ms <= (longest?.ms ?? 0) || (fields.get('draws') ?? 0) < 1000) return
  longest = { ms, gpu: fields.get('gpu_wait_ms') ?? 0, pipeline: fields.get('pso_wait_ms') ?? 0, prep: fields.get('prep_ms') ?? 0 }
  rows = [...rows]
  changed()
}
const listeners = new Set<() => void>()
export function subscribeBench(listener: () => void) {
  listeners.add(listener)
  return () => { listeners.delete(listener) }
}
export const getBatches = () => rows
const changed = () => listeners.forEach(fn => fn())
export function resetBench() { rows = []; longest = null; changed() }
export function ingestBench(text: string) {
  if (text.includes('hitch: frame interval exceeded threshold')) return recordStall(text)
  if (!text.includes('TENSOR_BENCH ')) return
  const m = /TENSOR_BENCH fg=(true|false) generated=(\d+) used=(\d+) budget=(\d+) us=\[([\d, ]+)\]/.exec(text)
  if (!m) return
  const us = m[5].split(',').map(Number)
  if (!us.length || us.some(t => !Number.isSafeInteger(t) || t <= 0)) return
  const seconds = us.reduce((a,b) => a+b,0)/1e6
  rows = [...rows,{ us, seconds, generated:+m[2], fg:m[1]==='true', used:+m[3], budget:+m[4] }]
  let sum = rows.reduce((a,r) => a+r.seconds,0)
  while (rows.length > 1 && sum-rows[0].seconds >= 60) sum -= rows.shift()!.seconds
  changed()
}
export function benchmark() {
  if (!rows.length) return null
  const us = rows.flatMap(r=>r.us).sort((a,b)=>b-a)
  const seconds = rows.reduce((s,r)=>s+r.seconds,0)
  const tail = us.slice(0,Math.ceil(us.length/100))
  const last = rows[rows.length-1]
  return { seconds, frames:us.length, fps:us.length/seconds,
    generated: rows.some(r=>r.fg) ? rows.reduce((s,r)=>s+r.generated,0)/seconds : null,
    low:us.length>=100 ? 1e6*tail.length/tail.reduce((s,n)=>s+n,0) : null,
    hitches: us.filter(t=>t>=100000).length, worst:us[0]/1000,
    used:last.used, budget:last.budget, series:rows.map(r=>r.us.length/r.seconds) }
}
