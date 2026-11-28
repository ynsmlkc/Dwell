/**
 * `dwell notch on|off|status` — the macOS notch companion.
 *
 * The app is a small native binary shipped inside this package (`notch/DwellNotch`,
 * universal arm64 + x86_64). It only reads the daemon (`health` and `peek`), so it
 * never counts or bills anything. A LaunchAgent starts it at login; `off` removes
 * the agent and stops the app.
 */

import { chmodSync, copyFileSync, existsSync, mkdirSync, rmSync, writeFileSync } from 'node:fs'
import { DWELL_HOME } from '../ipc.js'
import { homedir, userInfo } from 'node:os'
import { join } from 'node:path'
import { spawnSync } from 'node:child_process'
import { out, ok, warn, info, fail, dim, bold } from './output.js'

export const NOTCH_LABEL = 'dev.dwellsh.notch'
const plistPath = (): string => join(homedir(), 'Library', 'LaunchAgents', `${NOTCH_LABEL}.plist`)
const domain = (): string => `gui/${userInfo().uid}`

export const notchBinary = (pkgRoot: string): string => join(pkgRoot, 'notch', 'DwellNotch')
/** Where the app actually runs from: npm strips the executable bit from package files. */
const installedBinary = (): string => join(DWELL_HOME, 'notch', 'DwellNotch')

/** Copies the packaged app next to the daemon's data and makes it executable. */
function installBinary(pkgRoot: string): string {
  const dest = installedBinary()
  mkdirSync(join(DWELL_HOME, 'notch'), { recursive: true })
  rmSync(dest, { force: true })
  copyFileSync(notchBinary(pkgRoot), dest)
  chmodSync(dest, 0o755)
  // npm does not quarantine what it extracts, but a copied tarball might be.
  spawnSync('xattr', ['-d', 'com.apple.quarantine', dest])
  return dest
}

/** After an upgrade: if the companion is on, run the new app version. */
export function refreshNotch(pkgRoot: string): void {
  if (process.platform !== 'darwin' || !notchInstalled() || !existsSync(notchBinary(pkgRoot))) return
  stopAgent()
  writeFileSync(plistPath(), plist(installBinary(pkgRoot)))
  launchctl('bootstrap', domain(), plistPath())
}

const xml = (s: string): string => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

function plist(binary: string): string {
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>${NOTCH_LABEL}</string>
  <key>ProgramArguments</key><array><string>${xml(binary)}</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
`
}

const launchctl = (...args: string[]) => spawnSync('launchctl', args, { encoding: 'utf8' })

/** True when the agent is loaded and the app process is alive. */
export function notchRunning(): boolean {
  const r = launchctl('print', `${domain()}/${NOTCH_LABEL}`)
  return r.status === 0 && /\bpid = \d+/.test(r.stdout)
}

export function notchInstalled(): boolean {
  return existsSync(plistPath())
}

function stopAgent(): void {
  launchctl('bootout', `${domain()}/${NOTCH_LABEL}`)
}

/** Removes the agent quietly. Used by `dwell uninstall`; returns whether anything was there. */
export function removeNotch(): boolean {
  const had = notchInstalled()
  stopAgent()
  rmSync(plistPath(), { force: true })
  rmSync(join(DWELL_HOME, 'notch'), { recursive: true, force: true })
  return had
}

export async function cmdNotch(argv: readonly string[], pkgRoot: string): Promise<void> {
  const sub = argv[0] ?? 'status'
  if (process.platform !== 'darwin') {
    fail('DWL-1301', 'The notch companion is macOS only', 'Everything else in Dwell works the same on this machine.')
  }
  const binary = notchBinary(pkgRoot)

  if (sub === 'on') {
    if (!existsSync(binary)) {
      fail('DWL-1302', 'The notch app is missing from this install', 'Reinstall:  npm i -g dwellsh@latest')
    }
    stopAgent()
    const runnable = installBinary(pkgRoot)
    mkdirSync(join(homedir(), 'Library', 'LaunchAgents'), { recursive: true })
    writeFileSync(plistPath(), plist(runnable))
    const r = launchctl('bootstrap', domain(), plistPath())
    if (r.status !== 0) {
      fail('DWL-1303', 'macOS did not start the notch app', (r.stderr || r.stdout).trim() || `launchctl exit ${r.status}`)
    }
    ok('notch companion on — look at the top of your screen')
    info(dim('It starts at login. Menu bar fish icon → Quit to hide it for now · `dwell notch off` to remove'))
    info(dim('It only reads the local daemon; it shows no ads and counts nothing.'))
    out()
    return
  }

  if (sub === 'off') {
    const had = removeNotch()
    if (had) ok('notch companion off — it won\'t start at login anymore')
    else warn('the notch companion was not on')
    out()
    return
  }

  if (sub === 'status') {
    const installed = notchInstalled()
    out(`  ${bold('notch'.padEnd(14))} ${installed ? (notchRunning() ? 'on, running' : 'on, not running (quit from the menu bar?)') : dim('off · `dwell notch on`')}`)
    out()
    return
  }

  fail('DWL-1300', `Unknown notch command: ${sub}`, 'Use  dwell notch on | off | status')
}
