// Packs a release: node scripts/package.mjs <engine's target folder> <launcher exe> <owner/name>
// Writes release-out/TENSOR-<version>.zip and tensor.json, which the launcher reads for its updates.
// TENSOR_SIGN_KEY: the private key (PEM) of the pair whose public half is in launcher/src-tauri/src/updates.rs.
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { execFileSync } from 'node:child_process'

const root = path.join(import.meta.dirname, '..')
const [target, launcher, repository] = process.argv.slice(2)
if (!/^[\w.-]+\/[\w.-]+$/.test(repository ?? '')) throw new Error('usage: package.mjs <target folder> <launcher exe> <owner/name>')
const read = file => fs.readFileSync(path.join(root, file), 'utf8')
const version = JSON.parse(read('launcher/package.json')).version
const updates = read('launcher/src-tauri/src/updates.rs')

const key = crypto.createPrivateKey(process.env.TENSOR_SIGN_KEY ?? '')
const half = crypto.createPublicKey(key).export({ type: 'spki', format: 'der' }).subarray(-32).toString('hex')
if (!updates.includes(half)) throw new Error('TENSOR_SIGN_KEY is not the other half of the key in updates.rs')
if (!fs.readFileSync(launcher).includes(repository)) throw new Error('the launcher was built without TENSOR_UPDATE_REPO')
const engine = path.join(target, 'x86_64-pc-windows-msvc/release/tensor.exe')
if (!fs.readFileSync(engine).includes(`TENSOR-${version}`)) throw new Error(`the engine is not ${version}`)

const out = path.join(root, 'release-out'), staged = path.join(out, 'staged'), home = path.join(staged, 'TENSOR Engine')
fs.rmSync(out, { recursive: true, force: true })
fs.mkdirSync(path.join(home, 'shader-replace'), { recursive: true })
fs.copyFileSync(launcher, path.join(staged, 'TENSOR Launcher.exe'))
fs.copyFileSync(engine, path.join(home, 'tensor.exe'))
// 1.8.0 takes no update without the engine's old name, and starts that file until it is itself replaced.
fs.copyFileSync(engine, path.join(home, 'aura.exe'))
fs.copyFileSync(path.join(root, 'LICENSE'), path.join(home, 'LICENSE.txt'))
fs.copyFileSync(path.join(root, 'NOTICE.txt'), path.join(home, 'NOTICE.txt'))
fs.copyFileSync(path.join(root, 'README_RU.txt'), path.join(staged, 'README_RU.txt'))

// The engine never loads the programs on its list of retired ones.
const list = /const RETIRED:\s*&\[&str\]\s*=\s*&\[(.*?)\];/s.exec(read('crates/larp-gpu/src/shader_replace.rs'))
if (!list) throw new Error('no list of retired shaders in shader_replace.rs')
const retired = new Set([...list[1].matchAll(/"([0-9a-f]{16}\.\w+)"/g)].map(m => m[1]))
const shaders = path.join(root, 'target/shader-replace')
let count = 0
for (const file of fs.readdirSync(shaders)) {
  if (!/^([0-9a-f]{16}-)?[0-9a-f]{16}\.(compute|pixel|vertex|mesh)\.(dxil|views|interface)$/.test(file) || retired.has(file.replace(/\.\w+$/, ''))) continue
  fs.copyFileSync(path.join(shaders, file), path.join(home, 'shader-replace', file))
  count++
}
if (count < 200) throw new Error(`only ${count} shaders`)
// Last: the launcher takes an engine only once this file is there.
fs.writeFileSync(path.join(home, 'TENSOR.txt'), version)

const name = `TENSOR-${version}.zip`, zip = path.join(out, name)
execFileSync('C:/Windows/System32/tar.exe', ['-a', '-cf', zip, '-C', staged, ...fs.readdirSync(staged)], { stdio: 'inherit' })
const sha256 = crypto.createHash('sha256').update(fs.readFileSync(zip)).digest('hex')
const url = `https://github.com/${repository}/releases/download/v${version}/${name}`
const signature = crypto.sign(null, Buffer.from(`TENSOR-WIN64\n${version}\n${url}\n${sha256}`), key).toString('hex')
fs.writeFileSync(path.join(out, 'tensor.json'), JSON.stringify({ version, url, sha256, signature }, null, 2))
fs.rmSync(staged, { recursive: true })
console.log(`${name}: ${count} shaders, ${(fs.statSync(zip).size / 1e6).toFixed(1)} MB, ${sha256}`)
