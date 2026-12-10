// SPDX-License-Identifier: MIT
pragma solidity >=0.8.0;

import "forge-std/Test.sol";

import { BtcScript} from "../src/library/BtcScript.sol";

contract BtcProofTest is DSTest {

    function testGetP2SH() public {
        bytes memory validP2SH = hex"a914ae2f3d4b06579b62574d6178c10c882b9150374087";
        bytes memory invalidP2SH1 = hex"a914ae2f3d4b06579b62574d6178c10c882b9150374086";
        bytes memory invalidP2SH2 = hex"a900ae2f3d4b06579b62574d6178c10c882b9150374087";

        assertEq(
            uint160(this.decodeP2SH(validP2SH)),
            0x00ae2f3d4b06579b62574d6178c10c882b91503740
        );

        assertEq(uint160(this.decodeP2SH(invalidP2SH1)), 0);
        assertEq(uint160(this.decodeP2SH(invalidP2SH2)), 0);
    }

    function decodeP2SH(bytes calldata P2SH) external pure returns(bytes20) {
        return BtcScript.decodeP2SH(P2SH);
    }

    // --- embedOpReturn --- //
    // Bitcoin writes the length after OP_PUSHDATA2 and OP_PUSHDATA4 in little-endian: the lowest byte first.

    Vm constant vm = Vm(HEVM_ADDRESS);

    string constant PUSHDATA2_VECTOR = "/test/vectors/btcproof/real/outscript_opreturn_pushdata2_813.json";

    function embedOpReturn(bytes calldata data) external pure returns(bytes memory) {
        return BtcScript.embedOpReturn(data);
    }

    /// @dev Mainnet transaction 7604...279b at height 978350: OP_RETURN OP_PUSHDATA2 with 809 bytes of data.
    function testEmbedOpReturnMatchesMainnetPushdata2Output() public {
        string memory j = vm.readFile(string.concat(vm.projectRoot(), PUSHDATA2_VECTOR));
        bytes memory script = vm.parseJsonBytes(j, ".outputs[0].script");
        assertEq(script.length, 813);

        // OP_RETURN (1) | OP_PUSHDATA2 (1) | length (2) | data
        bytes memory data = new bytes(script.length - 4);
        for (uint256 i; i < data.length; ++i) {
            data[i] = script[i + 4];
        }

        assertEq0(this.embedOpReturn(data), script);
    }

    function testEmbedOpReturnPushPrefixes() public {
        assertPrefix(0, hex"6a00");
        assertPrefix(1, hex"6a01");
        assertPrefix(75, hex"6a4b");
        assertPrefix(76, hex"6a4c4c");
        assertPrefix(255, hex"6a4cff");
        assertPrefix(256, hex"6a4d0001");
        assertPrefix(300, hex"6a4d2c01");
        assertPrefix(65_535, hex"6a4dffff");
        assertPrefix(65_536, hex"6a4e00000100");
        assertPrefix(70_000, hex"6a4e70110100");
    }

    /// @dev Reads the script back the way a Bitcoin script interpreter does and compares with what was embedded.
    function testFuzzEmbedOpReturnReadsBack(uint256 length, bytes32 seed) public {
        length = 1 + (length % 70_000);
        bytes memory data = makeData(length, seed);

        bytes memory script = this.embedOpReturn(data);

        assertEq(uint8(script[0]), 0x6a);
        uint256 opcode = uint8(script[1]);
        uint256 pushed;
        uint256 offset;
        if (opcode <= 75) {
            (pushed, offset) = (opcode, 2);
        } else if (opcode == 0x4c) {
            (pushed, offset) = (uint8(script[2]), 3);
        } else if (opcode == 0x4d) {
            (pushed, offset) = (uint256(uint8(script[2])) | (uint256(uint8(script[3])) << 8), 4);
        } else {
            assertEq(opcode, 0x4e);
            pushed = uint256(uint8(script[2])) | (uint256(uint8(script[3])) << 8)
                | (uint256(uint8(script[4])) << 16) | (uint256(uint8(script[5])) << 24);
            offset = 6;
        }

        assertEq(pushed, length, "pushed length");
        assertEq(script.length, offset + length, "script length");
        // The shortest push that fits has to be used.
        uint256 shortest = length <= 75 ? length : length <= 255 ? 0x4c : length <= 65_535 ? 0x4d : 0x4e;
        assertEq(opcode, shortest, "opcode");

        bytes32 tail;
        assembly {
            tail := keccak256(add(add(script, 0x20), offset), length)
        }
        assertEq(tail, keccak256(data), "data");
    }

    /// @dev The script for `length` bytes of data starts with `prefix` and is followed by exactly the data.
    function assertPrefix(uint256 length, bytes memory prefix) internal {
        bytes memory data = makeData(length, bytes32(length));
        assertEq0(this.embedOpReturn(data), bytes.concat(prefix, data));
    }

    function makeData(uint256 length, bytes32 seed) internal pure returns (bytes memory data) {
        data = new bytes(length);
        for (uint256 i; i < length; i += 32) {
            bytes32 word = keccak256(abi.encode(seed, i));
            assembly {
                mstore(add(add(data, 0x20), i), word)
            }
        }
    }
}
