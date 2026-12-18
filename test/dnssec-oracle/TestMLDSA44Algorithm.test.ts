import { ml_dsa44 } from '@noble/post-quantum/ml-dsa.js'
import hre from 'hardhat'
import { bytesToHex, concat, hexToBytes, type Hex } from 'viem'

import { acvp, draftExample } from './fixtures/mldsa44.js'

const connection = await hre.network.connect()

async function fixture() {
  const mldsa = await connection.viem.deployContract('TestMLDSA44', [])
  const algorithm = await connection.viem.deployContract('MLDSA44Algorithm', [])
  return { mldsa, algorithm }
}
const loadFixture = async () => connection.networkHelpers.loadFixture(fixture)

/** Offsets in an ML-DSA-44 signature: c~ (32), z (4 * 576), then the hint (80 + 4). */
const Z = 32
const HINT = 32 + 4 * 576
const OMEGA = 80

function flipByte(hex: Hex, index: number): Hex {
  const bytes = hexToBytes(hex)
  bytes[index] ^= 0x01
  return bytesToHex(bytes)
}

function seed(n: number) {
  return new Uint8Array(32).map((_, i) => (i * 29 + n * 101) & 0xff)
}

function bytes(len: number, n: number) {
  return new Uint8Array(len).map((_, i) => (i * 131 + n * 17 + 5) & 0xff)
}

/** Deterministic keys and signatures, so failures reproduce. */
function signed(n: number, msgLen: number, ctxLen: number) {
  const { publicKey, secretKey } = ml_dsa44.keygen(seed(n))
  const msg = bytes(msgLen, n)
  const context = bytes(ctxLen, n + 1)
  const sig = ml_dsa44.sign(msg, secretKey, { context, extraEntropy: false })
  return {
    pk: bytesToHex(publicKey),
    sig: bytesToHex(sig),
    ctx: bytesToHex(context),
    msg: bytesToHex(msg),
    noble: (pk: Hex, sig: Hex, ctx: Hex, msg: Hex) =>
      ml_dsa44.verify(hexToBytes(sig), hexToBytes(msg), hexToBytes(pk), {
        context: hexToBytes(ctx),
      }),
  }
}

describe('MLDSA44', () => {
  describe('NIST ACVP sigVer', () => {
    for (const v of acvp) {
      it(`${v.interface} tcId ${v.tcId}: ${v.reason}`, async () => {
        const { mldsa } = await loadFixture()
        const result =
          v.interface === 'external'
            ? mldsa.read.verify([v.pk, v.signature, v.context, v.message])
            : mldsa.read.verifyInternal([v.pk, v.signature, v.message])
        await expect(result).resolves.toBe(v.testPassed)
      })
    }
  })

  describe('agrees with @noble/post-quantum', () => {
    for (const [n, msgLen, ctxLen] of [
      [0, 0, 0],
      [1, 1, 0],
      [2, 135, 0],
      [3, 136, 1],
      [4, 300, 255],
      [5, 3000, 0],
    ]) {
      it(`${msgLen} byte message, ${ctxLen} byte context`, async () => {
        const { mldsa } = await loadFixture()
        const { pk, sig, ctx, msg } = signed(n, msgLen, ctxLen)
        await expect(mldsa.read.verify([pk, sig, ctx, msg])).resolves.toBe(true)
      })
    }

    it('rejects every altered field', async () => {
      const { mldsa } = await loadFixture()
      const { pk, sig, ctx, msg, noble } = signed(6, 100, 3)
      const cases: [string, Hex, Hex, Hex, Hex][] = [
        ['message', pk, sig, ctx, flipByte(msg, 0)],
        ['context', pk, sig, flipByte(ctx, 2), msg],
        ['no context', pk, sig, '0x', msg],
        ['rho', flipByte(pk, 0), sig, ctx, msg],
        ['t1', flipByte(pk, 700), sig, ctx, msg],
        ['c~', pk, flipByte(sig, 5), ctx, msg],
        ['z, first', pk, flipByte(sig, Z), ctx, msg],
        ['z, last', pk, flipByte(sig, HINT - 1), ctx, msg],
        ['hint count', pk, flipByte(sig, HINT + OMEGA + 3), ctx, msg],
      ]
      for (const [name, ...args] of cases) {
        expect(noble(...args), name).toBe(false)
        await expect(mldsa.read.verify(args), name).resolves.toBe(false)
      }
    })
  })

  describe('hint encoding must be canonical', () => {
    // A signature whose first polynomial has at least two hint indices, so they can be
    // reordered or duplicated without changing which coefficients are hinted.
    function withHints() {
      for (let n = 10; ; n++) {
        const s = signed(n, 32, 0)
        const h = hexToBytes(s.sig).slice(HINT)
        if (h[OMEGA] >= 2 && h[OMEGA + 3] < OMEGA) return s
      }
    }

    function editHint(sig: Hex, edit: (h: Uint8Array) => void): Hex {
      const bytes = hexToBytes(sig)
      edit(bytes.subarray(HINT))
      return bytesToHex(bytes)
    }

    it('accepts the canonical encoding', async () => {
      const { mldsa } = await loadFixture()
      const { pk, sig, ctx, msg } = withHints()
      await expect(mldsa.read.verify([pk, sig, ctx, msg])).resolves.toBe(true)
    })

    it('rejects indices out of order', async () => {
      const { mldsa } = await loadFixture()
      const { pk, sig, ctx, msg, noble } = withHints()
      const swapped = editHint(sig, (h) => {
        ;[h[0], h[1]] = [h[1], h[0]]
      })
      expect(noble(pk, swapped, ctx, msg)).toBe(false)
      await expect(mldsa.read.verify([pk, swapped, ctx, msg])).resolves.toBe(
        false,
      )
    })

    it('rejects a repeated index', async () => {
      const { mldsa } = await loadFixture()
      const { pk, sig, ctx, msg } = withHints()
      // Insert a copy of the first index and shift the rest up: the same set of hinted
      // coefficients, one more entry.
      const repeated = editHint(sig, (h) => {
        const total = h[OMEGA + 3]
        h.copyWithin(1, 0, total)
        for (let i = 0; i < 4; i++) h[OMEGA + i]++
      })
      await expect(mldsa.read.verify([pk, repeated, ctx, msg])).resolves.toBe(
        false,
      )
    })

    it('rejects nonzero padding after the last index', async () => {
      const { mldsa } = await loadFixture()
      const { pk, sig, ctx, msg, noble } = withHints()
      const padded = editHint(sig, (h) => {
        h[OMEGA - 1] = 1
      })
      expect(noble(pk, padded, ctx, msg)).toBe(false)
      await expect(mldsa.read.verify([pk, padded, ctx, msg])).resolves.toBe(
        false,
      )
    })

    it('rejects a count above omega or decreasing counts', async () => {
      const { mldsa } = await loadFixture()
      const { pk, sig, ctx, msg } = withHints()
      for (const edit of [
        (h: Uint8Array) => (h[OMEGA + 3] = OMEGA + 1),
        (h: Uint8Array) => (h[OMEGA + 1] = h[OMEGA] - 1),
      ]) {
        await expect(
          mldsa.read.verify([pk, editHint(sig, edit), ctx, msg]),
        ).resolves.toBe(false)
      }
    })
  })

  describe('malformed input returns false', () => {
    const { pk, sig, ctx, msg } = signed(20, 10, 0)

    it('public key length', async () => {
      const { mldsa } = await loadFixture()
      await expect(mldsa.read.verify([`${pk}00`, sig, ctx, msg])).resolves.toBe(
        false,
      )
      await expect(
        mldsa.read.verify([pk.slice(0, -2) as Hex, sig, ctx, msg]),
      ).resolves.toBe(false)
    })

    it('signature length', async () => {
      const { mldsa } = await loadFixture()
      await expect(mldsa.read.verify([pk, `${sig}00`, ctx, msg])).resolves.toBe(
        false,
      )
      await expect(
        mldsa.read.verify([pk, sig.slice(0, -2) as Hex, ctx, msg]),
      ).resolves.toBe(false)
    })

    it('context longer than 255 bytes', async () => {
      const { mldsa } = await loadFixture()
      await expect(
        mldsa.read.verify([pk, sig, bytesToHex(new Uint8Array(256)), msg]),
      ).resolves.toBe(false)
    })
  })
})

describe('MLDSA44Algorithm', () => {
  const { key, data, sig } = draftExample

  it('accepts the draft-westerbaan-dnssec-mldsa-04 section 6 example', async () => {
    const { algorithm } = await loadFixture()
    await expect(algorithm.read.verify([key, data, sig])).resolves.toBe(true)
  })

  it('uses less than 5M gas for it', async () => {
    const { algorithm } = await loadFixture()
    const client = await connection.viem.getPublicClient()
    const gas = await client.estimateContractGas({
      address: algorithm.address,
      abi: algorithm.abi,
      functionName: 'verify',
      args: [key, data, sig],
    })
    expect(gas).toBeLessThan(5_000_000n)
  })

  it('rejects altered data', async () => {
    const { algorithm } = await loadFixture()
    await expect(
      algorithm.read.verify([key, flipByte(data, data.length / 2 - 2), sig]),
    ).resolves.toBe(false)
  })

  it('rejects a signature made with a context', async () => {
    const { algorithm } = await loadFixture()
    const { secretKey } = ml_dsa44.keygen(hexToBytes(draftExample.seed))
    const withContext = ml_dsa44.sign(hexToBytes(data), secretKey, {
      context: new Uint8Array([0]),
      extraEntropy: false,
    })
    await expect(
      algorithm.read.verify([key, data, bytesToHex(withContext)]),
    ).resolves.toBe(false)
  })

  it('rejects a DNSKEY of the wrong length', async () => {
    const { algorithm } = await loadFixture()
    await expect(
      algorithm.read.verify([concat([key, '0x00']), data, sig]),
    ).resolves.toBe(false)
    await expect(
      algorithm.read.verify([key.slice(0, -2) as Hex, data, sig]),
    ).resolves.toBe(false)
  })
})

describe('DNSSECImpl with algorithm 18', () => {
  const { key, data, sig, ds, inception, expiration } = draftExample
  const owner: Hex = '0x076578616d706c6503636f6d00' // example.com.
  const u16 = (n: number): Hex => `0x${n.toString(16).padStart(4, '0')}`
  const u32 = (n: number): Hex => `0x${n.toString(16).padStart(8, '0')}`
  const rr = (type: number, rdata: Hex) =>
    concat([
      owner,
      u16(type),
      u16(1),
      u32(3600),
      u16((rdata.length - 2) / 2),
      rdata,
    ])

  // The DNSKEY RRset, signed by its own key: RRSIG DNSKEY 18 2 3600, key tag 59829.
  const dnskeySet = concat([
    u16(48),
    '0x1202',
    u32(3600),
    u32(expiration),
    u32(inception),
    u16(59829),
    owner,
    rr(48, key),
  ])
  const dnskeySig = bytesToHex(
    ml_dsa44.sign(
      hexToBytes(dnskeySet),
      ml_dsa44.keygen(hexToBytes(draftExample.seed)).secretKey,
      { extraEntropy: false },
    ),
  )
  const now = BigInt(inception + 1000)

  async function dnssecFixture() {
    const { algorithm } = await fixture()
    const dnssec = await connection.viem.deployContract('DNSSECImpl', [
      rr(43, ds),
    ])
    const sha256 = await connection.viem.deployContract('SHA256Digest', [])
    await dnssec.write.setAlgorithm([18, algorithm.address])
    await dnssec.write.setDigest([2, sha256.address])
    return { dnssec }
  }
  const loadDnssec = async () =>
    connection.networkHelpers.loadFixture(dnssecFixture)

  it('verifies DS -> DNSKEY -> MX with the draft example key', async () => {
    const { dnssec } = await loadDnssec()
    const sss = await dnssec.read.verifyRRSetAt([
      [
        { rrset: dnskeySet, sig: dnskeySig },
        { rrset: data, sig },
      ],
      now,
    ])
    expect(sss.map((ss) => ss.typeCovered)).toEqual([48, 15])
  })

  it('rejects an altered MX signature', async () => {
    const { dnssec } = await loadDnssec()
    await expect(
      dnssec.read.verifyRRSetAt([
        [
          { rrset: dnskeySet, sig: dnskeySig },
          { rrset: data, sig: flipByte(sig, 100) },
        ],
        now,
      ]),
    ).rejects.toThrow('NoMatchingProof')
  })
})
