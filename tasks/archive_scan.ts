import fs from 'fs'
import type { NewTaskActionFunction } from 'hardhat/types/tasks'
import { loadDeployments } from 'rocketh'
import { archivedDeploymentPath } from '../hardhat.config.js'

const taskArchiveScan: NewTaskActionFunction = async (_, hre) => {
  const { networkName } = await hre.network.connect()
  const { deployments } = loadDeployments('deployments', networkName)
  const artifacts = Array.from(await hre.artifacts.getAllFullyQualifiedNames())

  for (const [name, deployment] of Object.entries(deployments)) {
    if (
      !deployment.receipt ||
      !deployment.bytecode ||
      deployment.bytecode === '0x'
    )
      continue

    const block = BigInt(deployment.receipt.blockNumber).toString()
    const archiveName = `${name}_${networkName}_${block}`
    const archivePath = `${archivedDeploymentPath}/${archiveName}.sol`
    if (fs.existsSync(archivePath)) {
      // Older saves could leave an empty directory or truncated JSON.
      const file = `${archivePath}/${archiveName}.json`
      const archived = JSON.parse(fs.readFileSync(file, 'utf8'))
      if (archived.contractName !== archiveName) {
        throw new Error(`Unexpected archive name in ${file}`)
      }
      continue
    }

    // A historical deployment may no longer match the current build.
    const contract = deployment.contractName ?? name
    const candidates = artifacts.filter((id) =>
      deployment.sourceName
        ? id === `${deployment.sourceName}:${contract}`
        : id.endsWith(`:${contract}`),
    )
    const matches = []
    for (const id of candidates) {
      const artifact = await hre.artifacts.readArtifact(id)
      if (artifact.bytecode === deployment.bytecode) matches.push(id)
    }
    if (matches.length !== 1) {
      console.warn(
        `Skipping ${name}: expected one matching artifact, found ${matches.length}`,
      )
      continue
    }

    await hre.tasks.getTask('save').run({
      contract: name,
      block,
      fullName: matches[0],
    })
  }
}

export default taskArchiveScan
