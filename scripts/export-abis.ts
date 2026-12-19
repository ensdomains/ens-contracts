import { writeFileSync } from 'node:fs'
import { Interface } from 'ethers'
import { artifacts } from 'hardhat'

const contracts = [
  'BaseRegistrarImplementation',
  'BulkRenewal',
  'ENS',
  'ENSRegistry',
  'ENSRegistryWithFallback',
  'ExponentialPremiumPriceOracle',
  'ETHRegistrarController',
  'FIFSRegistrar',
  'IBaseRegistrar',
  'IPriceOracle',
  'LinearPremiumPriceOracle',
  'PublicResolver',
  'Resolver',
  'ReverseRegistrar',
  'StablePriceOracle',
  'TestRegistrar',
  'DNSRegistrar',
  'PublicSuffixList',
  'SimplePublicSuffixList',
  'TLDPublicSuffixList',
  'Root',
  'DNSSEC',
  'RSASHA256Algorithm',
  'RSASHA1Algorithm',
  'SHA256Digest',
  'SHA1Digest',
]

// Static CommonJS assignments also expose named imports to Node's ESM loader.
const lines = []
for (const name of contracts) {
  const { abi } = await artifacts.readArtifact(name)
  const fragments = new Interface(abi).format(true)
  lines.push(`exports.${name} = ${JSON.stringify(fragments)}`)
}

writeFileSync('build/index.cjs', lines.join('\n') + '\n')
