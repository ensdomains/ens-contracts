import hre from 'hardhat'
import {
  getAddress,
  labelhash,
  namehash,
  zeroAddress,
  zeroHash,
  type Address,
} from 'viem'
import type { Answer } from 'dns-packet'
import {
  DNS_TYPES,
  hexEncodeSignedSet,
  leafName,
  rootRRSet,
  claimRRSet,
  computeRecordHash,
} from '../fixtures/dns.js'
import { dnsEncodeName } from '../fixtures/dnsEncodeName.js'
import { dnssecFixture } from '../fixtures/dnssecFixture.js'
import { getAccounts } from '../fixtures/utils.js'

const connection = await hre.network.connect()
const accounts = await getAccounts(connection)

async function fixture() {
  const { dnssec } = await dnssecFixture(connection)
  const ensRegistry = await connection.viem.deployContract('ENSRegistry', [])
  const reverseRegistrar = await connection.viem.deployContract(
    'ReverseRegistrar',
    [ensRegistry.address],
  )

  await ensRegistry.write.setSubnodeOwner([
    zeroHash,
    labelhash('reverse'),
    accounts[0].address,
  ])
  await ensRegistry.write.setSubnodeOwner([
    namehash('reverse'),
    labelhash('addr'),
    reverseRegistrar.address,
  ])

  const root = await connection.viem.deployContract('Root', [
    ensRegistry.address,
  ])

  await ensRegistry.write.setOwner([zeroHash, root.address])

  const suffixes = await connection.viem.deployContract(
    'SimplePublicSuffixList',
    [],
  )

  await suffixes.write.addPublicSuffixes([
    [dnsEncodeName('test'), dnsEncodeName('co.nz')],
  ])

  const dnsRegistrar = await connection.viem.deployContract('DNSRegistrar', [
    [], // Previous registrars
    zeroAddress, // Resolver
    dnssec.address,
    suffixes.address,
    ensRegistry.address,
  ])

  await root.write.setController([dnsRegistrar.address, true])

  return {
    ensRegistry,
    reverseRegistrar,
    root,
    suffixes,
    dnsRegistrar,
    dnssec,
  }
}

const loadFixture = async () => connection.networkHelpers.loadFixture(fixture)

describe('DNSRegistrar', () => {
  describe('computeRecordHash()', () => {
    const A: Answer = {
      name: 'a',
      class: 'A',
      ttl: 1,
      type: 'TXT',
      data: [Buffer.from('a')],
    }
    const B: Answer = { ...A, data: [Buffer.from('bb')] }

    it('ignores name, class, ttl', () =>
      expect(computeRecordHash([A])).toStrictEqual(
        computeRecordHash([{ ...A, name: 'b', class: 'B', ttl: 2 }]),
      ))
    it('unique', () =>
      expect(computeRecordHash([A])).not.toStrictEqual(computeRecordHash([B])))
    it('order-dependent', () =>
      expect(computeRecordHash([A, B])).not.toStrictEqual(
        computeRecordHash([B, A]),
      ))
    it('handles duplicates', () =>
      expect(computeRecordHash([B, B, A])).not.toStrictEqual(
        computeRecordHash([A]),
      ))
  })

  it('sets constructor variables correctly', async () => {
    const { dnsRegistrar, dnssec, ensRegistry } = await loadFixture()

    await expect(dnsRegistrar.read.oracle()).resolves.toEqualAddress(
      dnssec.address,
    )
    await expect(dnsRegistrar.read.ens()).resolves.toEqualAddress(
      ensRegistry.address,
    )
  })

  it('has backwards compatible inceptions() getter', async () => {
    const { dnsRegistrar } = await loadFixture()
    const name = 'foo.co.nz'
    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(claimRRSet({ name, address: accounts[0].address })),
    ]
    await dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), proof])
    await expect(
      dnsRegistrar.read.inceptions([namehash(name)]),
      'old',
    ).resolves.toStrictEqual(proof[1].event.inception)
    await expect(
      dnsRegistrar.read.getInception([
        dnsEncodeName(leafName(name)),
        DNS_TYPES.TXT,
      ]),
      'new',
    ).resolves.toStrictEqual([
      proof[1].event.inception,
      proof[1].event.recordHash,
    ])
  })

  it('supports multiple old registrars', async () => {
    const { dnsRegistrar, ensRegistry, dnssec, suffixes, root } =
      await loadFixture()
    const name1 = 'foo.co.nz'
    const name2 = 'bar.co.nz'

    // claim name1
    const proof1 = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(
        claimRRSet({ name: name1, address: accounts[0].address }),
      ),
    ]
    await dnsRegistrar.write.proveAndClaim([dnsEncodeName(name1), proof1])

    // activate registrar #2
    const dnsRegistrar2 = await connection.viem.deployContract('DNSRegistrar', [
      [dnsRegistrar.address],
      zeroAddress,
      dnssec.address,
      suffixes.address,
      ensRegistry.address,
    ])
    await root.write.setController([dnsRegistrar2.address, true])

    // claim name2
    const proof2 = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(
        claimRRSet({ name: name2, address: accounts[0].address }),
      ),
    ]
    await dnsRegistrar2.write.proveAndClaim([dnsEncodeName(name2), proof2])

    // activate registrar #3
    const dnsRegistrar3 = await connection.viem.deployContract('DNSRegistrar', [
      [dnsRegistrar.address, dnsRegistrar2.address],
      zeroAddress,
      dnssec.address,
      suffixes.address,
      ensRegistry.address,
    ])
    await root.write.setController([dnsRegistrar3.address, true])

    // claim name1 and name2
    await dnsRegistrar3.write.proveAndClaim([
      dnsEncodeName(name1),
      [
        hexEncodeSignedSet(rootRRSet()),
        hexEncodeSignedSet(
          claimRRSet({
            name: name1,
            address: accounts[0].address,
            inception: proof1[1].event.inception + 1,
          }),
        ),
      ],
    ])
    await dnsRegistrar3.write.proveAndClaim([
      dnsEncodeName(name2),
      [
        hexEncodeSignedSet(rootRRSet()),
        hexEncodeSignedSet(
          claimRRSet({
            name: name2,
            address: accounts[0].address,
            inception: proof2[1].event.inception + 1,
          }),
        ),
      ],
    ])
  })

  it('allows anyone to claim on behalf of the owner of an ENS name', async () => {
    const { dnsRegistrar, ensRegistry } = await loadFixture()

    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(
        claimRRSet({ name: 'foo.test', address: accounts[0].address }),
      ),
    ]

    await dnsRegistrar.write.proveAndClaim([dnsEncodeName('foo.test'), proof], {
      account: accounts[1],
    })

    await expect(
      ensRegistry.read.owner([namehash('foo.test')]),
    ).resolves.toEqualAddress(accounts[0].address)
  })

  it('allows claims on names that are not TLDs', async () => {
    const { dnsRegistrar, ensRegistry } = await loadFixture()

    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(
        claimRRSet({ name: 'foo.co.nz', address: accounts[0].address }),
      ),
    ]

    await dnsRegistrar.write.proveAndClaim([dnsEncodeName('foo.co.nz'), proof])

    await expect(
      ensRegistry.read.owner([namehash('foo.co.nz')]),
    ).resolves.toEqualAddress(accounts[0].address)
  })

  it('allows anyone to update a DNSSEC referenced name', async () => {
    const { dnsRegistrar, ensRegistry } = await loadFixture()

    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(
        claimRRSet({ name: 'foo.test', address: accounts[0].address }),
      ),
    ]

    await dnsRegistrar.write.proveAndClaim([dnsEncodeName('foo.test'), proof])

    await expect(
      ensRegistry.read.owner([namehash('foo.test')]),
    ).resolves.toEqualAddress(accounts[0].address)

    const newProof = [
      proof[0],
      hexEncodeSignedSet(
        claimRRSet({
          name: 'foo.test',
          address: accounts[1].address,
          inception: proof[1].event.inception + 1,
        }),
      ),
    ]

    await dnsRegistrar.write.proveAndClaim([
      dnsEncodeName('foo.test'),
      newProof,
    ])

    await expect(
      ensRegistry.read.owner([namehash('foo.test')]),
    ).resolves.toEqualAddress(accounts[1].address)
  })

  it('accepts proofs with earlier ancestor inceptions with same records', async () => {
    const { dnsRegistrar } = await loadFixture()
    const name = 'foo.test'

    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(claimRRSet({ name, address: accounts[0].address })),
    ]
    await dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), proof])

    const oldProof1 = [
      hexEncodeSignedSet(
        rootRRSet({ inception: proof[0].event.inception - 1 }),
      ),
      proof[1],
    ]
    const tx1 = dnsRegistrar.write.proveAndClaim([
      dnsEncodeName(name),
      oldProof1,
    ])
    await expect(tx1).not.toEmitEvent('InceptionUpdated') // no change

    const oldProof2 = [
      proof[0],
      hexEncodeSignedSet(
        claimRRSet({
          name,
          address: accounts[0].address, // unchanged
          inception: proof[1].event.inception - 1, // old
        }),
      ),
    ]
    const tx2 = dnsRegistrar.write.proveAndClaim([
      dnsEncodeName(name),
      oldProof2,
    ])
    await expect(tx2).not.toEmitEvent('InceptionUpdated') // no change
  })

  // A zone can sign two different sets with one inception: Verisign signs the
  // DNSKEY set of .com in fixed slots, so a key added or removed inside a slot
  // gives a second set with the slot's inception, and the oracle accepts both
  // until the signature expires. A claim with either set must not block claims
  // of other names that carry the other one.
  it('accepts a shared ancestor set that changed within one inception', async () => {
    const { dnsRegistrar, ensRegistry } = await loadFixture()
    const attackerName = 'attacker.test'
    const victimName = 'victim.test'

    // set before the key change (fetched by the attacker, still valid)
    const earlierSet = hexEncodeSignedSet(rootRRSet())
    // set after the key change, same inception, other records
    const laterSet = hexEncodeSignedSet(rootRRSet({ dummyKeySize: 2 }))
    expect(laterSet.event.inception).toStrictEqual(earlierSet.event.inception)
    expect(laterSet.event.recordHash).not.toStrictEqual(
      earlierSet.event.recordHash,
    )

    await dnsRegistrar.write.proveAndClaim([
      dnsEncodeName(attackerName),
      [
        earlierSet,
        hexEncodeSignedSet(
          claimRRSet({ name: attackerName, address: accounts[1].address }),
        ),
      ],
    ])

    // proof built from live DNS after the key change, for an unrelated name
    await dnsRegistrar.write.proveAndClaim([
      dnsEncodeName(victimName),
      [
        laterSet,
        hexEncodeSignedSet(
          claimRRSet({ name: victimName, address: accounts[0].address }),
        ),
      ],
    ])
    await expect(
      ensRegistry.read.owner([namehash(victimName)]),
    ).resolves.toEqualAddress(accounts[0].address)

    // the attacker's set does not block the victim's set either way round
    await dnsRegistrar.write.proveAndClaim([
      dnsEncodeName(attackerName),
      [
        laterSet,
        hexEncodeSignedSet(
          claimRRSet({ name: attackerName, address: accounts[1].address }),
        ),
      ],
    ])
  })

  it('accepts proofs with same inception with different records', async () => {
    const { dnsRegistrar, ensRegistry } = await loadFixture()
    const name = 'foo.test'

    const proof1 = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(claimRRSet({ name, address: accounts[0].address })),
    ]
    await dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), proof1])

    const proof2 = [
      hexEncodeSignedSet(rootRRSet({ dummyKeySize: 2 })),
      hexEncodeSignedSet(claimRRSet({ name, address: accounts[1].address })),
    ]
    const tx = dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), proof2])
    await expect(tx).not.toEmitEvent('InceptionUpdated') // inception unchanged
    await expect(
      ensRegistry.read.owner([namehash(name)]),
    ).resolves.toEqualAddress(accounts[1].address)
  })

  it('rejects proofs with earlier inception with different records', async () => {
    const { dnsRegistrar } = await loadFixture()
    const name = 'foo.test'

    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(claimRRSet({ name, address: accounts[0].address })),
    ]
    await dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), proof])

    const oldProof1 = [
      hexEncodeSignedSet(
        rootRRSet({
          dummyKeySize: 2, // different
          inception: proof[0].event.inception - 1, // old
        }),
      ),
      proof[1],
    ]
    await expect(
      dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), oldProof1]),
    )
      .toBeRevertedWithCustomError('StaleProof')
      .withArgs([
        proof[0].event.name,
        proof[0].event.typeCovered,
        proof[0].event.inception,
        proof[0].event.recordHash,
        oldProof1[0].event.inception,
        oldProof1[0].event.recordHash,
      ])

    const oldProof2 = [
      proof[0],
      hexEncodeSignedSet(
        claimRRSet({
          name,
          address: accounts[1].address, // different
          inception: proof[1].event.inception - 1, // old
        }),
      ),
    ]
    await expect(
      dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), oldProof2]),
    )
      .toBeRevertedWithCustomError('StaleProof')
      .withArgs([
        proof[1].event.name,
        proof[1].event.typeCovered,
        proof[1].event.inception,
        proof[1].event.recordHash,
        oldProof2[1].event.inception,
        oldProof2[1].event.recordHash,
      ])
  })

  // Inceptions are compared with serial number arithmetic over uint32, so once
  // they pass 2^31 (2038-01-19) an empty slot (0) would look newer than them.
  it('claims new names with inceptions past 2^31', async () => {
    const { dnsRegistrar, ensRegistry } = await loadFixture()
    const name = 'foo.test'
    const inception = 2 ** 31 + 60
    const expiration = inception + 3600
    await connection.networkHelpers.time.increaseTo(inception + 60)

    const proof = [
      hexEncodeSignedSet(rootRRSet({ inception, expiration })),
      hexEncodeSignedSet(
        claimRRSet({
          name,
          address: accounts[0].address,
          inception,
          expiration,
        }),
      ),
    ]
    await dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), proof])
    await expect(
      ensRegistry.read.owner([namehash(name)]),
    ).resolves.toEqualAddress(accounts[0].address)
    await expect(
      dnsRegistrar.read.getInception([
        dnsEncodeName(leafName(name)),
        DNS_TYPES.TXT,
      ]),
    ).resolves.toStrictEqual([inception, proof[1].event.recordHash])

    // stale proofs are still rejected past the boundary
    const oldProof = [
      proof[0],
      hexEncodeSignedSet(
        claimRRSet({
          name,
          address: accounts[1].address, // different
          inception: inception - 1, // old
          expiration,
        }),
      ),
    ]
    await expect(
      dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), oldProof]),
    )
      .toBeRevertedWithCustomError('StaleProof')
      .withArgs([
        proof[1].event.name,
        proof[1].event.typeCovered,
        inception,
        proof[1].event.recordHash,
        inception - 1,
        oldProof[1].event.recordHash,
      ])
  })

  // The oracle accepts any inception less than 2^31 seconds old. If a first claim
  // could store one near that limit, every later inception would compare as older
  // and the next owner of the DNS name could not claim it.
  for (const type of ['DNSKEY', 'TXT'] as const) {
    it(`rejects a first claim with a very old ${type} inception`, async () => {
      const { dnsRegistrar, ensRegistry } = await loadFixture()
      const name = 'foo.test'
      const now = await connection.networkHelpers.time.latest()
      const recent = now - 60
      const expiration = now + 7 * 86400
      const veryOld = (now - 2 ** 31 + 3600) >>> 0 // uint32

      const oldProof = [
        hexEncodeSignedSet(
          rootRRSet({
            inception: type === 'DNSKEY' ? veryOld : recent,
            expiration,
          }),
        ),
        hexEncodeSignedSet(
          claimRRSet({
            name,
            address: accounts[0].address,
            inception: type === 'TXT' ? veryOld : recent,
            expiration,
          }),
        ),
      ]
      const { event } = oldProof[type === 'DNSKEY' ? 0 : 1]
      await expect(
        dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), oldProof]),
      )
        .toBeRevertedWithCustomError('SignatureTooOld')
        .withArgs([event.name, event.typeCovered, veryOld])

      // the next owner can claim
      await connection.networkHelpers.time.increase(86400)
      const proof = [
        hexEncodeSignedSet(
          rootRRSet({
            inception: recent + 86400,
            expiration,
            dummyKeySize: 2, // different
          }),
        ),
        hexEncodeSignedSet(
          claimRRSet({
            name,
            address: accounts[1].address,
            inception: recent + 86400,
            expiration,
          }),
        ),
      ]
      await dnsRegistrar.write.proveAndClaim([dnsEncodeName(name), proof])
      await expect(
        ensRegistry.read.owner([namehash(name)]),
      ).resolves.toEqualAddress(accounts[1].address)
    })
  }

  it('accepts signatures up to the maximum age', async () => {
    const { dnsRegistrar, ensRegistry } = await loadFixture()
    const { time } = connection.networkHelpers
    const name = 'foo.test'
    const maxAge = 7300 * 86400
    const now = (await time.latest()) + 60
    const expiration = now + 86400
    const root = hexEncodeSignedSet(
      rootRRSet({ inception: now - 60, expiration }),
    )
    const claim = (inception: number) =>
      hexEncodeSignedSet(
        claimRRSet({
          name,
          address: accounts[0].address,
          inception,
          expiration,
        }),
      )

    await time.setNextBlockTimestamp(now)
    await expect(
      dnsRegistrar.write.proveAndClaim([
        dnsEncodeName(name),
        [root, claim(now - maxAge - 1)],
      ]),
    ).toBeRevertedWithCustomError('SignatureTooOld')

    const later = (await time.latest()) + 60
    await time.setNextBlockTimestamp(later)
    await dnsRegistrar.write.proveAndClaim([
      dnsEncodeName(name),
      [root, claim(later - maxAge)],
    ])
    await expect(
      ensRegistry.read.owner([namehash(name)]),
    ).resolves.toEqualAddress(accounts[0].address)
  })

  // Once a stored inception is 2^31 seconds old, every new inception compares as
  // older. It is also older than any signature that can still be accepted.
  for (const fallback of [false, true]) {
    it(`accepts new proofs once the ${
      fallback ? "previous registrar's" : 'stored'
    } inception is 2^31 seconds old`, async () => {
      const { dnsRegistrar, dnssec, ensRegistry, root, suffixes } =
        await loadFixture()
      const { time } = connection.networkHelpers
      const name = 'foo.test'
      const claim = async (
        registrar: typeof dnsRegistrar,
        address: Address,
        inception: number,
      ) => {
        const expiration = (await time.latest()) + 86400
        return registrar.write.proveAndClaim([
          dnsEncodeName(name),
          [
            hexEncodeSignedSet(rootRRSet({ inception, expiration })),
            hexEncodeSignedSet(
              claimRRSet({ name, address, inception, expiration }),
            ),
          ],
        ])
      }

      const oldInception = (await time.latest()) - 7299 * 86400
      await claim(dnsRegistrar, accounts[0].address, oldInception)

      let registrar = dnsRegistrar
      if (fallback) {
        registrar = await connection.viem.deployContract('DNSRegistrar', [
          [dnsRegistrar.address],
          zeroAddress,
          dnssec.address,
          suffixes.address,
          ensRegistry.address,
        ])
        await root.write.setController([registrar.address, true])
      }
      await expect(
        registrar.read.inceptions([namehash(name)]),
      ).resolves.toStrictEqual(oldInception)

      const inception = oldInception + 2 ** 31 + 86400
      await time.increaseTo(inception + 60)
      await claim(registrar, accounts[1].address, inception)
      await expect(
        ensRegistry.read.owner([namehash(name)]),
      ).resolves.toEqualAddress(accounts[1].address)
      await expect(
        registrar.read.inceptions([namehash(name)]),
      ).resolves.toStrictEqual(inception)
    })
  }

  it('does not allow updates with stale records', async () => {
    const { dnsRegistrar, dnssec } = await loadFixture()

    const rrset = claimRRSet({
      name: 'foo.test',
      address: accounts[0].address,
    })
    const now = await connection.networkHelpers.time.latest()
    rrset.sig.data.inception = now - 120
    rrset.sig.data.expiration = now - 60
    const proof = [hexEncodeSignedSet(rootRRSet()), hexEncodeSignedSet(rrset)]
    await expect(
      dnsRegistrar.write.proveAndClaim([dnsEncodeName('foo.test'), proof]),
    ).toBeRevertedWithCustomErrorFrom(dnssec, 'SignatureExpired')
  })

  it('allows the owner to claim and set a resolver', async () => {
    const { dnsRegistrar, ensRegistry } = await loadFixture()

    const name = 'foo.test'
    const { address } = accounts[0]
    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(claimRRSet({ name, address })),
    ]

    const tx = dnsRegistrar.write.proveAndClaimWithResolver([
      dnsEncodeName('foo.test'),
      proof,
      accounts[1].address,
      zeroAddress,
    ])
    await expect(tx).toEmitEvent('InceptionUpdated').withArgs(proof[0].event)
    await expect(tx).toEmitEvent('InceptionUpdated').withArgs(proof[1].event)
    await expect(tx)
      .toEmitEvent('Claim')
      .withArgs({
        node: namehash(name),
        owner: getAddress(address),
        name: dnsEncodeName(name),
        inception: proof[1].event.inception,
      })

    await expect(
      ensRegistry.read.owner([namehash('foo.test')]),
    ).resolves.toEqualAddress(accounts[0].address)
    await expect(
      ensRegistry.read.resolver([namehash('foo.test')]),
    ).resolves.toEqualAddress(accounts[1].address)
  })

  it('does not allow anyone else to claim and set a resolver', async () => {
    const { dnsRegistrar } = await loadFixture()

    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(
        claimRRSet({ name: 'foo.test', address: accounts[1].address }),
      ),
    ]

    await expect(
      dnsRegistrar.write.proveAndClaimWithResolver([
        dnsEncodeName('foo.test'),
        proof,
        accounts[1].address,
        zeroAddress,
      ]),
    ).toBeRevertedWithCustomError('PermissionDenied')
  })

  it('sets an address on the resolver if provided', async () => {
    const { dnsRegistrar, ensRegistry } = await loadFixture()

    const publicResolver = await connection.viem.deployContract(
      'PublicResolver',
      [ensRegistry.address, zeroAddress, zeroAddress, zeroAddress],
    )
    await publicResolver.write.setApprovalForAll([dnsRegistrar.address, true])

    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(
        claimRRSet({ name: 'foo.test', address: accounts[0].address }),
      ),
    ]

    await dnsRegistrar.write.proveAndClaimWithResolver([
      dnsEncodeName('foo.test'),
      proof,
      publicResolver.address,
      accounts[0].address,
    ])

    await expect(
      publicResolver.read.addr([namehash('foo.test')]) as Promise<Address>,
    ).resolves.toEqualAddress(accounts[0].address)
  })

  it('forbids setting an address if the resolver is not also set', async () => {
    const { dnsRegistrar } = await loadFixture()

    const proof = [
      hexEncodeSignedSet(rootRRSet()),
      hexEncodeSignedSet(
        claimRRSet({ name: 'foo.test', address: accounts[0].address }),
      ),
    ]

    await expect(
      dnsRegistrar.write.proveAndClaimWithResolver([
        dnsEncodeName('foo.test'),
        proof,
        zeroAddress,
        accounts[0].address,
      ]),
    ).toBeRevertedWithCustomError('PreconditionNotMet')
  })

  it('does not allow setting the owner to 0 with an empty record', async () => {
    const { dnsRegistrar } = await loadFixture()

    await expect(
      dnsRegistrar.write.proveAndClaim([dnsEncodeName('foo.test'), []]),
    ).toBeRevertedWithCustomError('NoOwnerRecordFound')
  })

  it('cannot claim name without TXT record', async () => {
    const { dnsRegistrar } = await loadFixture()
    const { address } = accounts[0]
    const rrset = claimRRSet({ name: 'foo.test', address })
    // change TXT to A
    rrset.sig.data.typeCovered = 'A'
    rrset.rrs[0] = {
      type: 'A',
      name: rrset.rrs[0].name,
      data: `a=${address}`,
    }
    await expect(
      dnsRegistrar.write.proveAndClaim([
        dnsEncodeName('foo.test'),
        [hexEncodeSignedSet(rootRRSet()), hexEncodeSignedSet(rrset)],
      ]),
    ).toBeRevertedWithCustomError('NoOwnerRecordFound')
  })

  describe('unrelated proof', () => {
    async function fixtureWithTestTld() {
      const { dnssec } = await loadFixture()
      const ensRegistry = await connection.viem.deployContract(
        'ENSRegistry',
        [],
      )
      const root = await connection.viem.deployContract('Root', [
        ensRegistry.address,
      ])

      await ensRegistry.write.setOwner([zeroHash, root.address])

      const suffixes = await connection.viem.deployContract(
        'SimplePublicSuffixList',
        [],
      )

      await suffixes.write.addPublicSuffixes([[dnsEncodeName('test')]])

      const dnsRegistrar = await connection.viem.deployContract(
        'DNSRegistrar',
        [
          [], // Previous registrars
          zeroAddress, // Resolver
          dnssec.address,
          suffixes.address,
          ensRegistry.address,
        ],
      )

      await root.write.setController([dnsRegistrar.address, true])

      return { dnssec, ensRegistry, root, suffixes, dnsRegistrar }
    }
    const loadFixtureWithTestTld = async () =>
      connection.networkHelpers.loadFixture(fixtureWithTestTld)

    it('cannot claim multiple names using single unrelated proof', async () => {
      const { ensRegistry, dnsRegistrar } = await loadFixtureWithTestTld()

      const alice = accounts[1]

      // Build sample proof for a DNS record with name `alice.test` that alice owns
      const proofForAliceDotTest = [
        hexEncodeSignedSet(rootRRSet()),
        hexEncodeSignedSet(
          claimRRSet({ name: 'alice.test', address: alice.address }),
        ),
      ]

      // This is the expected use case.
      // Using the proof for `alice.test`, can claim `alice.test`
      await dnsRegistrar.write.proveAndClaim([
        dnsEncodeName('alice.test'),
        proofForAliceDotTest,
      ])
      await expect(
        ensRegistry.read.owner([namehash('alice.test')]),
      ).resolves.toEqualAddress(alice.address)

      // Now using the same proof for `alice.test`, alice cannot also claim `foo.test`
      await expect(
        dnsRegistrar.write.proveAndClaim([
          dnsEncodeName('foo.test'),
          proofForAliceDotTest,
        ]),
      ).toBeRevertedWithCustomError('NoOwnerRecordFound')
    })

    it('cannot takeover claimed DNS domains using unrelated proof', async () => {
      const { ensRegistry, dnsRegistrar } = await loadFixtureWithTestTld()

      const alice = accounts[1]
      const bob = accounts[2]

      // Build sample proof for a DNS record with name `alice.test` that alice owns
      const proofForAliceDotTest = [
        hexEncodeSignedSet(rootRRSet()),
        hexEncodeSignedSet(
          claimRRSet({ name: 'alice.test', address: alice.address }),
        ),
      ]

      // Alice claims her domain
      await dnsRegistrar.write.proveAndClaim([
        dnsEncodeName('alice.test'),
        proofForAliceDotTest,
      ])
      await expect(
        ensRegistry.read.owner([namehash('alice.test')]),
      ).resolves.toEqualAddress(alice.address)

      // Build sample proof for a DNS record with name `bob.test` that bob owns
      const proofForBobDotTest = [
        hexEncodeSignedSet(rootRRSet()),
        hexEncodeSignedSet(
          claimRRSet({ name: 'bob.test', address: bob.address }),
        ),
      ]

      // Bob cannot claim alice's domain
      await expect(
        dnsRegistrar.write.proveAndClaim([
          dnsEncodeName('alice.test'),
          proofForBobDotTest,
        ]),
      ).toBeRevertedWithCustomError('NoOwnerRecordFound')
    })
  })
})
