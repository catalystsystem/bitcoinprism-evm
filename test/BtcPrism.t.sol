// SPDX-License-Identifier: MIT
pragma solidity >=0.8.0;

import "forge-std/Test.sol";

import "../src/interfaces/IBtcPrism.sol";
import "../src/BtcPrism.sol";

// Lets a test overwrite stored periods and block hashes, standing in for state
// that cannot be built from real mainnet data (a zero nTime, a competing fork).
contract BtcPrismHarness is BtcPrism {
    constructor(
        uint120 _blockHeight,
        bytes32 _blockHash,
        uint120 _blockTime,
        bytes4 _bits,
        uint32 _periodStartTime,
        bool _isTestnet
    ) BtcPrism(_blockHeight, _blockHash, _blockTime, _bits, _periodStartTime, _isTestnet) {}

    function setPeriod(uint256 period, bytes4 bits, uint32 startTime, uint32 endTime) external {
        periods[period] = Period({bits: bits, startTime: startTime, endTime: endTime});
    }

    function setBlockHash(uint256 blockHeight, bytes32 blockHash) external {
        blockHashes[blockHeight % 2000] = blockHash;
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

    function testTargetFromBits() public {
        BtcPrism prism = createBtcPrism();
        uint256 expectedTarget;
        expectedTarget = 0x0000000000000000000B8C8B0000000000000000000000000000000000000000;
        assertEq(prism.targetFromBits(hex"8b8c0b17"), expectedTarget);
        expectedTarget = 0x00000000000404CB000000000000000000000000000000000000000000000000;
        assertEq(prism.targetFromBits(hex"cb04041b"), expectedTarget);
        expectedTarget = 0x000000000000000000096A200000000000000000000000000000000000000000;
        assertEq(prism.targetFromBits(hex"206a0917"), expectedTarget);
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
            104678001670374021593451, // = (2^256 - 1) / (new target)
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

    // Every bignum_SetCompact vector of Bitcoin Core src/test/arith_uint256_tests.cpp, through
    // DeriveTarget (src/pow.cpp): a negative, zero, overflowing or above-powLimit target is invalid,
    // which targetFromBits reports as 0.
    function testTargetFromBitsCoreVectors() public {
        BtcPrism prism = createBtcPrism();
        // zero
        assertEq(prism.targetFromBits(le(0x00000000)), 0);
        assertEq(prism.targetFromBits(le(0x00123456)), 0);
        assertEq(prism.targetFromBits(le(0x01003456)), 0);
        assertEq(prism.targetFromBits(le(0x02000056)), 0);
        assertEq(prism.targetFromBits(le(0x03000000)), 0);
        assertEq(prism.targetFromBits(le(0x04000000)), 0);
        assertEq(prism.targetFromBits(le(0x00923456)), 0);
        assertEq(prism.targetFromBits(le(0x01803456)), 0);
        assertEq(prism.targetFromBits(le(0x02800056)), 0);
        assertEq(prism.targetFromBits(le(0x03800000)), 0);
        assertEq(prism.targetFromBits(le(0x04800000)), 0);
        // valid, including exponents below 3
        assertEq(prism.targetFromBits(le(0x01123456)), 0x12);
        assertEq(prism.targetFromBits(le(0x02123456)), 0x1234);
        assertEq(prism.targetFromBits(le(0x03123456)), 0x123456);
        assertEq(prism.targetFromBits(le(0x04123456)), 0x12345600);
        assertEq(prism.targetFromBits(le(0x05009234)), 0x92340000);
        // negative
        assertEq(prism.targetFromBits(le(0x01fedcba)), 0);
        assertEq(prism.targetFromBits(le(0x04923456)), 0);
        // above powLimit (a valid SetCompact value Core still rejects as a target), and overflowing
        assertEq(prism.targetFromBits(le(0x20123456)), 0);
        assertEq(prism.targetFromBits(le(0xff123456)), 0);
        // the largest representable target at most powLimit, and the next one up (2^224)
        assertEq(prism.targetFromBits(le(0x1d00ffff)), 0x00000000ffff0000000000000000000000000000000000000000000000000000);
        assertEq(prism.targetFromBits(le(0x1d010000)), 0);
    }

    // Core's retarget decodes the previous nBits without a range check and caps the result at powLimit.
    function testComputeNextDifficultyBitsUnvalidatedPreviousBits() public {
        BtcPrism prism = createBtcPrism();
        assertNextBits(prism, 0x1d010000, 0, 1209600, 0x1d00ffff);
    }

    // Bitcoin Core accepts a hash equal to the target, and checks the anchor like any other header.
    function testConstructorInvalidAnchorTarget() public {
        // a target the anchor hash does not meet
        vm.expectRevert(abi.encodeWithSelector(HashAboveTarget.selector));
        new BtcPrism(717694, hash717694, time717694, le(0x03000001), time715680, false);
        // negative
        vm.expectRevert(abi.encodeWithSelector(HashAboveTarget.selector));
        new BtcPrism(717694, hash717694, time717694, le(0x1b923456), time715680, false);
        // above powLimit: any hash would meet it
        vm.expectRevert(abi.encodeWithSelector(HashAboveTarget.selector));
        new BtcPrism(717694, hash717694, time717694, le(0x2100ffff), time715680, true);
        // a hash equal to the target is accepted
        new BtcPrism(717694, bytes32(uint256(0x123456) << 192), time717694, le(0x1b123456), time715680, true);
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

    function createHarness() internal returns (BtcPrismHarness) {
        return new BtcPrismHarness(717694, hash717694, time717694, bits355, time715680, false);
    }

    function assertPeriod(BtcPrism prism, uint256 period, bytes4 bits, uint256 startTime, uint256 endTime) internal {
        (bytes4 b, uint32 s, uint32 e) = prism.periods(period);
        assertEq(bytes32(b), bytes32(bits));
        assertEq(uint256(s), startTime);
        assertEq(uint256(e), endTime);
    }

    function testConstructorZeroPeriodStartTime() public {
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717694, hash717694, time717694, bits355, 0, false);
        // also when the anchor is the first or the last block of its period
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717696, hash717696, time717696, bits356, 0, false);
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717695, hash717695, time717695, bits355, 0, false);
    }

    function testConstructorZeroPeriodEndTime() public {
        // 717695 is the last block of period 355: its time is the period's end time.
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717695, hash717695, 0, bits355, time715680, false);
        // the end time is stored as uint32
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        new BtcPrism(717695, hash717695, 1 << 32, bits355, time715680, false);

        // anywhere else the anchor's own time is not a retarget input.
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

    function testRetargetZeroStartTime() public {
        BtcPrismHarness prism = createHarness();
        prism.submit(717695, headerGood);
        prism.setPeriod(355, bits355, 0, time717695);
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        prism.submit(717696, b717696);

        prism.setPeriod(355, bits355, time715680, time717695);
        prism.submit(717696, b717696);
        assertEq(prism.getLatestBlockHeight(), 717696);
    }

    function testRetargetZeroEndTime() public {
        BtcPrismHarness prism = createHarness();
        prism.submit(717695, headerGood);
        prism.setPeriod(355, bits355, time715680, 0);
        vm.expectRevert(abi.encodeWithSelector(ZeroPeriodTime.selector));
        prism.submit(717696, b717696);
        // in one segment the end time comes from the segment's own header 717695.
        prism.submit(717695, bytes.concat(headerGood, b717696));
        assertEq(prism.getLatestBlockHeight(), 717696);
        assertPeriod(prism, 355, bits355, time715680, time717695);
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
        // offset 0: the anchor's own time is the period start time.
        BtcPrism prism = new BtcPrism(717696, hash717696, time717696, bits356, time717696, false);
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

    function testReorgAcrossPeriodBoundary() public {
        BtcPrismHarness prism = createHarness();
        prism.submit(717695, headerGood);
        prism.submit(717696, b717696);
        assertEq(prism.getLatestBlockHeight(), 717696);

        // No competing mainnet fork exists in the test data, so the replaced
        // branch is the same two blocks with different boundary times on record.
        prism.setPeriod(355, bits355, time715680, time717695 + 86400);
        prism.setPeriod(356, bits356, time717696 + 600, 0);

        // equal work in the new period does not replace the tip
        vm.expectRevert(abi.encodeWithSelector(InsufficientTotalDifficulty.selector));
        prism.submit(717695, bytes.concat(headerGood, b717696));

        // replace 717695 and 717696, one block before and one after the retarget
        prism.submit(717695, bytes.concat(headerGood, b717696, b717697));
        assertEq(prism.getLatestBlockHeight(), 717697);
        assertEq(prism.getBlockHash(717695), hash717695);
        assertEq(prism.getBlockHash(717696), hash717696);
        assertEq(prism.getBlockHash(717697), hash717697);
        assertPeriod(prism, 355, bits355, time715680, time717695);
        assertPeriod(prism, 356, bits356, time717696, 0);
    }

    function testAnchorAtPeriodStartTimeMismatch() public {
        // offset 0: the two times describe the same block.
        vm.expectRevert(abi.encodeWithSelector(PeriodStartTimeMismatch.selector));
        new BtcPrism(717696, hash717696, time717696, bits356, time717696 + 1, false);
        vm.expectRevert(abi.encodeWithSelector(PeriodStartTimeMismatch.selector));
        new BtcPrism(717696, hash717696, time717696, bits356, time715680, false);
        // a zero block time cannot match a nonzero start time either
        vm.expectRevert(abi.encodeWithSelector(PeriodStartTimeMismatch.selector));
        new BtcPrism(717696, hash717696, 0, bits356, time717696, false);

        // anywhere else the two times are unrelated, and testnet never uses them.
        new BtcPrism(717697, hash717697, 1641628146, bits356, time717696, false);
        BtcPrism prism = new BtcPrism(717696, hash717696, time717696, bits356, time715680, true);
        assertPeriod(prism, 356, bits356, time715680, 0);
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
        // tip + 2000 is the tip's own. (Block 717694 stands in for that tip.)
        uint120 tip = 717696 + 5;
        BtcPrism prism = new BtcPrism(tip, hash717694, time717694, bits355, time715680, false);

        // its real successor is not accepted 2000 blocks higher...
        vm.expectRevert(abi.encodeWithSelector(SegmentAboveTip.selector));
        prism.submit(tip + 2001, headerGood);
        vm.expectRevert(abi.encodeWithSelector(SegmentAboveTip.selector));
        prism.submit(tip + 2, headerGood);
        assertEq(prism.getLatestBlockHeight(), tip);

        // ...only directly on top of the tip.
        prism.submit(tip + 1, headerGood);
        assertEq(prism.getLatestBlockHeight(), tip + 1);
        assertEq(prism.getBlockHash(tip + 1), hash717695);
    }

    function testSubmitAboveTipOnStaleSlot() public {
        // After 2000 blocks the slot of tip + 1 still holds block tip - 1999.
        // (Block 717694 stands in for that old block.) Its real successor must
        // not be accepted again at tip + 2.
        uint120 tip = 717680; // offset 2000 of period 355
        // The anchor must meet its own target, so plant the stand-in tip hash afterwards.
        BtcPrismHarness prism = new BtcPrismHarness(tip, hash717694, time717694, bits355, time715680, false);
        prism.setBlockHash(tip, keccak256("tip"));
        prism.setBlockHash(tip + 1, hash717694);

        vm.expectRevert(abi.encodeWithSelector(SegmentAboveTip.selector));
        prism.submit(tip + 2, headerGood);
        assertEq(prism.getLatestBlockHeight(), tip);
    }

    function testSubmitStartHeightScan() public {
        // one call per 400 start heights, to keep the memory of each call small
        uint256 accepted = 0;
        for (uint256 d = 0; d < 5200; d += 400) {
            accepted += this.scanFromRealAnchor(717694 - 1100 + d, 400);
            accepted += this.scanFromEarlyTip(717696 + 5 - 1100 + d, 400);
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

    /// Tip early in a period, where tip + 2001 is in the same period.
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

    function testReorgCountsReplacedBlocks() public {
        // The test data has no competing mainnet blocks, so the branch being
        // replaced is two planted hashes at 717695 and 717696.
        BtcPrismHarness prism = createHarness();
        prism.submit(717695, bytes.concat(headerGood, b717696));
        prism.setBlockHash(717696, keccak256("other 717696"));

        // one block replaced, one appended
        vm.expectEmit(true, true, true, true);
        emit Reorg(1, keccak256("other 717696"), hash717697);
        prism.submit(717696, bytes.concat(b717696, b717697));
        assertEq(prism.getBlockHash(717696), hash717696);

        prism = createHarness();
        prism.submit(717695, bytes.concat(headerGood, b717696));
        prism.setBlockHash(717695, keccak256("other 717695"));
        prism.setBlockHash(717696, keccak256("other 717696"));

        // two blocks replaced, one appended
        vm.expectEmit(true, true, true, true);
        emit Reorg(2, keccak256("other 717696"), hash717697);
        prism.submit(717695, bytes.concat(headerGood, b717696, b717697));
        assertEq(prism.getBlockHash(717695), hash717695);
        assertEq(prism.getBlockHash(717696), hash717696);
    }

    function testReorgCountsErasedBlocks() public {
        // A planted branch of three easy blocks 717696..717698 in period 356,
        // replaced by the single real block 717696, which carries more work.
        BtcPrismHarness prism =
            new BtcPrismHarness(717698, hash717697, 1641628146, hex"ffff001d", time717696, false);
        prism.setPeriod(355, bits355, time715680, time717695);
        prism.setBlockHash(717698, keccak256("other 717698"));
        prism.setBlockHash(717695, hash717695);
        prism.setBlockHash(717696, keccak256("other 717696"));
        prism.setBlockHash(717697, keccak256("other 717697"));

        // one block replaced, two erased
        vm.expectEmit(true, true, true, true);
        emit Reorg(3, keccak256("other 717698"), hash717696);
        prism.submit(717696, b717696);

        assertEq(prism.getLatestBlockHeight(), 717696);
        assertEq(prism.getBlockHash(717696), hash717696);
        assertEq(prism.blockHashes(717697 % 2000), bytes32(0));
        assertEq(prism.blockHashes(717698 % 2000), bytes32(0));
        assertPeriod(prism, 356, bits356, time717696, 0);
    }
}
