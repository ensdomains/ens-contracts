import { shake128, shake256 } from '@noble/hashes/sha3'
import hre from 'hardhat'
import { bytesToHex, concat, type Hex } from 'viem'

const connection = await hre.network.connect()

async function fixture() {
  const shake = await connection.viem.deployContract('TestSHAKE', [])
  return { shake }
}
const loadFixture = async () => connection.networkHelpers.loadFixture(fixture)

function input(len: number): Uint8Array {
  const out = new Uint8Array(len)
  for (let i = 0; i < len; i++) out[i] = (i * 151 + 7) & 0xff
  return out
}

// Lengths around both rates (136 and 168) and their multiples, where padding changes block.
const inputLengths = [
  0, 1, 7, 8, 31, 32, 33, 34, 135, 136, 137, 167, 168, 169, 272, 336, 1312,
]
const outputLengths = [1, 32, 64, 136, 168, 200, 500]

describe('SHAKE', () => {
  for (const [name, ref] of [
    ['shake128', shake128],
    ['shake256', shake256],
  ] as const) {
    describe(name, () => {
      for (const len of inputLengths) {
        it(`${len} byte input`, async () => {
          const { shake } = await loadFixture()
          const msg = input(len)
          for (const outLen of outputLengths) {
            const expected = bytesToHex(ref(msg, { dkLen: outLen }))
            await expect(
              shake.read[name]([bytesToHex(msg) as Hex, BigInt(outLen)]),
            ).resolves.toBe(expected)
          }
        })
      }
    })
  }
})

describe('SHAKE.permute4', () => {
  it('matches four separate SHAKE128 computations', async () => {
    const { shake } = await loadFixture()
    for (const lens of [
      [0, 1, 2, 3],
      [34, 34, 34, 34],
      [7, 100, 166, 167],
    ]) {
      const msgs = lens.map((len, m) => input(len).map((b) => b ^ m))
      const out = await shake.read.shake128x4([
        msgs.map((m) => bytesToHex(m)) as [Hex, Hex, Hex, Hex],
        3n,
      ])
      expect(out).toBe(
        concat(msgs.map((m) => bytesToHex(shake128(m, { dkLen: 3 * 168 })))),
      )
    }
  })
})
