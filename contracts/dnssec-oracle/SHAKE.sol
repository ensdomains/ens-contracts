// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

/// @title SHAKE
/// @notice SHAKE128 and SHAKE256 (FIPS 202) for verifiers that need an extendable-output function.
/// @dev The EVM's KECCAK256 opcode cannot be used: it fixes the padding (0x01 rather than SHAKE's
///      0x1F), the rate (136 bytes) and the output length (32 bytes). This library implements the
///      Keccak-f[1600] permutation directly.
///
///      Everything lives at fixed memory addresses, so the permutation addresses lanes with
///      immediate offsets rather than computing them from a base pointer. The caller owns memory
///      from 0x80 upwards: `init` checks that nothing has been allocated yet, and the caller must
///      move the free memory pointer past `END` (and past any buffers of its own) before
///      Solidity allocates anything.
///
///      Layout, one 64-bit lane per 32-byte word (lane x + 5y at offset 32(x + 5y)):
///        STATE  [0x080, 0x3a0)  the state; holds the output after `permute`
///        TEMP   [0x3a0, 0x6c0)  the state after an odd round
///        -      [0x6c0, 0x760)  unused
///        RC     [0x760, 0xa60)  the 24 round constants, written by `init`
///
///      `permute4` runs four independent states at once, one per 64-bit slot of each lane word,
///      with the same layout.
///
///      Lanes are little-endian, as FIPS 202 specifies: byte i of the stream is byte (i mod 8) of
///      lane (i / 8), counting from the least significant byte.
library SHAKE {
    error MemoryInUse();

    uint256 internal constant STATE = 0x80;
    uint256 internal constant END = 0xa60;
    uint256 internal constant RATE128 = 168;
    uint256 internal constant RATE256 = 136;

    uint256 private constant TEMP = 0x3a0;
    uint256 private constant RC = 0x760;
    uint256 private constant M64 = 0xffffffffffffffff;
    /// @dev Multiplying a lane by 2^64 + 1 puts two copies side by side, so a rotation is one
    ///      shift of the product and a mask, and the lane is used only once.
    uint256 private constant DUP = 0x10000000000000001;
    /// @dev Multiplying a 64-bit value by REP4 copies it into all four slots.
    uint256 internal constant REP4 =
        0x0000000000000001000000000000000100000000000000010000000000000001;

    /// @dev Writes the round constants. Reverts if memory has already been allocated, since the
    ///      fixed layout would overwrite it.
    function init() internal pure {
        uint256 fmp;
        assembly {
            fmp := mload(0x40)
        }
        if (fmp != 0x80) {
            revert MemoryInUse();
        }
        assembly {
            mstore(0x760, 0x1)
            mstore(0x780, 0x8082)
            mstore(0x7a0, 0x800000000000808a)
            mstore(0x7c0, 0x8000000080008000)
            mstore(0x7e0, 0x808b)
            mstore(0x800, 0x80000001)
            mstore(0x820, 0x8000000080008081)
            mstore(0x840, 0x8000000000008009)
            mstore(0x860, 0x8a)
            mstore(0x880, 0x88)
            mstore(0x8a0, 0x80008009)
            mstore(0x8c0, 0x8000000a)
            mstore(0x8e0, 0x8000808b)
            mstore(0x900, 0x800000000000008b)
            mstore(0x920, 0x8000000000008089)
            mstore(0x940, 0x8000000000008003)
            mstore(0x960, 0x8000000000008002)
            mstore(0x980, 0x8000000000000080)
            mstore(0x9a0, 0x800a)
            mstore(0x9c0, 0x800000008000000a)
            mstore(0x9e0, 0x8000000080008081)
            mstore(0xa00, 0x8000000000008080)
            mstore(0xa20, 0x80000001)
            mstore(0xa40, 0x8000000080008008)
        }
    }

    /// @dev Applies Keccak-f[1600] to the state, two rounds per iteration: STATE to TEMP, then
    ///      TEMP back to STATE. The theta parities stay on the stack; rho, pi and chi are fused
    ///      into one pass per output row, which reads the five lanes it needs. Rotations use
    ///      DUP (see above).
    function permute() internal pure {
        assembly {
            for {
                let rcp := RC
            } lt(rcp, END) {
                rcp := add(rcp, 0x40)
            } {
                {
                    let d0, d1, d2, d3, d4
                    {
                        let c0 := xor(
                            xor(
                                xor(
                                    xor(mload(0x80), mload(0x120)),
                                    mload(0x1c0)
                                ),
                                mload(0x260)
                            ),
                            mload(0x300)
                        )
                        let c1 := xor(
                            xor(
                                xor(
                                    xor(mload(0xa0), mload(0x140)),
                                    mload(0x1e0)
                                ),
                                mload(0x280)
                            ),
                            mload(0x320)
                        )
                        let c2 := xor(
                            xor(
                                xor(
                                    xor(mload(0xc0), mload(0x160)),
                                    mload(0x200)
                                ),
                                mload(0x2a0)
                            ),
                            mload(0x340)
                        )
                        let c3 := xor(
                            xor(
                                xor(
                                    xor(mload(0xe0), mload(0x180)),
                                    mload(0x220)
                                ),
                                mload(0x2c0)
                            ),
                            mload(0x360)
                        )
                        let c4 := xor(
                            xor(
                                xor(
                                    xor(mload(0x100), mload(0x1a0)),
                                    mload(0x240)
                                ),
                                mload(0x2e0)
                            ),
                            mload(0x380)
                        )
                        d0 := xor(c4, and(shr(63, mul(c1, DUP)), M64))
                        d1 := xor(c0, and(shr(63, mul(c2, DUP)), M64))
                        d2 := xor(c1, and(shr(63, mul(c3, DUP)), M64))
                        d3 := xor(c2, and(shr(63, mul(c4, DUP)), M64))
                        d4 := xor(c3, and(shr(63, mul(c0, DUP)), M64))
                    }
                    {
                        let b0 := xor(mload(0x80), d0)
                        let b1 := and(
                            shr(20, mul(xor(mload(0x140), d1), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(21, mul(xor(mload(0x200), d2), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(43, mul(xor(mload(0x2c0), d3), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(50, mul(xor(mload(0x380), d4), DUP)),
                            M64
                        )
                        mstore(
                            0x3a0,
                            xor(xor(b0, and(not(b1), b2)), mload(rcp))
                        )
                        mstore(0x3c0, xor(b1, and(not(b2), b3)))
                        mstore(0x3e0, xor(b2, and(not(b3), b4)))
                        mstore(0x400, xor(b3, and(not(b4), b0)))
                        mstore(0x420, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := and(
                            shr(36, mul(xor(mload(0xe0), d3), DUP)),
                            M64
                        )
                        let b1 := and(
                            shr(44, mul(xor(mload(0x1a0), d4), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(61, mul(xor(mload(0x1c0), d0), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(19, mul(xor(mload(0x280), d1), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(3, mul(xor(mload(0x340), d2), DUP)),
                            M64
                        )
                        mstore(0x440, xor(b0, and(not(b1), b2)))
                        mstore(0x460, xor(b1, and(not(b2), b3)))
                        mstore(0x480, xor(b2, and(not(b3), b4)))
                        mstore(0x4a0, xor(b3, and(not(b4), b0)))
                        mstore(0x4c0, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := and(
                            shr(63, mul(xor(mload(0xa0), d1), DUP)),
                            M64
                        )
                        let b1 := and(
                            shr(58, mul(xor(mload(0x160), d2), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(39, mul(xor(mload(0x220), d3), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(56, mul(xor(mload(0x2e0), d4), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(46, mul(xor(mload(0x300), d0), DUP)),
                            M64
                        )
                        mstore(0x4e0, xor(b0, and(not(b1), b2)))
                        mstore(0x500, xor(b1, and(not(b2), b3)))
                        mstore(0x520, xor(b2, and(not(b3), b4)))
                        mstore(0x540, xor(b3, and(not(b4), b0)))
                        mstore(0x560, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := and(
                            shr(37, mul(xor(mload(0x100), d4), DUP)),
                            M64
                        )
                        let b1 := and(
                            shr(28, mul(xor(mload(0x120), d0), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(54, mul(xor(mload(0x1e0), d1), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(49, mul(xor(mload(0x2a0), d2), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(8, mul(xor(mload(0x360), d3), DUP)),
                            M64
                        )
                        mstore(0x580, xor(b0, and(not(b1), b2)))
                        mstore(0x5a0, xor(b1, and(not(b2), b3)))
                        mstore(0x5c0, xor(b2, and(not(b3), b4)))
                        mstore(0x5e0, xor(b3, and(not(b4), b0)))
                        mstore(0x600, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := and(
                            shr(2, mul(xor(mload(0xc0), d2), DUP)),
                            M64
                        )
                        let b1 := and(
                            shr(9, mul(xor(mload(0x180), d3), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(25, mul(xor(mload(0x240), d4), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(23, mul(xor(mload(0x260), d0), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(62, mul(xor(mload(0x320), d1), DUP)),
                            M64
                        )
                        mstore(0x620, xor(b0, and(not(b1), b2)))
                        mstore(0x640, xor(b1, and(not(b2), b3)))
                        mstore(0x660, xor(b2, and(not(b3), b4)))
                        mstore(0x680, xor(b3, and(not(b4), b0)))
                        mstore(0x6a0, xor(b4, and(not(b0), b1)))
                    }
                }
                {
                    let d0, d1, d2, d3, d4
                    {
                        let c0 := xor(
                            xor(
                                xor(
                                    xor(mload(0x3a0), mload(0x440)),
                                    mload(0x4e0)
                                ),
                                mload(0x580)
                            ),
                            mload(0x620)
                        )
                        let c1 := xor(
                            xor(
                                xor(
                                    xor(mload(0x3c0), mload(0x460)),
                                    mload(0x500)
                                ),
                                mload(0x5a0)
                            ),
                            mload(0x640)
                        )
                        let c2 := xor(
                            xor(
                                xor(
                                    xor(mload(0x3e0), mload(0x480)),
                                    mload(0x520)
                                ),
                                mload(0x5c0)
                            ),
                            mload(0x660)
                        )
                        let c3 := xor(
                            xor(
                                xor(
                                    xor(mload(0x400), mload(0x4a0)),
                                    mload(0x540)
                                ),
                                mload(0x5e0)
                            ),
                            mload(0x680)
                        )
                        let c4 := xor(
                            xor(
                                xor(
                                    xor(mload(0x420), mload(0x4c0)),
                                    mload(0x560)
                                ),
                                mload(0x600)
                            ),
                            mload(0x6a0)
                        )
                        d0 := xor(c4, and(shr(63, mul(c1, DUP)), M64))
                        d1 := xor(c0, and(shr(63, mul(c2, DUP)), M64))
                        d2 := xor(c1, and(shr(63, mul(c3, DUP)), M64))
                        d3 := xor(c2, and(shr(63, mul(c4, DUP)), M64))
                        d4 := xor(c3, and(shr(63, mul(c0, DUP)), M64))
                    }
                    {
                        let b0 := xor(mload(0x3a0), d0)
                        let b1 := and(
                            shr(20, mul(xor(mload(0x460), d1), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(21, mul(xor(mload(0x520), d2), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(43, mul(xor(mload(0x5e0), d3), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(50, mul(xor(mload(0x6a0), d4), DUP)),
                            M64
                        )
                        mstore(
                            0x80,
                            xor(
                                xor(b0, and(not(b1), b2)),
                                mload(add(rcp, 0x20))
                            )
                        )
                        mstore(0xa0, xor(b1, and(not(b2), b3)))
                        mstore(0xc0, xor(b2, and(not(b3), b4)))
                        mstore(0xe0, xor(b3, and(not(b4), b0)))
                        mstore(0x100, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := and(
                            shr(36, mul(xor(mload(0x400), d3), DUP)),
                            M64
                        )
                        let b1 := and(
                            shr(44, mul(xor(mload(0x4c0), d4), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(61, mul(xor(mload(0x4e0), d0), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(19, mul(xor(mload(0x5a0), d1), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(3, mul(xor(mload(0x660), d2), DUP)),
                            M64
                        )
                        mstore(0x120, xor(b0, and(not(b1), b2)))
                        mstore(0x140, xor(b1, and(not(b2), b3)))
                        mstore(0x160, xor(b2, and(not(b3), b4)))
                        mstore(0x180, xor(b3, and(not(b4), b0)))
                        mstore(0x1a0, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := and(
                            shr(63, mul(xor(mload(0x3c0), d1), DUP)),
                            M64
                        )
                        let b1 := and(
                            shr(58, mul(xor(mload(0x480), d2), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(39, mul(xor(mload(0x540), d3), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(56, mul(xor(mload(0x600), d4), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(46, mul(xor(mload(0x620), d0), DUP)),
                            M64
                        )
                        mstore(0x1c0, xor(b0, and(not(b1), b2)))
                        mstore(0x1e0, xor(b1, and(not(b2), b3)))
                        mstore(0x200, xor(b2, and(not(b3), b4)))
                        mstore(0x220, xor(b3, and(not(b4), b0)))
                        mstore(0x240, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := and(
                            shr(37, mul(xor(mload(0x420), d4), DUP)),
                            M64
                        )
                        let b1 := and(
                            shr(28, mul(xor(mload(0x440), d0), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(54, mul(xor(mload(0x500), d1), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(49, mul(xor(mload(0x5c0), d2), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(8, mul(xor(mload(0x680), d3), DUP)),
                            M64
                        )
                        mstore(0x260, xor(b0, and(not(b1), b2)))
                        mstore(0x280, xor(b1, and(not(b2), b3)))
                        mstore(0x2a0, xor(b2, and(not(b3), b4)))
                        mstore(0x2c0, xor(b3, and(not(b4), b0)))
                        mstore(0x2e0, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := and(
                            shr(2, mul(xor(mload(0x3e0), d2), DUP)),
                            M64
                        )
                        let b1 := and(
                            shr(9, mul(xor(mload(0x4a0), d3), DUP)),
                            M64
                        )
                        let b2 := and(
                            shr(25, mul(xor(mload(0x560), d4), DUP)),
                            M64
                        )
                        let b3 := and(
                            shr(23, mul(xor(mload(0x580), d0), DUP)),
                            M64
                        )
                        let b4 := and(
                            shr(62, mul(xor(mload(0x640), d1), DUP)),
                            M64
                        )
                        mstore(0x300, xor(b0, and(not(b1), b2)))
                        mstore(0x320, xor(b1, and(not(b2), b3)))
                        mstore(0x340, xor(b2, and(not(b3), b4)))
                        mstore(0x360, xor(b3, and(not(b4), b0)))
                        mstore(0x380, xor(b4, and(not(b0), b1)))
                    }
                }
            }
        }
    }

    /// @dev Applies Keccak-f[1600] to four states at once, one per 64-bit slot of each lane
    ///      word (slot m is bits 64m to 64m + 63). The bitwise steps act on all four slots
    ///      together; rotations shift the whole word and mask off what crosses a slot boundary.
    ///      Costs little more than `permute`, so four independent SHAKE instances run for about
    ///      the price of one.
    function permute4() internal pure {
        assembly {
            for {
                let rcp := RC
            } lt(rcp, END) {
                rcp := add(rcp, 0x40)
            } {
                {
                    let d0, d1, d2, d3, d4
                    {
                        let c0 := xor(
                            xor(
                                xor(
                                    xor(mload(0x80), mload(0x120)),
                                    mload(0x1c0)
                                ),
                                mload(0x260)
                            ),
                            mload(0x300)
                        )
                        let c1 := xor(
                            xor(
                                xor(
                                    xor(mload(0xa0), mload(0x140)),
                                    mload(0x1e0)
                                ),
                                mload(0x280)
                            ),
                            mload(0x320)
                        )
                        let c2 := xor(
                            xor(
                                xor(
                                    xor(mload(0xc0), mload(0x160)),
                                    mload(0x200)
                                ),
                                mload(0x2a0)
                            ),
                            mload(0x340)
                        )
                        let c3 := xor(
                            xor(
                                xor(
                                    xor(mload(0xe0), mload(0x180)),
                                    mload(0x220)
                                ),
                                mload(0x2c0)
                            ),
                            mload(0x360)
                        )
                        let c4 := xor(
                            xor(
                                xor(
                                    xor(mload(0x100), mload(0x1a0)),
                                    mload(0x240)
                                ),
                                mload(0x2e0)
                            ),
                            mload(0x380)
                        )
                        d0 := xor(
                            c4,
                            or(
                                and(
                                    shl(1, c1),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c1),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                        d1 := xor(
                            c0,
                            or(
                                and(
                                    shl(1, c2),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c2),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                        d2 := xor(
                            c1,
                            or(
                                and(
                                    shl(1, c3),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c3),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                        d3 := xor(
                            c2,
                            or(
                                and(
                                    shl(1, c4),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c4),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                        d4 := xor(
                            c3,
                            or(
                                and(
                                    shl(1, c0),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c0),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                    }
                    {
                        let b0 := xor(mload(0x80), d0)
                        let b1 := xor(mload(0x140), d1)
                        b1 := or(
                            and(
                                shl(44, b1),
                                0xfffff00000000000fffff00000000000fffff00000000000fffff00000000000
                            ),
                            and(
                                shr(20, b1),
                                not(
                                    0xfffff00000000000fffff00000000000fffff00000000000fffff00000000000
                                )
                            )
                        )
                        let b2 := xor(mload(0x200), d2)
                        b2 := or(
                            and(
                                shl(43, b2),
                                0xfffff80000000000fffff80000000000fffff80000000000fffff80000000000
                            ),
                            and(
                                shr(21, b2),
                                not(
                                    0xfffff80000000000fffff80000000000fffff80000000000fffff80000000000
                                )
                            )
                        )
                        let b3 := xor(mload(0x2c0), d3)
                        b3 := or(
                            and(
                                shl(21, b3),
                                0xffffffffffe00000ffffffffffe00000ffffffffffe00000ffffffffffe00000
                            ),
                            and(
                                shr(43, b3),
                                not(
                                    0xffffffffffe00000ffffffffffe00000ffffffffffe00000ffffffffffe00000
                                )
                            )
                        )
                        let b4 := xor(mload(0x380), d4)
                        b4 := or(
                            and(
                                shl(14, b4),
                                0xffffffffffffc000ffffffffffffc000ffffffffffffc000ffffffffffffc000
                            ),
                            and(
                                shr(50, b4),
                                not(
                                    0xffffffffffffc000ffffffffffffc000ffffffffffffc000ffffffffffffc000
                                )
                            )
                        )
                        mstore(
                            0x3a0,
                            xor(
                                xor(b0, and(not(b1), b2)),
                                mul(mload(rcp), REP4)
                            )
                        )
                        mstore(0x3c0, xor(b1, and(not(b2), b3)))
                        mstore(0x3e0, xor(b2, and(not(b3), b4)))
                        mstore(0x400, xor(b3, and(not(b4), b0)))
                        mstore(0x420, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := xor(mload(0xe0), d3)
                        b0 := or(
                            and(
                                shl(28, b0),
                                0xfffffffff0000000fffffffff0000000fffffffff0000000fffffffff0000000
                            ),
                            and(
                                shr(36, b0),
                                not(
                                    0xfffffffff0000000fffffffff0000000fffffffff0000000fffffffff0000000
                                )
                            )
                        )
                        let b1 := xor(mload(0x1a0), d4)
                        b1 := or(
                            and(
                                shl(20, b1),
                                0xfffffffffff00000fffffffffff00000fffffffffff00000fffffffffff00000
                            ),
                            and(
                                shr(44, b1),
                                not(
                                    0xfffffffffff00000fffffffffff00000fffffffffff00000fffffffffff00000
                                )
                            )
                        )
                        let b2 := xor(mload(0x1c0), d0)
                        b2 := or(
                            and(
                                shl(3, b2),
                                0xfffffffffffffff8fffffffffffffff8fffffffffffffff8fffffffffffffff8
                            ),
                            and(
                                shr(61, b2),
                                not(
                                    0xfffffffffffffff8fffffffffffffff8fffffffffffffff8fffffffffffffff8
                                )
                            )
                        )
                        let b3 := xor(mload(0x280), d1)
                        b3 := or(
                            and(
                                shl(45, b3),
                                0xffffe00000000000ffffe00000000000ffffe00000000000ffffe00000000000
                            ),
                            and(
                                shr(19, b3),
                                not(
                                    0xffffe00000000000ffffe00000000000ffffe00000000000ffffe00000000000
                                )
                            )
                        )
                        let b4 := xor(mload(0x340), d2)
                        b4 := or(
                            and(
                                shl(61, b4),
                                0xe000000000000000e000000000000000e000000000000000e000000000000000
                            ),
                            and(
                                shr(3, b4),
                                not(
                                    0xe000000000000000e000000000000000e000000000000000e000000000000000
                                )
                            )
                        )
                        mstore(0x440, xor(b0, and(not(b1), b2)))
                        mstore(0x460, xor(b1, and(not(b2), b3)))
                        mstore(0x480, xor(b2, and(not(b3), b4)))
                        mstore(0x4a0, xor(b3, and(not(b4), b0)))
                        mstore(0x4c0, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := xor(mload(0xa0), d1)
                        b0 := or(
                            and(
                                shl(1, b0),
                                0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                            ),
                            and(
                                shr(63, b0),
                                not(
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                )
                            )
                        )
                        let b1 := xor(mload(0x160), d2)
                        b1 := or(
                            and(
                                shl(6, b1),
                                0xffffffffffffffc0ffffffffffffffc0ffffffffffffffc0ffffffffffffffc0
                            ),
                            and(
                                shr(58, b1),
                                not(
                                    0xffffffffffffffc0ffffffffffffffc0ffffffffffffffc0ffffffffffffffc0
                                )
                            )
                        )
                        let b2 := xor(mload(0x220), d3)
                        b2 := or(
                            and(
                                shl(25, b2),
                                0xfffffffffe000000fffffffffe000000fffffffffe000000fffffffffe000000
                            ),
                            and(
                                shr(39, b2),
                                not(
                                    0xfffffffffe000000fffffffffe000000fffffffffe000000fffffffffe000000
                                )
                            )
                        )
                        let b3 := xor(mload(0x2e0), d4)
                        b3 := or(
                            and(
                                shl(8, b3),
                                0xffffffffffffff00ffffffffffffff00ffffffffffffff00ffffffffffffff00
                            ),
                            and(
                                shr(56, b3),
                                not(
                                    0xffffffffffffff00ffffffffffffff00ffffffffffffff00ffffffffffffff00
                                )
                            )
                        )
                        let b4 := xor(mload(0x300), d0)
                        b4 := or(
                            and(
                                shl(18, b4),
                                0xfffffffffffc0000fffffffffffc0000fffffffffffc0000fffffffffffc0000
                            ),
                            and(
                                shr(46, b4),
                                not(
                                    0xfffffffffffc0000fffffffffffc0000fffffffffffc0000fffffffffffc0000
                                )
                            )
                        )
                        mstore(0x4e0, xor(b0, and(not(b1), b2)))
                        mstore(0x500, xor(b1, and(not(b2), b3)))
                        mstore(0x520, xor(b2, and(not(b3), b4)))
                        mstore(0x540, xor(b3, and(not(b4), b0)))
                        mstore(0x560, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := xor(mload(0x100), d4)
                        b0 := or(
                            and(
                                shl(27, b0),
                                0xfffffffff8000000fffffffff8000000fffffffff8000000fffffffff8000000
                            ),
                            and(
                                shr(37, b0),
                                not(
                                    0xfffffffff8000000fffffffff8000000fffffffff8000000fffffffff8000000
                                )
                            )
                        )
                        let b1 := xor(mload(0x120), d0)
                        b1 := or(
                            and(
                                shl(36, b1),
                                0xfffffff000000000fffffff000000000fffffff000000000fffffff000000000
                            ),
                            and(
                                shr(28, b1),
                                not(
                                    0xfffffff000000000fffffff000000000fffffff000000000fffffff000000000
                                )
                            )
                        )
                        let b2 := xor(mload(0x1e0), d1)
                        b2 := or(
                            and(
                                shl(10, b2),
                                0xfffffffffffffc00fffffffffffffc00fffffffffffffc00fffffffffffffc00
                            ),
                            and(
                                shr(54, b2),
                                not(
                                    0xfffffffffffffc00fffffffffffffc00fffffffffffffc00fffffffffffffc00
                                )
                            )
                        )
                        let b3 := xor(mload(0x2a0), d2)
                        b3 := or(
                            and(
                                shl(15, b3),
                                0xffffffffffff8000ffffffffffff8000ffffffffffff8000ffffffffffff8000
                            ),
                            and(
                                shr(49, b3),
                                not(
                                    0xffffffffffff8000ffffffffffff8000ffffffffffff8000ffffffffffff8000
                                )
                            )
                        )
                        let b4 := xor(mload(0x360), d3)
                        b4 := or(
                            and(
                                shl(56, b4),
                                0xff00000000000000ff00000000000000ff00000000000000ff00000000000000
                            ),
                            and(
                                shr(8, b4),
                                not(
                                    0xff00000000000000ff00000000000000ff00000000000000ff00000000000000
                                )
                            )
                        )
                        mstore(0x580, xor(b0, and(not(b1), b2)))
                        mstore(0x5a0, xor(b1, and(not(b2), b3)))
                        mstore(0x5c0, xor(b2, and(not(b3), b4)))
                        mstore(0x5e0, xor(b3, and(not(b4), b0)))
                        mstore(0x600, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := xor(mload(0xc0), d2)
                        b0 := or(
                            and(
                                shl(62, b0),
                                0xc000000000000000c000000000000000c000000000000000c000000000000000
                            ),
                            and(
                                shr(2, b0),
                                not(
                                    0xc000000000000000c000000000000000c000000000000000c000000000000000
                                )
                            )
                        )
                        let b1 := xor(mload(0x180), d3)
                        b1 := or(
                            and(
                                shl(55, b1),
                                0xff80000000000000ff80000000000000ff80000000000000ff80000000000000
                            ),
                            and(
                                shr(9, b1),
                                not(
                                    0xff80000000000000ff80000000000000ff80000000000000ff80000000000000
                                )
                            )
                        )
                        let b2 := xor(mload(0x240), d4)
                        b2 := or(
                            and(
                                shl(39, b2),
                                0xffffff8000000000ffffff8000000000ffffff8000000000ffffff8000000000
                            ),
                            and(
                                shr(25, b2),
                                not(
                                    0xffffff8000000000ffffff8000000000ffffff8000000000ffffff8000000000
                                )
                            )
                        )
                        let b3 := xor(mload(0x260), d0)
                        b3 := or(
                            and(
                                shl(41, b3),
                                0xfffffe0000000000fffffe0000000000fffffe0000000000fffffe0000000000
                            ),
                            and(
                                shr(23, b3),
                                not(
                                    0xfffffe0000000000fffffe0000000000fffffe0000000000fffffe0000000000
                                )
                            )
                        )
                        let b4 := xor(mload(0x320), d1)
                        b4 := or(
                            and(
                                shl(2, b4),
                                0xfffffffffffffffcfffffffffffffffcfffffffffffffffcfffffffffffffffc
                            ),
                            and(
                                shr(62, b4),
                                not(
                                    0xfffffffffffffffcfffffffffffffffcfffffffffffffffcfffffffffffffffc
                                )
                            )
                        )
                        mstore(0x620, xor(b0, and(not(b1), b2)))
                        mstore(0x640, xor(b1, and(not(b2), b3)))
                        mstore(0x660, xor(b2, and(not(b3), b4)))
                        mstore(0x680, xor(b3, and(not(b4), b0)))
                        mstore(0x6a0, xor(b4, and(not(b0), b1)))
                    }
                }
                {
                    let d0, d1, d2, d3, d4
                    {
                        let c0 := xor(
                            xor(
                                xor(
                                    xor(mload(0x3a0), mload(0x440)),
                                    mload(0x4e0)
                                ),
                                mload(0x580)
                            ),
                            mload(0x620)
                        )
                        let c1 := xor(
                            xor(
                                xor(
                                    xor(mload(0x3c0), mload(0x460)),
                                    mload(0x500)
                                ),
                                mload(0x5a0)
                            ),
                            mload(0x640)
                        )
                        let c2 := xor(
                            xor(
                                xor(
                                    xor(mload(0x3e0), mload(0x480)),
                                    mload(0x520)
                                ),
                                mload(0x5c0)
                            ),
                            mload(0x660)
                        )
                        let c3 := xor(
                            xor(
                                xor(
                                    xor(mload(0x400), mload(0x4a0)),
                                    mload(0x540)
                                ),
                                mload(0x5e0)
                            ),
                            mload(0x680)
                        )
                        let c4 := xor(
                            xor(
                                xor(
                                    xor(mload(0x420), mload(0x4c0)),
                                    mload(0x560)
                                ),
                                mload(0x600)
                            ),
                            mload(0x6a0)
                        )
                        d0 := xor(
                            c4,
                            or(
                                and(
                                    shl(1, c1),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c1),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                        d1 := xor(
                            c0,
                            or(
                                and(
                                    shl(1, c2),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c2),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                        d2 := xor(
                            c1,
                            or(
                                and(
                                    shl(1, c3),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c3),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                        d3 := xor(
                            c2,
                            or(
                                and(
                                    shl(1, c4),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c4),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                        d4 := xor(
                            c3,
                            or(
                                and(
                                    shl(1, c0),
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                ),
                                and(
                                    shr(63, c0),
                                    not(
                                        0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                    )
                                )
                            )
                        )
                    }
                    {
                        let b0 := xor(mload(0x3a0), d0)
                        let b1 := xor(mload(0x460), d1)
                        b1 := or(
                            and(
                                shl(44, b1),
                                0xfffff00000000000fffff00000000000fffff00000000000fffff00000000000
                            ),
                            and(
                                shr(20, b1),
                                not(
                                    0xfffff00000000000fffff00000000000fffff00000000000fffff00000000000
                                )
                            )
                        )
                        let b2 := xor(mload(0x520), d2)
                        b2 := or(
                            and(
                                shl(43, b2),
                                0xfffff80000000000fffff80000000000fffff80000000000fffff80000000000
                            ),
                            and(
                                shr(21, b2),
                                not(
                                    0xfffff80000000000fffff80000000000fffff80000000000fffff80000000000
                                )
                            )
                        )
                        let b3 := xor(mload(0x5e0), d3)
                        b3 := or(
                            and(
                                shl(21, b3),
                                0xffffffffffe00000ffffffffffe00000ffffffffffe00000ffffffffffe00000
                            ),
                            and(
                                shr(43, b3),
                                not(
                                    0xffffffffffe00000ffffffffffe00000ffffffffffe00000ffffffffffe00000
                                )
                            )
                        )
                        let b4 := xor(mload(0x6a0), d4)
                        b4 := or(
                            and(
                                shl(14, b4),
                                0xffffffffffffc000ffffffffffffc000ffffffffffffc000ffffffffffffc000
                            ),
                            and(
                                shr(50, b4),
                                not(
                                    0xffffffffffffc000ffffffffffffc000ffffffffffffc000ffffffffffffc000
                                )
                            )
                        )
                        mstore(
                            0x80,
                            xor(
                                xor(b0, and(not(b1), b2)),
                                mul(mload(add(rcp, 0x20)), REP4)
                            )
                        )
                        mstore(0xa0, xor(b1, and(not(b2), b3)))
                        mstore(0xc0, xor(b2, and(not(b3), b4)))
                        mstore(0xe0, xor(b3, and(not(b4), b0)))
                        mstore(0x100, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := xor(mload(0x400), d3)
                        b0 := or(
                            and(
                                shl(28, b0),
                                0xfffffffff0000000fffffffff0000000fffffffff0000000fffffffff0000000
                            ),
                            and(
                                shr(36, b0),
                                not(
                                    0xfffffffff0000000fffffffff0000000fffffffff0000000fffffffff0000000
                                )
                            )
                        )
                        let b1 := xor(mload(0x4c0), d4)
                        b1 := or(
                            and(
                                shl(20, b1),
                                0xfffffffffff00000fffffffffff00000fffffffffff00000fffffffffff00000
                            ),
                            and(
                                shr(44, b1),
                                not(
                                    0xfffffffffff00000fffffffffff00000fffffffffff00000fffffffffff00000
                                )
                            )
                        )
                        let b2 := xor(mload(0x4e0), d0)
                        b2 := or(
                            and(
                                shl(3, b2),
                                0xfffffffffffffff8fffffffffffffff8fffffffffffffff8fffffffffffffff8
                            ),
                            and(
                                shr(61, b2),
                                not(
                                    0xfffffffffffffff8fffffffffffffff8fffffffffffffff8fffffffffffffff8
                                )
                            )
                        )
                        let b3 := xor(mload(0x5a0), d1)
                        b3 := or(
                            and(
                                shl(45, b3),
                                0xffffe00000000000ffffe00000000000ffffe00000000000ffffe00000000000
                            ),
                            and(
                                shr(19, b3),
                                not(
                                    0xffffe00000000000ffffe00000000000ffffe00000000000ffffe00000000000
                                )
                            )
                        )
                        let b4 := xor(mload(0x660), d2)
                        b4 := or(
                            and(
                                shl(61, b4),
                                0xe000000000000000e000000000000000e000000000000000e000000000000000
                            ),
                            and(
                                shr(3, b4),
                                not(
                                    0xe000000000000000e000000000000000e000000000000000e000000000000000
                                )
                            )
                        )
                        mstore(0x120, xor(b0, and(not(b1), b2)))
                        mstore(0x140, xor(b1, and(not(b2), b3)))
                        mstore(0x160, xor(b2, and(not(b3), b4)))
                        mstore(0x180, xor(b3, and(not(b4), b0)))
                        mstore(0x1a0, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := xor(mload(0x3c0), d1)
                        b0 := or(
                            and(
                                shl(1, b0),
                                0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                            ),
                            and(
                                shr(63, b0),
                                not(
                                    0xfffffffffffffffefffffffffffffffefffffffffffffffefffffffffffffffe
                                )
                            )
                        )
                        let b1 := xor(mload(0x480), d2)
                        b1 := or(
                            and(
                                shl(6, b1),
                                0xffffffffffffffc0ffffffffffffffc0ffffffffffffffc0ffffffffffffffc0
                            ),
                            and(
                                shr(58, b1),
                                not(
                                    0xffffffffffffffc0ffffffffffffffc0ffffffffffffffc0ffffffffffffffc0
                                )
                            )
                        )
                        let b2 := xor(mload(0x540), d3)
                        b2 := or(
                            and(
                                shl(25, b2),
                                0xfffffffffe000000fffffffffe000000fffffffffe000000fffffffffe000000
                            ),
                            and(
                                shr(39, b2),
                                not(
                                    0xfffffffffe000000fffffffffe000000fffffffffe000000fffffffffe000000
                                )
                            )
                        )
                        let b3 := xor(mload(0x600), d4)
                        b3 := or(
                            and(
                                shl(8, b3),
                                0xffffffffffffff00ffffffffffffff00ffffffffffffff00ffffffffffffff00
                            ),
                            and(
                                shr(56, b3),
                                not(
                                    0xffffffffffffff00ffffffffffffff00ffffffffffffff00ffffffffffffff00
                                )
                            )
                        )
                        let b4 := xor(mload(0x620), d0)
                        b4 := or(
                            and(
                                shl(18, b4),
                                0xfffffffffffc0000fffffffffffc0000fffffffffffc0000fffffffffffc0000
                            ),
                            and(
                                shr(46, b4),
                                not(
                                    0xfffffffffffc0000fffffffffffc0000fffffffffffc0000fffffffffffc0000
                                )
                            )
                        )
                        mstore(0x1c0, xor(b0, and(not(b1), b2)))
                        mstore(0x1e0, xor(b1, and(not(b2), b3)))
                        mstore(0x200, xor(b2, and(not(b3), b4)))
                        mstore(0x220, xor(b3, and(not(b4), b0)))
                        mstore(0x240, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := xor(mload(0x420), d4)
                        b0 := or(
                            and(
                                shl(27, b0),
                                0xfffffffff8000000fffffffff8000000fffffffff8000000fffffffff8000000
                            ),
                            and(
                                shr(37, b0),
                                not(
                                    0xfffffffff8000000fffffffff8000000fffffffff8000000fffffffff8000000
                                )
                            )
                        )
                        let b1 := xor(mload(0x440), d0)
                        b1 := or(
                            and(
                                shl(36, b1),
                                0xfffffff000000000fffffff000000000fffffff000000000fffffff000000000
                            ),
                            and(
                                shr(28, b1),
                                not(
                                    0xfffffff000000000fffffff000000000fffffff000000000fffffff000000000
                                )
                            )
                        )
                        let b2 := xor(mload(0x500), d1)
                        b2 := or(
                            and(
                                shl(10, b2),
                                0xfffffffffffffc00fffffffffffffc00fffffffffffffc00fffffffffffffc00
                            ),
                            and(
                                shr(54, b2),
                                not(
                                    0xfffffffffffffc00fffffffffffffc00fffffffffffffc00fffffffffffffc00
                                )
                            )
                        )
                        let b3 := xor(mload(0x5c0), d2)
                        b3 := or(
                            and(
                                shl(15, b3),
                                0xffffffffffff8000ffffffffffff8000ffffffffffff8000ffffffffffff8000
                            ),
                            and(
                                shr(49, b3),
                                not(
                                    0xffffffffffff8000ffffffffffff8000ffffffffffff8000ffffffffffff8000
                                )
                            )
                        )
                        let b4 := xor(mload(0x680), d3)
                        b4 := or(
                            and(
                                shl(56, b4),
                                0xff00000000000000ff00000000000000ff00000000000000ff00000000000000
                            ),
                            and(
                                shr(8, b4),
                                not(
                                    0xff00000000000000ff00000000000000ff00000000000000ff00000000000000
                                )
                            )
                        )
                        mstore(0x260, xor(b0, and(not(b1), b2)))
                        mstore(0x280, xor(b1, and(not(b2), b3)))
                        mstore(0x2a0, xor(b2, and(not(b3), b4)))
                        mstore(0x2c0, xor(b3, and(not(b4), b0)))
                        mstore(0x2e0, xor(b4, and(not(b0), b1)))
                    }
                    {
                        let b0 := xor(mload(0x3e0), d2)
                        b0 := or(
                            and(
                                shl(62, b0),
                                0xc000000000000000c000000000000000c000000000000000c000000000000000
                            ),
                            and(
                                shr(2, b0),
                                not(
                                    0xc000000000000000c000000000000000c000000000000000c000000000000000
                                )
                            )
                        )
                        let b1 := xor(mload(0x4a0), d3)
                        b1 := or(
                            and(
                                shl(55, b1),
                                0xff80000000000000ff80000000000000ff80000000000000ff80000000000000
                            ),
                            and(
                                shr(9, b1),
                                not(
                                    0xff80000000000000ff80000000000000ff80000000000000ff80000000000000
                                )
                            )
                        )
                        let b2 := xor(mload(0x560), d4)
                        b2 := or(
                            and(
                                shl(39, b2),
                                0xffffff8000000000ffffff8000000000ffffff8000000000ffffff8000000000
                            ),
                            and(
                                shr(25, b2),
                                not(
                                    0xffffff8000000000ffffff8000000000ffffff8000000000ffffff8000000000
                                )
                            )
                        )
                        let b3 := xor(mload(0x580), d0)
                        b3 := or(
                            and(
                                shl(41, b3),
                                0xfffffe0000000000fffffe0000000000fffffe0000000000fffffe0000000000
                            ),
                            and(
                                shr(23, b3),
                                not(
                                    0xfffffe0000000000fffffe0000000000fffffe0000000000fffffe0000000000
                                )
                            )
                        )
                        let b4 := xor(mload(0x640), d1)
                        b4 := or(
                            and(
                                shl(2, b4),
                                0xfffffffffffffffcfffffffffffffffcfffffffffffffffcfffffffffffffffc
                            ),
                            and(
                                shr(62, b4),
                                not(
                                    0xfffffffffffffffcfffffffffffffffcfffffffffffffffcfffffffffffffffc
                                )
                            )
                        )
                        mstore(0x300, xor(b0, and(not(b1), b2)))
                        mstore(0x320, xor(b1, and(not(b2), b3)))
                        mstore(0x340, xor(b2, and(not(b3), b4)))
                        mstore(0x360, xor(b3, and(not(b4), b0)))
                        mstore(0x380, xor(b4, and(not(b0), b1)))
                    }
                }
            }
        }
    }

    /// @dev Computes SHAKE over `len` bytes at `buf`, leaving the first `rate` bytes of output in
    ///      the state. Pads in place: the caller must own `rate + 32` bytes past `buf + len`.
    /// @param rate RATE128 for SHAKE128 or RATE256 for SHAKE256.
    function absorb(uint256 buf, uint256 len, uint256 rate) internal pure {
        uint256 end;
        assembly {
            for {
                let p := STATE
            } lt(p, TEMP) {
                p := add(p, 0x20)
            } {
                mstore(p, 0)
            }
            let tail := add(buf, len)
            end := add(buf, mul(add(div(len, rate), 1), rate))
            for {
                let p := tail
            } lt(p, end) {
                p := add(p, 0x20)
            } {
                mstore(p, 0)
            }
            mstore8(tail, 0x1f)
            let last := sub(end, 1)
            mstore8(last, or(byte(0, mload(last)), 0x80))
        }
        for (; buf < end; buf += rate) {
            assembly {
                function bswap64x4(v) -> r {
                    r := or(
                        shr(
                            8,
                            and(
                                v,
                                0xff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00
                            )
                        ),
                        shl(
                            8,
                            and(
                                v,
                                0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff
                            )
                        )
                    )
                    r := or(
                        shr(
                            16,
                            and(
                                r,
                                0xffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000
                            )
                        ),
                        shl(
                            16,
                            and(
                                r,
                                0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff
                            )
                        )
                    )
                    r := or(
                        shr(
                            32,
                            and(
                                r,
                                0xffffffff00000000ffffffff00000000ffffffff00000000ffffffff00000000
                            )
                        ),
                        shl(
                            32,
                            and(
                                r,
                                0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff
                            )
                        )
                    )
                }
                // Both rates are 32k + 8 bytes: k words of four lanes, then one lane.
                let words := shr(5, rate)
                for {
                    let i := 0
                } lt(i, words) {
                    i := add(i, 1)
                } {
                    let w := bswap64x4(mload(add(buf, shl(5, i))))
                    let s := add(STATE, shl(7, i))
                    mstore(s, xor(mload(s), shr(192, w)))
                    s := add(s, 0x20)
                    mstore(s, xor(mload(s), and(shr(128, w), M64)))
                    s := add(s, 0x20)
                    mstore(s, xor(mload(s), and(shr(64, w), M64)))
                    s := add(s, 0x20)
                    mstore(s, xor(mload(s), and(w, M64)))
                }
                let s := add(STATE, shl(7, words))
                mstore(
                    s,
                    xor(
                        mload(s),
                        shr(192, bswap64x4(mload(add(buf, shl(5, words)))))
                    )
                )
            }
            permute();
        }
    }

    /// @dev Writes the first `4 * words` lanes of the state to `dst` as bytes.
    function squeezeWords(uint256 dst, uint256 words) internal pure {
        assembly {
            for {
                let i := 0
            } lt(i, words) {
                i := add(i, 1)
            } {
                let s := add(STATE, shl(7, i))
                let v := or(
                    or(shl(192, mload(s)), shl(128, mload(add(s, 0x20)))),
                    or(shl(64, mload(add(s, 0x40))), mload(add(s, 0x60)))
                )
                v := or(
                    shr(
                        8,
                        and(
                            v,
                            0xff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00
                        )
                    ),
                    shl(
                        8,
                        and(
                            v,
                            0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff
                        )
                    )
                )
                v := or(
                    shr(
                        16,
                        and(
                            v,
                            0xffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000
                        )
                    ),
                    shl(
                        16,
                        and(
                            v,
                            0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff
                        )
                    )
                )
                v := or(
                    shr(
                        32,
                        and(
                            v,
                            0xffffffff00000000ffffffff00000000ffffffff00000000ffffffff00000000
                        )
                    ),
                    shl(
                        32,
                        and(
                            v,
                            0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff
                        )
                    )
                )
                mstore(add(dst, shl(5, i)), v)
            }
        }
    }
}
