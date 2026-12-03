// SPDX-License-Identifier: MIT
pragma solidity >=0.8.0;

import "forge-std/Test.sol";

import "../src/Endian.sol";
import "../src/BtcPrism.sol";
import { BtcProof, BitcoinTx } from "../src/library/BtcProof.sol";

contract TxAsNodeTest is DSTest {
    Vm vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    function getTxMerkleRoot(
        bytes32 txId,
        uint256 txIndex,
        bytes calldata siblings
    ) external view returns (bytes32) {
        return BtcProof.getTxMerkleRoot(
            txId,
            txIndex,
            siblings
        );
    }

    function splitTransaction(
        bytes calldata rawTx
    ) external pure returns(bytes32 a, bytes32 b) {
        require(rawTx.length == 64);
        a = bytes32(rawTx[0:32]);
        b = bytes32(rawTx[32:64]);
    }

    // 64 bytes long transaction
    bytes constant smallTransaction = (
        hex"02000000" // Version flag, length: 4
        hex"01" // number of inputs, 1 is needed. length 5
        hex"b572b2c8c43737c1b9e7be57b742b939eaa58fb55df5d91f5a41d48c6706bda8" hex"00000000" hex"00" hex"" hex"fdffffff" // txid, outputIndex, script length, sequence, length 46
        hex"01" // number of outputs. Can be 1-2. length 47
        hex"9cfb050000000000" hex"04" hex"00000000" // value, outscript length, outscript, length, length 60
        hex"e3d10000" // locktime, length 64
    );

    // Is big endian.
    bytes32 constant smallTransactionId = 0x623d75f0edf34ac4f3f4ec29c2d96a08ca2479410c1bef2fb0abe46203231b3d;

    bytes32 merkleRoot = bytes32(Endian.reverse256(uint256(smallTransactionId)));

    // all bitcoin header values are little-endian:
    bytes customBlockHeader = bytes.concat(
        hex"04002020"
        hex"edae5e1bd8a0e007e529fe33d099ebb7a82a06d6d63d0b000000000000000000", // prev block.
        merkleRoot,
        hex"0b40d961"
        hex"ab980b17"
        hex"3dcc4d5a"
    );

    function testConstructionFunctionLength() public {
        assertEq(smallTransaction.length, 64);
    }

    // The transaction itself is a valid transaction. Lets verify its inclusion.
    function testVerifyTransactionaAsId() public {
        bytes32 txRoot = this.getTxMerkleRoot(
            smallTransactionId, 
            0,
            hex""
        );

        assertEq(txRoot, merkleRoot);
    }

    function testRevertVerifyTransactionAsSiblings() public {
        (bytes32 a, bytes32 b) = this.splitTransaction(smallTransaction);
        assertEq(sha256(abi.encodePacked(a, b)), smallTransactionId, "Tx not split correctly");

        vm.expectRevert(abi.encodeWithSignature(
            "InvalidMerkleNodePair(uint256,bytes32,bytes32)",
            0,
            a,
            b
        ));
        bytes32 txRoot = this.getTxMerkleRoot(
            bytes32(Endian.reverse256(uint256(a))), 
            0,
            bytes.concat(bytes32(Endian.reverse256(uint256(b))))
        );
    }

    function testRevertVerifyTransactionAsSiblings2() public {
        (bytes32 a, bytes32 b) = this.splitTransaction(smallTransaction);
        assertEq(sha256(abi.encodePacked(a, b)), smallTransactionId, "Tx not split correctly");

        vm.expectRevert(abi.encodeWithSignature(
            "InvalidMerkleNodePair(uint256,bytes32,bytes32)",
            1,
            b,
            a
        ));
        bytes32 txRoot = this.getTxMerkleRoot(
            bytes32(Endian.reverse256(uint256(b))),
            1,
            bytes.concat(bytes32(Endian.reverse256(uint256(a))))
        );
    }

    // 1 input with a signature script of k bytes, 1 output with a script of 4 - k bytes: every transaction of 64 bytes.
    function transaction64(bytes4 version, uint8 k, uint64 valueSats) internal pure returns (bytes memory small) {
        small = abi.encodePacked(
            version, hex"01", keccak256("previous transaction"), uint32(7), k, new bytes(k), hex"fdffffff"
        );
        small = abi.encodePacked(
            small, hex"01", Endian.reverse64(valueSats), uint8(4 - k), new bytes(4 - k), hex"e3d10000"
        );
        require(small.length == 64);
    }

    function isTransaction64(bytes memory small) internal pure returns (bool) {
        require(small.length == 64);
        bytes32 a;
        bytes32 b;
        assembly ("memory-safe") {
            a := mload(add(small, 0x20))
            b := mload(add(small, 0x40))
        }
        return BtcProof.isTransaction64(a, b);
    }

    // Every shape of a 64-byte transaction, at any version, is refused as a pair of nodes on either side.
    function testRevertVerifyTransactionAsSiblingsEveryShape() public {
        bytes4[6] memory versions =
            [bytes4(hex"01000000"), hex"02000000", hex"03000000", hex"00000000", hex"04000000", hex"ffffffff"];
        for (uint256 v = 0; v < versions.length; ++v) {
            for (uint8 k = 0; k <= 4; ++k) {
                bytes memory small = transaction64(versions[v], k, 21_000_000 * 100_000_000);
                assertTrue(isTransaction64(small));
                (bytes32 a, bytes32 b) = this.splitTransaction(small);

                // The claimed transaction is the left node.
                vm.expectRevert(abi.encodeWithSignature("InvalidMerkleNodePair(uint256,bytes32,bytes32)", 0, a, b));
                this.getTxMerkleRoot(
                    bytes32(Endian.reverse256(uint256(a))), 0, bytes.concat(bytes32(Endian.reverse256(uint256(b))))
                );
                // The claimed transaction is the right node: the second half of the 64 bytes.
                vm.expectRevert(abi.encodeWithSignature("InvalidMerkleNodePair(uint256,bytes32,bytes32)", 1, b, a));
                this.getTxMerkleRoot(
                    bytes32(Endian.reverse256(uint256(b))), 1, bytes.concat(bytes32(Endian.reverse256(uint256(a))))
                );
            }
        }
    }

    // Each condition of the check on its own: 1 byte off is not a transaction.
    function testTransaction64NearMisses() public {
        for (uint8 k = 0; k <= 4; ++k) {
            bytes memory small = transaction64(hex"02000000", k, 5000);
            assertTrue(isTransaction64(small));

            // 0 and 2 inputs.
            small[4] = 0x00;
            assertTrue(!isTransaction64(small));
            small[4] = 0x02;
            assertTrue(!isTransaction64(small));
            small[4] = 0x01;

            // 0 and 2 outputs.
            small[46 + k] = 0x00;
            assertTrue(!isTransaction64(small));
            small[46 + k] = 0x02;
            assertTrue(!isTransaction64(small));
            small[46 + k] = 0x01;

            // An output script 1 byte longer or shorter than what is left.
            small[55 + k] = bytes1(uint8(5 - k));
            assertTrue(!isTransaction64(small));
            if (k < 4) {
                small[55 + k] = bytes1(uint8(3 - k));
                assertTrue(!isTransaction64(small));
            }
            small[55 + k] = bytes1(uint8(4 - k));
            assertTrue(isTransaction64(small));

            // No value, all the value there is, 1 sat more, and a negative value.
            assertTrue(isTransaction64(transaction64(hex"02000000", k, 0)));
            assertTrue(isTransaction64(transaction64(hex"02000000", k, 21_000_000 * 100_000_000)));
            assertTrue(!isTransaction64(transaction64(hex"02000000", k, 21_000_000 * 100_000_000 + 1)));
            assertTrue(!isTransaction64(transaction64(hex"02000000", k, 1 << 63)));
        }

        // A signature script of 5 bytes leaves no room for an output script.
        bytes memory long = transaction64(hex"02000000", 4, 5000);
        long[41] = 0x05;
        assertTrue(!isTransaction64(long));

        // What is not a transaction is hashed as a pair of nodes.
        (bytes32 a, bytes32 b) = this.splitTransaction(long);
        assertEq(
            this.getTxMerkleRoot(
                bytes32(Endian.reverse256(uint256(a))), 0, bytes.concat(bytes32(Endian.reverse256(uint256(b))))
            ),
            sha256(bytes.concat(sha256(long)))
        );
    }

    // The root of a 12-level proof equals the one computed the plain way, at every index and for partial siblings.
    function testFuzzMerkleRootMatchesReference(bytes32 txId, uint16 index, bytes32[12] calldata nodes, uint8 extra) public {
        uint256 txIndex = index & 0xfff;
        bytes memory siblings = abi.encodePacked(nodes);

        bytes32 expected = bytes32(Endian.reverse256(uint256(txId)));
        for (uint256 i = 0; i < 12; ++i) {
            bytes32 sibling = bytes32(Endian.reverse256(uint256(nodes[i])));
            bytes memory pair = (txIndex >> i) & 1 == 0 ? abi.encodePacked(expected, sibling) : abi.encodePacked(sibling, expected);
            expected = sha256(bytes.concat(sha256(pair)));
        }
        assertEq(this.getTxMerkleRoot(txId, txIndex, siblings), expected);
        // Up to 31 bytes after the last sibling are not a sibling.
        assertEq(this.getTxMerkleRoot(txId, txIndex, bytes.concat(siblings, new bytes(extra % 32))), expected);

        // An index with a bit above the depth of the proof.
        vm.expectRevert(abi.encodeWithSignature("TxIndexNot0(uint256)", 1));
        this.getTxMerkleRoot(txId, txIndex | (1 << 12), siblings);
    }

    // 64 random bytes given the 4 count and length bytes of a transaction are one exactly when the 8 bytes of
    // value are an amount that can exist. Without those 4 bytes they are not.
    function testFuzzTransaction64(bytes32 a, bytes32 b, uint8 k) public {
        k = k % 5;
        bytes memory small = abi.encodePacked(a, b);
        small[4] = 0x01;
        small[41] = bytes1(k);
        small[46 + k] = 0x01;
        small[55 + k] = bytes1(4 - k);

        uint256 value = 0;
        for (uint256 i = 0; i < 8; ++i) value |= uint256(uint8(small[47 + k + i])) << (8 * i);
        assertTrue(isTransaction64(small) == (value <= 21_000_000 * 100_000_000));

        // With an amount that exists, the full parser reads the same 64 bytes as 1 input and 1 output.
        for (uint256 i = 0; i < 8; ++i) small[47 + k + i] = i < 6 ? small[47 + k + i] : bytes1(0);
        assertTrue(isTransaction64(small));
        small[0] = 0x02;
        small[1] = small[2] = small[3] = 0x00;
        BitcoinTx memory t = this.parse(small);
        assertTrue(t.validFormat);
        assertEq(t.inputs.length, 1);
        assertEq(t.inputs[0].script.length, k);
        assertEq(t.outputs.length, 1);
        assertEq(t.outputs[0].script.length, 4 - k);
        assertEq(t.locktime, Endian.reverse32(uint32(uint256(b))));

        // Any of the 4 bytes off by one and it is not a transaction.
        small[4] = 0x02;
        assertTrue(!isTransaction64(small));
        small[4] = 0x01;
        small[46 + k] = 0x02;
        assertTrue(!isTransaction64(small));
        small[46 + k] = 0x01;
        small[55 + k] = bytes1(5 - k);
        assertTrue(!isTransaction64(small));
    }

    function parse(bytes calldata rawTx) external pure returns (BitcoinTx memory) {
        return BtcProof.parseBitcoinTx(rawTx);
    }
}
