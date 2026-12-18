// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import "./Algorithm.sol";
import "../SHA512.sol";

/// @title Ed25519Algorithm
/// @notice DNSSEC algorithm 15, ED25519, RFC 8080.
/// @dev Verification follows RFC 8032 section 5.1.7 in its cofactorless form, as in the ref10
///      reference implementation, OpenSSL and libsodium: decode A, reject S >= L, compute
///      R' = [S]B - [k]A with k = SHA-512(R || A || M) mod L, and accept iff the canonical
///      encoding of R' equals the R bytes of the signature. Comparing encodings means a
///      non-canonical R is rejected without being decoded.
///
///      There is no precompile for either half. SHA-512 comes from `SHA512`; the curve is
///      edwards25519, whose field prime 2^255 - 19 fits in a word, so field arithmetic is native
///      `addmod`/`mulmod`. Points use extended twisted Edwards coordinates (X:Y:Z:T), x = X/Z,
///      y = Y/Z, xy = T/Z, with the a = -1 formulas from Hisil, Wong, Carter and Dawson (2008).
///      Their unified addition is complete on this curve, so the identity needs no special case.
///      Exponentiation (square root and inversion) uses the MODEXP precompile at 0x05.
///
///      Every malformed input returns false rather than reverting, so `DNSSECImpl` can move on
///      to the next candidate key.
contract Ed25519Algorithm is Algorithm {
    /// @dev Field prime, 2^255 - 19.
    uint256 private constant P =
        0x7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffed;
    /// @dev Group order of the base point, 2^252 + 27742317777372353535851937790883648493.
    uint256 private constant L =
        0x1000000000000000000000000000000014def9dea2f79cd65812631a5cf5d3ed;
    /// @dev 2^256 mod L, for reducing the 512 bit hash.
    uint256 private constant R256_MOD_L =
        0x0ffffffffffffffffffffffffffffffec6ef5bf4737dcf70d6ec31748d98951d;
    /// @dev Curve constant d = -121665/121666 mod P.
    uint256 private constant D =
        0x52036cee2b6ffe738cc740797779e89800700a4d4141d8ab75eb4dca135978a3;
    /// @dev 2d mod P.
    uint256 private constant D2 =
        0x2406d9dc56dffce7198e80f2eef3d13000e0149a8283b156ebd69b9426b2f159;
    /// @dev A square root of -1 mod P, 2^((P-1)/4).
    uint256 private constant SQRT_M1 =
        0x2b8324804fc1df0b2b4d00993dfbd7a72f431806ad2fe478c4ee1b274a0ea0b0;
    /// @dev (P - 5) / 8, the exponent for the combined square root and division.
    uint256 private constant P_5_8 =
        0x0ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffd;
    /// @dev Base point B, affine x, y and x*y.
    uint256 private constant BX =
        0x216936d3cd6e53fec0a4e231fdd6dc5c692cc7609525a7b2c9562d608f25d51a;
    uint256 private constant BY =
        0x6666666666666666666666666666666666666666666666666666666666666658;
    uint256 private constant BT =
        0x67875f0fd78b766566ea4e8e64abe37d20f09f80775152f56dde8ab3a5b7dda3;

    /// @dev Verifies a DNSSEC signature.
    /// @param key The DNSKEY RDATA (36 bytes: 4 byte header + 32 byte public key), RFC 8080 3.
    /// @param data The signed data to verify.
    /// @param signature The signature to verify (64 bytes: R || S), RFC 8080 section 4.
    /// @return True iff the signature is valid.
    function verify(
        bytes calldata key,
        bytes calldata data,
        bytes calldata signature
    ) external view override returns (bool) {
        if (key.length != 36 || signature.length != 64) {
            return false;
        }

        bytes32 rBytes = bytes32(signature[0:32]);
        bytes32 aBytes = bytes32(key[4:36]);

        uint256 s = _le(bytes32(signature[32:64]));
        if (s >= L) {
            return false;
        }

        (bool ok, uint256 ax, uint256 ay) = _decompress(_le(aBytes));
        if (!ok) {
            return false;
        }

        uint256 k = _reduce(
            SHA512.hash(abi.encodePacked(rBytes, aBytes, data))
        );

        // -A = (-x, y), so T = -x * y.
        uint256 nax = (P - ax) % P;
        uint256[4] memory negA = [nax, ay, 1, mulmod(nax, ay, P)];
        uint256[4] memory r = _doubleScalarMul(s, k, negA);

        // To affine, then the RFC 8032 section 5.1.2 encoding.
        uint256 zinv = _expmod(r[2], P - 2);
        uint256 x = mulmod(r[0], zinv, P);
        uint256 y = mulmod(r[1], zinv, P);
        return (y | ((x & 1) << 255)) == _le(rBytes);
    }

    /// @dev [s]B + [k]Q by Straus' method: one shared doubling chain, adding B, Q or B + Q
    ///      according to the bit pair. s and k are below L < 2^253.
    function _doubleScalarMul(
        uint256 s,
        uint256 k,
        uint256[4] memory q
    ) private pure returns (uint256[4] memory acc) {
        uint256[4] memory b = [BX, BY, 1, BT];
        uint256[4] memory bq = [BX, BY, 1, BT];
        _add(bq, q);

        acc = [uint256(0), 1, 1, 0];
        for (uint256 i = 253; i > 0; ) {
            unchecked {
                --i;
            }
            _double(acc);
            uint256 sel = ((s >> i) & 1) | (((k >> i) & 1) << 1);
            if (sel == 1) {
                _add(acc, b);
            } else if (sel == 2) {
                _add(acc, q);
            } else if (sel == 3) {
                _add(acc, bq);
            }
        }
    }

    /// @dev p1 := p1 + p2, add-2008-hwcd-3 with a = -1 (8M + 1 constant multiplication).
    function _add(uint256[4] memory p1, uint256[4] memory p2) private pure {
        assembly ("memory-safe") {
            let p := P
            let x1 := mload(p1)
            let y1 := mload(add(p1, 0x20))
            let x2 := mload(p2)
            let y2 := mload(add(p2, 0x20))
            // A = (Y1 - X1)(Y2 - X2), B = (Y1 + X1)(Y2 + X2)
            let a := mulmod(
                addmod(y1, sub(p, x1), p),
                addmod(y2, sub(p, x2), p),
                p
            )
            let b := mulmod(addmod(y1, x1, p), addmod(y2, x2, p), p)
            // C = 2d T1 T2, D = 2 Z1 Z2
            let c := mulmod(
                mulmod(mload(add(p1, 0x60)), D2, p),
                mload(add(p2, 0x60)),
                p
            )
            let d := mulmod(
                mulmod(mload(add(p1, 0x40)), 2, p),
                mload(add(p2, 0x40)),
                p
            )
            let e := addmod(b, sub(p, a), p)
            let f := addmod(d, sub(p, c), p)
            let g := addmod(d, c, p)
            let h := addmod(b, a, p)
            mstore(p1, mulmod(e, f, p))
            mstore(add(p1, 0x20), mulmod(g, h, p))
            mstore(add(p1, 0x40), mulmod(f, g, p))
            mstore(add(p1, 0x60), mulmod(e, h, p))
        }
    }

    /// @dev p1 := 2 * p1, dbl-2008-hwcd with a = -1 (4M + 4S). T1 is not read.
    function _double(uint256[4] memory p1) private pure {
        assembly ("memory-safe") {
            let p := P
            let x1 := mload(p1)
            let y1 := mload(add(p1, 0x20))
            let z1 := mload(add(p1, 0x40))
            let a := mulmod(x1, x1, p)
            let b := mulmod(y1, y1, p)
            let c := mulmod(2, mulmod(z1, z1, p), p)
            let xy := addmod(x1, y1, p)
            // E = (X1 + Y1)^2 - A - B
            let e := addmod(mulmod(xy, xy, p), sub(p, addmod(a, b, p)), p)
            // D = aA = -A; G = D + B; F = G - C; H = D - B
            let g := addmod(b, sub(p, a), p)
            let f := addmod(g, sub(p, c), p)
            let h := sub(p, addmod(a, b, p))
            if eq(h, p) {
                h := 0
            }
            mstore(p1, mulmod(e, f, p))
            mstore(add(p1, 0x20), mulmod(g, h, p))
            mstore(add(p1, 0x40), mulmod(f, g, p))
            mstore(add(p1, 0x60), mulmod(e, h, p))
        }
    }

    /// @dev Point decoding, RFC 8032 section 5.1.3.
    /// @param v The 32 byte encoding read as a little-endian integer.
    function _decompress(
        uint256 v
    ) private view returns (bool ok, uint256 x, uint256 y) {
        uint256 sign = v >> 255;
        y = v & ((1 << 255) - 1);
        if (y >= P) {
            return (false, 0, 0);
        }
        uint256 yy = mulmod(y, y, P);
        uint256 u = addmod(yy, P - 1, P); // y^2 - 1
        uint256 w = addmod(mulmod(D, yy, P), 1, P); // d y^2 + 1
        // x = u w^3 (u w^7)^((p-5)/8)
        uint256 w3 = mulmod(mulmod(w, w, P), w, P);
        uint256 w7 = mulmod(mulmod(w3, w3, P), w, P);
        x = mulmod(mulmod(u, w3, P), _expmod(mulmod(u, w7, P), P_5_8), P);
        uint256 wxx = mulmod(w, mulmod(x, x, P), P);
        if (wxx != u) {
            if (wxx != (P - u) % P) {
                return (false, 0, 0);
            }
            x = mulmod(x, SQRT_M1, P);
        }
        if (x == 0 && sign == 1) {
            return (false, 0, 0);
        }
        if (x & 1 != sign) {
            x = P - x;
        }
        ok = true;
    }

    /// @dev The 64 byte SHA-512 digest as a little-endian integer, mod L.
    function _reduce(bytes memory h) private pure returns (uint256) {
        bytes32 lo;
        bytes32 hi;
        assembly ("memory-safe") {
            lo := mload(add(h, 0x20))
            hi := mload(add(h, 0x40))
        }
        return addmod(mulmod(_le(hi), R256_MOD_L, L), _le(lo), L);
    }

    /// @dev base^e mod P via the MODEXP precompile.
    function _expmod(uint256 base, uint256 e) private view returns (uint256 r) {
        assembly ("memory-safe") {
            let ptr := mload(0x40)
            mstore(ptr, 0x20)
            mstore(add(ptr, 0x20), 0x20)
            mstore(add(ptr, 0x40), 0x20)
            mstore(add(ptr, 0x60), base)
            mstore(add(ptr, 0x80), e)
            mstore(add(ptr, 0xa0), P)
            if iszero(staticcall(gas(), 0x05, ptr, 0xc0, ptr, 0x20)) {
                revert(0, 0)
            }
            r := mload(ptr)
        }
    }

    /// @dev Reads 32 bytes as a little-endian integer (a byte reversal).
    function _le(bytes32 b) private pure returns (uint256 v) {
        v = uint256(b);
        v =
            ((v &
                0xff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00) >>
                8) |
            ((v &
                0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff) <<
                8);
        v =
            ((v &
                0xffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000) >>
                16) |
            ((v &
                0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff) <<
                16);
        v =
            ((v &
                0xffffffff00000000ffffffff00000000ffffffff00000000ffffffff00000000) >>
                32) |
            ((v &
                0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff) <<
                32);
        v =
            ((v &
                0xffffffffffffffff0000000000000000ffffffffffffffff0000000000000000) >>
                64) |
            ((v &
                0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff) <<
                64);
        v = (v >> 128) | (v << 128);
    }
}
