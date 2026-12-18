// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {SHAKE} from "../SHAKE.sol";

/// @title MLDSA44
/// @notice ML-DSA-44 signature verification, FIPS 204 Algorithms 3 and 8.
/// @dev Parameters (FIPS 204 Table 1): q = 8380417, d = 13, tau = 39, lambda = 128,
///      gamma1 = 2^17, gamma2 = (q - 1) / 88, (k, l) = (4, 4), eta = 2, beta = 78, omega = 80.
///      Public keys are 1312 bytes and signatures 2420 bytes.
///
///      Verification computes w' = NTT^-1(A * NTT(z) - NTT(c) * NTT(t1 * 2^d)), recovers
///      w1 = UseHint(h, w'), and accepts iff ||z||_inf < gamma1 - beta and
///      c~ = H(mu || w1Encode(w1)). A is expanded a row at a time, its four SHAKE128 instances
///      sharing one `SHAKE.permute4`, and multiplied into the accumulator as its coefficients
///      are sampled, so it is never stored. Expanding A is a little under half the gas.
///
///      Coefficients are held one per word. The NTT reduces lazily: the forward transform keeps
///      values below 10q and the inverse below 2^8 * 5q, both far from overflow, and MULMOD
///      reduces whatever it is given.
///
///      Memory is laid out at fixed addresses after SHAKE's, so this library must run before
///      anything else allocates memory (see `SHAKE.init`). Malformed keys and signatures return
///      false.
library MLDSA44 {
    uint256 internal constant PUBLIC_KEY_SIZE = 1312;
    uint256 internal constant SIGNATURE_SIZE = 2420;

    uint256 private constant Q = 8380417;
    uint256 private constant GAMMA1 = 1 << 17;
    uint256 private constant GAMMA2 = 95232; // (q - 1) / 88
    uint256 private constant BETA = 78;
    uint256 private constant OMEGA = 80;
    uint256 private constant ZETA = 1753; // primitive 512th root of unity mod q
    uint256 private constant N_INV = 8347681; // 256^-1 mod q
    uint256 private constant TWO_D = 8192; // 2^d
    /// @dev A multiple of q larger than any value the inverse NTT subtracts.
    uint256 private constant BIG_Q = 0x7fe0010000; // q * 2^16

    uint256 private constant STATE = 0x80; // SHAKE.STATE
    /// @dev Copies a 64-bit value into all four slots (SHAKE.REP4).
    uint256 private constant REP4 =
        0x0000000000000001000000000000000100000000000000010000000000000001;
    uint256 private constant M64 = 0xffffffffffffffff;

    /// @dev One polynomial: 256 coefficients, one per word.
    ///      The regions below follow SHAKE's (which ends at 0xa60), each after the last.
    uint256 private constant POLY = 0x2000;

    uint256 private constant ZETAS = 0xa60; // SHAKE.END; zetas[m] = zeta^brv8(m)
    uint256 private constant ZHAT = 0x2a60; // NTT(z), l = 4 polynomials
    uint256 private constant CHAT = 0xaa60; // NTT(c) * 2^d
    uint256 private constant ACC = 0xca60; // one row of w'
    uint256 private constant TMP = 0xea60; // one row of NTT(t1)
    uint256 private constant HINT = 0x10a60; // h as four 256-bit masks
    uint256 private constant SLOTS = 0x10ae0; // per-instance (acc, zp) pointers for ExpandA
    uint256 private constant W1BUF = 0x10be0; // mu || w1Encode(w1), 832 bytes
    uint256 private constant MBUF = 0x10fe0; // pk, then tr || M'

    /// @dev ML-DSA.Verify (FIPS 204 Algorithm 3): pure ML-DSA with context string `ctx`.
    function verify(
        bytes calldata pk,
        bytes calldata sig,
        bytes calldata ctx,
        bytes calldata message
    ) internal pure returns (bool) {
        if (ctx.length > 255) {
            return false;
        }
        return _verify(pk, sig, true, ctx, message);
    }

    /// @dev ML-DSA.Verify_internal (FIPS 204 Algorithm 8), over a caller-formatted M'.
    function verifyInternal(
        bytes calldata pk,
        bytes calldata sig,
        bytes calldata mPrime
    ) internal pure returns (bool) {
        return _verify(pk, sig, false, mPrime[0:0], mPrime);
    }

    function _verify(
        bytes calldata pk,
        bytes calldata sig,
        bool external_,
        bytes calldata ctx,
        bytes calldata message
    ) private pure returns (bool) {
        if (pk.length != PUBLIC_KEY_SIZE || sig.length != SIGNATURE_SIZE) {
            return false;
        }
        SHAKE.init();
        {
            uint256 mLen = message.length + ctx.length + 66;
            if (mLen < PUBLIC_KEY_SIZE) {
                mLen = PUBLIC_KEY_SIZE;
            }
            uint256 end = MBUF + mLen + SHAKE.RATE256 + 0x40;
            assembly {
                mstore(0x40, and(end, not(0x1f)))
            }
        }

        // The cheap structural checks first.
        if (!_decodeHint(sig) || !_decodeZ(sig)) {
            return false;
        }

        _initZetas();
        for (uint256 p = ZHAT; p < CHAT; p += POLY) {
            _ntt(p);
        }
        _sampleInBall(sig);
        _ntt(CHAT);
        _scale(CHAT, TWO_D);

        // tr = H(pk, 64), then mu = H(tr || M', 64), stored at the start of W1BUF.
        assembly {
            calldatacopy(MBUF, pk.offset, PUBLIC_KEY_SIZE)
        }
        SHAKE.absorb(MBUF, PUBLIC_KEY_SIZE, SHAKE.RATE256);
        SHAKE.squeezeWords(MBUF, 2);
        uint256 mLength;
        assembly {
            let p := add(MBUF, 64)
            if external_ {
                mstore8(p, 0)
                mstore8(add(p, 1), ctx.length)
                calldatacopy(add(p, 2), ctx.offset, ctx.length)
                p := add(add(p, 2), ctx.length)
            }
            calldatacopy(p, message.offset, message.length)
            mLength := sub(add(p, message.length), MBUF)
        }
        SHAKE.absorb(MBUF, mLength, SHAKE.RATE256);
        SHAKE.squeezeWords(W1BUF, 2);

        // w' = NTT^-1(A * NTT(z) - NTT(c) * NTT(t1) * 2^d), one row at a time.
        uint256 rho;
        assembly {
            rho := calldataload(pk.offset)
        }
        for (uint256 r; r < 4; ++r) {
            _zero(ACC);
            _expandRow(rho, r);
            _decodeT1(pk, r);
            _ntt(TMP);
            _subtractCT1();
            _invNtt(ACC);
            _useHintAndPack(r);
        }

        // c~' = H(mu || w1Encode(w1), 32)
        SHAKE.absorb(W1BUF, 64 + 4 * 192, SHAKE.RATE256);
        SHAKE.squeezeWords(0, 1);
        bool ok;
        assembly {
            ok := eq(mload(0), calldataload(sig.offset))
        }
        return ok;
    }

    /// @dev HintBitUnpack (FIPS 204 Algorithm 21). Writes h[i] as a bit mask to HINT + 32i.
    ///      The indices for each polynomial must be strictly increasing, the cumulative counts
    ///      nondecreasing and at most omega, and the unused index bytes zero.
    function _decodeHint(bytes calldata sig) private pure returns (bool ok) {
        assembly {
            let y := add(sig.offset, 2336)
            let index := 0
            ok := 1
            for {
                let i := 0
            } lt(i, 4) {
                i := add(i, 1)
            } {
                let limit := byte(0, calldataload(add(y, add(OMEGA, i))))
                if or(lt(limit, index), gt(limit, OMEGA)) {
                    ok := 0
                    break
                }
                let h := 0
                let prev := 0
                let first := index
                for {} lt(index, limit) {
                    index := add(index, 1)
                } {
                    let cur := byte(0, calldataload(add(y, index)))
                    if and(gt(index, first), iszero(lt(prev, cur))) {
                        ok := 0
                        break
                    }
                    h := or(h, shl(cur, 1))
                    prev := cur
                }
                if iszero(ok) {
                    break
                }
                mstore(add(HINT, shl(5, i)), h)
            }
            if ok {
                for {} lt(index, OMEGA) {
                    index := add(index, 1)
                } {
                    if byte(0, calldataload(add(y, index))) {
                        ok := 0
                        break
                    }
                }
            }
        }
    }

    /// @dev Unpacks z (FIPS 204 Algorithm 27): 18-bit fields x, z = gamma1 - x, little-endian.
    ///      Checks ||z||_inf < gamma1 - beta, i.e. beta < x < 2 gamma1 - beta, and stores
    ///      z mod q (unreduced, below 2q) to ZHAT.
    function _decodeZ(bytes calldata sig) private pure returns (bool ok) {
        assembly {
            function bswap256(v) -> r {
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
                r := or(
                    shr(
                        64,
                        and(
                            r,
                            0xffffffffffffffff0000000000000000ffffffffffffffff0000000000000000
                        )
                    ),
                    shl(
                        64,
                        and(
                            r,
                            0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff
                        )
                    )
                )
                r := or(shr(128, r), shl(128, r))
            }
            ok := 1
            let src := add(sig.offset, 32)
            // 4 polynomials * 32 chunks of 18 bytes, 8 coefficients each. The bound
            // beta < x < 2 gamma1 - beta is one unsigned comparison: x - 79 < 261987.
            for {
                let p := ZHAT
            } lt(p, CHAT) {
                p := add(p, 0x100)
                src := add(src, 18)
            } {
                let w := bswap256(calldataload(src))
                {
                    let x := and(w, 0x3ffff)
                    ok := and(ok, lt(sub(x, 79), 261987))
                    mstore(p, sub(add(GAMMA1, Q), x))
                }
                {
                    let x := and(shr(18, w), 0x3ffff)
                    ok := and(ok, lt(sub(x, 79), 261987))
                    mstore(add(p, 0x20), sub(add(GAMMA1, Q), x))
                }
                {
                    let x := and(shr(36, w), 0x3ffff)
                    ok := and(ok, lt(sub(x, 79), 261987))
                    mstore(add(p, 0x40), sub(add(GAMMA1, Q), x))
                }
                {
                    let x := and(shr(54, w), 0x3ffff)
                    ok := and(ok, lt(sub(x, 79), 261987))
                    mstore(add(p, 0x60), sub(add(GAMMA1, Q), x))
                }
                {
                    let x := and(shr(72, w), 0x3ffff)
                    ok := and(ok, lt(sub(x, 79), 261987))
                    mstore(add(p, 0x80), sub(add(GAMMA1, Q), x))
                }
                {
                    let x := and(shr(90, w), 0x3ffff)
                    ok := and(ok, lt(sub(x, 79), 261987))
                    mstore(add(p, 0xa0), sub(add(GAMMA1, Q), x))
                }
                {
                    let x := and(shr(108, w), 0x3ffff)
                    ok := and(ok, lt(sub(x, 79), 261987))
                    mstore(add(p, 0xc0), sub(add(GAMMA1, Q), x))
                }
                {
                    let x := and(shr(126, w), 0x3ffff)
                    ok := and(ok, lt(sub(x, 79), 261987))
                    mstore(add(p, 0xe0), sub(add(GAMMA1, Q), x))
                }
            }
        }
    }

    /// @dev Unpacks row r of t1 (FIPS 204 Algorithm 23): 10-bit fields, little-endian, to TMP.
    function _decodeT1(bytes calldata pk, uint256 r) private pure {
        assembly {
            function bswap256(v) -> r_ {
                r_ := or(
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
                r_ := or(
                    shr(
                        16,
                        and(
                            r_,
                            0xffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000
                        )
                    ),
                    shl(
                        16,
                        and(
                            r_,
                            0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff
                        )
                    )
                )
                r_ := or(
                    shr(
                        32,
                        and(
                            r_,
                            0xffffffff00000000ffffffff00000000ffffffff00000000ffffffff00000000
                        )
                    ),
                    shl(
                        32,
                        and(
                            r_,
                            0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff
                        )
                    )
                )
                r_ := or(
                    shr(
                        64,
                        and(
                            r_,
                            0xffffffffffffffff0000000000000000ffffffffffffffff0000000000000000
                        )
                    ),
                    shl(
                        64,
                        and(
                            r_,
                            0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff
                        )
                    )
                )
                r_ := or(shr(128, r_), shl(128, r_))
            }
            let src := add(pk.offset, add(32, mul(320, r)))
            // 16 chunks of 20 bytes (16 coefficients each).
            for {
                let p := TMP
            } lt(p, HINT) {
                src := add(src, 20)
            } {
                let w := bswap256(calldataload(src))
                for {
                    let k := 0
                } lt(k, 160) {
                    k := add(k, 10)
                } {
                    mstore(p, and(shr(k, w), 0x3ff))
                    p := add(p, 0x20)
                }
            }
        }
    }

    /// @dev zetas[m] = zeta^brv8(m) mod q, as FIPS 204 Appendix B tabulates.
    function _initZetas() private pure {
        assembly {
            let z := 1
            for {
                let k := 0
            } lt(k, 256) {
                k := add(k, 1)
            } {
                let b := or(shr(4, and(k, 0xf0)), shl(4, and(k, 0x0f)))
                b := or(shr(2, and(b, 0xcc)), shl(2, and(b, 0x33)))
                b := or(shr(1, and(b, 0xaa)), shl(1, and(b, 0x55)))
                mstore(add(ZETAS, shl(5, b)), z)
                z := mulmod(z, ZETA, Q)
            }
        }
    }

    /// @dev NTT (FIPS 204 Algorithm 41), in place, with lazy reduction. Layers are done in
    ///      pairs (radix 4): each group of four coefficients is loaded once for two layers.
    function _ntt(uint256 poly) private pure {
        assembly {
            // Layers len = 128 and 64.
            {
                let z1p := 0xa80
                let z2p := 0xaa0
                for {
                    let start := poly
                } lt(start, add(poly, POLY)) {
                    start := add(start, 0x2000)
                    z1p := add(z1p, 0x20)
                    z2p := add(z2p, 0x40)
                } {
                    let z1 := mload(z1p)
                    let z2a := mload(z2p)
                    let z2b := mload(add(z2p, 0x20))
                    for {
                        let a := start
                    } lt(a, add(start, 0x800)) {
                        a := add(a, 0x20)
                    } {
                        let a0 := mload(a)
                        let a2 := mload(add(a, 0x1000))
                        let t := mulmod(z1, a2, Q)
                        a2 := add(a0, sub(Q, t))
                        a0 := add(a0, t)
                        let a1 := mload(add(a, 0x800))
                        let a3 := mload(add(a, 0x1800))
                        t := mulmod(z1, a3, Q)
                        a3 := add(a1, sub(Q, t))
                        a1 := add(a1, t)
                        t := mulmod(z2a, a1, Q)
                        mstore(a, add(a0, t))
                        mstore(add(a, 0x800), add(a0, sub(Q, t)))
                        t := mulmod(z2b, a3, Q)
                        mstore(add(a, 0x1000), add(a2, t))
                        mstore(add(a, 0x1800), add(a2, sub(Q, t)))
                    }
                }
            }
            // Layers len = 32 and 16.
            {
                let z1p := 0xae0
                let z2p := 0xb60
                for {
                    let start := poly
                } lt(start, add(poly, POLY)) {
                    start := add(start, 0x800)
                    z1p := add(z1p, 0x20)
                    z2p := add(z2p, 0x40)
                } {
                    let z1 := mload(z1p)
                    let z2a := mload(z2p)
                    let z2b := mload(add(z2p, 0x20))
                    for {
                        let a := start
                    } lt(a, add(start, 0x200)) {
                        a := add(a, 0x20)
                    } {
                        let a0 := mload(a)
                        let a2 := mload(add(a, 0x400))
                        let t := mulmod(z1, a2, Q)
                        a2 := add(a0, sub(Q, t))
                        a0 := add(a0, t)
                        let a1 := mload(add(a, 0x200))
                        let a3 := mload(add(a, 0x600))
                        t := mulmod(z1, a3, Q)
                        a3 := add(a1, sub(Q, t))
                        a1 := add(a1, t)
                        t := mulmod(z2a, a1, Q)
                        mstore(a, add(a0, t))
                        mstore(add(a, 0x200), add(a0, sub(Q, t)))
                        t := mulmod(z2b, a3, Q)
                        mstore(add(a, 0x400), add(a2, t))
                        mstore(add(a, 0x600), add(a2, sub(Q, t)))
                    }
                }
            }
            // Layers len = 8 and 4.
            {
                let z1p := 0xc60
                let z2p := 0xe60
                for {
                    let start := poly
                } lt(start, add(poly, POLY)) {
                    start := add(start, 0x200)
                    z1p := add(z1p, 0x20)
                    z2p := add(z2p, 0x40)
                } {
                    let z1 := mload(z1p)
                    let z2a := mload(z2p)
                    let z2b := mload(add(z2p, 0x20))
                    for {
                        let a := start
                    } lt(a, add(start, 0x80)) {
                        a := add(a, 0x20)
                    } {
                        let a0 := mload(a)
                        let a2 := mload(add(a, 0x100))
                        let t := mulmod(z1, a2, Q)
                        a2 := add(a0, sub(Q, t))
                        a0 := add(a0, t)
                        let a1 := mload(add(a, 0x80))
                        let a3 := mload(add(a, 0x180))
                        t := mulmod(z1, a3, Q)
                        a3 := add(a1, sub(Q, t))
                        a1 := add(a1, t)
                        t := mulmod(z2a, a1, Q)
                        mstore(a, add(a0, t))
                        mstore(add(a, 0x80), add(a0, sub(Q, t)))
                        t := mulmod(z2b, a3, Q)
                        mstore(add(a, 0x100), add(a2, t))
                        mstore(add(a, 0x180), add(a2, sub(Q, t)))
                    }
                }
            }
            // Layers len = 2 and 1.
            {
                let z1p := 0x1260
                let z2p := 0x1a60
                for {
                    let start := poly
                } lt(start, add(poly, POLY)) {
                    start := add(start, 0x80)
                    z1p := add(z1p, 0x20)
                    z2p := add(z2p, 0x40)
                } {
                    let z1 := mload(z1p)
                    let z2a := mload(z2p)
                    let z2b := mload(add(z2p, 0x20))
                    for {
                        let a := start
                    } lt(a, add(start, 0x20)) {
                        a := add(a, 0x20)
                    } {
                        let a0 := mload(a)
                        let a2 := mload(add(a, 0x40))
                        let t := mulmod(z1, a2, Q)
                        a2 := add(a0, sub(Q, t))
                        a0 := add(a0, t)
                        let a1 := mload(add(a, 0x20))
                        let a3 := mload(add(a, 0x60))
                        t := mulmod(z1, a3, Q)
                        a3 := add(a1, sub(Q, t))
                        a1 := add(a1, t)
                        t := mulmod(z2a, a1, Q)
                        mstore(a, add(a0, t))
                        mstore(add(a, 0x20), add(a0, sub(Q, t)))
                        t := mulmod(z2b, a3, Q)
                        mstore(add(a, 0x40), add(a2, t))
                        mstore(add(a, 0x60), add(a2, sub(Q, t)))
                    }
                }
            }
        }
    }

    /// @dev NTT^-1 (FIPS 204 Algorithm 42), in place, without the final factor 256^-1,
    ///      which `_useHintAndPack` applies. Layers are done in pairs, as in `_ntt`. The
    ///      butterfly computes zeta * (b - a) rather than -zeta * (a - b).
    function _invNtt(uint256 poly) private pure {
        assembly {
            // Layers len = 1 and 2.
            {
                let zp := 0x2a40
                let zcp := 0x1a40
                for {
                    let start := poly
                } lt(start, add(poly, POLY)) {
                    start := add(start, 0x80)
                    zp := sub(zp, 0x40)
                    zcp := sub(zcp, 0x20)
                } {
                    let za := mload(zp)
                    let zb := mload(sub(zp, 0x20))
                    let zc := mload(zcp)
                    for {
                        let a := start
                    } lt(a, add(start, 0x20)) {
                        a := add(a, 0x20)
                    } {
                        let a0 := mload(a)
                        let a1 := mload(add(a, 0x20))
                        let t := add(a0, a1)
                        a1 := mulmod(za, add(a1, sub(BIG_Q, a0)), Q)
                        a0 := t
                        let a2 := mload(add(a, 0x40))
                        let a3 := mload(add(a, 0x60))
                        t := add(a2, a3)
                        a3 := mulmod(zb, add(a3, sub(BIG_Q, a2)), Q)
                        mstore(a, add(a0, t))
                        mstore(
                            add(a, 0x40),
                            mulmod(zc, add(t, sub(BIG_Q, a0)), Q)
                        )
                        mstore(add(a, 0x20), add(a1, a3))
                        mstore(
                            add(a, 0x60),
                            mulmod(zc, add(a3, sub(BIG_Q, a1)), Q)
                        )
                    }
                }
            }
            // Layers len = 4 and 8.
            {
                let zp := 0x1240
                let zcp := 0xe40
                for {
                    let start := poly
                } lt(start, add(poly, POLY)) {
                    start := add(start, 0x200)
                    zp := sub(zp, 0x40)
                    zcp := sub(zcp, 0x20)
                } {
                    let za := mload(zp)
                    let zb := mload(sub(zp, 0x20))
                    let zc := mload(zcp)
                    for {
                        let a := start
                    } lt(a, add(start, 0x80)) {
                        a := add(a, 0x20)
                    } {
                        let a0 := mload(a)
                        let a1 := mload(add(a, 0x80))
                        let t := add(a0, a1)
                        a1 := mulmod(za, add(a1, sub(BIG_Q, a0)), Q)
                        a0 := t
                        let a2 := mload(add(a, 0x100))
                        let a3 := mload(add(a, 0x180))
                        t := add(a2, a3)
                        a3 := mulmod(zb, add(a3, sub(BIG_Q, a2)), Q)
                        mstore(a, add(a0, t))
                        mstore(
                            add(a, 0x100),
                            mulmod(zc, add(t, sub(BIG_Q, a0)), Q)
                        )
                        mstore(add(a, 0x80), add(a1, a3))
                        mstore(
                            add(a, 0x180),
                            mulmod(zc, add(a3, sub(BIG_Q, a1)), Q)
                        )
                    }
                }
            }
            // Layers len = 16 and 32.
            {
                let zp := 0xc40
                let zcp := 0xb40
                for {
                    let start := poly
                } lt(start, add(poly, POLY)) {
                    start := add(start, 0x800)
                    zp := sub(zp, 0x40)
                    zcp := sub(zcp, 0x20)
                } {
                    let za := mload(zp)
                    let zb := mload(sub(zp, 0x20))
                    let zc := mload(zcp)
                    for {
                        let a := start
                    } lt(a, add(start, 0x200)) {
                        a := add(a, 0x20)
                    } {
                        let a0 := mload(a)
                        let a1 := mload(add(a, 0x200))
                        let t := add(a0, a1)
                        a1 := mulmod(za, add(a1, sub(BIG_Q, a0)), Q)
                        a0 := t
                        let a2 := mload(add(a, 0x400))
                        let a3 := mload(add(a, 0x600))
                        t := add(a2, a3)
                        a3 := mulmod(zb, add(a3, sub(BIG_Q, a2)), Q)
                        mstore(a, add(a0, t))
                        mstore(
                            add(a, 0x400),
                            mulmod(zc, add(t, sub(BIG_Q, a0)), Q)
                        )
                        mstore(add(a, 0x200), add(a1, a3))
                        mstore(
                            add(a, 0x600),
                            mulmod(zc, add(a3, sub(BIG_Q, a1)), Q)
                        )
                    }
                }
            }
            // Layers len = 64 and 128.
            {
                let zp := 0xac0
                let zcp := 0xa80
                for {
                    let start := poly
                } lt(start, add(poly, POLY)) {
                    start := add(start, 0x2000)
                    zp := sub(zp, 0x40)
                    zcp := sub(zcp, 0x20)
                } {
                    let za := mload(zp)
                    let zb := mload(sub(zp, 0x20))
                    let zc := mload(zcp)
                    for {
                        let a := start
                    } lt(a, add(start, 0x800)) {
                        a := add(a, 0x20)
                    } {
                        let a0 := mload(a)
                        let a1 := mload(add(a, 0x800))
                        let t := add(a0, a1)
                        a1 := mulmod(za, add(a1, sub(BIG_Q, a0)), Q)
                        a0 := t
                        let a2 := mload(add(a, 0x1000))
                        let a3 := mload(add(a, 0x1800))
                        t := add(a2, a3)
                        a3 := mulmod(zb, add(a3, sub(BIG_Q, a2)), Q)
                        mstore(a, add(a0, t))
                        mstore(
                            add(a, 0x1000),
                            mulmod(zc, add(t, sub(BIG_Q, a0)), Q)
                        )
                        mstore(add(a, 0x800), add(a1, a3))
                        mstore(
                            add(a, 0x1800),
                            mulmod(zc, add(a3, sub(BIG_Q, a1)), Q)
                        )
                    }
                }
            }
        }
    }

    /// @dev poly = 0.
    function _zero(uint256 poly) private pure {
        assembly {
            for {
                let p := poly
                let end := add(poly, POLY)
            } lt(p, end) {
                p := add(p, 0x20)
            } {
                mstore(p, 0)
            }
        }
    }

    /// @dev poly *= f, reduced.
    function _scale(uint256 poly, uint256 f) private pure {
        assembly {
            for {
                let p := poly
                let end := add(poly, POLY)
            } lt(p, end) {
                p := add(p, 0x20)
            } {
                mstore(p, mulmod(mload(p), f, Q))
            }
        }
    }

    /// @dev SampleInBall (FIPS 204 Algorithm 29) from c~, then stored to CHAT as 0, 1 or q - 1.
    function _sampleInBall(bytes calldata sig) private pure {
        assembly {
            calldatacopy(W1BUF, sig.offset, 32)
            for {
                let p := CHAT
            } lt(p, ACC) {
                p := add(p, 0x20)
            } {
                mstore(p, 0)
            }
        }
        SHAKE.absorb(W1BUF, 32, SHAKE.RATE256);
        uint256 signs;
        assembly {
            signs := mload(STATE)
        }
        uint256 pos = 8;
        for (uint256 i = 256 - 39; i < 256; ++i) {
            uint256 j;
            do {
                if (pos == SHAKE.RATE256) {
                    SHAKE.permute();
                    pos = 0;
                }
                assembly {
                    j := and(
                        shr(
                            shl(3, and(pos, 7)),
                            mload(add(STATE, shl(5, shr(3, pos))))
                        ),
                        0xff
                    )
                }
                ++pos;
            } while (j > i);
            assembly {
                let ci := add(CHAT, shl(5, i))
                let cj := add(CHAT, shl(5, j))
                mstore(ci, mload(cj))
                mstore(cj, add(1, mul(and(signs, 1), sub(Q, 2))))
            }
            signs >>= 1;
        }
    }

    /// @dev Samples row r of A, A[r][s] = RejNTTPoly(rho || s || r) for s = 0..3 (FIPS 204
    ///      Algorithms 30 and 32), and accumulates the sum of A[r][s] * NTT(z[s]) into ACC.
    ///
    ///      The four SHAKE128 instances run in the four slots of `SHAKE.permute4`, so slot s
    ///      samples A[r][s]. Each squeezed block yields 56 candidates per slot, all consumed while
    ///      the slot still needs coefficients; up to 55 accepted past the 256th spill into TMP,
    ///      which is rewritten before it is read, and multiply against whatever follows NTT(z[s]).
    ///      Neither affects ACC.
    function _expandRow(uint256 rho, uint256 r) private pure {
        // Absorb the 34-byte seeds directly: rho is lanes 0-3 of every slot, then s, r and the
        // 0x1F pad byte, with the final 0x80 bit at byte 167.
        assembly {
            let v := rho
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
            mstore(STATE, mul(shr(192, v), REP4))
            mstore(add(STATE, 0x20), mul(and(shr(128, v), M64), REP4))
            mstore(add(STATE, 0x40), mul(and(shr(64, v), M64), REP4))
            mstore(add(STATE, 0x60), mul(and(v, M64), REP4))
            // Slot s: s | r << 8 | 0x1f << 16.
            mstore(
                add(STATE, 0x80),
                add(
                    mul(or(shl(8, r), 0x1f0000), REP4),
                    0x0000000000000003000000000000000200000000000000010000000000000000
                )
            )
            for {
                let p := add(STATE, 0xa0)
            } lt(p, add(STATE, 0x320)) {
                p := add(p, 0x20)
            } {
                mstore(p, 0)
            }
            mstore(add(STATE, 0x280), mul(shl(63, 1), REP4))
            for {
                let m := 0
            } lt(m, 4) {
                m := add(m, 1)
            } {
                mstore(add(SLOTS, shl(6, m)), ACC)
                mstore(
                    add(SLOTS, add(shl(6, m), 0x20)),
                    add(ZHAT, mul(m, POLY))
                )
            }
        }
        bool pending = true;
        while (pending) {
            SHAKE.permute4();
            pending = false;
            for (uint256 sh; sh < 256; sh += 64) {
                assembly {
                    let slot := add(SLOTS, sh)
                    let acc := mload(slot)
                    if lt(acc, TMP) {
                        let zp := mload(add(slot, 0x20))
                        // Lanes 0 to 2 of this slot: eight 24-bit candidates.
                        {
                            let v := or(
                                or(
                                    and(shr(sh, mload(0x80)), M64),
                                    shl(64, and(shr(sh, mload(0xa0)), M64))
                                ),
                                shl(128, and(shr(sh, mload(0xc0)), M64))
                            )
                            {
                                let a := and(v, 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(24, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(48, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(72, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(96, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(120, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(144, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(168, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                        }
                        // Lanes 3 to 5 of this slot: eight 24-bit candidates.
                        {
                            let v := or(
                                or(
                                    and(shr(sh, mload(0xe0)), M64),
                                    shl(64, and(shr(sh, mload(0x100)), M64))
                                ),
                                shl(128, and(shr(sh, mload(0x120)), M64))
                            )
                            {
                                let a := and(v, 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(24, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(48, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(72, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(96, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(120, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(144, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(168, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                        }
                        // Lanes 6 to 8 of this slot: eight 24-bit candidates.
                        {
                            let v := or(
                                or(
                                    and(shr(sh, mload(0x140)), M64),
                                    shl(64, and(shr(sh, mload(0x160)), M64))
                                ),
                                shl(128, and(shr(sh, mload(0x180)), M64))
                            )
                            {
                                let a := and(v, 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(24, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(48, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(72, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(96, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(120, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(144, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(168, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                        }
                        // Lanes 9 to 11 of this slot: eight 24-bit candidates.
                        {
                            let v := or(
                                or(
                                    and(shr(sh, mload(0x1a0)), M64),
                                    shl(64, and(shr(sh, mload(0x1c0)), M64))
                                ),
                                shl(128, and(shr(sh, mload(0x1e0)), M64))
                            )
                            {
                                let a := and(v, 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(24, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(48, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(72, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(96, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(120, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(144, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(168, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                        }
                        // Lanes 12 to 14 of this slot: eight 24-bit candidates.
                        {
                            let v := or(
                                or(
                                    and(shr(sh, mload(0x200)), M64),
                                    shl(64, and(shr(sh, mload(0x220)), M64))
                                ),
                                shl(128, and(shr(sh, mload(0x240)), M64))
                            )
                            {
                                let a := and(v, 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(24, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(48, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(72, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(96, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(120, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(144, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(168, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                        }
                        // Lanes 15 to 17 of this slot: eight 24-bit candidates.
                        {
                            let v := or(
                                or(
                                    and(shr(sh, mload(0x260)), M64),
                                    shl(64, and(shr(sh, mload(0x280)), M64))
                                ),
                                shl(128, and(shr(sh, mload(0x2a0)), M64))
                            )
                            {
                                let a := and(v, 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(24, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(48, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(72, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(96, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(120, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(144, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(168, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                        }
                        // Lanes 18 to 20 of this slot: eight 24-bit candidates.
                        {
                            let v := or(
                                or(
                                    and(shr(sh, mload(0x2c0)), M64),
                                    shl(64, and(shr(sh, mload(0x2e0)), M64))
                                ),
                                shl(128, and(shr(sh, mload(0x300)), M64))
                            )
                            {
                                let a := and(v, 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(24, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(48, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(72, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(96, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(120, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(144, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                            {
                                let a := and(shr(168, v), 0x7fffff)
                                if lt(a, Q) {
                                    mstore(
                                        acc,
                                        add(mload(acc), mulmod(a, mload(zp), Q))
                                    )
                                    acc := add(acc, 0x20)
                                    zp := add(zp, 0x20)
                                }
                            }
                        }
                        mstore(slot, acc)
                        mstore(add(slot, 0x20), zp)
                        pending := or(pending, lt(acc, TMP))
                    }
                }
            }
        }
    }

    /// @dev ACC -= CHAT * TMP, i.e. subtracts NTT(c) * NTT(t1[r]) * 2^d.
    function _subtractCT1() private pure {
        assembly {
            for {
                let i := 0
            } lt(i, POLY) {
                i := add(i, 0x20)
            } {
                let a := add(ACC, i)
                mstore(
                    a,
                    add(
                        mload(a),
                        sub(
                            Q,
                            mulmod(mload(add(CHAT, i)), mload(add(TMP, i)), Q)
                        )
                    )
                )
            }
        }
    }

    /// @dev w1[r] = UseHint(h[r], ACC / 256) (FIPS 204 Algorithms 36 and 40), packed as 6-bit
    ///      fields (w1Encode, Algorithm 28) to W1BUF + 64 + 192r. The division by 256 completes
    ///      the inverse NTT.
    ///
    ///      Decompose gives r0 = r mod+- 2 gamma2 in (-gamma2, gamma2] and
    ///      r1 = (r - r0) / (2 gamma2), which is floor((r + gamma2 - 1) / (2 gamma2)), except that
    ///      r1 = 44 (r - r0 = q - 1) becomes 0 with r0 - 1 <= 0. Taking r1 mod 44 covers that, and
    ///      r0 > 0 iff r > 2 gamma2 * r1 before the reduction, which is false when r1 = 44.
    ///      UseHint adds 1 if r0 > 0 and -1 otherwise, mod 44; at most omega coefficients have a
    ///      hint, so that is a branch.
    function _useHintAndPack(uint256 r) private pure {
        assembly {
            let h := mload(add(HINT, shl(5, r)))
            let out := add(W1BUF, add(64, mul(192, r)))
            for {
                let p := ACC
            } lt(p, TMP) {
                out := add(out, 24)
            } {
                // 32 coefficients, 192 bits, little-endian.
                let v := 0
                for {
                    let k := 0
                } lt(k, 192) {
                    k := add(k, 6)
                } {
                    let rp := mulmod(mload(p), N_INV, Q)
                    let r1 := div(add(rp, sub(GAMMA2, 1)), 190464)
                    switch and(h, 1)
                    case 0 {
                        r1 := mod(r1, 44)
                    }
                    default {
                        // r1 + 44 + (r0 > 0 ? 1 : -1), with -1 as 2^256 - 1.
                        r1 := mod(
                            add(
                                add(r1, 44),
                                sub(shl(1, gt(rp, mul(r1, 190464))), 1)
                            ),
                            44
                        )
                    }
                    v := or(v, shl(k, r1))
                    h := shr(1, h)
                    p := add(p, 0x20)
                }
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
                v := or(
                    shr(
                        64,
                        and(
                            v,
                            0xffffffffffffffff0000000000000000ffffffffffffffff0000000000000000
                        )
                    ),
                    shl(
                        64,
                        and(
                            v,
                            0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff
                        )
                    )
                )
                // Written in order, so each store's 8 trailing zero bytes are overwritten.
                mstore(out, or(shr(128, v), shl(128, v)))
            }
        }
    }
}
