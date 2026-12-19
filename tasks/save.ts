import { exec as _exec } from 'child_process'
import { existsSync } from 'fs'
import fs from 'fs/promises'
import { promisify } from 'util'

import type { NewTaskActionFunction } from 'hardhat/types/tasks'

import { Artifact } from 'hardhat/types/artifacts'
import { archivedDeploymentPath } from '../hardhat.config.js'

const exec = promisify(_exec)

type SaveArgs = {
  contract: string
  block: string
  fullName?: string
}

const taskSave: NewTaskActionFunction<SaveArgs> = async (
  { contract, block, fullName },
  hre,
) => {
  // .addPositionalArgument({
  //   name: 'contract',
  //   description: 'The contract to save',
  // })
  // .addPositionalArgument({
  //   name: 'block',
  //   description: 'The block number the contract was deployed at',
  // })
  // .addPositionalArgument({
  //   name: 'fullName',
  //   description:
  //     '(Optional) The fully qualified name of the contract (e.g. contracts/resolvers/PublicResolver.sol:PublicResolver)',
  // })
  const { networkName } = await hre.network.connect()
  const network = networkName

  const artifactReference = fullName || contract
  const artifact = await hre.artifacts.readArtifact(artifactReference)

  const archiveName = `${contract}_${network}_${block}`
  const archivePath = `${archivedDeploymentPath}/${archiveName}.sol`

  if (existsSync(archivePath)) {
    throw new Error('Archive already exists')
  }

  const newArtifact: Artifact & {
    commitHash: string
    treeHash: string
  } = {
    ...artifact,
    contractName: archiveName,
    sourceName: archivePath.substring(2),
    commitHash: (await exec('git rev-parse HEAD')).stdout.trim(),
    treeHash: (
      await exec(`git rev-parse HEAD:${artifact.sourceName}`)
    ).stdout.trim(),
  }

  // The scanner skips existing archives. Publish the directory only after the write succeeds.
  const staging = await fs.mkdtemp(`${archivedDeploymentPath}/.save-`)
  try {
    await fs.writeFile(
      `${staging}/${archiveName}.json`,
      JSON.stringify(newArtifact, null, 2),
    )
    await fs.rename(staging, archivePath)
  } catch (error) {
    await fs.rm(staging, { recursive: true, force: true })
    throw error
  }
  console.log("Archived contract to '" + archivePath + "'")
}

export default taskSave
