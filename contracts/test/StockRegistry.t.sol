// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/core/StockRegistry.sol";

contract StockRegistryTest is Test {
    StockRegistry public registry;

    address public admin = address(1);
    address public operator = address(2);
    address public user = address(3);

    bytes32 public constant AAPL = bytes32("AAPL");
    bytes32 public constant MSFT = bytes32("MSFT");
    bytes32 public constant PETR4 = bytes32("PETR4");

    event StockRegistered(bytes32 indexed symbol, bytes32 name, uint8 exchange);
    event StockActivated(bytes32 indexed symbol);
    event StockDeactivated(bytes32 indexed symbol);

    function setUp() public {
        vm.startPrank(admin);
        registry = new StockRegistry(admin);

        // Grant operator role
        registry.grantRole(registry.OPERATOR_ROLE(), operator);
        vm.stopPrank();
    }

    // ============ Initialization Tests ============

    function test_Initialize() public view {
        assertEq(registry.hasRole(registry.DEFAULT_ADMIN_ROLE(), admin), true);
        assertEq(registry.hasRole(registry.ADMIN_ROLE(), admin), true);
        assertEq(registry.totalStocks(), 0);
        assertEq(registry.activeStockCount(), 0);
    }

    // ============ Stock Registration Tests ============

    function test_RegisterStock() public {
        vm.prank(admin);
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1, // NASDAQ
            address(0), // No Chainlink
            bytes32(0), // No Pyth
            8
        );

        assertEq(registry.totalStocks(), 1);

        IStockRegistry.StockInfo memory stock = registry.getStock(AAPL);
        assertEq(stock.symbol, AAPL);
        assertEq(stock.exchange, 1);
        assertEq(stock.decimals, 8);
        assertEq(stock.isActive, false);
    }

    function test_RegisterStock_RevertIfNotAdmin() public {
        vm.prank(user);
        vm.expectRevert();
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );
    }

    function test_RegisterStock_RevertIfEmptySymbol() public {
        vm.prank(admin);
        vm.expectRevert(
            abi.encodeWithSelector(StockRegistry.InvalidSymbol.selector)
        );
        registry.registerStock(
            bytes32(0),
            bytes32("Empty"),
            1,
            address(0),
            bytes32(0),
            8
        );
    }

    function test_RegisterStock_RevertIfDuplicate() public {
        vm.startPrank(admin);
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );

        vm.expectRevert(
            abi.encodeWithSelector(
                StockRegistry.StockAlreadyExists.selector,
                AAPL
            )
        );
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );
        vm.stopPrank();
    }

    function test_RegisterStockBatch() public {
        bytes32[] memory symbols = new bytes32[](3);
        bytes32[] memory names = new bytes32[](3);
        uint8[] memory exchanges = new uint8[](3);
        address[] memory chainlinkFeeds = new address[](3);
        bytes32[] memory pythPriceIds = new bytes32[](3);
        uint8[] memory decimalsArr = new uint8[](3);

        symbols[0] = AAPL;
        symbols[1] = MSFT;
        symbols[2] = PETR4;

        names[0] = bytes32("Apple Inc.");
        names[1] = bytes32("Microsoft");
        names[2] = bytes32("Petrobras");

        exchanges[0] = 1; // NASDAQ
        exchanges[1] = 1; // NASDAQ
        exchanges[2] = 2; // B3

        for (uint i = 0; i < 3; i++) {
            chainlinkFeeds[i] = address(0);
            pythPriceIds[i] = bytes32(0);
            decimalsArr[i] = 8;
        }

        vm.prank(admin);
        registry.registerStockBatch(
            symbols,
            names,
            exchanges,
            chainlinkFeeds,
            pythPriceIds,
            decimalsArr
        );

        assertEq(registry.totalStocks(), 3);

        IStockRegistry.StockInfo memory apple = registry.getStock(AAPL);
        assertEq(apple.exchange, 1);

        IStockRegistry.StockInfo memory petro = registry.getStock(PETR4);
        assertEq(petro.exchange, 2);
    }

    // ============ Activation Tests ============

    function test_ActivateStock() public {
        vm.prank(admin);
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );

        vm.prank(operator);
        registry.activateStock(AAPL);

        assertEq(registry.isStockActive(AAPL), true);
        assertEq(registry.activeStockCount(), 1);
    }

    function test_DeactivateStock() public {
        vm.prank(admin);
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );

        vm.prank(operator);
        registry.activateStock(AAPL);
        assertEq(registry.isStockActive(AAPL), true);

        vm.prank(operator);
        registry.deactivateStock(AAPL);
        assertEq(registry.isStockActive(AAPL), false);
        assertEq(registry.activeStockCount(), 0);
    }

    // ============ Oracle Configuration Tests ============

    function test_UpdateOracleConfig() public {
        vm.prank(admin);
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );

        address mockChainlink = address(100);
        bytes32 mockPyth = bytes32(uint256(200));

        vm.prank(admin);
        registry.updateStockOracles(AAPL, mockChainlink, mockPyth);

        IStockRegistry.StockInfo memory stock = registry.getStock(AAPL);
        assertEq(stock.chainlinkFeed, mockChainlink);
        assertEq(stock.pythPriceId, mockPyth);
    }

    // ============ Synthetic Token Tests ============

    function test_SetSyntheticToken() public {
        vm.prank(admin);
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );

        address mockToken = address(500);

        vm.prank(admin);
        registry.setSyntheticToken(AAPL, mockToken);

        assertEq(registry.getSyntheticToken(AAPL), mockToken);
    }

    // ============ Query Tests ============

    function test_GetAllSymbols() public {
        vm.startPrank(admin);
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
        vm.stopPrank();

        bytes32[] memory symbols = registry.getAllSymbols();
        assertEq(symbols.length, 3);
    }

    function test_GetActiveSymbols() public {
        vm.startPrank(admin);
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
        vm.stopPrank();

        vm.startPrank(operator);
        registry.activateStock(AAPL);
        registry.activateStock(PETR4);
        vm.stopPrank();

        bytes32[] memory active = registry.getActiveStocks();
        assertEq(active.length, 2);
    }

    function test_GetStocksByExchange() public {
        vm.startPrank(admin);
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
        vm.stopPrank();

        bytes32[] memory nasdaq = registry.getStocksByExchange(1);
        bytes32[] memory b3 = registry.getStocksByExchange(2);

        assertEq(nasdaq.length, 2);
        assertEq(b3.length, 1);
    }

    // ============ Collateral Ratio Tests ============

    function test_SetMinCollateralRatio() public {
        vm.prank(admin);
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );

        vm.prank(admin);
        registry.setMinCollateralRatio(AAPL, 17500); // 175%

        IStockRegistry.StockInfo memory stock = registry.getStock(AAPL);
        assertEq(stock.minCollateralRatio, 17500);
    }

    function test_SetMinCollateralRatio_RevertIfTooLow() public {
        vm.prank(admin);
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );

        vm.prank(admin);
        vm.expectRevert();
        registry.setMinCollateralRatio(AAPL, 10000); // 100% - too low
    }

    // ============ Pause Tests ============

    function test_Pause() public {
        vm.prank(admin);
        registry.pause();

        assertEq(registry.paused(), true);
    }

    function test_Unpause() public {
        vm.prank(admin);
        registry.pause();

        vm.prank(admin);
        registry.unpause();

        assertEq(registry.paused(), false);
    }

    // ============ Fuzz Tests ============

    function testFuzz_RegisterMultipleStocks(uint8 count) public {
        vm.assume(count > 0 && count <= 100);

        vm.startPrank(admin);
        for (uint8 i = 0; i < count; i++) {
            bytes32 symbol = bytes32(uint256(i + 1));
            registry.registerStock(
                symbol,
                bytes32("Test Stock"),
                i % 3,
                address(0),
                bytes32(0),
                8
            );
        }
        vm.stopPrank();

        assertEq(registry.totalStocks(), count);
    }
}
