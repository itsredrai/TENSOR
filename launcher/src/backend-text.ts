import { getLanguage, t } from './i18n'

// The native launcher sends these formatted status strings over IPC. Localize
// known messages for display only; the diagnostic log still receives the original.
const formattedMessages: readonly [RegExp, string][] = [
  [/^Custom, up to (\d+) GB\.$/, 'Custom, up to {0} GB.'],
  [/^Custom and small \(up to (\d+) GB\)\. Shader preparation and the game can crash with 0xC0000005 \/ 0xC0000409 when it runs out\.$/, 'Custom and small (up to {0} GB). Shader preparation and the game can crash with 0xC0000005 / 0xC0000409 when it runs out.'],
  [/^(.*)\. TENSOR is tuned and tested on NVIDIA only\.$/, '{0}. TENSOR is tuned and tested on NVIDIA only.'],
  [/^Version ([\d.]+)\. Older than ([\d.]+): update for DLSS 4 \/ Frame Generation and fewer driver resets\.$/, 'Version {0}. Older than {1}: update for DLSS 4 / Frame Generation and fewer driver resets.'],
  [/^Version ([\d.]+)\.$/, 'Version {0}.'],
  [/^Matches the recommendation for (\d+) GB: (.+)\.$/, 'Matches the recommendation for {0} GB: {1}.'],
  [/^Recommended for (\d+) GB: (.+)\.$/, 'Recommended for {0} GB: {1}.'],
  [/^Missing: (.+)\. Re-copy your game dump\.$/, 'Missing: {0}. Re-copy your game dump.'],
  [/^(.+) running: it can swap triggers and bumpers or send each button twice\. Close it while playing \(TENSOR reads Xbox, PlayStation and most pads directly\)\.$/, '{0} running: it can swap triggers and bumpers or send each button twice. Close it while playing (TENSOR reads Xbox, PlayStation and most pads directly).'],
  [/^(.+) running: its overlay can crash Frame Generation or cost frames\. Close it if you have problems\.$/, '{0} running: its overlay can crash Frame Generation or cost frames. Close it if you have problems.'],
  [/\b(\d+) GB RAM: 16 GB or more is needed; keep the pagefile System Managed and close other apps\./, '{0} GB RAM: 16 GB or more is needed; keep the pagefile System Managed and close other apps.'],
  [/\b(\d+) GB RAM\./, '{0} GB RAM.'],
  [/Only (\d+) GB free on the shader cache drive: keep at least 20 GB free\.$/, 'Only {0} GB free on the shader cache drive: keep at least 20 GB free.'],
  [/\b(\d+) GB free on the shader cache drive\.$/, '{0} GB free on the shader cache drive.'],
  [/^Fetching checksums for v([^\s]+)…$/, 'Fetching checksums for v{0}…'],
  [/^Downloading AURA v([^\s]+)…$/, 'Downloading AURA v{0}…'],
  [/^Installing AURA v([^\s]+)…$/, 'Installing AURA v{0}…'],
  [/^Updated to v([^\s]+) — restarting AURA…$/, 'Updated to v{0} — restarting AURA…'],
  [/^Verifying (.+)$/, 'Verifying {0}'],
  [/^Preparing everything the map is drawn with: (\d+) of (\d+)$/, 'Preparing everything the map is drawn with: {0} of {1}'],
  [/^Shaders for the whole map are ready: (\d+), new: (\d+)$/, 'Shaders for the whole map are ready: {0}, new: {1}'],
  // Why the preparing of shaders failed: the engine's own words, alone or as its `Error: …`.
  [/^(?:Error: )?No Direct3D 12 device could be made with this PC's graphics card, so nothing can be prepared\. Restart the PC; if it stays so, install the card's driver again\.$/, "No Direct3D 12 device could be made with this PC's graphics card, so nothing can be prepared. Restart the PC; if it stays so, install the card's driver again."],
  [/^(?:Error: )?The disk is full: (\d+) files could not be written\. The whole map takes about (\d+) GB\. Free some space and press the button again\.$/, 'The disk is full: {0} files could not be written. The whole map takes about {1} GB. Free some space and press the button again.'],
  [/^(?:Error: )?The disk is nearly full, so the rest was not prepared\. The whole map takes about (\d+) GB\. Free some space and press the button again\.$/, 'The disk is nearly full, so the rest was not prepared. The whole map takes about {0} GB. Free some space and press the button again.'],
  [/^(?:Error: )?The PC ran out of memory for (\d+) pipelines\. Close other programs and press the button again\.$/, 'The PC ran out of memory for {0} pipelines. Close other programs and press the button again.'],
  [/^(?:Error: )?The graphics card was reset or its driver was replaced, so the rest could not be prepared\. What is done is kept: press the button again\.$/, 'The graphics card was reset or its driver was replaced, so the rest could not be prepared. What is done is kept: press the button again.'],
  [/^(?:Error: )?(\d+) files could not be written\. Check the disk and press the button again\.$/, '{0} files could not be written. Check the disk and press the button again.'],
  [/^Prepare Shaders stopped on an internal TENSOR error \((0x[0-9a-f]+)\): (.+)\. Press the button again: it goes on where it stopped\.$/, 'Prepare Shaders stopped on an internal TENSOR error ({0}): {1}. Press the button again: it goes on where it stopped.'],
  // How a run ended: what of it, why, and what to do. Each part has its own Russian.
  [/^Preparing shaders: (\d+) of (\d+)$/, 'Preparing shaders: {0} of {1}'],
  [/^GPU failure \((0x[0-9A-F]{8})\)\. .+$/, 'GPU failure ({0}). Check the driver and see launcher.log for details.'],
  [/^Play (?:ended|stopped)\b/, 'Play stopped'],
  [/^Prepare Shaders (?:ended|stopped)\b/, 'Prepare Shaders stopped'],
  [/^NVIDIA Shader Profile (?:ended|stopped)\b/, 'NVIDIA Shader Profile stopped'],
  [/ with exit code (-?\d+) \((0x[0-9a-f]{8})\)$/, ' with exit code {0} ({1})'],
  [/ because LLVM ran out of memory \((0x[0-9A-F]{8})\)\. .+$/, ' because LLVM ran out of memory ({0}). Close heavy apps and check the Windows pagefile.'],
  [/ after a reported GPU failure \(exit (0x[0-9A-F]{8})\)\. .+$/, ' after a reported GPU failure (exit {0}). Check launcher.log for the device error.'],
  [/ on an internal TENSOR error \((0x[0-9a-f]{8})\): (.+)\. Update the engine to the latest version; .+$/, ' on an internal TENSOR error ({0}): {1}. Update the engine to the latest version; if it still happens, report it on GitHub with your logs (Console → Open Logs Folder).'],
  [/ on an illegal instruction \(0xC000001D\).+$/, ' on an illegal instruction (0xC000001D). Include your CPU model and launcher.log in the report (Console → Open Logs Folder).'],
  [/ unexpectedly \(0xC0000409\)\. .+$/, ' unexpectedly (0xC0000409). This code alone does not identify the cause. Check launcher.log for the last error (Console → Open Logs Folder).'],
  [/ on an error the game or a graphics component did not handle \(0xE06D7363\)/, ' on an error the game or a graphics component did not handle (0xE06D7363)'],
  [/: the game said "(.*)"\. /, ': the game said "{0}". '],
  [/The GPU driver reset: .+$/, 'The GPU driver reset: run Apply NVIDIA Profile in Settings -> Advanced, use Series S on 8 GB cards, and close browsers and overlays.'],
  [/D3D12 \/ Agility SDK initialization failed: .+$/, 'D3D12 / Agility SDK initialization failed: open Runtimes -> verify Direct3D 12 Agility SDK, set tensor.exe to High Performance NVIDIA GPU in Windows Graphics Settings, and close overlays (RivaTuner/MSI Afterburner).'],
  [/Windows ran out of memory: .+$/, 'Windows ran out of memory: set your pagefile to System Managed and close other heavy apps.'],
  [/It came from DLSS \/ Frame Generation: .+$/, 'It came from DLSS / Frame Generation: turn off Built-in MFG-Unlocker or Frame Generation and update your NVIDIA driver.'],
  [/Update your GPU driver, try with Frame Generation .+$/, 'Update your GPU driver, try with Frame Generation and Built-in MFG-Unlocker off, and click Play again. If it keeps happening, report it on GitHub with your logs (Console -> Open Logs Folder).'],
  [/^System managed, but only ([\d.]+) GB free on (.+?) — Windows needs ~20 GB free to grow the pagefile or the game can crash with os error 1455\.$/, "System managed, but only {0} GB free on {1} — Windows needs ~20 GB free to grow the pagefile or the game can crash with os error 1455."],
  [/^Custom and small \(up to (\d+) GB; commit limit ~(\d+) GB\)\. The game and shader compiler can crash with os error 1455 \/ 0xC0000409 when commit runs out\.$/, "Custom and small (up to {0} GB; commit limit ~{1} GB). The game and shader compiler can crash with os error 1455 / 0xC0000409 when commit runs out."],
  [/^Found (\d+) foreign file\(s\) in shader-replace \(Victory \/ ReVictory shader pack detected via \.shader-pack-version\)\. Foreign shader packs use a different layout and cause missing pipelines \/ a black 3D world\.$/, "Found {0} foreign file(s) in shader-replace (Victory / ReVictory shader pack detected via .shader-pack-version). Foreign shader packs use a different layout and cause missing pipelines / a black 3D world."],
  [/^Found (\d+) unrecognized file\(s\) in shader-replace \((\d+) foreign \.dxil\)\. Mixing shader packs from other forks \(Victory, LarpCity, etc\.\) causes missing pipelines and a black 3D world\.$/, "Found {0} unrecognized file(s) in shader-replace ({1} foreign .dxil). Mixing shader packs from other forks (Victory, LarpCity, etc.) causes missing pipelines and a black 3D world."],
  [/^Found (\d+) unrecognized extra file\(s\) in shader-replace\. Clean them so only TENSOR's shipped shaders remain\.$/, "Found {0} unrecognized extra file(s) in shader-replace. Clean them so only TENSOR's shipped shaders remain."],
  [/^Clean \((\d+) TENSOR shader files, no foreign shader packs\)\.$/, "Clean ({0} TENSOR shader files, no foreign shader packs)."],
  [/^Removed (\d+) foreign file\(s\) from shader-replace\. Run Prepare Shaders once if needed\.$/, "Removed {0} foreign file(s) from shader-replace. Run Prepare Shaders once if needed."],
  [/^Downloading (.+)$/, "Downloading {0}"],
  [/^SHA-256 mismatch: (.+) does not match a file for (.+)$/, "SHA-256 mismatch: {0} does not match a file for {1}"],
  [/^SHA-256 mismatch for (.+)\. Expected (.+), received (.+)$/, "SHA-256 mismatch for {0}. Expected {1}, received {2}"],
  [/^Select an existing \.(ini|dll) file$/, 'Select an existing .{0} file'],
  [/^Imported (\d+) save files\./, 'Imported {0} save files.'],
  [/ Your previous saves were kept in (.+)\.$/, ' Your previous saves were kept in {0}.'],
]

export function backendText(source: string): string {
  if (getLanguage() === 'en') return source
  if (/^Could not read a valid header from .*\. Check the game folder and verify the executable\.$/.test(source)) {
    return t('Check the game folder and verify the executable.')
  }
  let text = t(source)
  for (const [pattern, template] of formattedMessages) {
    text = text.replace(pattern, (_full, ...args: unknown[]) => {
      const values = args.slice(0, -2).map(String)
      if (template.startsWith('Recommended for ') || template.startsWith('Matches the recommendation ')) {
        values[1] = t(values[1])
      }
      return t(template, ...values)
    })
  }
  return text
}
