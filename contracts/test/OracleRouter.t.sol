// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/oracles/OracleRouter.sol";
import "../src/oracles/KeeperOracle.sol";
import "../src/core/StockRegistry.sol";

contract OracleRouterTest is Test {
    OracleRouter public router;
    KeeperOracle public keeperOracle;
    StockRegistry public registry;

    address public admin = address(1);
    address public keeper = address(2);

    bytes32 public constant AAPL = bytes32("AAPL");
    bytes32 public constant MSFT = bytes32("MSFT");
    bytes32 public constant PETR4 = bytes32("PETR4");

    uint256 public constant AAPL_PRICE = 175_00000000; // $175
    uint256 public constant MSFT_PRICE = 420_00000000; // $420

    function setUp() public {
        vm.startPrank(admin);

        // Deploy contracts
        registry = new StockRegistry(admin);
        keeperOracle = new KeeperOracle(admin);
        router = new OracleRouter(address(registry), address(0), admin);

        // Setup
        router.setKeeperOracle(address(keeperOracle));
        keeperOracle.grantRole(keeperOracle.KEEPER_ROLE(), keeper);

        // Register stocks
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );
        registry.registerStock(
            MSFT,
            bytes32("Microsoft"),
            1,
            address(0),
            bytes32(0),
            8
        );
        registry.registerStock(
            PETR4,
            bytes32("Petrobras"),
            2,
            address(0),
            bytes32(0),
            8
        );

        // Register in keeper oracle
        keeperOracle.registerSymbol(AAPL);
        keeperOracle.registerSymbol(MSFT);
        keeperOracle.registerSymbol(PETR4);

        vm.stopPrank();
    }

    // ============ Configuration Tests ============

    function test_Initialize() public view {
        assertEq(router.stockRegistry(), address(registry));
        assertEq(router.keeperOracle(), address(keeperOracle));
    }

    function test_ConfigureOracle() public {
        vm.prank(admin);
        router.configureOracle(
            AAPL,
            address(0),
            bytes32(0),
            IOracleRouter.OracleSource.KEEPER,
            3600,
            true
        );

        OracleRouter.OracleConfig memory config = router.getOracleConfig(AAPL);
        assertEq(config.maxAge, 3600);
        assertEq(config.useKeeperFallback, true);
    }

    function test_ConfigureOracleBatch() public {
        bytes32[] memory symbols = new bytes32[](3);
        address[] memory chainlinkFeeds = new address[](3);
        bytes32[] memory pythPriceIds = new bytes32[](3);
        IOracleRouter.OracleSource[]
            memory primarySources = new IOracleRouter.OracleSource[](3);

        symbols[0] = AAPL;
        symbols[1] = MSFT;
        symbols[2] = PETR4;

        for (uint i = 0; i < 3; i++) {
            chainlinkFeeds[i] = address(0);
            pythPriceIds[i] = bytes32(0);
            primarySources[i] = IOracleRouter.OracleSource.KEEPER;
        }

        vm.prank(admin);
        router.configureOracleBatch(
            symbols,
            chainlinkFeeds,
            pythPriceIds,
            primarySources
        );

        OracleRouter.OracleConfig memory aaplConfig = router.getOracleConfig(
            AAPL
        );
        assertEq(
            uint(aaplConfig.primarySource),
            uint(IOracleRouter.OracleSource.KEEPER)
        );
    }

    // ============ Price Retrieval Tests ============

    function test_GetPrice_FromKeeper() public {
        // Configure oracle
        vm.prank(admin);
        router.configureOracle(
            AAPL,
            address(0),
            bytes32(0),
            IOracleRouter.OracleSource.KEEPER,
            3600,
            true
        );

        // Update keeper price
        vm.prank(keeper);
        keeperOracle.updatePrice(AAPL, AAPL_PRICE, block.timestamp);

        // Get price
        IOracleRouter.PriceData memory priceData = router.getPrice(AAPL);

        assertEq(priceData.price, AAPL_PRICE);
        assertEq(
            uint(priceData.source),
            uint(IOracleRouter.OracleSource.KEEPER)
        );
    }

    function test_GetPriceUnsafe() public {
        vm.prank(admin);
        router.configureOracle(
            AAPL,
            address(0),
            bytes32(0),
            IOracleRouter.OracleSource.KEEPER,
            3600,
            true
        );

        vm.prank(keeper);
        keeperOracle.updatePrice(AAPL, AAPL_PRICE, block.timestamp);

        uint256 price = router.getPriceUnsafe(AAPL);
        assertEq(price, AAPL_PRICE);
    }

    // ============ Last Good Price Tests ============

    function test_UpdateLastGoodPrice() public {
        vm.startPrank(admin);
        router.grantRole(router.KEEPER_ROLE(), keeper);
        vm.stopPrank();

        vm.prank(keeper);
        router.updateLastGoodPrice(AAPL, AAPL_PRICE);

        (uint256 price, uint256 timestamp, , ) = router.lastGoodPrices(AAPL);
        assertEq(price, AAPL_PRICE);
        assertTrue(timestamp > 0);
    }

    function test_UpdateLastGoodPrice_DeviationAlert() public {
        vm.startPrank(admin);
        router.grantRole(router.KEEPER_ROLE(), keeper);
        vm.stopPrank();

        // Set initial price
        vm.prank(keeper);
        router.updateLastGoodPrice(AAPL, AAPL_PRICE);

        // Update with large deviation (>5%)
        uint256 newPrice = (AAPL_PRICE * 110) / 100; // +10%

        vm.prank(keeper);
        router.updateLastGoodPrice(AAPL, newPrice);

        // Alert should be set
        assertTrue(router.priceAlerts(AAPL));
    }

    // ============ Validation Tests ============

    function test_ValidatePrice_Valid() public {
        vm.prank(admin);
        router.configureOracle(
            AAPL,
            address(0),
            bytes32(0),
            IOracleRouter.OracleSource.KEEPER,
            3600,
            true
        );

        vm.prank(keeper);
        keeperOracle.updatePrice(AAPL, AAPL_PRICE, block.timestamp);

        // Price within 5% deviation
        uint256 testPrice = (AAPL_PRICE * 102) / 100;
        bool valid = router.validatePrice(AAPL, testPrice);
        assertTrue(valid);
    }

    function test_ValidatePrice_Invalid() public {
        vm.prank(admin);
        router.configureOracle(
            AAPL,
            address(0),
            bytes32(0),
            IOracleRouter.OracleSource.KEEPER,
            3600,
            true
        );

        vm.prank(keeper);
        keeperOracle.updatePrice(AAPL, AAPL_PRICE, block.timestamp);

        // Price with >5% deviation
        uint256 testPrice = (AAPL_PRICE * 110) / 100;
        bool valid = router.validatePrice(AAPL, testPrice);
        assertFalse(valid);
    }

    // ============ Staleness Tests ============

    function test_IsPriceStale_Fresh() public {
        vm.startPrank(admin);
        router.grantRole(router.KEEPER_ROLE(), keeper);
        router.configureOracle(
            AAPL,
            address(0),
            bytes32(0),
            IOracleRouter.OracleSource.KEEPER,
            3600,
            true
        );
        vm.stopPrank();

        vm.prank(keeper);
        router.updateLastGoodPrice(AAPL, AAPL_PRICE);

        bool stale = router.isPriceStale(AAPL);
        assertFalse(stale);
    }

    function test_IsPriceStale_Stale() public {
        vm.startPrank(admin);
        router.grantRole(router.KEEPER_ROLE(), keeper);
        router.configureOracle(
            AAPL,
            address(0),
            bytes32(0),
            IOracleRouter.OracleSource.KEEPER,
            3600,
            true
        );
        vm.stopPrank();

        vm.prank(keeper);
        router.updateLastGoodPrice(AAPL, AAPL_PRICE);

        // Advance time beyond max age
        vm.warp(block.timestamp + 3601);

        bool stale = router.isPriceStale(AAPL);
        assertTrue(stale);
    }

    // ============ Admin Tests ============

    function test_SetPythOracle() public {
        address newPyth = address(100);

        vm.prank(admin);
        router.setPythOracle(newPyth);

        assertEq(router.pythOracle(), newPyth);
    }

    function test_SetKeeperOracle() public {
        address newKeeper = address(200);

        vm.prank(admin);
        router.setKeeperOracle(newKeeper);

        assertEq(router.keeperOracle(), newKeeper);
    }

    function test_Pause() public {
        vm.prank(admin);
        router.pause();

        assertTrue(router.paused());
    }

    function test_Unpause() public {
        vm.prank(admin);
        router.pause();

        vm.prank(admin);
        router.unpause();

        assertFalse(router.paused());
    }

    // ============ Access Control Tests ============

    function test_ConfigureOracle_RevertIfNotAdmin() public {
        vm.prank(keeper);
        vm.expectRevert();
        router.configureOracle(
            AAPL,
            address(0),
            bytes32(0),
            IOracleRouter.OracleSource.KEEPER,
            3600,
            true
        );
    }

    function test_UpdateLastGoodPrice_RevertIfNotKeeper() public {
        vm.prank(address(999));
        vm.expectRevert();
        router.updateLastGoodPrice(AAPL, AAPL_PRICE);
    }
}

contract KeeperOracleTest is Test {
    KeeperOracle public oracle;

    address public admin = address(1);
    address public keeper = address(2);

    bytes32 public constant AAPL = bytes32("AAPL");
    uint256 public constant AAPL_PRICE = 175_00000000;

    function setUp() public {
        vm.startPrank(admin);
        oracle = new KeeperOracle(admin);
        oracle.grantRole(oracle.KEEPER_ROLE(), keeper);
        oracle.registerSymbol(AAPL);
        vm.stopPrank();
    }

    function test_RegisterSymbol() public {
        bytes32 newSymbol = bytes32("TSLA");

        vm.prank(admin);
        oracle.registerSymbol(newSymbol);

        assertTrue(oracle.isRegistered(newSymbol));
    }

    function test_RegisterSymbols_Batch() public {
        bytes32[] memory symbols = new bytes32[](3);
        symbols[0] = bytes32("MSFT");
        symbols[1] = bytes32("GOOGL");
        symbols[2] = bytes32("AMZN");

        vm.prank(admin);
        oracle.registerSymbols(symbols);

        assertTrue(oracle.isRegistered(bytes32("MSFT")));
        assertTrue(oracle.isRegistered(bytes32("GOOGL")));
        assertTrue(oracle.isRegistered(bytes32("AMZN")));
    }

    function test_UpdatePrice() public {
        vm.prank(keeper);
        oracle.updatePrice(AAPL, AAPL_PRICE, block.timestamp);

        (uint256 price, uint256 timestamp) = oracle.getPrice(AAPL);
        assertEq(price, AAPL_PRICE);
        assertEq(timestamp, block.timestamp);
    }

    function test_UpdatePrices_Batch() public {
        bytes32 msft = bytes32("MSFT");
        bytes32 googl = bytes32("GOOGL");

        vm.startPrank(admin);
        oracle.registerSymbol(msft);
        oracle.registerSymbol(googl);
        vm.stopPrank();

        bytes32[] memory symbols = new bytes32[](3);
        uint256[] memory prices = new uint256[](3);

        symbols[0] = AAPL;
        symbols[1] = msft;
        symbols[2] = googl;

        prices[0] = 175_00000000;
        prices[1] = 420_00000000;
        prices[2] = 140_00000000;

        vm.prank(keeper);
        oracle.updatePrices(symbols, prices, block.timestamp);

        (uint256 aaplPrice, ) = oracle.getPrice(AAPL);
        (uint256 msftPrice, ) = oracle.getPrice(msft);
        (uint256 googlPrice, ) = oracle.getPrice(googl);

        assertEq(aaplPrice, 175_00000000);
        assertEq(msftPrice, 420_00000000);
        assertEq(googlPrice, 140_00000000);
    }

    function test_GetPriceData() public {
        vm.prank(keeper);
        oracle.updatePriceWithMetadata(
            AAPL,
            AAPL_PRICE,
            block.timestamp,
            9500,
            1
        );

        KeeperOracle.PriceData memory data = oracle.getPriceData(AAPL);

        assertEq(data.price, AAPL_PRICE);
        assertEq(data.confidence, 9500);
        assertEq(data.source, 1);
    }

    function test_IsStale() public {
        vm.prank(keeper);
        oracle.updatePrice(AAPL, AAPL_PRICE, block.timestamp);

        assertFalse(oracle.isStale(AAPL));

        vm.warp(block.timestamp + 3601);
        assertTrue(oracle.isStale(AAPL));
    }

    function test_SetMaxAge() public {
        vm.prank(admin);
        oracle.setMaxAge(AAPL, 7200);

        assertEq(oracle.maxAges(AAPL), 7200);
    }

    function test_DeviationAlert() public {
        // Initial price
        vm.prank(keeper);
        oracle.updatePrice(AAPL, AAPL_PRICE, block.timestamp);

        // Price with >10% deviation
        uint256 newPrice = (AAPL_PRICE * 115) / 100;

        vm.prank(keeper);
        oracle.updatePrice(AAPL, newPrice, block.timestamp);

        // Should have stored previous price
        assertEq(oracle.previousPrices(AAPL), AAPL_PRICE);
    }

    function testFuzz_UpdatePrice(uint256 price) public {
        vm.assume(price > 0 && price <= type(uint128).max);

        vm.prank(keeper);
        oracle.updatePrice(AAPL, price, block.timestamp);

        (uint256 storedPrice, ) = oracle.getPrice(AAPL);
        assertEq(storedPrice, price);
    }
}
