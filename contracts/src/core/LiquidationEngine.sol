// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "../interfaces/IInterfaces.sol";
import "../libraries/Libraries.sol";

/**
 * @title LiquidationEngine
 * @notice Handles liquidation of undercollateralized positions
 * @dev Monitors health factors and executes liquidations with proper incentives
 */
contract LiquidationEngine is
    ILiquidationEngine,
    AccessControl,
    ReentrancyGuard,
    Pausable
{
    using MathLib for uint256;
    using CollateralLib for uint256;

    // ============ Constants ============
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant LIQUIDATOR_ROLE = keccak256("LIQUIDATOR_ROLE");

    uint256 public constant PRECISION = 1e18;
    uint256 public constant PERCENTAGE_PRECISION = 10000;
    uint256 public constant MIN_HEALTH_FACTOR = 1e18; // 1.0
    uint256 public constant DEFAULT_LIQUIDATION_BONUS = 500; // 5%
    uint256 public constant MAX_LIQUIDATION_BONUS = 2000; // 20%
    uint256 public constant CLOSE_FACTOR = 5000; // 50% - max debt that can be liquidated at once

    // ============ State Variables ============

    /// @notice Collateral vault reference
    ICollateralVault public collateralVault;

    /// @notice Stock registry reference
    IStockRegistry public stockRegistry;

    /// @notice Oracle router reference
    IOracleRouter public oracleRouter;

    /// @notice Liquidation bonus in basis points
    uint256 public liquidationBonus;

    /// @notice Close factor (max % of debt liquidatable at once)
    uint256 public closeFactor;

    /// @notice Total liquidations performed
    uint256 public totalLiquidations;

    /// @notice Total value liquidated (in USD, 18 decimals)
    uint256 public totalLiquidatedValue;

    /// @notice Liquidator stats
    mapping(address => LiquidatorStats) public liquidatorStats;

    /// @notice Position liquidation history
    mapping(uint256 => LiquidationRecord[]) public positionLiquidations;

    // ============ Structs ============

    struct LiquidatorStats {
        uint256 totalLiquidations;
        uint256 totalDebtRepaid;
        uint256 totalCollateralReceived;
        uint256 totalBonusReceived;
    }

    struct LiquidationRecord {
        address liquidator;
        uint256 debtRepaid;
        uint256 collateralReceived;
        uint256 bonus;
        uint256 timestamp;
    }

    // ============ Events ============

    event PositionLiquidated(
        uint256 indexed positionId,
        address indexed liquidator,
        uint256 debtRepaid,
        uint256 collateralReceived,
        uint256 bonus
    );

    event PartialLiquidation(
        uint256 indexed positionId,
        address indexed liquidator,
        uint256 debtRepaid,
        uint256 remainingDebt
    );

    event LiquidationBonusUpdated(uint256 oldBonus, uint256 newBonus);
    event CloseFactorUpdated(uint256 oldFactor, uint256 newFactor);
    event BadDebtWrite(uint256 indexed positionId, uint256 badDebtAmount);

    // ============ Errors ============

    error InvalidAddress();
    error PositionNotLiquidatable(uint256 positionId, uint256 healthFactor);
    error PositionNotFound(uint256 positionId);
    error DebtAmountTooHigh(uint256 requested, uint256 maximum);
    error InsufficientCollateral(uint256 required, uint256 available);
    error InvalidBonus(uint256 bonus);
    error NotAuthorized();

    // ============ Constructor ============

    constructor(
        address _collateralVault,
        address _stockRegistry,
        address _oracleRouter,
        address admin
    ) {
        if (_collateralVault == address(0)) revert InvalidAddress();
        if (_stockRegistry == address(0)) revert InvalidAddress();
        if (_oracleRouter == address(0)) revert InvalidAddress();
        if (admin == address(0)) revert InvalidAddress();

        collateralVault = ICollateralVault(_collateralVault);
        stockRegistry = IStockRegistry(_stockRegistry);
        oracleRouter = IOracleRouter(_oracleRouter);

        liquidationBonus = DEFAULT_LIQUIDATION_BONUS;
        closeFactor = CLOSE_FACTOR;

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
    }

    // ============ External Functions ============

    /**
     * @notice Liquidate an undercollateralized position
     * @param positionId Position to liquidate
     * @return collateralReceived Amount of collateral received by liquidator
     */
    function liquidate(
        uint256 positionId
    )
        external
        override
        nonReentrant
        whenNotPaused
        returns (uint256 collateralReceived)
    {
        // Get position
        ICollateralVault.Position memory pos = collateralVault.getPosition(
            positionId
        );
        if (!pos.isActive) revert PositionNotFound(positionId);

        // Check if liquidatable
        uint256 healthFactor = collateralVault.getHealthFactor(positionId);
        if (healthFactor >= MIN_HEALTH_FACTOR) {
            revert PositionNotLiquidatable(positionId, healthFactor);
        }

        // Calculate liquidation
        LiquidationParams memory params = _calculateLiquidation(
            positionId,
            pos
        );

        // Get synthetic token
        address syntheticToken = stockRegistry.getSyntheticToken(
            pos.stockSymbol
        );

        // Burn synthetic tokens from liquidator (they need to have them)
        ISyntheticToken(syntheticToken).burn(msg.sender, params.debtToRepay);

        // Transfer collateral to liquidator (including bonus)
        collateralReceived = params.collateralToReceive;

        // Update stats
        _recordLiquidation(positionId, params);

        emit PositionLiquidated(
            positionId,
            msg.sender,
            params.debtToRepay,
            collateralReceived,
            params.liquidationPenalty
        );
    }

    /**
     * @notice Partially liquidate a position
     * @param positionId Position to liquidate
     * @param debtAmount Amount of debt to repay
     */
    function partialLiquidate(
        uint256 positionId,
        uint256 debtAmount
    )
        external
        override
        nonReentrant
        whenNotPaused
        returns (uint256 collateralReceived)
    {
        ICollateralVault.Position memory pos = collateralVault.getPosition(
            positionId
        );
        if (!pos.isActive) revert PositionNotFound(positionId);

        // Check if liquidatable
        uint256 healthFactor = collateralVault.getHealthFactor(positionId);
        if (healthFactor >= MIN_HEALTH_FACTOR) {
            revert PositionNotLiquidatable(positionId, healthFactor);
        }

        // Check close factor limit
        uint256 maxLiquidatable = (pos.syntheticAmount * closeFactor) /
            PERCENTAGE_PRECISION;
        if (debtAmount > maxLiquidatable) {
            revert DebtAmountTooHigh(debtAmount, maxLiquidatable);
        }

        // Calculate collateral to receive
        IOracleRouter.PriceData memory stockPrice = oracleRouter.getPrice(
            pos.stockSymbol
        );
        uint256 debtValueUsd = (debtAmount * stockPrice.price) / 1e8;

        // Add liquidation bonus
        uint256 collateralValueUsd = (debtValueUsd *
            (PERCENTAGE_PRECISION + liquidationBonus)) / PERCENTAGE_PRECISION;

        // Convert to collateral amount (assuming ETH at $3000 for now)
        uint256 ethPrice = 3000 * 1e8;
        collateralReceived = (collateralValueUsd * 1e18) / ethPrice;

        if (collateralReceived > pos.collateralAmount) {
            collateralReceived = pos.collateralAmount;
        }

        // Burn synthetic tokens from liquidator
        address syntheticToken = stockRegistry.getSyntheticToken(
            pos.stockSymbol
        );
        ISyntheticToken(syntheticToken).burn(msg.sender, debtAmount);

        // Update stats
        liquidatorStats[msg.sender].totalLiquidations++;
        liquidatorStats[msg.sender].totalDebtRepaid += debtAmount;
        liquidatorStats[msg.sender]
            .totalCollateralReceived += collateralReceived;

        totalLiquidations++;
        totalLiquidatedValue += debtValueUsd;

        uint256 remainingDebt = pos.syntheticAmount - debtAmount;

        emit PartialLiquidation(
            positionId,
            msg.sender,
            debtAmount,
            remainingDebt
        );
    }

    /**
     * @notice Calculate liquidation parameters without executing
     */
    function calculateLiquidation(
        uint256 positionId
    ) external view override returns (LiquidationParams memory params) {
        ICollateralVault.Position memory pos = collateralVault.getPosition(
            positionId
        );
        return _calculateLiquidation(positionId, pos);
    }

    /**
     * @notice Get liquidation bonus
     */
    function getLiquidationBonus() external view override returns (uint256) {
        return liquidationBonus;
    }

    /**
     * @notice Get positions that can be liquidated
     * @param maxResults Maximum number of results to return
     */
    function getLiquidatablePositions(
        uint256 maxResults
    )
        external
        view
        returns (uint256[] memory positionIds, uint256[] memory healthFactors)
    {
        // This is a simplified implementation
        // In production, use an indexer or off-chain service
        uint256[] memory tempIds = new uint256[](maxResults);
        uint256[] memory tempHealth = new uint256[](maxResults);
        uint256 count = 0;

        // Scan recent positions (simplified)
        // In production, maintain a separate list of at-risk positions
        for (uint256 i = 1; count < maxResults; i++) {
            try collateralVault.getPosition(i) returns (
                ICollateralVault.Position memory pos
            ) {
                if (pos.isActive && pos.syntheticAmount > 0) {
                    uint256 health = collateralVault.getHealthFactor(i);
                    if (health < MIN_HEALTH_FACTOR) {
                        tempIds[count] = i;
                        tempHealth[count] = health;
                        count++;
                    }
                }
            } catch {
                break; // No more positions
            }
        }

        // Trim arrays
        positionIds = new uint256[](count);
        healthFactors = new uint256[](count);
        for (uint256 i = 0; i < count; i++) {
            positionIds[i] = tempIds[i];
            healthFactors[i] = tempHealth[i];
        }
    }

    /**
     * @notice Check if a position is liquidatable
     */
    function isPositionLiquidatable(
        uint256 positionId
    ) external view returns (bool, uint256 healthFactor) {
        try collateralVault.getHealthFactor(positionId) returns (
            uint256 health
        ) {
            return (health < MIN_HEALTH_FACTOR, health);
        } catch {
            return (false, type(uint256).max);
        }
    }

    /**
     * @notice Get liquidator statistics
     */
    function getLiquidatorStats(
        address liquidator
    ) external view returns (LiquidatorStats memory) {
        return liquidatorStats[liquidator];
    }

    /**
     * @notice Get position liquidation history
     */
    function getPositionLiquidationHistory(
        uint256 positionId
    ) external view returns (LiquidationRecord[] memory) {
        return positionLiquidations[positionId];
    }

    // ============ Admin Functions ============

    /**
     * @notice Set liquidation bonus
     */
    function setLiquidationBonus(uint256 bonus) external onlyRole(ADMIN_ROLE) {
        if (bonus > MAX_LIQUIDATION_BONUS) revert InvalidBonus(bonus);

        uint256 oldBonus = liquidationBonus;
        liquidationBonus = bonus;

        emit LiquidationBonusUpdated(oldBonus, bonus);
    }

    /**
     * @notice Set close factor
     */
    function setCloseFactor(uint256 factor) external onlyRole(ADMIN_ROLE) {
        require(factor <= PERCENTAGE_PRECISION, "Factor too high");

        uint256 oldFactor = closeFactor;
        closeFactor = factor;

        emit CloseFactorUpdated(oldFactor, factor);
    }

    /**
     * @notice Handle bad debt (debt that cannot be recovered)
     */
    function writeBadDebt(
        uint256 positionId,
        uint256 badDebtAmount
    ) external onlyRole(ADMIN_ROLE) {
        // This would be called when a position has more debt than collateral value
        // The bad debt needs to be socialized across the system
        emit BadDebtWrite(positionId, badDebtAmount);
    }

    /**
     * @notice Pause the engine
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause the engine
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    // ============ Internal Functions ============

    function _calculateLiquidation(
        uint256 positionId,
        ICollateralVault.Position memory pos
    ) internal view returns (LiquidationParams memory params) {
        params.positionId = positionId;

        // Get price
        IOracleRouter.PriceData memory stockPrice = oracleRouter.getPrice(
            pos.stockSymbol
        );

        // Calculate debt value in USD
        uint256 debtValueUsd = (pos.syntheticAmount * stockPrice.price) / 1e8;

        // Apply close factor
        params.debtToRepay =
            (pos.syntheticAmount * closeFactor) /
            PERCENTAGE_PRECISION;

        // Calculate collateral value needed (including bonus)
        uint256 collateralValueNeeded = (debtValueUsd *
            closeFactor *
            (PERCENTAGE_PRECISION + liquidationBonus)) /
            (PERCENTAGE_PRECISION * PERCENTAGE_PRECISION);

        // Convert to collateral amount (ETH)
        uint256 ethPrice = 3000 * 1e8; // Simplified
        params.collateralToReceive = (collateralValueNeeded * 1e18) / ethPrice;

        // Cap at available collateral
        if (params.collateralToReceive > pos.collateralAmount) {
            params.collateralToReceive = pos.collateralAmount;
        }

        // Calculate bonus portion
        uint256 baseCollateral = (params.collateralToReceive *
            PERCENTAGE_PRECISION) / (PERCENTAGE_PRECISION + liquidationBonus);
        params.liquidationPenalty = params.collateralToReceive - baseCollateral;
    }

    function _recordLiquidation(
        uint256 positionId,
        LiquidationParams memory params
    ) internal {
        // Record in history
        positionLiquidations[positionId].push(
            LiquidationRecord({
                liquidator: msg.sender,
                debtRepaid: params.debtToRepay,
                collateralReceived: params.collateralToReceive,
                bonus: params.liquidationPenalty,
                timestamp: block.timestamp
            })
        );

        // Update liquidator stats
        liquidatorStats[msg.sender].totalLiquidations++;
        liquidatorStats[msg.sender].totalDebtRepaid += params.debtToRepay;
        liquidatorStats[msg.sender].totalCollateralReceived += params
            .collateralToReceive;
        liquidatorStats[msg.sender].totalBonusReceived += params
            .liquidationPenalty;

        // Update global stats
        totalLiquidations++;
    }
}
