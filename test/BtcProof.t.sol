// SPDX-License-Identifier: MIT
pragma solidity >=0.8.0;

import "forge-std/Test.sol";

import { Endian } from "../src/Endian.sol";
import { BtcProof, BtcTxProof, BitcoinTx, TxMerkleRootMismatch, ScriptMismatch, AmountMismatch, TxIDMismatch, BlockHashMismatch, InvalidFormat } from "../src/library/BtcProof.sol";

contract MockBtcProof {
    function validateTx(
        bytes32 blockHash,
        BtcTxProof calldata txProof,
        uint256 txOutIx
    ) external view returns (uint256, bytes memory) {
        return BtcProof.validateTx(blockHash, txProof, txOutIx);
    }

    function validateTxData(
        bytes32 blockHash,
        BtcTxProof calldata txProof,
        uint256 txOutIx
    ) external view returns (uint256, bytes memory, bytes memory) {
        return BtcProof.validateTxData(blockHash, txProof, txOutIx);
    }

    function validateOrdinalTransfer(
        bytes32 blockHash,
        BtcTxProof calldata txProof,
        uint256 txInId,
        uint32 txInPrevTxIndex,
        bytes calldata outputScript,
        uint256 satoshisExpected
    ) external view returns (bool) {
        return BtcProof.validateOrdinalTransfer(blockHash, txProof, txInId, txInPrevTxIndex, outputScript, satoshisExpected);
    }

    function readOutput(bytes calldata rawTx, uint256 txOutIx)
        external
        pure
        returns (uint256, bytes memory, bytes memory, uint256)
    {
        return BtcProof.readOutput(rawTx, txOutIx);
    }

    function getBlockHash(bytes calldata blockHeader)
        external
        pure
        returns (bytes32)
    {
        return BtcProof.getBlockHash(blockHeader);
    }

    function getBlockTxMerkleRoot(bytes calldata blockHeader)
        external
        pure
        returns (bytes32)
    {
        return BtcProof.getBlockTxMerkleRoot(blockHeader);
    }

    function getTxMerkleRoot(
        bytes32 txId,
        uint256 txIndex,
        bytes calldata siblings
    ) external view returns (bytes32) {
        return BtcProof.getTxMerkleRoot(txId, txIndex, siblings);
    }

    function getTxID(bytes calldata rawTransaction)
        external
        pure
        returns (bytes32)
    {
        return BtcProof.getTxID(rawTransaction);
    }

    function parseBitcoinTx(bytes calldata rawTx)
        external
        pure
        returns (BitcoinTx memory ret)
    {
        return BtcProof.parseBitcoinTx(rawTx);
    }

    function readVarInt(bytes calldata buf, uint256 offset)
        external
        pure
        returns (uint256 val, uint256 newOffset)
    {
        return BtcProof.readVarInt(buf, offset);
    }

    function compareScripts(bytes calldata a, bytes calldata b) external pure returns (bool cc, bool mm, bool cm) {
        return (BtcProof.compareScriptsCC(a, b), BtcProof.compareScripts(a, b), BtcProof.compareScriptsCM(a, b));
    }
}


contract BtcProofTest is DSTest {
    Vm vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    MockBtcProof BtcProofUtils = new MockBtcProof();

    // correct header for bitcoin block #717695
    // all bitcoin header values are little-endian:
    bytes constant bVer = hex"04002020";
    bytes constant bParent =
        hex"edae5e1bd8a0e007e529fe33d099ebb7a82a06d6d63d0b000000000000000000";
    bytes constant bTxRoot =
        hex"f8aec519bcd878c9713dc8153a72fd62e3667c5ade70d8d0415584b8528d79ca";
    bytes constant bTime = hex"0b40d961";
    bytes constant bBits = hex"ab980b17";
    bytes constant bNonce = hex"3dcc4d5a";

    bytes headerGood =
        bytes.concat(bVer, bParent, bTxRoot, bTime, bBits, bNonce);

    bytes32 blockHash717695 =
        0x00000000000000000000135a8473d7d3a3b091c928246c65ce2a396dd2a5ca9a;

    // correct header for bitcoin block #717696
    // in order, all little-endian:
    // - version
    // - parent hash
    // - tx merkle root
    // - timestamp
    // - difficulty bits
    // - nonce
    bytes constant header717696 = (
        hex"00004020"
        hex"9acaa5d26d392ace656c2428c991b0a3d3d773845a1300000000000000000000"
        hex"aa8e225b1f3ea6c4b7afd5aa1cecf691a8beaa7fa1e579ce240e4a62b5ac8ecc"
        hex"2141d961"
        hex"8b8c0b17"
        hex"0d5c05bb"
    );

    // header for bitcoin block #736000
    bytes constant header736000 = (
        hex"04000020"
        hex"d8280f9ce6eeebd2e117f39e1af27cb17b23c5eae6e703000000000000000000"
        hex"31b669b35884e22c31b286ed8949007609db6cb50afe8b6e6e649e62cc24e19c"
        hex"a5657c62"
        hex"ba010917"
        hex"36d09865"
    );

    bytes32 blockHash736000 =
        hex"00000000000000000002d52d9816a419b45f1f0efe9a9df4f7b64161e508323d";

    // a Bitcoin P2SH (pay to script hash) transaction.
    // in order, all little-endian:
    // - version
    // - flags
    // - tx inputs
    // - tx outputs
    // - witnesses
    // - locktime
    // bytes constant tx736000_2 = (
    //     hex"02000000"
    //     hex"0001"
    //     hex"01"
    //     hex"bb185dfa5b5c7682f4b2537fe2dcd00ce4f28de42eb4213c68fe57aaa264268b"
    //     hex"01000000"
    //     hex"17"
    //     hex"16001407bf360a5fc365d23da4889952bcb59121088ee1"
    //     hex"feffffff"
    //     hex"02"
    //     hex"8085800100000000"
    //     hex"17"
    //     hex"a914ae2f3d4b06579b62574d6178c10c882b9150374087"
    //     hex"1c20590500000000"
    //     hex"17"
    //     hex"a91415ecf89e95eb07fbc351b3f7f4c54406f7ee5c1087"
    //     hex"0247"
    //     hex"3044022025ace11487fbd2fb222ef00b14f0be6dc38cf0d028d8fc67476f4e2bb844d301022061d5a922d87186688d86d36507b1633a94d180a4f7f2b36f0f5c004e440ae57801"
    //     hex"21"
    //     hex"028401531bb6226b1068f4482ae50f94cc78f64a1dd5cf7e1e41c8eceb1dcc0be3"
    //     hex"00000000"
    // );

    // the same transaction, excluding flags and witnesses
    // the txid is a hash of this serialization
    bytes constant tx736 = (
        hex"02000000"
        hex"01"
        hex"bb185dfa5b5c7682f4b2537fe2dcd00ce4f28de42eb4213c68fe57aaa264268b"
        hex"01000000"
        hex"17"
        hex"16001407bf360a5fc365d23da4889952bcb59121088ee1"
        hex"feffffff"
        hex"02"
        hex"8085800100000000"
        hex"17"
        hex"a914ae2f3d4b06579b62574d6178c10c882b9150374087"
        hex"1c20590500000000"
        hex"17"
        hex"a91415ecf89e95eb07fbc351b3f7f4c54406f7ee5c1087"
        hex"00000000"
    );

    // merkle proof that transaction above is in block 736000
    bytes constant txProof736 = (
        hex"d298f062a08ccb73abb327f01d2e2c6109a363ac0973abc497eec663e08a6a13"
        hex"2e64222ee84f7b90b3c37ed29e4576c41868c7dcf73b1183c1c84a73c3bb0451"
        hex"ea4cc81f31578f895bd3c14fcfdd9273173e754bddca44252f261e28ba814b8a"
        hex"d3199dac99561c60e9ea390d15633534de8864c7eb37512c6a6efa1e248e91e5"
        hex"fb0f53df4e177151d7b0a41d7a49d42f4dcf5984f6198b223112d20cf6ae41ed"
        hex"b0914821bd72a12b518dc94e140d651b7a93e5bb7671b3c8821480b0838740ab"
        hex"19d90729a753c500c9dc22cc7fec9a36f9f42597edbf15ccd1d68847cf76da67"
        hex"bc09b6091ec5863f23a2f4739e4c6ba28bb7ba9bcf2266527647194e0fccd94a"
        hex"e6925c8491e0ff7e5a7db9d35c5c15f1cccc49b082fc31b1cc0a364ca1ecc358"
        hex"d7ff70aa2af09f007a0aba4e1df6e850906d22a4c3cc23cd3b87ba0cb3a57e33"
        hex"fb1f9877e50b5cbb8b88b2db234687ea108ac91a232b2472f96f08f136a5eba4"
        hex"0b2be0cdd7773b1ddd2b847c14887d9005daf04da6188f9beeccab698dcc26b9"
    );

    // Counting down from the chain of Bitcoin block hashes, to a specific txo.
    // 5. verify that we can hash a block header correctly
    function testGetBlockHash() public {
        // Block 717695
        assertEq(BtcProofUtils.getBlockHash(headerGood), blockHash717695);

        // Block 736000
        assertEq(BtcProofUtils.getBlockHash(header736000), blockHash736000);
    }

    // 4. verify that we can get the transaction merkle root from a block header
    function testGetBlockTxMerkleRoot() public {
        bytes32 expectedRoot = 0xf8aec519bcd878c9713dc8153a72fd62e3667c5ade70d8d0415584b8528d79ca;
        assertEq(BtcProofUtils.getBlockTxMerkleRoot(headerGood), expectedRoot);

        assertEq(
            BtcProofUtils.getBlockTxMerkleRoot(header736000),
            0x31b669b35884e22c31b286ed8949007609db6cb50afe8b6e6e649e62cc24e19c
        );
    }

    // 3. verify that we can recreate the same merkle root from a merkle proof
    function testGetTxMerkleRoot() public {
        // block 100000 has just 4 txs, short proof
        assertEq(
            BtcProofUtils.getTxMerkleRoot(
                0xfff2525b8931402dd09222c50775608f75787bd2b87e56995a7bdd30f79702c4,
                1,
                hex"8c14f0db3df150123e6f3dbbf30f8b955a8249b62ac1d1ff16284aefa3d06d87"
                hex"8e30899078ca1813be036a073bbf80b86cdddde1c96e9e9c99e9e3782df4ae49"
            ),
            0x6657a9252aacd5c0b2940996ecff952228c3067cc38d4885efb5a4ac4247e9f3
        );

        // block 736000, long proof
        bytes32 txId = 0x3667d5beede7d89e41b0ec456f99c93d6cc5e5caff4c4a5f993caea477b4b9b9;
        uint256 txIndex = 1;
        bytes32 expectedRoot = 0x31b669b35884e22c31b286ed8949007609db6cb50afe8b6e6e649e62cc24e19c;
        assertEq(
            BtcProofUtils.getTxMerkleRoot(txId, txIndex, txProof736),
            expectedRoot
        );
    }

    // 2. verify that we can get hash a raw tx to get the txid (merkle leaf)
    function testGetTxID() public {
        bytes32 expectedID = 0x3667d5beede7d89e41b0ec456f99c93d6cc5e5caff4c4a5f993caea477b4b9b9;
        assertEq(BtcProofUtils.getTxID(tx736), expectedID);
    }

    // 1a. to parse a raw transaction, we must understand Bitcoin's
    //     wire format. verify that we can deserialize varints.
    bytes constant buf63_offset = hex"00003f";
    bytes constant buf255 = hex"fdff00";
    bytes constant buf2to16 = hex"fe00000100";
    bytes constant buf2to32 = hex"ff0000000001000000";

    function testReadVarInt() public {
        uint256 val;
        uint256 newOffset;
        (val, newOffset) = BtcProofUtils.readVarInt(buf63_offset, 0);
        assertEq(val, 0);
        assertEq(newOffset, 1);

        (val, newOffset) = BtcProofUtils.readVarInt(buf63_offset, 2);
        assertEq(val, 63);
        assertEq(newOffset, 3);

        (val, newOffset) = BtcProofUtils.readVarInt(buf255, 0);
        assertEq(val, 255);
        assertEq(newOffset, 3);

        (val, newOffset) = BtcProofUtils.readVarInt(buf2to16, 0);
        assertEq(val, 2**16);
        assertEq(newOffset, 5);

        (val, newOffset) = BtcProofUtils.readVarInt(buf2to32, 0);
        assertEq(val, 2**32);
        assertEq(newOffset, 9);
    }

    // 1b. verify that we can parse a raw Bitcoin transaction
    function testParseTx() public {
        BitcoinTx memory t = BtcProofUtils.parseBitcoinTx(tx736);
        assertTrue(t.validFormat);

        assertEq(t.version, 2); // BIP68

        assertEq(t.inputs.length, 1);
        assertEq(
            t.inputs[0].prevTxID,
            0x8b2664a2aa57fe683c21b42ee48df2e40cd0dce27f53b2f482765c5bfa5d18bb
        );
        assertEq(t.inputs[0].prevTxIndex, 1);
        assertEq(
            keccak256(t.inputs[0].script),
            keccak256(hex"16001407bf360a5fc365d23da4889952bcb59121088ee1")
        );
        assertEq(t.inputs[0].seqNo, 4294967294);

        assertEq(t.outputs.length, 2);
        assertEq(t.outputs[0].valueSats, 25200000);
        assertEq(
            keccak256(t.outputs[0].script),
            keccak256(hex"a914ae2f3d4b06579b62574d6178c10c882b9150374087")
        );

        assertEq(t.locktime, 0);
    }

    // Versions 1 to 3 parse alike: the version is only the first 4 bytes. Others are rejected.
    function testParseTxVersions() public {
        bytes memory body = this.sliceFrom(tx736, 4);
        for (uint32 version = 0; version <= 4; ++version) {
            BitcoinTx memory t = BtcProofUtils.parseBitcoinTx(bytes.concat(bytes1(uint8(version)), hex"000000", body));
            assertTrue(t.validFormat == (version >= 1 && version <= 3));
            assertEq(t.version, version);
            if (!t.validFormat) continue;
            assertEq(t.outputs.length, 2);
            assertEq(t.outputs[0].valueSats, 25200000);
            assertEq(keccak256(t.outputs[0].script), keccak256(hex"a914ae2f3d4b06579b62574d6178c10c882b9150374087"));
        }
        // The version is all 4 bytes, little-endian.
        assertTrue(!BtcProofUtils.parseBitcoinTx(bytes.concat(hex"03000001", body)).validFormat);
    }

    function sliceFrom(bytes calldata data, uint256 start) external pure returns (bytes memory) {
        return data[start:];
    }

    function assertScriptsEqual(bytes memory a, bytes memory b, bool expected) internal {
        (bool cc, bool mm, bool cm) = BtcProofUtils.compareScripts(a, b);
        assertTrue(cc == expected);
        assertTrue(mm == expected);
        assertTrue(cm == expected);
    }

    // A script is not equal to itself with zero bytes appended, in either order and at either side of 32 bytes.
    function testCompareScripts() public {
        bytes memory p2wpkh = hex"00141111111111111111111111111111111111111111";
        bytes memory p2tr = hex"51202222222222222222222222222222222222222222222222222222222222222222";
        assertScriptsEqual(p2wpkh, p2wpkh, true);
        assertScriptsEqual(p2tr, p2tr, true);
        assertScriptsEqual(p2wpkh, p2tr, false);
        // Equal lengths, 1 byte apart: at the end, where the bytes32 comparison of a short script could cut it off.
        assertScriptsEqual(p2wpkh, hex"00141111111111111111111111111111111111111112", false);
        assertScriptsEqual(p2tr, hex"51202222222222222222222222222222222222222222222222222222222222222223", false);
        assertScriptsEqual(p2wpkh, bytes.concat(p2wpkh, hex"00"), false);
        assertScriptsEqual(bytes.concat(p2wpkh, hex"00"), p2wpkh, false);
        assertScriptsEqual(p2tr, bytes.concat(p2tr, hex"00"), false);
        assertScriptsEqual(bytes.concat(p2tr, hex"00"), p2tr, false);
        assertScriptsEqual(hex"", hex"00", false);
        assertScriptsEqual(hex"", hex"", true);
    }

    // 1,2,3,4,5. putting it all together, verify a payment.
    function testValidatePayment() public {
        bytes32 txId736 = 0x3667d5beede7d89e41b0ec456f99c93d6cc5e5caff4c4a5f993caea477b4b9b9;

        // Should succeed
        (uint256 measuredOut, ) = BtcProofUtils.validateTx(
            blockHash736000,
            BtcTxProof(header736000, txId736, 1, txProof736, tx736),
            0
        );
        assertEq(
            measuredOut,
            25200000
        );

        // Make each argument invalid, one at a time.
        vm.expectRevert(abi.encodeWithSelector(BlockHashMismatch.selector, 0x00000000000000000002d52d9816a419b45f1f0efe9a9df4f7b64161e508323d, 0x00000000000000000000135a8473d7d3a3b091c928246c65ce2a396dd2a5ca9a));
        BtcProofUtils.validateTx(
            blockHash717695,
            BtcTxProof(header736000, txId736, 1, txProof736, tx736),
            0
        );

        // - Bad tx proof (doesn't match root)
        vm.expectRevert(abi.encodeWithSelector(TxMerkleRootMismatch.selector, 0xf8aec519bcd878c9713dc8153a72fd62e3667c5ade70d8d0415584b8528d79ca, 0x31b669b35884e22c31b286ed8949007609db6cb50afe8b6e6e649e62cc24e19c));
        BtcProofUtils.validateTx(
            blockHash717695,
            BtcTxProof(headerGood, txId736, 1, txProof736, tx736),
            0
        );

        // - Wrong tx index
        vm.expectRevert(abi.encodeWithSelector(TxMerkleRootMismatch.selector, 0x31b669b35884e22c31b286ed8949007609db6cb50afe8b6e6e649e62cc24e19c, 0x28ce7a513419e3d298d4cac4ce4e7b2ede283c56f4faf3d99801bc3585b29387));
        BtcProofUtils.validateTx(
            blockHash736000,
            BtcTxProof(header736000, txId736, 2, txProof736, tx736),
            0
        );
    }

    // ---- readOutput: 1 output without building the transaction ----

    function compactSize(uint256 n) internal pure returns (bytes memory) {
        if (n < 0xfd) return abi.encodePacked(uint8(n));
        return abi.encodePacked(hex"fd", Endian.reverse16(uint16(n)));
    }

    function randomBytes(uint256 seed, bytes32 salt, uint256 length) internal pure returns (bytes memory data) {
        while (data.length < length) data = bytes.concat(data, keccak256(abi.encode(seed, salt, data.length)));
        assembly ("memory-safe") {
            mstore(data, length)
        }
    }

    // A transaction of nIn inputs and nOut outputs whose scripts are shorter than maxScript bytes: at 300, both
    // sides of the 1-byte and the 3-byte compact size.
    function buildTx(uint256 seed, uint256 nIn, uint256 nOut, uint256 maxScript) internal pure returns (bytes memory t) {
        t = abi.encodePacked(hex"02000000", compactSize(nIn));
        for (uint256 i = 0; i < nIn; ++i) {
            uint256 length = uint256(keccak256(abi.encode(seed, "in", i))) % maxScript;
            t = abi.encodePacked(
                t, keccak256(abi.encode(seed, i)), uint32(i), compactSize(length), randomBytes(seed, bytes32(i), length), hex"fdffffff"
            );
        }
        t = abi.encodePacked(t, compactSize(nOut));
        for (uint256 i = 0; i < nOut; ++i) {
            uint256 length = uint256(keccak256(abi.encode(seed, "out", i))) % maxScript;
            t = abi.encodePacked(
                t, uint64(uint256(keccak256(abi.encode(seed, "value", i)))), compactSize(length), randomBytes(seed, ~bytes32(i), length)
            );
        }
        t = abi.encodePacked(t, uint32(seed));
    }

    function buildTx(uint256 seed, uint256 nIn, uint256 nOut) internal pure returns (bytes memory) {
        return buildTx(seed, nIn, nOut, 300);
    }

    function assertReadsLikeParser(bytes memory rawTx) internal {
        assertReadsLikeParser(rawTx, 1);
    }

    // readOutput returns what parseBitcoinTx parsed, for every step-th output and the last, and panics like it past
    // the last one.
    function assertReadsLikeParser(bytes memory rawTx, uint256 step) internal {
        BitcoinTx memory t = BtcProofUtils.parseBitcoinTx(rawTx);
        assertTrue(t.validFormat);
        uint256 n = t.outputs.length;
        for (uint256 i = 0; i < n; i = i + step < n || i == n - 1 ? i + step : n - 1) {
            (uint256 sats, bytes memory script, bytes memory nextScript, uint256 nOutputs) =
                BtcProofUtils.readOutput(rawTx, i);
            assertEq(sats, t.outputs[i].valueSats);
            assertEq(keccak256(script), keccak256(t.outputs[i].script));
            assertEq(keccak256(nextScript), keccak256(i + 1 < n ? t.outputs[i + 1].script : bytes("")));
            assertEq(nOutputs, n);
        }
        vm.expectRevert(stdError.indexOOBError);
        BtcProofUtils.readOutput(rawTx, n);
        vm.expectRevert(stdError.indexOOBError);
        BtcProofUtils.readOutput(rawTx, type(uint256).max);
    }

    function testReadOutput() public {
        (uint256 sats, bytes memory script, bytes memory nextScript, uint256 nOutputs) =
            BtcProofUtils.readOutput(tx736, 0);
        assertEq(sats, 25200000);
        assertEq(keccak256(script), keccak256(hex"a914ae2f3d4b06579b62574d6178c10c882b9150374087"));
        assertEq(nextScript.length, 23);
        assertEq(nOutputs, 2);

        assertReadsLikeParser(tx736);
    }

    function testFuzzReadOutputMatchesParser(uint256 seed) public {
        assertReadsLikeParser(buildTx(seed, seed % 4, (seed >> 8) % 5));
    }

    // 252 and 253 inputs and outputs: the last count of 1 byte and the first of 3.
    function testReadOutputCompactSizeBoundary() public {
        assertReadsLikeParser(buildTx(1, 252, 252, 4), 63);
        assertReadsLikeParser(buildTx(2, 253, 253, 4), 63);
    }

    // A count that takes more bytes than it needs is read as the parser reads it.
    function testReadOutputNonMinimalCompactSize() public {
        bytes memory minimal = buildTx(3, 1, 2);
        bytes memory inputs = this.slice(minimal, 5, minimal.length);
        bytes memory nonMinimal = bytes.concat(hex"02000000", hex"fd0100", inputs);
        assertEq(nonMinimal.length, minimal.length + 2);
        assertReadsLikeParser(nonMinimal);
    }

    // Cut short anywhere, or with a byte too many, a transaction is not read.
    function testReadOutputWrongLength() public {
        bytes memory rawTx = buildTx(4, 2, 3);
        for (uint256 length = 0; length < rawTx.length; ++length) {
            bytes memory cut = this.slice(rawTx, 0, length);
            for (uint256 i = 0; i < 3; ++i) {
                vm.expectRevert();
                BtcProofUtils.readOutput(cut, i);
            }
        }
        for (uint256 i = 0; i < 3; ++i) {
            vm.expectRevert(abi.encodeWithSelector(InvalidFormat.selector));
            BtcProofUtils.readOutput(bytes.concat(rawTx, hex"00"), i);
        }
    }

    // Versions 1 to 3 are read alike, others are not.
    function testReadOutputVersions() public {
        bytes memory body = this.sliceFrom(tx736, 4);
        for (uint32 version = 0; version <= 4; ++version) {
            bytes memory rawTx = bytes.concat(bytes1(uint8(version)), hex"000000", body);
            if (version < 1 || version > 3) vm.expectRevert(abi.encodeWithSelector(InvalidFormat.selector));
            (uint256 sats,,,) = BtcProofUtils.readOutput(rawTx, 0);
            if (version >= 1 && version <= 3) assertEq(sats, 25200000);
        }
    }

    function slice(bytes calldata data, uint256 start, uint256 end) external pure returns (bytes memory) {
        return data[start:end];
    }

    // The proof of 736000 #1 with the script of the output after the payment.
    function testValidateTxData() public {
        bytes32 txId736 = 0x3667d5beede7d89e41b0ec456f99c93d6cc5e5caff4c4a5f993caea477b4b9b9;
        BtcTxProof memory proof = BtcTxProof(header736000, txId736, 1, txProof736, tx736);
        BitcoinTx memory t = BtcProofUtils.parseBitcoinTx(tx736);

        (uint256 sats, bytes memory script, bytes memory nextScript) = BtcProofUtils.validateTxData(blockHash736000, proof, 0);
        assertEq(sats, 25200000);
        assertEq(keccak256(script), keccak256(t.outputs[0].script));
        assertEq(keccak256(nextScript), keccak256(t.outputs[1].script));

        // The last output has none after it, and there is no third.
        (sats,) = BtcProofUtils.validateTx(blockHash736000, proof, 1);
        assertEq(sats, t.outputs[1].valueSats);
        vm.expectRevert(stdError.indexOOBError);
        BtcProofUtils.validateTxData(blockHash736000, proof, 1);
        vm.expectRevert(stdError.indexOOBError);
        BtcProofUtils.validateTx(blockHash736000, proof, 2);
        vm.expectRevert(stdError.indexOOBError);
        BtcProofUtils.validateTxData(blockHash736000, proof, type(uint256).max);
    }

    // A block of 1 transaction: its ID is the root. The raw transaction is 1 input and 1 output.
    function proofOfOnlyTransaction(bytes memory rawTx) internal pure returns (bytes32 blockHash, BtcTxProof memory proof) {
        bytes32 root = sha256(bytes.concat(sha256(rawTx)));
        bytes memory header = abi.encodePacked(hex"00000020", keccak256("previous block"), root, hex"0b40d961", hex"ab980b17", hex"3dcc4d5a");
        blockHash = bytes32(Endian.reverse256(uint256(sha256(bytes.concat(sha256(header))))));
        proof = BtcTxProof(header, bytes32(Endian.reverse256(uint256(root))), 0, hex"", rawTx);
    }

    // 64 bytes that hash to a node of the tree may be the 2 nodes under it: they are not read as a transaction.
    function testValidateRefuses64ByteTransaction() public {
        bytes memory head = abi.encodePacked(hex"02000000", hex"01", keccak256("previous transaction"), uint32(0), hex"00", hex"fdffffff", hex"01", Endian.reverse64(5000));

        // An output script of 4 bytes: 64 bytes.
        bytes memory rawTx = bytes.concat(head, hex"04", hex"51515151", hex"00000000");
        assertEq(rawTx.length, 64);
        (bytes32 blockHash, BtcTxProof memory proof) = proofOfOnlyTransaction(rawTx);
        vm.expectRevert(abi.encodeWithSelector(InvalidFormat.selector));
        BtcProofUtils.validateTx(blockHash, proof, 0);
        vm.expectRevert(abi.encodeWithSelector(InvalidFormat.selector));
        BtcProofUtils.validateTxData(blockHash, proof, 0);

        // The transfer of an ordinal is read with parseBitcoinTx, after the same refusal.
        uint256 previous = Endian.reverse256(uint256(keccak256("previous transaction")));
        vm.expectRevert(abi.encodeWithSelector(InvalidFormat.selector));
        BtcProofUtils.validateOrdinalTransfer(blockHash, proof, previous, 0, hex"51515151", 5000);

        // 1 byte more is a transaction like any other.
        rawTx = bytes.concat(head, hex"05", hex"5151515151", hex"00000000");
        assertEq(rawTx.length, 65);
        (blockHash, proof) = proofOfOnlyTransaction(rawTx);
        (uint256 sats, bytes memory script) = BtcProofUtils.validateTx(blockHash, proof, 0);
        assertEq(sats, 5000);
        assertEq(keccak256(script), keccak256(hex"5151515151"));
        assertTrue(BtcProofUtils.validateOrdinalTransfer(blockHash, proof, previous, 0, hex"5151515151", 5000));
    }
}
