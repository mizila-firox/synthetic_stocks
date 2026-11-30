// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "../interfaces/IInterfaces.sol";
import "../libraries/Libraries.sol";

/**
 * @title CollateralVault
 * @notice Manages collateral deposits and synthetic stock minting/burning
 * @dev Supports ETH and ERC-20 tokens as collateral
 */
contract CollateralVault is
    ICollateralVault,
    AccessControl,
    ReentrancyGuard,
    Pausable
{
    using SafeERC20 for IERC20;
    using MathLib for uint256;
    using CollateralLib for uint256;
    using PriceLib for uint256;

    // ============ Constants ============
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant LIQUIDATOR_ROLE = keccak256("LIQUIDATOR_ROLE");

    uint256 public constant PRECISION = 1e18;
    uint256 public constant PERCENTAGE_PRECISION = 10000;
    uint256 public constant MIN_COLLATERAL_RATIO = 11000; // 110%
    uint256 public constant DEFAULT_COLLATERAL_RATIO = 15000; // 150%
    uint256 public constant LIQUIDATION_THRESHOLD = 12000; // 120%
    uint256 public constant LIQUIDATION_BONUS = 500; // 5%
    uint256 public constant MIN_POSITION_VALUE = 10 * 1e18; // $10 minimum

    // ============ State Variables ============

    /// @notice Stock registry
    IStockRegistry public stockRegistry;

    /// @notice Oracle router for prices
    IOracleRouter public oracleRouter;

    /// @notice Synthetic token factory
    address public syntheticTokenFactory;

    /// @notice Liquidation engine
    address public liquidationEngine;

    /// @notice Position counter
    uint256 public positionIdCounter;

    /// @notice Position storage
    mapping(uint256 => Position) public positions;

    /// @notice User position IDs
    mapping(address => uint256[]) public userPositions;

    /// @notice Accepted collateral tokens (address(0) = ETH)
    mapping(address => bool) public acceptedCollateral;

    /// @notice Collateral token prices (for non-ETH collateral)
    mapping(address => address) public collateralPriceFeeds;

    /// @notice Total collateral per token
    mapping(address => uint256) public totalCollateral;

    /// @notice Total synthetic debt per stock
    mapping(bytes32 => uint256) public totalDebt;

    /// @notice Protocol fee in basis points
    uint256 public protocolFee = 30; // 0.3%

    /// @notice Accumulated fees
    uint256 public accumulatedFees;

    // ============ Structs ============

    struct PositionExtended {
        uint256 id;
        address owner;
        bytes32 stockSymbol;
        address collateralToken;
        uint256 collateralAmount;
        uint256 syntheticAmount;
        uint256 lastUpdateTime;
        uint256 healthFactor;
        bool isActive;
    }

    // ============ Events ============

    event PositionCreated(
        uint256 indexed positionId,
        address indexed owner,
        bytes32 stockSymbol,
        address collateralToken,
        uint256 collateralAmount
    );

    event CollateralDeposited(
        uint256 indexed positionId,
        uint256 amount,
        uint256 newTotal
    );

    event CollateralWithdrawn(
        uint256 indexed positionId,
        uint256 amount,
        uint256 newTotal
    );

    event SyntheticMinted(
        uint256 indexed positionId,
        uint256 amount,
        uint256 newDebt
    );

    event SyntheticBurned(
        uint256 indexed positionId,
        uint256 amount,
        uint256 newDebt
    );

    event PositionClosed(uint256 indexed positionId);
    event CollateralAccepted(address indexed token, bool accepted);
    event ProtocolFeeUpdated(uint256 oldFee, uint256 newFee);
    event FeesCollected(address indexed recipient, uint256 amount);

    // ============ Errors ============

    error InvalidAddress();
    error InvalidAmount();
    error PositionNotFound(uint256 positionId);
    error NotPositionOwner(uint256 positionId, address caller);
    error PositionInactive(uint256 positionId);
    error CollateralNotAccepted(address token);
    error InsufficientCollateral(uint256 required, uint256 provided);
    error CollateralRatioTooLow(uint256 ratio, uint256 minimum);
    error PositionNotLiquidatable(uint256 positionId);
    error StockNotActive(bytes32 symbol);
    error BelowMinimumValue(uint256 value, uint256 minimum);
    error InsufficientBalance(uint256 required, uint256 available);

    // ============ Constructor ============

    constructor(address _stockRegistry, address _oracleRouter, address admin) {
        if (_stockRegistry == address(0)) revert InvalidAddress();
        if (_oracleRouter == address(0)) revert InvalidAddress();
        if (admin == address(0)) revert InvalidAddress();

        stockRegistry = IStockRegistry(_stockRegistry);
        oracleRouter = IOracleRouter(_oracleRouter);

        // Accept ETH by default
        acceptedCollateral[address(0)] = true;

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
    }

    // ============ External Functions ============

    /**
     * @notice Deposit ETH and create/add to a position
     * @param stockSymbol Stock to create position for
     */
    function deposit(
        bytes32 stockSymbol
    )
        external
        payable
        override
        nonReentrant
        whenNotPaused
        returns (uint256 positionId)
    {
        if (msg.value == 0) revert InvalidAmount();
        if (!stockRegistry.isStockActive(stockSymbol))
            revert StockNotActive(stockSymbol);

        positionId = _createPosition(
            msg.sender,
            stockSymbol,
            address(0),
            msg.value
        );

        emit PositionCreated(
            positionId,
            msg.sender,
            stockSymbol,
            address(0),
            msg.value
        );
    }

    /**
     * @notice Deposit ERC-20 collateral and create/add to a position
     * @param stockSymbol Stock to create position for
     * @param token Collateral token address
     * @param amount Amount to deposit
     */
    function depositToken(
        bytes32 stockSymbol,
        address token,
        uint256 amount
    )
        external
        override
        nonReentrant
        whenNotPaused
        returns (uint256 positionId)
    {
        if (amount == 0) revert InvalidAmount();
        if (!acceptedCollateral[token]) revert CollateralNotAccepted(token);
        if (!stockRegistry.isStockActive(stockSymbol))
            revert StockNotActive(stockSymbol);

        // Transfer tokens
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        positionId = _createPosition(msg.sender, stockSymbol, token, amount);

        emit PositionCreated(
            positionId,
            msg.sender,
            stockSymbol,
            token,
            amount
        );
    }

    /**
     * @notice Add collateral to existing position
     * @param positionId Position ID
     */
    function addCollateral(
        uint256 positionId
    ) external payable nonReentrant whenNotPaused {
        Position storage pos = positions[positionId];
        _validatePosition(positionId, pos);
        if (msg.sender != pos.owner)
            revert NotPositionOwner(positionId, msg.sender);
        if (msg.value == 0) revert InvalidAmount();

        pos.collateralAmount += msg.value;
        pos.lastUpdateTime = block.timestamp;
        totalCollateral[address(0)] += msg.value;

        emit CollateralDeposited(positionId, msg.value, pos.collateralAmount);
    }

    /**
     * @notice Add ERC-20 collateral to existing position
     */
    function addCollateralToken(
        uint256 positionId,
        address token,
        uint256 amount
    ) external nonReentrant whenNotPaused {
        Position storage pos = positions[positionId];
        _validatePosition(positionId, pos);
        if (msg.sender != pos.owner)
            revert NotPositionOwner(positionId, msg.sender);
        if (amount == 0) revert InvalidAmount();

        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        pos.collateralAmount += amount;
        pos.lastUpdateTime = block.timestamp;
        totalCollateral[token] += amount;

        emit CollateralDeposited(positionId, amount, pos.collateralAmount);
    }

    /**
     * @notice Withdraw collateral from position
     * @param positionId Position ID
     * @param amount Amount to withdraw
     */
    function withdraw(
        uint256 positionId,
        uint256 amount
    ) external override nonReentrant whenNotPaused {
        Position storage pos = positions[positionId];
        _validatePosition(positionId, pos);
        if (msg.sender != pos.owner)
            revert NotPositionOwner(positionId, msg.sender);
        if (amount == 0) revert InvalidAmount();
        if (amount > pos.collateralAmount)
            revert InsufficientBalance(amount, pos.collateralAmount);

        // Check collateral ratio after withdrawal
        uint256 newCollateral = pos.collateralAmount - amount;
        if (pos.syntheticAmount > 0) {
            uint256 ratio = _calculateCollateralRatio(
                pos.stockSymbol,
                newCollateral,
                pos.syntheticAmount,
                address(0) // TODO: support token collateral
            );

            IStockRegistry.StockInfo memory stock = stockRegistry.getStock(
                pos.stockSymbol
            );
            if (ratio < stock.minCollateralRatio) {
                revert CollateralRatioTooLow(ratio, stock.minCollateralRatio);
            }
        }

        pos.collateralAmount = newCollateral;
        pos.lastUpdateTime = block.timestamp;
        totalCollateral[address(0)] -= amount;

        // Transfer collateral
        (bool success, ) = msg.sender.call{value: amount}("");
        require(success, "ETH transfer failed");

        emit CollateralWithdrawn(positionId, amount, pos.collateralAmount);
    }

    /**
     * @notice Mint synthetic tokens against collateral
     * @param positionId Position ID
     * @param synthAmount Amount of synthetic tokens to mint
     */
    function mint(
        uint256 positionId,
        uint256 synthAmount
    ) external override nonReentrant whenNotPaused {
        if (synthAmount == 0) revert InvalidAmount();

        Position storage pos = positions[positionId];
        _validatePosition(positionId, pos);
        if (msg.sender != pos.owner)
            revert NotPositionOwner(positionId, msg.sender);

        // Check collateral ratio after minting
        uint256 newDebt = pos.syntheticAmount + synthAmount;
        uint256 ratio = _calculateCollateralRatio(
            pos.stockSymbol,
            pos.collateralAmount,
            newDebt,
            address(0)
        );

        IStockRegistry.StockInfo memory stock = stockRegistry.getStock(
            pos.stockSymbol
        );
        if (ratio < stock.minCollateralRatio) {
            revert CollateralRatioTooLow(ratio, stock.minCollateralRatio);
        }

        // Calculate and collect fee
        uint256 fee = (synthAmount * protocolFee) / PERCENTAGE_PRECISION;
        uint256 netAmount = synthAmount - fee;

        pos.syntheticAmount = newDebt;
        pos.lastUpdateTime = block.timestamp;
        totalDebt[pos.stockSymbol] += synthAmount;
        accumulatedFees += fee;

        // Mint synthetic tokens
        address syntheticToken = stockRegistry.getSyntheticToken(
            pos.stockSymbol
        );
        ISyntheticToken(syntheticToken).mint(msg.sender, netAmount);

        emit SyntheticMinted(positionId, synthAmount, pos.syntheticAmount);
    }

    /**
     * @notice Burn synthetic tokens to reduce debt
     * @param positionId Position ID
     * @param synthAmount Amount of synthetic tokens to burn
     */
    function burn(
        uint256 positionId,
        uint256 synthAmount
    ) external override nonReentrant whenNotPaused {
        if (synthAmount == 0) revert InvalidAmount();

        Position storage pos = positions[positionId];
        _validatePosition(positionId, pos);

        if (synthAmount > pos.syntheticAmount) {
            synthAmount = pos.syntheticAmount;
        }

        // Burn tokens from user
        address syntheticToken = stockRegistry.getSyntheticToken(
            pos.stockSymbol
        );
        ISyntheticToken(syntheticToken).burn(msg.sender, synthAmount);

        pos.syntheticAmount -= synthAmount;
        pos.lastUpdateTime = block.timestamp;
        totalDebt[pos.stockSymbol] -= synthAmount;

        emit SyntheticBurned(positionId, synthAmount, pos.syntheticAmount);
    }

    /**
     * @notice Close position (repay all debt and withdraw collateral)
     */
    function closePosition(
        uint256 positionId
    ) external nonReentrant whenNotPaused {
        Position storage pos = positions[positionId];
        _validatePosition(positionId, pos);
        if (msg.sender != pos.owner)
            revert NotPositionOwner(positionId, msg.sender);

        // Burn any remaining synthetic tokens
        if (pos.syntheticAmount > 0) {
            address syntheticToken = stockRegistry.getSyntheticToken(
                pos.stockSymbol
            );
            ISyntheticToken(syntheticToken).burn(
                msg.sender,
                pos.syntheticAmount
            );
            totalDebt[pos.stockSymbol] -= pos.syntheticAmount;
        }

        // Return collateral
        uint256 collateralToReturn = pos.collateralAmount;
        totalCollateral[address(0)] -= collateralToReturn;

        pos.collateralAmount = 0;
        pos.syntheticAmount = 0;
        pos.isActive = false;

        (bool success, ) = msg.sender.call{value: collateralToReturn}("");
        require(success, "ETH transfer failed");

        emit PositionClosed(positionId);
    }

    // ============ Admin Functions ============

    /**
     * @notice Set accepted collateral token
     */
    function setAcceptedCollateral(
        address token,
        bool accepted,
        address priceFeed
    ) external onlyRole(ADMIN_ROLE) {
        acceptedCollateral[token] = accepted;
        if (accepted && priceFeed != address(0)) {
            collateralPriceFeeds[token] = priceFeed;
        }
        emit CollateralAccepted(token, accepted);
    }

    /**
     * @notice Set protocol fee
     */
    function setProtocolFee(uint256 fee) external onlyRole(ADMIN_ROLE) {
        require(fee <= 1000, "Fee too high"); // Max 10%
        uint256 oldFee = protocolFee;
        protocolFee = fee;
        emit ProtocolFeeUpdated(oldFee, fee);
    }

    /**
     * @notice Set liquidation engine
     */
    function setLiquidationEngine(
        address _liquidationEngine
    ) external onlyRole(ADMIN_ROLE) {
        liquidationEngine = _liquidationEngine;
        _grantRole(LIQUIDATOR_ROLE, _liquidationEngine);
    }

    /**
     * @notice Collect accumulated fees
     */
    function collectFees(address recipient) external onlyRole(ADMIN_ROLE) {
        uint256 fees = accumulatedFees;
        accumulatedFees = 0;

        (bool success, ) = recipient.call{value: fees}("");
        require(success, "ETH transfer failed");

        emit FeesCollected(recipient, fees);
    }

    /**
     * @notice Pause the vault
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause the vault
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    // ============ View Functions ============

    /**
     * @notice Get position details
     */
    function getPosition(
        uint256 positionId
    ) external view override returns (Position memory) {
        return positions[positionId];
    }

    /**
     * @notice Get extended position info with health factor
     */
    function getPositionExtended(
        uint256 positionId
    ) external view returns (PositionExtended memory) {
        Position storage pos = positions[positionId];

        return
            PositionExtended({
                id: positionId,
                owner: pos.owner,
                stockSymbol: pos.stockSymbol,
                collateralToken: address(0), // TODO: add to Position struct
                collateralAmount: pos.collateralAmount,
                syntheticAmount: pos.syntheticAmount,
                lastUpdateTime: pos.lastUpdateTime,
                healthFactor: _getHealthFactor(positionId),
                isActive: pos.isActive
            });
    }

    /**
     * @notice Get health factor for a position
     */
    function getHealthFactor(
        uint256 positionId
    ) external view override returns (uint256) {
        return _getHealthFactor(positionId);
    }

    /**
     * @notice Check if position is liquidatable
     */
    function isLiquidatable(
        uint256 positionId
    ) external view override returns (bool) {
        Position storage pos = positions[positionId];
        if (!pos.isActive || pos.syntheticAmount == 0) return false;

        uint256 health = _getHealthFactor(positionId);
        return health < PRECISION;
    }

    /**
     * @notice Get all positions for a user
     */
    function getUserPositions(
        address user
    ) external view returns (uint256[] memory) {
        return userPositions[user];
    }

    /**
     * @notice Get collateral ratio for a position
     */
    function getCollateralRatio(
        uint256 positionId
    ) external view returns (uint256) {
        Position storage pos = positions[positionId];
        if (!pos.isActive || pos.syntheticAmount == 0) return type(uint256).max;

        return
            _calculateCollateralRatio(
                pos.stockSymbol,
                pos.collateralAmount,
                pos.syntheticAmount,
                address(0)
            );
    }

    /**
     * @notice Calculate how much can be minted
     */
    function maxMintable(uint256 positionId) external view returns (uint256) {
        Position storage pos = positions[positionId];
        if (!pos.isActive) return 0;

        IStockRegistry.StockInfo memory stock = stockRegistry.getStock(
            pos.stockSymbol
        );
        IOracleRouter.PriceData memory stockPrice = oracleRouter.getPrice(
            pos.stockSymbol
        );

        // Get ETH price (assuming ETH/USD feed exists)
        uint256 ethPrice = 3000 * 1e8; // TODO: Get actual ETH price

        uint256 collateralValueUsd = (pos.collateralAmount * ethPrice) / 1e18;
        uint256 currentDebtValueUsd = (pos.syntheticAmount * stockPrice.price) /
            1e8;

        uint256 maxDebtValueUsd = (collateralValueUsd * PERCENTAGE_PRECISION) /
            stock.minCollateralRatio;

        if (maxDebtValueUsd <= currentDebtValueUsd) return 0;

        uint256 remainingDebtCapacity = maxDebtValueUsd - currentDebtValueUsd;
        return (remainingDebtCapacity * 1e8) / stockPrice.price;
    }

    // ============ Internal Functions ============

    function _createPosition(
        address owner,
        bytes32 stockSymbol,
        address collateralToken,
        uint256 amount
    ) internal returns (uint256 positionId) {
        positionId = ++positionIdCounter;

        positions[positionId] = Position({
            owner: owner,
            stockSymbol: stockSymbol,
            collateralAmount: amount,
            syntheticAmount: 0,
            lastUpdateTime: block.timestamp,
            isActive: true
        });

        userPositions[owner].push(positionId);
        totalCollateral[collateralToken] += amount;
    }

    function _validatePosition(
        uint256 positionId,
        Position storage pos
    ) internal view {
        if (positionId == 0 || positionId > positionIdCounter)
            revert PositionNotFound(positionId);
        if (!pos.isActive) revert PositionInactive(positionId);
    }

    function _getHealthFactor(
        uint256 positionId
    ) internal view returns (uint256) {
        Position storage pos = positions[positionId];
        if (!pos.isActive || pos.syntheticAmount == 0) return type(uint256).max;

        uint256 ratio = _calculateCollateralRatio(
            pos.stockSymbol,
            pos.collateralAmount,
            pos.syntheticAmount,
            address(0)
        );

        // Health factor = ratio / liquidation threshold
        return (ratio * PRECISION) / LIQUIDATION_THRESHOLD;
    }

    function _calculateCollateralRatio(
        bytes32 stockSymbol,
        uint256 collateralAmount,
        uint256 syntheticAmount,
        address /* collateralToken */
    ) internal view returns (uint256) {
        if (syntheticAmount == 0) return type(uint256).max;

        // Get stock price
        IOracleRouter.PriceData memory stockPrice = oracleRouter.getPrice(
            stockSymbol
        );

        // Get ETH price (simplified - in production, use actual ETH/USD oracle)
        uint256 ethPrice = 3000 * 1e8; // $3000 hardcoded for now

        // Calculate values in USD
        uint256 collateralValueUsd = (collateralAmount * ethPrice) / 1e18;
        uint256 debtValueUsd = (syntheticAmount * stockPrice.price) / 1e8;

        if (debtValueUsd == 0) return type(uint256).max;

        return (collateralValueUsd * PERCENTAGE_PRECISION) / debtValueUsd;
    }

    // ============ Receive ============

    receive() external payable {}
}
