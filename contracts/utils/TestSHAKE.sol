// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {SHAKE} from "../dnssec-oracle/SHAKE.sol";

/// @dev Exposes SHAKE128 and SHAKE256 for testing against an independent implementation.
contract TestSHAKE {
    function shake128(
        bytes calldata input,
        uint256 outLen
    ) external pure returns (bytes memory) {
        return _shake(input, SHAKE.RATE128, outLen);
    }

    function shake256(
        bytes calldata input,
        uint256 outLen
    ) external pure returns (bytes memory) {
        return _shake(input, SHAKE.RATE256, outLen);
    }

    /// @dev SHAKE128 of four inputs of at most 167 bytes each, computed together with
    ///      `permute4`; returns `blocks` blocks of output for each, concatenated.
    function shake128x4(
        bytes[4] calldata inputs,
        uint256 blocks
    ) external pure returns (bytes memory out) {
        SHAKE.init();
        uint256 rate = SHAKE.RATE128;
        uint256 buf = SHAKE.END;
        // Pad each input to one block, then interleave its lanes into slot m.
        uint256[25] memory lanes;
        assembly {
            mstore(0x40, add(buf, 0x1000))
        }
        for (uint256 m; m < 4; ++m) {
            bytes calldata input = inputs[m];
            require(input.length < rate);
            bytes memory block_ = new bytes(rate);
            for (uint256 i; i < input.length; ++i) {
                block_[i] = input[i];
            }
            block_[input.length] = 0x1f;
            block_[rate - 1] |= 0x80;
            for (uint256 i; i < rate / 8; ++i) {
                uint256 lane;
                for (uint256 b; b < 8; ++b) {
                    lane |= uint256(uint8(block_[i * 8 + b])) << (8 * b);
                }
                lanes[i] |= lane << (64 * m);
            }
        }
        for (uint256 i; i < 25; ++i) {
            uint256 lane = lanes[i];
            assembly {
                mstore(add(0x80, shl(5, i)), lane)
            }
        }
        out = new bytes(4 * blocks * rate);
        for (uint256 k; k < blocks; ++k) {
            SHAKE.permute4();
            for (uint256 m; m < 4; ++m) {
                for (uint256 i; i < rate; ++i) {
                    uint256 lane;
                    assembly {
                        lane := mload(add(0x80, shl(5, shr(3, i))))
                    }
                    out[(m * blocks + k) * rate + i] = bytes1(
                        uint8(lane >> (64 * m + 8 * (i % 8)))
                    );
                }
            }
        }
    }

    function _shake(
        bytes calldata input,
        uint256 rate,
        uint256 outLen
    ) internal pure returns (bytes memory out) {
        SHAKE.init();
        uint256 buf = SHAKE.END;
        uint256 outPtr = buf + input.length + rate + 32;
        // Each block writes whole words, up to 31 bytes past the rate.
        uint256 blocks = (outLen + rate - 1) / rate;
        assembly {
            calldatacopy(buf, input.offset, input.length)
            out := outPtr
            mstore(0x40, add(add(out, 0x40), mul(blocks, add(rate, 0x20))))
        }
        SHAKE.absorb(buf, input.length, rate);
        for (uint256 i; i < blocks; ++i) {
            if (i > 0) {
                SHAKE.permute();
            }
            SHAKE.squeezeWords(outPtr + 32 + i * rate, (rate + 31) / 32);
        }
        assembly {
            mstore(out, outLen)
        }
    }
}
