// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/core/CollateralVault.sol";
import "../src/core/StockRegistry.sol";
import "../src/oracles/OracleRouter.sol";
import "../src/oracles/KeeperOracle.sol";

contract CollateralVaultTest is Test {
    CollateralVault public vault;
    StockRegistry public registry;
    OracleRouter public oracleRouter;
    KeeperOracle public keeperOracle;

    address public admin = address(1);
    address public user = address(2);
    address public liquidator = address(3);

    bytes32 public constant AAPL = bytes32("AAPL");

    // Price: $150 = 150 * 1e8
    uint256 public constant AAPL_PRICE = 150_00000000;

    function setUp() public {
        vm.deal(user, 100 ether);
        vm.deal(liquidator, 100 ether);

        // Deploy contracts
        vm.startPrank(admin);

        registry = new StockRegistry(admin);
        keeperOracle = new KeeperOracle(admin);
        oracleRouter = new OracleRouter(address(registry), address(0), admin);
        oracleRouter.setKeeperOracle(address(keeperOracle));

        vault = new CollateralVault(
            address(registry),
            address(oracleRouter),
            admin
        );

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

        // Configure oracle router for AAPL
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

    // ============ Deposit Tests ============

    function test_DepositETH() public {
        uint256 depositAmount = 1 ether;

        vm.prank(user);
        uint256 positionId = vault.deposit{value: depositAmount}(AAPL);

        assertEq(positionId, 1);

        ICollateralVault.Position memory pos = vault.getPosition(positionId);
        assertEq(pos.owner, user);
        assertEq(pos.stockSymbol, AAPL);
        assertEq(pos.collateralAmount, depositAmount);
        assertEq(pos.syntheticAmount, 0);
        assertEq(pos.isActive, true);
    }

    function test_DepositETH_MultipleDeposits() public {
        vm.startPrank(user);

        vault.deposit{value: 1 ether}(AAPL);
        vault.addCollateral{value: 0.5 ether}(1);

        ICollateralVault.Position memory pos = vault.getPosition(1);
        assertEq(pos.collateralAmount, 1.5 ether);

        vm.stopPrank();
    }

    function test_DepositETH_RevertIfZero() public {
        vm.prank(user);
        vm.expectRevert(
            abi.encodeWithSelector(CollateralVault.InvalidAmount.selector)
        );
        vault.deposit{value: 0}(AAPL);
    }

    function test_DepositETH_RevertIfInactiveStock() public {
        vm.prank(admin);
        registry.deactivateStock(AAPL);

        vm.prank(user);
        vm.expectRevert(
            abi.encodeWithSelector(
                CollateralVault.StockNotActive.selector,
                AAPL
            )
        );
        vault.deposit{value: 1 ether}(AAPL);
    }

    // ============ Withdrawal Tests ============

    function test_Withdraw() public {
        vm.startPrank(user);

        vault.deposit{value: 2 ether}(AAPL);

        uint256 balanceBefore = user.balance;
        vault.withdraw(1, 1 ether);
        uint256 balanceAfter = user.balance;

        assertEq(balanceAfter - balanceBefore, 1 ether);

        ICollateralVault.Position memory pos = vault.getPosition(1);
        assertEq(pos.collateralAmount, 1 ether);

        vm.stopPrank();
    }

    function test_Withdraw_RevertIfNotOwner() public {
        vm.prank(user);
        vault.deposit{value: 2 ether}(AAPL);

        vm.prank(liquidator);
        vm.expectRevert(
            abi.encodeWithSelector(
                CollateralVault.NotPositionOwner.selector,
                1,
                liquidator
            )
        );
        vault.withdraw(1, 1 ether);
    }

    function test_Withdraw_RevertIfInsufficientBalance() public {
        vm.startPrank(user);

        vault.deposit{value: 1 ether}(AAPL);

        vm.expectRevert(
            abi.encodeWithSelector(
                CollateralVault.InsufficientBalance.selector,
                2 ether,
                1 ether
            )
        );
        vault.withdraw(1, 2 ether);

        vm.stopPrank();
    }

    // ============ Mint Tests ============

    function test_Mint() public {
        // Create mock synthetic token
        address mockToken = address(100);
        vm.prank(admin);
        registry.setSyntheticToken(AAPL, mockToken);

        // Mock the synthetic token mint function
        vm.mockCall(
            mockToken,
            abi.encodeWithSignature(
                "mint(address,uint256)",
                user,
                100_00000000 - 30000000
            ), // minus fee
            abi.encode()
        );

        vm.startPrank(user);

        // Deposit 10 ETH (worth ~$30,000 at $3000/ETH)
        vault.deposit{value: 10 ether}(AAPL);

        // Mint $100 worth of AAPL (1 share at $150 = ~0.67 tokens)
        // With 150% collateral ratio, $30,000 collateral allows ~$20,000 debt
        uint256 mintAmount = 100_00000000; // 100 tokens with 8 decimals
        vault.mint(1, mintAmount);

        ICollateralVault.Position memory pos = vault.getPosition(1);
        assertEq(pos.syntheticAmount, mintAmount);

        vm.stopPrank();
    }

    // ============ Burn Tests ============

    function test_Burn() public {
        // Setup
        address mockToken = address(100);
        vm.prank(admin);
        registry.setSyntheticToken(AAPL, mockToken);

        uint256 mintAmount = 100_00000000;

        // Mock mint
        vm.mockCall(
            mockToken,
            abi.encodeWithSignature(
                "mint(address,uint256)",
                user,
                mintAmount - 30000000
            ),
            abi.encode()
        );

        vm.startPrank(user);
        vault.deposit{value: 10 ether}(AAPL);
        vault.mint(1, mintAmount);

        // Mock burn
        uint256 burnAmount = 50_00000000;
        vm.mockCall(
            mockToken,
            abi.encodeWithSignature("burn(address,uint256)", user, burnAmount),
            abi.encode()
        );

        vault.burn(1, burnAmount);

        ICollateralVault.Position memory pos = vault.getPosition(1);
        assertEq(pos.syntheticAmount, mintAmount - burnAmount);

        vm.stopPrank();
    }

    // ============ Close Position Tests ============

    function test_ClosePosition() public {
        // Setup with no debt
        vm.startPrank(user);

        vault.deposit{value: 5 ether}(AAPL);

        uint256 balanceBefore = user.balance;
        vault.closePosition(1);
        uint256 balanceAfter = user.balance;

        assertEq(balanceAfter - balanceBefore, 5 ether);

        ICollateralVault.Position memory pos = vault.getPosition(1);
        assertEq(pos.isActive, false);
        assertEq(pos.collateralAmount, 0);

        vm.stopPrank();
    }

    // ============ Health Factor Tests ============

    function test_GetHealthFactor_NoDebt() public {
        vm.prank(user);
        vault.deposit{value: 1 ether}(AAPL);

        uint256 health = vault.getHealthFactor(1);
        assertEq(health, type(uint256).max);
    }

    // ============ Admin Tests ============

    function test_SetProtocolFee() public {
        vm.prank(admin);
        vault.setProtocolFee(50); // 0.5%

        assertEq(vault.protocolFee(), 50);
    }

    function test_SetProtocolFee_RevertIfTooHigh() public {
        vm.prank(admin);
        vm.expectRevert("Fee too high");
        vault.setProtocolFee(1100); // 11%
    }

    function test_Pause() public {
        vm.prank(admin);
        vault.pause();

        vm.prank(user);
        vm.expectRevert();
        vault.deposit{value: 1 ether}(AAPL);
    }

    // ============ View Function Tests ============

    function test_GetUserPositions() public {
        vm.startPrank(user);

        vault.deposit{value: 1 ether}(AAPL);

        uint256[] memory positions = vault.getUserPositions(user);
        assertEq(positions.length, 1);
        assertEq(positions[0], 1);

        vm.stopPrank();
    }

    function test_GetCollateralRatio_NoDebt() public {
        vm.prank(user);
        vault.deposit{value: 1 ether}(AAPL);

        uint256 ratio = vault.getCollateralRatio(1);
        assertEq(ratio, type(uint256).max);
    }

    // ============ Fuzz Tests ============

    function testFuzz_Deposit(uint256 amount) public {
        vm.assume(amount > 0 && amount <= 100 ether);
        vm.deal(user, amount);

        vm.prank(user);
        uint256 positionId = vault.deposit{value: amount}(AAPL);

        ICollateralVault.Position memory pos = vault.getPosition(positionId);
        assertEq(pos.collateralAmount, amount);
    }

    // ============ Receive ETH ============

    function test_ReceiveETH() public {
        (bool success, ) = address(vault).call{value: 1 ether}("");
        assertTrue(success);
    }
}
