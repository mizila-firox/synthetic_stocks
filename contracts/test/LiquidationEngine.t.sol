// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/core/LiquidationEngine.sol";
import "../src/core/CollateralVault.sol";
import "../src/core/StockRegistry.sol";
import "../src/oracles/OracleRouter.sol";
import "../src/oracles/KeeperOracle.sol";

contract LiquidationEngineTest is Test {
    LiquidationEngine public liquidationEngine;
    CollateralVault public vault;
    StockRegistry public registry;
    OracleRouter public oracleRouter;
    KeeperOracle public keeperOracle;

    address public admin = address(1);
    address public user = address(2);
    address public liquidator = address(3);

    bytes32 public constant AAPL = bytes32("AAPL");
    uint256 public constant AAPL_PRICE = 150_00000000; // $150

    function setUp() public {
        vm.deal(user, 100 ether);
        vm.deal(liquidator, 100 ether);

        vm.startPrank(admin);

        // Deploy core contracts
        registry = new StockRegistry(admin);
        keeperOracle = new KeeperOracle(admin);
        oracleRouter = new OracleRouter(address(registry), address(0), admin);
        oracleRouter.setKeeperOracle(address(keeperOracle));

        vault = new CollateralVault(
            address(registry),
            address(oracleRouter),
            admin
        );

        liquidationEngine = new LiquidationEngine(
            address(vault),
            address(registry),
            address(oracleRouter),
            admin
        );

        // Setup vault
        vault.setLiquidationEngine(address(liquidationEngine));

        // Setup registry
        registry.setOracleRouter(address(oracleRouter));
        registry.registerStock(
            AAPL,
            bytes32("Apple Inc."),
            1,
            address(0),
            bytes32(0),
            8
        );
        registry.activateStock(AAPL);

        // Setup oracle
        keeperOracle.registerSymbol(AAPL);
        keeperOracle.updatePrice(AAPL, AAPL_PRICE, block.timestamp);

        oracleRouter.configureOracle(
            AAPL,
            address(0),
            bytes32(0),
            IOracleRouter.OracleSource.KEEPER,
            3600,
            true
        );

        vm.stopPrank();
    }

    // ============ Initialization Tests ============

    function test_Initialize() public view {
        assertEq(address(liquidationEngine.collateralVault()), address(vault));
        assertEq(address(liquidationEngine.stockRegistry()), address(registry));
        assertEq(
            address(liquidationEngine.oracleRouter()),
            address(oracleRouter)
        );
        assertEq(liquidationEngine.liquidationBonus(), 500); // 5%
        assertEq(liquidationEngine.closeFactor(), 5000); // 50%
    }

    // ============ Admin Tests ============

    function test_SetLiquidationBonus() public {
        vm.prank(admin);
        liquidationEngine.setLiquidationBonus(1000); // 10%

        assertEq(liquidationEngine.liquidationBonus(), 1000);
    }

    function test_SetLiquidationBonus_RevertIfTooHigh() public {
        vm.prank(admin);
        vm.expectRevert(
            abi.encodeWithSelector(
                LiquidationEngine.InvalidBonus.selector,
                2500
            )
        );
        liquidationEngine.setLiquidationBonus(2500); // 25% - too high
    }

    function test_SetCloseFactor() public {
        vm.prank(admin);
        liquidationEngine.setCloseFactor(7500); // 75%

        assertEq(liquidationEngine.closeFactor(), 7500);
    }

    function test_SetCloseFactor_RevertIfTooHigh() public {
        vm.prank(admin);
        vm.expectRevert("Factor too high");
        liquidationEngine.setCloseFactor(15000); // 150% - invalid
    }

    function test_Pause() public {
        vm.prank(admin);
        liquidationEngine.pause();

        assertTrue(liquidationEngine.paused());
    }

    // ============ View Function Tests ============

    function test_GetLiquidatorStats() public view {
        LiquidationEngine.LiquidatorStats memory stats = liquidationEngine
            .getLiquidatorStats(liquidator);

        assertEq(stats.totalLiquidations, 0);
        assertEq(stats.totalDebtRepaid, 0);
        assertEq(stats.totalCollateralReceived, 0);
    }

    // ============ Access Control Tests ============

    function test_SetLiquidationBonus_RevertIfNotAdmin() public {
        vm.prank(user);
        vm.expectRevert();
        liquidationEngine.setLiquidationBonus(1000);
    }

    function test_SetCloseFactor_RevertIfNotAdmin() public {
        vm.prank(user);
        vm.expectRevert();
        liquidationEngine.setCloseFactor(7500);
    }

    // ============ Fuzz Tests ============

    function testFuzz_SetLiquidationBonus(uint256 bonus) public {
        vm.assume(bonus <= 2000); // Max 20%

        vm.prank(admin);
        liquidationEngine.setLiquidationBonus(bonus);

        assertEq(liquidationEngine.liquidationBonus(), bonus);
    }

    function testFuzz_SetCloseFactor(uint256 factor) public {
        vm.assume(factor <= 10000);

        vm.prank(admin);
        liquidationEngine.setCloseFactor(factor);

        assertEq(liquidationEngine.closeFactor(), factor);
    }
}
