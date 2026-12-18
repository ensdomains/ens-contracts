import hre from 'hardhat'
import { type Hex } from 'viem'

import { invalid, multiBlock, rfc8032, rfc8080 } from './fixtures/ed25519.js'

const connection = await hre.network.connect()

async function fixture() {
  const algorithm = await connection.viem.deployContract('Ed25519Algorithm', [])
  return { algorithm }
}
const loadFixture = async () => connection.networkHelpers.loadFixture(fixture)

function flipByte(hex: Hex, index: number): Hex {
  const bytes = hex.slice(2)
  const at = index * 2
  const flipped = (parseInt(bytes.slice(at, at + 2), 16) ^ 0x01)
    .toString(16)
    .padStart(2, '0')
  return `0x${bytes.slice(0, at)}${flipped}${bytes.slice(at + 2)}`
}

describe('Ed25519Algorithm', () => {
  describe('RFC 8032 section 7.1', () => {
    for (const v of rfc8032) {
      it(`accepts ${v.name}`, async () => {
        const { algorithm } = await loadFixture()
        await expect(
          algorithm.read.verify([v.key, v.data, v.sig]),
        ).resolves.toBe(true)
      })

      it(`rejects ${v.name} with an altered message`, async () => {
        const { algorithm } = await loadFixture()
        const data: Hex = v.data === '0x' ? '0x00' : flipByte(v.data, 0)
        await expect(algorithm.read.verify([v.key, data, v.sig])).resolves.toBe(
          false,
        )
      })
    }
  })

  describe('RFC 8080 section 6.1', () => {
    for (const v of rfc8080) {
      it(`accepts ${v.name}`, async () => {
        const { algorithm } = await loadFixture()
        await expect(
          algorithm.read.verify([v.key, v.data, v.sig]),
        ).resolves.toBe(true)
      })
    }

    it('rejects a signature checked against the other key', async () => {
      const { algorithm } = await loadFixture()
      await expect(
        algorithm.read.verify([
          rfc8080[1].key,
          rfc8080[0].data,
          rfc8080[0].sig,
        ]),
      ).resolves.toBe(false)
    })
  })

  it('accepts a multi-block RRset', async () => {
    const { algorithm } = await loadFixture()
    await expect(
      algorithm.read.verify([multiBlock.key, multiBlock.data, multiBlock.sig]),
    ).resolves.toBe(true)
  })

  describe('malformed input returns false', () => {
    const { key, data, sig } = rfc8080[0]

    it('S >= L', async () => {
      const { algorithm } = await loadFixture()
      await expect(
        algorithm.read.verify([key, data, invalid.sigSPlusL]),
      ).resolves.toBe(false)
    })

    it('R altered', async () => {
      const { algorithm } = await loadFixture()
      await expect(
        algorithm.read.verify([key, data, flipByte(sig, 0)]),
      ).resolves.toBe(false)
    })

    it('S altered', async () => {
      const { algorithm } = await loadFixture()
      await expect(
        algorithm.read.verify([key, data, flipByte(sig, 32)]),
      ).resolves.toBe(false)
    })

    it('public key not on the curve', async () => {
      const { algorithm } = await loadFixture()
      await expect(
        algorithm.read.verify([invalid.keyOffCurve, data, sig]),
      ).resolves.toBe(false)
    })

    it('public key y not reduced', async () => {
      const { algorithm } = await loadFixture()
      await expect(
        algorithm.read.verify([invalid.keyYNotReduced, data, sig]),
      ).resolves.toBe(false)
    })

    it('public key x = 0 with the sign bit set', async () => {
      const { algorithm } = await loadFixture()
      await expect(
        algorithm.read.verify([invalid.keyNegativeZero, data, sig]),
      ).resolves.toBe(false)
    })

    it('key length', async () => {
      const { algorithm } = await loadFixture()
      await expect(
        algorithm.read.verify([`${key}00`, data, sig]),
      ).resolves.toBe(false)
      await expect(
        algorithm.read.verify([key.slice(0, -2) as Hex, data, sig]),
      ).resolves.toBe(false)
    })

    it('signature length', async () => {
      const { algorithm } = await loadFixture()
      await expect(
        algorithm.read.verify([key, data, `${sig}00`]),
      ).resolves.toBe(false)
      await expect(
        algorithm.read.verify([key, data, sig.slice(0, -2) as Hex]),
      ).resolves.toBe(false)
    })
  })
})
