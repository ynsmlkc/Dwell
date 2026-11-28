/**
 * `peek` — centik uygulamasinin reklama bakisi.
 *
 * Iki sey kanitlanir: centik status line ile AYNI reklami gorur (rotasyon
 * dahil) ve bakmak hicbir sey saymaz. `tick` gibi davransaydi ayni tur iki
 * kez sayilir, rotasyon iki kat hizlanirdi.
 */

import { describe, it, expect, afterEach } from 'vitest'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { startDaemon } from '../src/daemon/index.js'
import { ask } from '../src/cli/daemon-control.js'
import { FALLBACK_CONFIG } from '@dwell/protocol'
import type { AdPayload } from '@dwell/protocol'
import type { Response } from '../src/ipc.js'

const ADS: AdPayload[] = [
  { campaignId: 'c1', nonce: '1'.repeat(32), nonceExpiresAt: 9e12, creative: { brand: 'Acme', text: 'fast CI', cta: 'acme.dev' } },
  { campaignId: 'c2', nonce: '2'.repeat(32), nonceExpiresAt: 9e12, creative: { brand: 'Beta', text: 'nice db' } },
]

const dirs: string[] = []
afterEach(() => { for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true }) })

async function kur() {
  const dir = mkdtempSync(join(tmpdir(), 'dwell-peek-'))
  dirs.push(dir)
  const socketPath = join(dir, 's.sock')
  let now = 1_000_000
  const clock = { now: () => now }
  const counted: { durationMs: number }[] = []
  const daemon = await startDaemon({
    ads: ADS, socketPath, dataDir: dir, syncSpinner: false, clock,
    onImpression: (i) => counted.push(i),
    config: { ...FALLBACK_CONFIG, renderEnabled: true, surfaces: { statusline: true, spinnerVerb: true, spinnerTip: true },
      minImpressionMs: 1000, rotateMs: 20_000, idleGraceMs: 4_000 },
  })
  return { daemon, socketPath, counted, advance: (ms: number) => { now += ms } }
}

const peek = async (socketPath: string) => {
  const r = await ask({ t: 'peek' }, socketPath) as Extract<Response, { t: 'peek' }> | null
  expect(r?.t).toBe('peek')
  return r!
}

describe('peek', () => {
  it('bosta reklam yok', async () => {
    const { daemon, socketPath } = await kur()
    try {
      const r = await peek(socketPath)
      expect(r.ad).toBeNull()
      expect(r.phase).toBe('idle')
    } finally { await daemon.stop() }
  })

  it('status line ile ayni reklami, temiz metin olarak verir', async () => {
    const { daemon, socketPath } = await kur()
    try {
      await ask({ t: 'hook', event: 'UserPromptSubmit', session: 's1' }, socketPath)
      await ask({ t: 'tick', session: 's1', columns: 100 }, socketPath)
      const r = await peek(socketPath)
      expect(r.phase).toBe('showing')
      expect(r.ad).toEqual({ campaignId: 'c1', brand: 'Acme', line: 'Acme — fast CI · https://acme.dev' })
    } finally { await daemon.stop() }
  })

  it('rotasyonu status line belirler, peek izler', async () => {
    const { daemon, socketPath, advance } = await kur()
    try {
      await ask({ t: 'hook', event: 'UserPromptSubmit', session: 's1' }, socketPath)
      await ask({ t: 'tick', session: 's1', columns: 100 }, socketPath)
      expect((await peek(socketPath)).ad?.campaignId).toBe('c1')

      advance(21_000)
      // Tick gelmeden peek rotasyonu ILERLETMEZ.
      expect((await peek(socketPath)).ad?.campaignId).toBe('c1')

      await ask({ t: 'tick', session: 's1', columns: 100 }, socketPath)
      expect((await peek(socketPath)).ad?.campaignId).toBe('c2')
    } finally { await daemon.stop() }
  })

  it('peek hicbir gosterim saymaz ve sureyi uzatmaz', async () => {
    const { daemon, socketPath, advance, counted } = await kur()
    try {
      await ask({ t: 'hook', event: 'UserPromptSubmit', session: 's1' }, socketPath)
      await ask({ t: 'tick', session: 's1', columns: 100 }, socketPath)
      for (let i = 0; i < 30; i++) { advance(1_000); await peek(socketPath) }
      expect(counted, 'peek gosterim kapatmamali').toHaveLength(0)

      await ask({ t: 'hook', event: 'SessionEnd', session: 's1' }, socketPath)
      // Tek gosterim, ve suresi sifir: yalnizca ilk tick goruldu, 30 peek
      // sureye bir milisaniye bile eklemedi.
      expect(counted).toHaveLength(1)
      expect(counted[0]!.durationMs).toBe(0)
    } finally { await daemon.stop() }
  })

  it('duraklatilinca centik de bos', async () => {
    const { daemon, socketPath } = await kur()
    try {
      await ask({ t: 'hook', event: 'UserPromptSubmit', session: 's1' }, socketPath)
      await ask({ t: 'tick', session: 's1', columns: 100 }, socketPath)
      await ask({ t: 'pause', on: true }, socketPath)
      expect((await peek(socketPath)).ad).toBeNull()
    } finally { await daemon.stop() }
  })
})
