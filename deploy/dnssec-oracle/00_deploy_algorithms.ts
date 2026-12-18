import { artifacts, deployScript } from '@rocketh'

export default deployScript(
  async ({ deploy, namedAccounts, network }) => {
    const { deployer } = namedAccounts

    await deploy('RSASHA1Algorithm', {
      account: deployer,
      artifact: artifacts.RSASHA1Algorithm,
      args: [],
    })

    await deploy('RSASHA256Algorithm', {
      account: deployer,
      artifact: artifacts.RSASHA256Algorithm,
      args: [],
    })

    await deploy('RSASHA512Algorithm', {
      account: deployer,
      artifact: artifacts.RSASHA512Algorithm,
      args: [],
    })

    await deploy('P256SHA256Algorithm', {
      account: deployer,
      artifact: artifacts.P256SHA256Algorithm,
      args: [],
    })

    await deploy('Ed25519Algorithm', {
      account: deployer,
      artifact: artifacts.Ed25519Algorithm,
      args: [],
    })

    await deploy('MLDSA44Algorithm', {
      account: deployer,
      artifact: artifacts.MLDSA44Algorithm,
      args: [],
    })

    if (network.tags?.test) {
      await deploy('DummyAlgorithm', {
        account: deployer,
        artifact: artifacts.DummyAlgorithm,
        args: [],
      })
    }
  },
  {
    id: 'dnssec-algorithms v1.0.0',
    tags: [
      'category:dnssec-oracle',
      'dnssec-algorithms',
      'RSASHA1Algorithm',
      'RSASHA256Algorithm',
      'RSASHA512Algorithm',
      'P256SHA256Algorithm',
      'Ed25519Algorithm',
      'MLDSA44Algorithm',
      'DummyAlgorithm',
    ],
    dependencies: [],
  },
)
