// SPDX-License-Identifier: MIT
pragma solidity >=0.8.0;

import "forge-std/Test.sol";

import "../src/interfaces/IBtcPrism.sol";
import "../src/BtcPrism.sol";

// Lets a test overwrite stored block hashes, standing in for a ring buffer that
// 4032 submitted blocks have wrapped around.
contract BtcPrismHarness is BtcPrism {
    constructor(
        uint120 _blockHeight,
        bytes32 _blockHash,
        uint120 _blockTime,
        bytes4 _bits,
        uint32 _periodStartTime,
        bool _isTestnet
    ) BtcPrism(_blockHeight, _blockHash, _blockTime, _bits, _periodStartTime, _isTestnet) {}

    function setBlockHash(uint256 blockHeight, bytes32 blockHash) external {
        blockHashes[blockHeight % 4032] = blockHash;
    }
}

contract BtcPrismTest is DSTest {
    Vm vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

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

    // correct header for bitcoin block #717696
    // in order, all little-endian:
    // - version
    // - parent hash
    // - tx merkle root
    // - timestamp
    // - difficulty bits
    // - nonce
    bytes constant b717696 = (
        hex"00004020"
        hex"9acaa5d26d392ace656c2428c991b0a3d3d773845a1300000000000000000000"
        hex"aa8e225b1f3ea6c4b7afd5aa1cecf691a8beaa7fa1e579ce240e4a62b5ac8ecc"
        hex"2141d961"
        hex"8b8c0b17"
        hex"0d5c05bb"
    );

    bytes constant b717697 = (
        hex"0400c020"
        hex"bf559a5b0479c2a73627af40cef1835d44de7b32dd3503000000000000000000"
        hex"fe7be65b41f6cf522eac2a63f9dde1f7a6f61eee93c648c74b79cfc242dd1a94"
        hex"f241d9618b8c0b17ac09604c"
    );

    bytes headerGood =
        bytes.concat(bVer, bParent, bTxRoot, bTime, bBits, bNonce);

    bytes headerWrongParentHash =
        bytes.concat(bVer, bTxRoot, bTxRoot, bTime, bBits, bNonce);

    bytes headerWrongLength =
        bytes.concat(bVer, bParent, bTxRoot, bTime, bBits, bNonce, hex"00");

    bytes headerHashTooEasy =
        bytes.concat(bVer, bParent, bTxRoot, bTime, bBits, hex"41b360c0");

    // A clock later than every header in this file: submit rejects a header
    // timestamped more than two hours ahead of block.timestamp.
    function setUp() public {
        vm.warp(1750000000);
    }

    function testGetTarget() public {
        BtcPrism prism = createBtcPrism();
        uint256 expectedTarget;
        expectedTarget = 0x0000000000000000000B8C8B0000000000000000000000000000000000000000;
        assertEq(prism.getTarget(hex"8b8c0b17"), expectedTarget);
        expectedTarget = 0x00000000000404CB000000000000000000000000000000000000000000000000;
        assertEq(prism.getTarget(hex"cb04041b"), expectedTarget);
        expectedTarget = 0x000000000000000000096A200000000000000000000000000000000000000000;
        assertEq(prism.getTarget(hex"206a0917"), expectedTarget);
    }

    function testSubmitError() public {
        BtcPrism prism = createBtcPrism();
        assertEq(prism.getLatestBlockHeight(), 717694);
        vm.expectRevert(abi.encodeWithSelector(BadParent.selector));
        prism.submit(717695, headerWrongParentHash);
        vm.expectRevert(abi.encodeWithSelector(WrongHeaderLength.selector));
        prism.submit(717695, headerWrongLength);
        vm.expectRevert(abi.encodeWithSelector(HashAboveTarget.selector));
        prism.submit(717695, headerHashTooEasy);
    }

    // function testSubmitErrorFuzz1(bytes calldata x) public {
    //     vm.expectRevert("");
    //     prism.submit(718115, x);
    //     assert(prism.getLatestBlockHeight() == 718115);
    // }

    // function testSubmitErrorFuzz2(uint256 height, bytes calldata x) public {
    //     vm.expectRevert("");
    //     prism.submit(height, x);
    //     assert(prism.getLatestBlockHeight() == 718115);
    // }

    event NewTip(uint256 blockHeight, uint256 blockTime, bytes32 blockHash);
    event NewTotalDifficultySinceRetarget(
        uint256 blockHeight,
        uint256 totalDifficulty,
        uint32 newDifficultyBits
    );
    event Reorg(uint256 count, bytes32 oldTip, bytes32 newTip);

    function createBtcPrism() internal returns (BtcPrism prism) {
        prism = new BtcPrism(
            717694, // start at block #717694, two  blocks before retarget
            0x0000000000000000000b3dd6d6062aa8b7eb99d033fe29e507e0a0d81b5eaeed,
            1641627092,
            hex"ab980b17", // nBits of period 355
            1640422999, // time of block 715680, first of period 355
            false
        );
    }

    function testSubmit() public {
        BtcPrism prism = createBtcPrism();
        assertEq(prism.getLatestBlockHeight(), 717694);
        assertEq(prism.getLatestBlockTime(), 1641627092);
        assertEq(
            prism.getBlockHash(717694),
            0x0000000000000000000b3dd6d6062aa8b7eb99d033fe29e507e0a0d81b5eaeed
        );
        vm.expectEmit(true, true, true, true);
        emit NewTip(
            717695,
            1641627659,
            0x00000000000000000000135a8473d7d3a3b091c928246c65ce2a396dd2a5ca9a
        );
        prism.submit(717695, headerGood);
        assertEq(prism.getLatestBlockHeight(), 717695);
        assertEq(prism.getLatestBlockTime(), 1641627659);
        assertEq(
            prism.getBlockHash(717695),
            0x00000000000000000000135a8473d7d3a3b091c928246c65ce2a396dd2a5ca9a
        );
    }

    function testSubmitError2() public {
        BtcPrism prism = createBtcPrism();
        prism.submit(717695, headerGood);
        assertEq(prism.getLatestBlockHeight(), 717695);
        vm.expectRevert(abi.encodeWithSelector(NoBlocksSubmitted.selector));
        prism.submit(717696, hex"");
        assertEq(prism.getLatestBlockHeight(), 717695);
    }

    function testRetarget() public {
        BtcPrism prism = createBtcPrism();
        prism.submit(717695, headerGood);
        assertEq(prism.getLatestBlockHeight(), 717695);

        vm.expectEmit(true, true, true, true);
        emit NewTotalDifficultySinceRetarget(
            717696,
            104678001670374021593451, // = 2^256 / (new target + 1)
            386632843
        );
        vm.expectEmit(true, true, true, true);
        emit NewTip(
            717696,
            1641627937,
            0x0000000000000000000335dd327bde445d83f1ce40af2736a7c279045b9a55bf
        );
        prism.submit(717696, b717696);
        assertEq(prism.getLatestBlockHeight(), 717696);
        assertEq(prism.getLatestBlockTime(), 1641627937);
        assertEq(
            prism.getBlockHash(717696),
            0x0000000000000000000335dd327bde445d83f1ce40af2736a7c279045b9a55bf
        );
    }

    function testRetargetLonger() public {
        BtcPrism prism = createBtcPrism();
        prism.submit(717695, headerGood);
        assertEq(prism.getLatestBlockHeight(), 717695);

        vm.expectEmit(true, true, true, true);
        emit NewTotalDifficultySinceRetarget(
            717697,
            209356003340748043186902,
            386632843
        );
        vm.expectEmit(true, true, true, true);
        emit NewTip(
            717697,
            1641628146,
            0x00000000000000000000794d6f4f6ee1c09e69a81469d7456e67be3d724223fb
        );
        vm.recordLogs();
        prism.submit(717695, bytes.concat(headerGood, b717696, b717697));
        assertEq(prism.getLatestBlockHeight(), 717697);
        assertEq(vm.getRecordedLogs().length, 2);
    }

    function testComputeNextDifficultyBits() public {
        BtcPrism prism = createBtcPrism();
        // real retarget @717696
        assertEq(bytes32(prism.computeNextDifficultyBits(hex"ab980b17", 1640422999, 1641627659)), bytes32(bytes4(hex"8b8c0b17")));
        // real first difficulty change @32256
        assertEq(bytes32(prism.computeNextDifficultyBits(hex"ffff001d", 1261130161, 1262152739)), bytes32(bytes4(hex"6ad8001d")));
        // @2016: capped at powLimit, mantissa sign bit normalised
        assertEq(bytes32(prism.computeNextDifficultyBits(hex"ffff001d", 1231006505, 1233061996)), bytes32(bytes4(hex"ffff001d")));
        // negative timespan clamps to 2 weeks / 4
        assertEq(bytes32(prism.computeNextDifficultyBits(hex"ab980b17", 1000, 0)), bytes32(bytes4(hex"2ae60217")));
        // timespan clamps to 2 weeks * 4
        assertEq(bytes32(prism.computeNextDifficultyBits(hex"ab980b17", 0, 100000000)), bytes32(bytes4(hex"ac622e17")));
    }

    // Compact nBits as Bitcoin Core writes them (0x1d00ffff) to header byte order (hex"ffff001d").
    function le(uint32 compact) internal pure returns (bytes4) {
        return bytes4(
            (compact >> 24) | ((compact >> 8) & 0xff00) | ((compact << 8) & 0xff0000) | ((compact << 24) & 0xff000000)
        );
    }

    function assertNextBits(BtcPrism prism, uint32 currentDifficultyBits, uint256 startTime, uint256 endTime, uint32 nextBits)
        internal
    {
        assertEq(bytes32(prism.computeNextDifficultyBits(le(currentDifficultyBits), startTime, endTime)), bytes32(le(nextBits)));
    }

    // Bitcoin Core src/test/pow_tests.cpp: CalculateNextWorkRequired(nBits, nFirstBlockTime, nTime).
    function testComputeNextDifficultyBitsCoreVectors() public {
        BtcPrism prism = createBtcPrism();
        // get_next_work: no constraint applies (retarget @32256)
        assertNextBits(prism, 0x1d00ffff, 1261130161, 1262152739, 0x1d00d86a);
        // get_next_work_pow_limit: capped at powLimit (retarget @2016)
        assertNextBits(prism, 0x1d00ffff, 1231006505, 1233061996, 0x1d00ffff);
        // get_next_work_lower_limit_actual: timespan clamped to 2 weeks / 4 (retarget @68544)
        assertNextBits(prism, 0x1c05a3f4, 1279008237, 1279297671, 0x1c0168fd);
        // get_next_work_lower_limit_rounding: mantissa not a multiple of 4, exactly 2 weeks / 4
        assertNextBits(prism, 0x1c05a3f5, 1279297671 - 302400, 1279297671, 0x1c0168fd);
        // get_next_work_negative_actual: last block earlier than the first
        assertNextBits(prism, 0x1c05a3f4, 1279297671, 1279008237, 0x1c0168fd);
        // get_next_work_upper_limit_actual: timespan clamped to 2 weeks * 4
        assertNextBits(prism, 0x1c387f6f, 1263163443, 1269211443, 0x1d00e1fd);
        // get_next_work_first_block_time: 2015 intervals of 600s, measured from the first block's own time
        assertNextBits(prism, 0x1c05a3f4, 1269211443 + 2016 * 600, 1269211443 + 4031 * 600, 0x1c05a33c);
    }

    function testComputeNextDifficultyBitsClampBoundaries() public {
        BtcPrism prism = createBtcPrism();
        // exactly 2 weeks * 4, and one second more: clamped to the same nBits.
        // (unclamped, the extra second gives 0x18600001.)
        assertNextBits(prism, 0x18180000, 0, 4838400, 0x18600000);
        assertNextBits(prism, 0x18180000, 0, 4838401, 0x18600000);
        // one second less is not clamped
        assertNextBits(prism, 0x18180000, 0, 4838399, 0x185ffffe);
        // exactly 2 weeks / 4, and one second less: clamped to the same nBits
        assertNextBits(prism, 0x18180000, 0, 302400, 0x18060000);
        assertNextBits(prism, 0x18180000, 0, 302399, 0x18060000);
        assertNextBits(prism, 0x18180000, 0, 302401, 0x18060001);
        // the last block two weeks earlier than the first: a negative timespan clamps to
        // 2 weeks / 4. (its absolute value would leave the nBits unchanged.)
        assertNextBits(prism, 0x1c05a3f4, 1279297671 + 1209600, 1279297671, 0x1c0168fd);
    }

    // Targets of at most three bytes, which no mainnet period has: Core's GetCompact
    // shifts them up into the mantissa.
    function testComputeNextDifficultyBitsSmallTargets() public {
        BtcPrism prism = createBtcPrism();
        // 0x123456 / 4 = 0x048d15, three bytes
        assertNextBits(prism, 0x03123456, 0, 302400, 0x03048d15);
        // 0x1234 / 4 = 0x048d, two bytes
        assertNextBits(prism, 0x02123456, 0, 302400, 0x02048d00);
        // 0x12 / 4 = 0x04, one byte
        assertNextBits(prism, 0x01120000, 0, 302400, 0x01040000);
        // 0x03 / 4 = 0
        assertNextBits(prism, 0x01030000, 0, 302400, 0x00000000);
        // 0x400000 * 4 = 0x01000000, four bytes
        assertNextBits(prism, 0x03400000, 0, 4838400, 0x04010000);
    }

    // Every bignum_SetCompact vector of Bitcoin Core src/test/arith_uint256_tests.cpp, through
    // DeriveTarget (src/pow.cpp): a negative, zero, overflowing or above-powLimit target is invalid,
    // which getTarget reports as 0.
    function testGetTargetCoreVectors() public {
        BtcPrism prism = createBtcPrism();
        // zero
        assertEq(prism.getTarget(le(0x00000000)), 0);
        assertEq(prism.getTarget(le(0x00123456)), 0);
        assertEq(prism.getTarget(le(0x01003456)), 0);
        assertEq(prism.getTarget(le(0x02000056)), 0);
        assertEq(prism.getTarget(le(0x03000000)), 0);
        assertEq(prism.getTarget(le(0x04000000)), 0);
        assertEq(prism.getTarget(le(0x00923456)), 0);
        assertEq(prism.getTarget(le(0x01803456)), 0);
        assertEq(prism.getTarget(le(0x02800056)), 0);
        assertEq(prism.getTarget(le(0x03800000)), 0);
        assertEq(prism.getTarget(le(0x04800000)), 0);
        // valid, including exponents below 3
        assertEq(prism.getTarget(le(0x01123456)), 0x12);
        assertEq(prism.getTarget(le(0x02123456)), 0x1234);
        assertEq(prism.getTarget(le(0x03123456)), 0x123456);
        assertEq(prism.getTarget(le(0x04123456)), 0x12345600);
        assertEq(prism.getTarget(le(0x05009234)), 0x92340000);
        // negative
        assertEq(prism.getTarget(le(0x01fedcba)), 0);
        assertEq(prism.getTarget(le(0x04923456)), 0);
        // above powLimit (a valid SetCompact value Core still rejects as a target), and overflowing
        assertEq(prism.getTarget(le(0x20123456)), 0);
        assertEq(prism.getTarget(le(0xff123456)), 0);
        // the largest representable target at most powLimit, and the next one up (2^224)
        assertEq(prism.getTarget(le(0x1d00ffff)), 0x00000000ffff0000000000000000000000000000000000000000000000000000);
        assertEq(prism.getTarget(le(0x1d010000)), 0);
    }

    // Testnet skips the difficulty rules, but a header must still carry a target Core accepts.
    function testSubmitTestnetInvalidTarget() public {
        BtcPrism prism = new BtcPrism(717694, hash717694, time717694, bits355, time715680, true);
        // Header 717695 with nBits replaced: one above powLimit, one negative. Before Core's range
        // check either decoded to a target every hash meets.
        bytes memory head = bytes.concat(bVer, bParent, bTxRoot, bTime);
        vm.expectRevert(abi.encodeWithSelector(HashAboveTarget.selector));
        prism.submit(717695, bytes.concat(head, hex"ffff0021", bNonce));
        vm.expectRevert(abi.encodeWithSelector(HashAboveTarget.selector));
        prism.submit(717695, bytes.concat(head, hex"ffffff20", bNonce));
        assertEq(prism.getLatestBlockHeight(), 717694);
    }

    function testRetargetWrongBits() public {
        // period 355 claimed to start a day later: real header 717696 no longer matches.
        BtcPrism prism = new BtcPrism(
            717694,
            0x0000000000000000000b3dd6d6062aa8b7eb99d033fe29e507e0a0d81b5eaeed,
            1641627092,
            hex"ab980b17",
            1640422999 + 86400,
            false
        );
        prism.submit(717695, headerGood);
        vm.expectRevert(abi.encodeWithSelector(WrongDifficultyBits.selector));
        prism.submit(717696, b717696);
    }

    // ---- zero period time guard ----

    bytes32 constant hash717694 = 0x0000000000000000000b3dd6d6062aa8b7eb99d033fe29e507e0a0d81b5eaeed;
    bytes32 constant hash717695 = 0x00000000000000000000135a8473d7d3a3b091c928246c65ce2a396dd2a5ca9a;
    bytes32 constant hash717696 = 0x0000000000000000000335dd327bde445d83f1ce40af2736a7c279045b9a55bf;
    bytes32 constant hash717697 = 0x00000000000000000000794d6f4f6ee1c09e69a81469d7456e67be3d724223fb;
    uint32 constant time715680 = 1640422999; // first block of period 355
    uint32 constant time717694 = 1641627092;
    uint32 constant time717695 = 1641627659; // last block of period 355
    uint32 constant time717696 = 1641627937; // first block of period 356
    bytes4 constant bits355 = hex"ab980b17";
    bytes4 constant bits356 = hex"8b8c0b17";

    function assertPeriod(BtcPrism prism, uint256 period, bytes4 bits, uint256 startTime, uint256 endTime) internal {
        (bytes4 b, uint32 s, uint32 e) = prism.periods(period);
        assertEq(bytes32(b), bytes32(bits));
        assertEq(uint256(s), startTime);
        assertEq(uint256(e), endTime);
    }

    function testConstructorZeroPeriodStartTime() public {
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717694, hash717694, time717694, bits355, 0, false);
        // also when the anchor is the last block of its period
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717695, hash717695, time717695, bits355, 0, false);

        // The first block of a period is its own period start: there the
        // anchor's time must be nonzero, as the uint32 it is stored as.
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717696, hash717696, 0, bits356, time717696, false);
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717696, hash717696, 1 << 32, bits356, time717696, false);
    }

    function testConstructorZeroPeriodEndTime() public {
        // 717695 is the last block of period 355: its time is the period's end time.
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717695, hash717695, 0, bits355, time715680, false);
        // the end time is stored as uint32
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717695, hash717695, 1 << 32, bits355, time715680, false);

        // between the first and the last block of a period the anchor's own time is not a retarget input.
        BtcPrism prism = new BtcPrism(717694, hash717694, 0, bits355, time715680, false);
        prism.submit(717695, bytes.concat(headerGood, b717696));
        assertEq(prism.getLatestBlockHeight(), 717696);
    }

    function testTestnetAcceptsZeroPeriodTimes() public {
        // testnet difficulty is unchecked, so the period times are never used.
        BtcPrism prism = new BtcPrism(717694, hash717694, 0, bits355, 0, true);
        assertPeriod(prism, 355, bits355, 0, 0);
        prism.submit(717695, bytes.concat(headerGood, b717696, b717697));
        assertEq(prism.getLatestBlockHeight(), 717697);
        assertPeriod(prism, 355, bits355, 0, time717695);
        assertPeriod(prism, 356, bits356, time717696, 0);

        prism = new BtcPrism(717695, hash717695, 0, bits355, 0, true);
        assertPeriod(prism, 355, bits355, 0, 0);
        prism.submit(717696, b717696);
        assertEq(prism.getLatestBlockHeight(), 717696);
    }

    // ---- period bookkeeping ----

    function testAnchorMidPeriod() public {
        // 717694 is offset 2014 of period 355: the end time is not known yet.
        BtcPrism prism = createBtcPrism();
        assertPeriod(prism, 355, bits355, time715680, 0);
        assertPeriod(prism, 356, 0, 0, 0);

        prism.submit(717695, headerGood);
        assertPeriod(prism, 355, bits355, time715680, time717695);
        assertPeriod(prism, 356, 0, 0, 0);

        prism.submit(717696, b717696);
        assertPeriod(prism, 355, bits355, time715680, time717695);
        assertPeriod(prism, 356, bits356, time717696, 0);

        prism.submit(717697, b717697);
        assertPeriod(prism, 355, bits355, time715680, time717695);
        assertPeriod(prism, 356, bits356, time717696, 0);

        // 718115 (test/testblock.json) is offset 419 of period 356.
        prism = new BtcPrism(
            718115,
            0x000000000000000000061223fa4eabfa8dd8898fbd985873238ca3c31193ff25,
            1641877662,
            bits356,
            time717696,
            false
        );
        assertPeriod(prism, 356, bits356, time717696, 0);
    }

    function testAnchorAtPeriodStart() public {
        // offset 0: the anchor's own time is the period start time, and _periodStartTime is ignored.
        BtcPrism prism = new BtcPrism(717696, hash717696, time717696, bits356, 0, false);
        assertPeriod(prism, 356, bits356, time717696, 0);
        prism = new BtcPrism(717696, hash717696, time717696, bits356, time715680, false);
        assertPeriod(prism, 356, bits356, time717696, 0);
        assertPeriod(prism, 355, 0, 0, 0);

        prism.submit(717697, b717697);
        assertEq(prism.getLatestBlockHeight(), 717697);
        assertEq(prism.getBlockHash(717697), hash717697);
        assertPeriod(prism, 356, bits356, time717696, 0);
    }

    function testAnchorAtPeriodEnd() public {
        // offset 2015: the anchor's own time is the period end time, and the
        // very next header is a retarget computed from the constructor's values.
        BtcPrism prism = new BtcPrism(717695, hash717695, time717695, bits355, time715680, false);
        assertPeriod(prism, 355, bits355, time715680, time717695);

        prism.submit(717696, bytes.concat(b717696, b717697));
        assertEq(prism.getLatestBlockHeight(), 717697);
        assertPeriod(prism, 355, bits355, time715680, time717695);
        assertPeriod(prism, 356, bits356, time717696, 0);
    }

    function testAnchorAtPeriodEndWrongTime() public {
        BtcPrism prism = new BtcPrism(717695, hash717695, time717695 + 86400, bits355, time715680, false);
        vm.expectRevert(abi.encodeWithSelector(WrongDifficultyBits.selector));
        prism.submit(717696, b717696);
    }

    function testSegmentCrossingRetarget() public {
        BtcPrism prism = createBtcPrism();
        prism.submit(717695, bytes.concat(headerGood, b717696, b717697));
        assertEq(prism.getLatestBlockHeight(), 717697);
        assertEq(prism.getLatestBlockTime(), 1641628146);
        assertEq(prism.getBlockHash(717695), hash717695);
        assertEq(prism.getBlockHash(717696), hash717696);
        assertEq(prism.getBlockHash(717697), hash717697);
        assertPeriod(prism, 355, bits355, time715680, time717695);
        assertPeriod(prism, 356, bits356, time717696, 0);
    }

    // ---- segment start height ----

    bytes32 constant REORG_TOPIC = keccak256("Reorg(uint256,bytes32,bytes32)");

    /// Submits and, when the segment is accepted, checks that it started no
    /// higher than the block after the old tip and that the tip is its last header.
    function trySubmit(BtcPrism prism, uint256 blockHeight, bytes memory headers) internal returns (bool accepted) {
        uint256 oldTip = prism.getLatestBlockHeight();
        try prism.submit(blockHeight, headers) {
            accepted = true;
        } catch {}
        uint256 newTip = prism.getLatestBlockHeight();
        if (!accepted) {
            assertEq(newTip, oldTip);
            return false;
        }
        uint256 numHeaders = headers.length / 80;
        assertTrue(blockHeight <= oldTip + 1);
        assertEq(newTip, blockHeight + numHeaders - 1);
        // the tip grows by exactly the accepted headers that lie above the old tip
        // (a shorter, heavier chain lowers it instead)
        if (newTip > oldTip) assertEq(newTip - oldTip, numHeaders - (oldTip + 1 - blockHeight));
    }

    function testSubmitAboveTip() public {
        // The tip is the sixth block of a period, and the ring buffer slot of
        // tip + 4032 is the tip's own. (Block 717694 stands in for that tip.)
        uint120 tip = 717696 + 5;
        BtcPrism prism = new BtcPrism(tip, hash717694, time717694, bits355, time715680, false);

        // its real successor is not accepted 4032 blocks higher...
        vm.expectRevert(abi.encodeWithSelector(SegmentAboveTip.selector));
        prism.submit(tip + 4033, headerGood);
        vm.expectRevert(abi.encodeWithSelector(SegmentAboveTip.selector));
        prism.submit(tip + 2, headerGood);
        assertEq(prism.getLatestBlockHeight(), tip);

        // ...only directly on top of the tip.
        prism.submit(tip + 1, headerGood);
        assertEq(prism.getLatestBlockHeight(), tip + 1);
        assertEq(prism.getBlockHash(tip + 1), hash717695);
    }

    function testSubmitAboveTipOnStaleSlot() public {
        // After 4032 blocks the slot of tip + 1 still holds block tip - 4031.
        // (Block 717694 stands in for that old block.) Its real successor must
        // not be accepted again at tip + 2.
        uint120 tip = 717680; // offset 2000 of period 355
        BtcPrismHarness prism = new BtcPrismHarness(tip, keccak256("tip"), time717694, bits355, time715680, false);
        prism.setBlockHash(tip + 1, hash717694);

        vm.expectRevert(abi.encodeWithSelector(SegmentAboveTip.selector));
        prism.submit(tip + 2, headerGood);
        assertEq(prism.getLatestBlockHeight(), tip);
    }

    function testRingKeepsHashWindowAfterDeepestRollback() public {
        // Testnet mode weighs a period at its first block's nBits, so block 717696 alone
        // outweighs a full period at difficulty 1. The tip falls from the last block of
        // period 356 to its first, the furthest a tip can fall.
        uint120 tip = 717696 + 2015;
        BtcPrismHarness prism = new BtcPrismHarness(tip, keccak256("tip"), time717694, hex"ffff001d", time715680, true);
        prism.setBlockHash(717695, hash717695);
        prism.setBlockHash(717696 - 2016, keccak256("oldest"));

        vm.expectEmit(true, true, true, true);
        emit Reorg(2016, keccak256("tip"), hash717696);
        prism.submit(717696, b717696);
        assertEq(prism.getLatestBlockHeight(), 717696);
        assertEq(prism.blockHashes(tip % 4032), bytes32(0));

        // getBlockHash now serves down to 717696 - 2016, which is 4031 below the old tip.
        // 4032 slots is the smallest ring in which erasing the old tip leaves that hash alone.
        assertEq(prism.getBlockHash(717696 - 2016), keccak256("oldest"));
        prism.blockHashes(4031);
        vm.expectRevert();
        prism.blockHashes(4032);
    }

    function testSubmitStartHeightScan() public {
        // one call per 400 start heights, to keep the memory of each call small
        uint256 accepted = 0;
        for (uint256 d = 0; d < 6400; d += 400) {
            accepted += this.scanFromRealAnchor(717694 - 2100 + d, 400);
            accepted += this.scanFromEarlyTip(717696 + 5 - 2100 + d, 400);
        }
        // one header and three headers on the real anchor, one header on the early tip
        assertEq(accepted, 3);
    }

    /// Real anchor: block 717695 and its successors are accepted at their own height only.
    function scanFromRealAnchor(uint256 from, uint256 count) external returns (uint256 accepted) {
        bytes memory three = bytes.concat(headerGood, b717696, b717697);
        BtcPrism prism = createBtcPrism();
        for (uint256 h = from; h < from + count; ++h) {
            if (trySubmit(prism, h, headerGood)) {
                assertEq(h, 717695);
                ++accepted;
                prism = createBtcPrism();
            }
            if (trySubmit(prism, h, three)) {
                assertEq(h, 717695);
                assertEq(prism.getLatestBlockHeight(), 717697);
                ++accepted;
                prism = createBtcPrism();
            }
        }
    }

    /// Tip early in a period. The scan passes tip + 4033, whose parent slot is the tip's.
    function scanFromEarlyTip(uint256 from, uint256 count) external returns (uint256 accepted) {
        uint120 tip = 717696 + 5;
        BtcPrism prism = new BtcPrism(tip, hash717694, time717694, bits355, time715680, false);
        for (uint256 h = from; h < from + count; ++h) {
            if (trySubmit(prism, h, headerGood)) {
                assertEq(h, tip + 1);
                ++accepted;
                prism = new BtcPrism(tip, hash717694, time717694, bits355, time715680, false);
            }
        }
    }

    function testTipGrowsByHeadersAboveOldTip() public {
        BtcPrism prism = createBtcPrism();
        // append one, then replay it with one more, then replay two with one more
        assertTrue(trySubmit(prism, 717695, headerGood));
        assertEq(prism.getLatestBlockHeight(), 717695);
        assertTrue(trySubmit(prism, 717695, bytes.concat(headerGood, b717696)));
        assertEq(prism.getLatestBlockHeight(), 717696);
        assertTrue(trySubmit(prism, 717695, bytes.concat(headerGood, b717696, b717697)));
        assertEq(prism.getLatestBlockHeight(), 717697);
        // nothing left that is heavier
        assertTrue(!trySubmit(prism, 717697, b717697));
        assertTrue(!trySubmit(prism, 717696, bytes.concat(b717696, b717697)));
        assertTrue(!trySubmit(prism, 717698, b717697));
    }

    // ---- Reorg event ----

    function assertNoReorg(Vm.Log[] memory logs) internal {
        for (uint256 i = 0; i < logs.length; ++i) {
            assertTrue(logs[i].topics[0] != REORG_TOPIC);
        }
    }

    function testAppendEmitsNoReorg() public {
        BtcPrism prism = createBtcPrism();

        vm.recordLogs();
        prism.submit(717695, headerGood);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1); // NewTip
        assertNoReorg(logs);

        // across the retarget
        prism.submit(717696, bytes.concat(b717696, b717697));
        logs = vm.getRecordedLogs();
        assertEq(logs.length, 2); // NewTotalDifficultySinceRetarget, NewTip
        assertNoReorg(logs);
    }

    function testReplayEmitsNoReorg() public {
        // resubmitting blocks that are already stored replaces nothing
        BtcPrism prism = createBtcPrism();
        prism.submit(717695, bytes.concat(headerGood, b717696));

        vm.recordLogs();
        prism.submit(717695, bytes.concat(headerGood, b717696, b717697));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 2);
        assertNoReorg(logs);
    }

    // ---- header timestamp ----

    function testBlockTimeTooNew() public {
        BtcPrism prism = createBtcPrism();
        // header 717695 is rejected while its timestamp is more than two hours ahead...
        vm.warp(time717695 - 2 hours - 1);
        vm.expectRevert(abi.encodeWithSelector(BlockTimeTooNew.selector));
        prism.submit(717695, headerGood);
        // ...and accepted at exactly two hours.
        vm.warp(time717695 - 2 hours);
        prism.submit(717695, headerGood);
        assertEq(prism.getLatestBlockHeight(), 717695);

        // The same for the header that starts a period.
        prism = new BtcPrism(717695, hash717695, time717695, bits355, time715680, false);
        vm.warp(time717696 - 2 hours - 1);
        vm.expectRevert(abi.encodeWithSelector(BlockTimeTooNew.selector));
        prism.submit(717696, b717696);
        vm.warp(time717696 - 2 hours);
        prism.submit(717696, b717696);
        assertEq(prism.getLatestBlockHeight(), 717696);

        // Testnet skips the difficulty rules, not this one.
        prism = new BtcPrism(717694, hash717694, time717694, bits355, time715680, true);
        vm.warp(time717695 - 2 hours - 1);
        vm.expectRevert(abi.encodeWithSelector(BlockTimeTooNew.selector));
        prism.submit(717695, headerGood);
    }

    // ---- difficulty inside a period ----

    function testInPeriodWrongBits() public {
        // Period 356 anchored with other nBits than its blocks carry: real header 717697
        // meets its own target, but mainnet wants the period's nBits.
        BtcPrism prism = new BtcPrism(717696, hash717696, time717696, hex"ffff001d", 0, false);
        vm.expectRevert(abi.encodeWithSelector(WrongDifficultyBits.selector));
        prism.submit(717697, b717697);

        // testnet enforces no difficulty rule
        prism = new BtcPrism(717696, hash717696, time717696, hex"ffff001d", 0, true);
        prism.submit(717697, b717697);
        assertEq(prism.getLatestBlockHeight(), 717697);
    }

    // ---- parent ----

    // header 717695 with an all-zero parent hash
    bytes headerNoParent = bytes.concat(bVer, bytes32(0), bTxRoot, bTime, bBits, bNonce);

    function testNoParent() public {
        // Nothing is stored below the anchor, so a header at the anchor's height has no parent.
        BtcPrism prism = createBtcPrism();
        vm.expectRevert(abi.encodeWithSelector(NoParent.selector));
        prism.submit(717694, headerNoParent);
        // a nonzero parent hash does not match the empty slot
        vm.expectRevert(abi.encodeWithSelector(BadParent.selector));
        prism.submit(717694, headerGood);
    }

    // ---- segments that guards removed from submit used to reject ----

    function testConstructorHeightAboveFirstRetarget() public {
        // submit's unchecked math relies on a tip above 2016, the first retarget.
        try new BtcPrism(2016, hash717694, time717694, bits355, time715680, false) {
            fail();
        } catch (bytes memory reason) {
            assertEq(reason.length, 0);
        }
        new BtcPrism(2017, hash717694, time717694, bits355, time715680, false);
    }

    function testSubmitAtOrBelowFirstRetarget() public {
        // The lowest tip there can be. Heights up to 2016 are either more than 2016 blocks
        // deep, or their parent is not stored.
        BtcPrism prism = new BtcPrism(2017, hash717694, time717694, bits355, time715680, false);
        vm.expectRevert(abi.encodeWithSelector(TooDeepReorg.selector));
        prism.submit(0, headerGood);
        vm.expectRevert(abi.encodeWithSelector(TooDeepReorg.selector));
        prism.submit(1, headerGood);
        vm.expectRevert(abi.encodeWithSelector(BadParent.selector));
        prism.submit(2, headerGood);
        vm.expectRevert(abi.encodeWithSelector(NoParent.selector));
        prism.submit(2, headerNoParent);
        // 2016 is the first block of period 1: it never gets as far as reading period 0.
        vm.expectRevert(abi.encodeWithSelector(BadParent.selector));
        prism.submit(2016, headerGood);
        vm.expectRevert(abi.encodeWithSelector(NoParent.selector));
        prism.submit(2016, headerNoParent);
        assertEq(prism.getLatestBlockHeight(), 2017);
    }

    function testSegmentEndingInOlderPeriod() public {
        // The tip is in period 356. A segment that ends in period 355 ends below the tip.
        BtcPrism prism = createBtcPrism();
        prism.submit(717695, bytes.concat(headerGood, b717696, b717697));
        vm.expectRevert(abi.encodeWithSelector(InsufficientChainLength.selector));
        prism.submit(717695, headerGood);
        assertEq(prism.getLatestBlockHeight(), 717697);
        assertPeriod(prism, 355, bits355, time715680, time717695);
        assertPeriod(prism, 356, bits356, time717696, 0);

        // The tip is the first block of period 357. A segment that crosses into period 356
        // replaces at least the 2017 blocks from 717696 up, one more than MAX_ALLOWED_REORG.
        prism = new BtcPrism(719712, hash717694, time717694, bits356, 0, false);
        vm.expectRevert(abi.encodeWithSelector(TooDeepReorg.selector));
        prism.submit(717696, b717696);
    }

    function testSegmentSpanningTwoRetargets() public {
        BtcPrism prism = createBtcPrism();
        // 717695 is the last block of period 355. 2017 headers from there end with the last
        // block of period 356: the (all-zero) headers get as far as the parent check.
        vm.expectRevert(abi.encodeWithSelector(BadParent.selector));
        prism.submit(717695, new bytes(2017 * 80));
        // One more header crosses a second retarget, which submit does not weigh.
        try prism.submit(717695, new bytes(2018 * 80)) {
            fail();
        } catch (bytes memory reason) {
            assertEq(reason.length, 0);
        }
    }

    // ---- fork choice between mined branches ----
    //
    // The mainnet fixtures have no two branches that carry different nBits into the same period, so these headers
    // are mined for the tests, under mainnet rules, on a made-up anchor: block 4030, the last but one of period 1,
    // which started at FORK_START with nBits 0x1d00ffff (difficulty 1).
    //   X: 4031 is timestamped two weeks after FORK_START, so period 2 keeps 0x1d00ffff. X holds 4031..4034.
    //   Y: 4031 is timestamped one week after FORK_START, so period 2 has twice the difficulty, 0x1c7fff80.
    //      Y holds 4031..4034.
    //   Z: 4033..4036 on top of X's 4032, inside period 2 at difficulty 1.

    bytes32 constant FORK_ANCHOR = bytes32(uint256(0x5eed));
    uint32 constant FORK_START = 1700000000;
    bytes4 constant BITS_DIFFICULTY_1 = hex"ffff001d";
    bytes4 constant BITS_DIFFICULTY_2 = hex"80ff7f1c";
    // 2^256 / (target + 1) at difficulty 1. Difficulty 2 is exactly twice that.
    uint256 constant WORK_DIFFICULTY_1 = 4295032833;

    bytes constant X_4031 =
        hex"04000000ed5e000000000000000000000000000000000000000000000000000000000000030000000000000000000000000000000000000000000000000000000000000000666665ffff001d6e318604";
    bytes constant X_4032 =
        hex"040000002af44f9fa937d1834df37acc562c9b263c61eaa8d878e58f10776ad000000000070000000000000000000000000000000000000000000000000000000000000058686665ffff001d2103a109";
    bytes constant X_4033 =
        hex"04000000ea76717fb0a3b72ecbd8155286511f65406ffe49ff2f0f6db6ab7fc1000000000500000000000000000000000000000000000000000000000000000000000000b06a6665ffff001d45927409";
    bytes constant X_4034 =
        hex"04000000d9758b57714967bc435c47e0a5e3dc314666068b611ccbd306df3c16000000000700000000000000000000000000000000000000000000000000000000000000086d6665ffff001d1db62508";
    bytes constant Y_4031 =
        hex"04000000ed5e0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000802b5d65ffff001dc1c56607";
    bytes constant Y_4032 =
        hex"0400000003793b1a6cab27d0b979c67d10611392d8a3cb52e472aec3af5dbd0a000000000500000000000000000000000000000000000000000000000000000000000000d82d5d6580ff7f1c71b4a602";
    bytes constant Y_4033 =
        hex"04000000cc6aa78df042878e04bdbf88c1299f95c88de7e0e29d5bae6408083f00000000010000000000000000000000000000000000000000000000000000000000000030305d6580ff7f1c9e099869";
    bytes constant Y_4034 =
        hex"04000000fb64667ae8abd23f7c15a927ffb43bd7c299be4342d133a2bfff581700000000010000000000000000000000000000000000000000000000000000000000000088325d6580ff7f1c6e09c408";
    bytes constant Z_4033 =
        hex"04000000ea76717fb0a3b72ecbd8155286511f65406ffe49ff2f0f6db6ab7fc1000000000200000000000000000000000000000000000000000000000000000000000000b16a6665ffff001df3f6d208";
    bytes constant Z_4034 =
        hex"040000000758ee51c4fccbb8df2c9656617e276a200df747a7feb3975c7cf938000000000000000000000000000000000000000000000000000000000000000000000000096d6665ffff001d34bf4747";
    bytes constant Z_4035 =
        hex"0400000053031bfb4e218d1db7ebfe290204a8a76da227bad280176a8e64a17f000000000600000000000000000000000000000000000000000000000000000000000000616f6665ffff001d1015e892";
    bytes constant Z_4036 =
        hex"0400000057d340913b84e40a75309e94065b4f70e8b8b6593055e069f8e0575e000000000500000000000000000000000000000000000000000000000000000000000000b9716665ffff001df7c16a57";

    bytes32 constant HASH_X_4031 = 0x00000000d06a77108fe578d8a8ea613c269b2c56cc7af34d83d137a99f4ff42a;
    bytes32 constant HASH_X_4032 = 0x00000000c17fabb66d0f2fff49fe6f40651f51865215d8cb2eb7a3b07f7176ea;
    bytes32 constant HASH_X_4033 = 0x00000000163cdf06d3cb1c618b06664631dce3a5e0475c43bc674971578b75d9;
    bytes32 constant HASH_X_4034 = 0x00000000ac6bd45472c7ad42d16a2f169eebb14507b98c42411c98fa72ebda27;
    bytes32 constant HASH_Y_4031 = 0x000000000abd5dafc3ae72e452cba3d8921361107dc679b9d027ab6c1a3b7903;
    bytes32 constant HASH_Y_4032 = 0x000000003f080864ae5b9de2e0e78dc8959f29c188bfbd048e8742f08da76acc;
    bytes32 constant HASH_Y_4033 = 0x000000001758ffbfa233d14243be99c2d73bb4ff27a9157c3fd2abe87a6664fb;
    bytes32 constant HASH_Y_4034 = 0x00000000511c646771e6c3875a82878a9b42d4bac46d79f09477969778c381eb;
    bytes32 constant HASH_Z_4033 = 0x0000000038f97c5c97b3fea747f70d206a277e6156962cdfb8cbfcc451ee5807;
    bytes32 constant HASH_Z_4034 = 0x000000007fa1648e6a1780d2ba27a26da7a8040229feebb71d8d214efb1b0353;
    bytes32 constant HASH_Z_4035 = 0x000000005e57e0f869e0553059b6b8e8704f5b06949e30750ae4843b9140d357;
    bytes32 constant HASH_Z_4036 = 0x00000000cd6c5b4434846e2cd825ed99c4f3d0af74ae6d5a96ccc5ffafefe4d1;

    // A mainnet light client at the made-up anchor.
    function createForkAnchor() internal returns (BtcPrism) {
        return new BtcPrism(4030, FORK_ANCHOR, FORK_START + 2 weeks - 600, BITS_DIFFICULTY_1, FORK_START, false);
    }

    // A mainnet light client whose tip is branch X: 4034, the third block of period 2.
    function createForkPrism() internal returns (BtcPrism prism) {
        prism = createForkAnchor();
        prism.submit(4031, bytes.concat(X_4031, X_4032, X_4033, X_4034));
        assertBranchX(prism);
    }

    function assertBranchX(BtcPrism prism) internal {
        assertEq(prism.getLatestBlockHeight(), 4034);
        assertEq(prism.getBlockHash(4031), HASH_X_4031);
        assertEq(prism.getBlockHash(4032), HASH_X_4032);
        assertEq(prism.getBlockHash(4033), HASH_X_4033);
        assertEq(prism.getBlockHash(4034), HASH_X_4034);
        assertPeriod(prism, 1, BITS_DIFFICULTY_1, FORK_START, FORK_START + 2 weeks);
        assertPeriod(prism, 2, BITS_DIFFICULTY_1, FORK_START + 2 weeks + 600, 0);
    }

    function testForkChoiceAcrossRetarget() public {
        BtcPrism prism = createForkPrism();

        // Branch X has three blocks in period 2. One block at twice the difficulty is lighter, and the rejected
        // segment leaves the hashes and both period records as they were.
        vm.expectRevert(abi.encodeWithSelector(InsufficientTotalDifficulty.selector));
        prism.submit(4031, bytes.concat(Y_4031, Y_4032));
        assertBranchX(prism);
        // a replay of the stored branch has equal work and does not replace the tip either
        vm.expectRevert(abi.encodeWithSelector(InsufficientTotalDifficulty.selector));
        prism.submit(4031, bytes.concat(X_4031, X_4032, X_4033, X_4034));

        // Two blocks at twice the difficulty are heavier, although the branch is shorter: three blocks are replaced
        // and 4034 is erased.
        vm.expectEmit(true, true, true, true);
        emit NewTotalDifficultySinceRetarget(4033, 4 * WORK_DIFFICULTY_1, 0x1c7fff80);
        vm.expectEmit(true, true, true, true);
        emit NewTip(4033, FORK_START + 1 weeks + 1200, HASH_Y_4033);
        vm.expectEmit(true, true, true, true);
        emit Reorg(4, HASH_X_4034, HASH_Y_4033);
        prism.submit(4031, bytes.concat(Y_4031, Y_4032, Y_4033));

        assertEq(prism.getLatestBlockHeight(), 4033);
        assertEq(prism.getBlockHash(4031), HASH_Y_4031);
        assertEq(prism.getBlockHash(4032), HASH_Y_4032);
        assertEq(prism.getBlockHash(4033), HASH_Y_4033);
        assertEq(prism.blockHashes(4034 % 4032), bytes32(0));
        assertPeriod(prism, 1, BITS_DIFFICULTY_1, FORK_START, FORK_START + 1 weeks);
        assertPeriod(prism, 2, BITS_DIFFICULTY_2, FORK_START + 1 weeks + 600, 0);

        // Branch X is longer and lighter: it does not come back, and the period records stay branch Y's.
        vm.expectRevert(abi.encodeWithSelector(InsufficientTotalDifficulty.selector));
        prism.submit(4031, bytes.concat(X_4031, X_4032, X_4033, X_4034));
        assertEq(prism.getLatestBlockHeight(), 4033);
        assertEq(prism.getBlockHash(4033), HASH_Y_4033);
        assertPeriod(prism, 1, BITS_DIFFICULTY_1, FORK_START, FORK_START + 1 weeks);
        assertPeriod(prism, 2, BITS_DIFFICULTY_2, FORK_START + 1 weeks + 600, 0);
    }

    function testForkChoiceTieKeepsTip() public {
        // Two X blocks in period 2 weigh exactly as much as one Y block: a tie between different branches keeps
        // the tip.
        BtcPrism prism = createForkAnchor();
        prism.submit(4031, bytes.concat(X_4031, X_4032, X_4033));
        vm.expectRevert(abi.encodeWithSelector(InsufficientTotalDifficulty.selector));
        prism.submit(4031, bytes.concat(Y_4031, Y_4032));
        assertEq(prism.getBlockHash(4033), HASH_X_4033);
        assertPeriod(prism, 2, BITS_DIFFICULTY_1, FORK_START + 2 weeks + 600, 0);
    }

    function testForkChoiceShorterBranchErasesTail() public {
        // The tip is 4036: X up to 4032, then Z. Five blocks in period 2.
        BtcPrism prism = createForkAnchor();
        prism.submit(4031, bytes.concat(X_4031, X_4032, Z_4033, Z_4034, Z_4035, Z_4036));
        assertEq(prism.getLatestBlockHeight(), 4036);

        // Two blocks at twice the difficulty are lighter than five...
        vm.expectRevert(abi.encodeWithSelector(InsufficientTotalDifficulty.selector));
        prism.submit(4031, bytes.concat(Y_4031, Y_4032, Y_4033));
        assertEq(prism.getBlockHash(4036), HASH_Z_4036);

        // ...and three are heavier: four blocks are replaced, 4035 and 4036 are erased.
        vm.expectEmit(true, true, true, true);
        emit NewTotalDifficultySinceRetarget(4034, 6 * WORK_DIFFICULTY_1, 0x1c7fff80);
        vm.expectEmit(true, true, true, true);
        emit NewTip(4034, FORK_START + 1 weeks + 1800, HASH_Y_4034);
        vm.expectEmit(true, true, true, true);
        emit Reorg(6, HASH_Z_4036, HASH_Y_4034);
        prism.submit(4031, bytes.concat(Y_4031, Y_4032, Y_4033, Y_4034));

        assertEq(prism.getLatestBlockHeight(), 4034);
        assertEq(prism.getBlockHash(4031), HASH_Y_4031);
        assertEq(prism.getBlockHash(4034), HASH_Y_4034);
        assertEq(prism.blockHashes(4035 % 4032), bytes32(0));
        assertEq(prism.blockHashes(4036 % 4032), bytes32(0));
    }

    function testForkChoiceInsidePeriod() public {
        BtcPrism prism = createForkPrism();

        // Inside a period every block weighs the same. A branch of equal length does not replace the tip...
        vm.expectRevert(abi.encodeWithSelector(InsufficientChainLength.selector));
        prism.submit(4033, bytes.concat(Z_4033, Z_4034));
        assertBranchX(prism);

        // ...and a longer one does: two blocks replaced, one appended.
        vm.expectEmit(true, true, true, true);
        emit NewTip(4035, FORK_START + 2 weeks + 2401, HASH_Z_4035);
        vm.expectEmit(true, true, true, true);
        emit Reorg(2, HASH_X_4034, HASH_Z_4035);
        prism.submit(4033, bytes.concat(Z_4033, Z_4034, Z_4035));

        assertEq(prism.getLatestBlockHeight(), 4035);
        assertEq(prism.getBlockHash(4032), HASH_X_4032);
        assertEq(prism.getBlockHash(4033), HASH_Z_4033);
        assertEq(prism.getBlockHash(4034), HASH_Z_4034);
        assertEq(prism.getBlockHash(4035), HASH_Z_4035);
        assertPeriod(prism, 2, BITS_DIFFICULTY_1, FORK_START + 2 weeks + 600, 0);

        // The replaced branch, now one block shorter, does not come back.
        vm.expectRevert(abi.encodeWithSelector(InsufficientChainLength.selector));
        prism.submit(4033, bytes.concat(X_4033, X_4034));
        assertEq(prism.getBlockHash(4034), HASH_Z_4034);
    }
}
