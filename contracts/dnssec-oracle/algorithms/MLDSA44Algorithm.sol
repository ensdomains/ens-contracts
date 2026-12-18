// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import "./Algorithm.sol";
import {MLDSA44} from "./MLDSA44.sol";

/// @title MLDSA44Algorithm
/// @notice DNSSEC algorithm 18, MLDSA44, draft-westerbaan-dnssec-mldsa.
/// @dev The DNSKEY public key field is the 1312-byte ML-DSA-44 public key and the RRSIG
///      signature field the 2420-byte signature, both in the FIPS 204 encodings. Signatures use
///      pure ML-DSA (not HashML-DSA) with an empty context string over the RFC 4034 section
///      3.1.8.1 signed data, which is what `DNSSECImpl` passes as `data`.
///
///      `MLDSA44` uses fixed memory from 0x80 upwards, so nothing may allocate memory before
///      the call; `verify` takes only calldata, which keeps it that way.
contract MLDSA44Algorithm is Algorithm {
    /// @dev Verifies a DNSSEC signature.
    /// @param key The DNSKEY RDATA: 4 byte header, then the 1312 byte public key.
    /// @param data The signed data to verify.
    /// @param signature The 2420 byte signature.
    /// @return True iff the signature is valid.
    function verify(
        bytes calldata key,
        bytes calldata data,
        bytes calldata signature
    ) external pure override returns (bool) {
        if (key.length != 4 + MLDSA44.PUBLIC_KEY_SIZE) {
            return false;
        }
        return MLDSA44.verify(key[4:], signature, key[0:0], data);
    }
}
