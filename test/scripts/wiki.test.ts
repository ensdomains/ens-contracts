import { spawnSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

it('fails for a missing wiki section and still checks the next chain', () => {
  const cwd = mkdtempSync(join(tmpdir(), 'ens-wiki-'))
  try {
    for (const chain of ['mainnet', 'sepolia']) {
      const dir = join(cwd, 'deployments', chain)
      mkdirSync(dir, { recursive: true })
      writeFileSync(join(dir, 'Example.json'), '{"address":"0x01"}')
    }

    const stub = join(cwd, 'wiki-fetch.js')
    writeFileSync(
      stub,
      'globalThis.fetch = async () => new Response(process.env.WIKI)',
    )
    const check = (wiki: string) =>
      spawnSync(
        'bun',
        ['--preload', stub, resolve('scripts/wiki.ts'), 'check'],
        {
          cwd,
          encoding: 'utf8',
          env: { ...process.env, WIKI: wiki },
        },
      )

    const row = '| Example | [0x01](https://example.org) |'
    const sepolia = `# sepolia\n${row}\n`
    const missing = check(sepolia)
    expect(missing.status).toBe(1)
    expect(missing.stdout).toContain(
      'mainnet > No existing wiki deployments for chain',
    )
    expect(missing.stdout).toContain('sepolia: All deployments match')
    expect(check(`# mainnet\n${row}\n${sepolia}`).status).toBe(0)
  } finally {
    rmSync(cwd, { recursive: true, force: true })
  }
})
