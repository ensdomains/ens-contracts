// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {MLDSA44} from "../dnssec-oracle/algorithms/MLDSA44.sol";

/// @dev Exposes both ML-DSA-44 verification interfaces for testing against FIPS 204 vectors.
contract TestMLDSA44 {
    function verify(
        bytes calldata pk,
        bytes calldata sig,
        bytes calldata ctx,
        bytes calldata message
    ) external pure returns (bool) {
        return MLDSA44.verify(pk, sig, ctx, message);
    }

    function verifyInternal(
        bytes calldata pk,
        bytes calldata sig,
        bytes calldata mPrime
    ) external pure returns (bool) {
        return MLDSA44.verifyInternal(pk, sig, mPrime);
    }
}
