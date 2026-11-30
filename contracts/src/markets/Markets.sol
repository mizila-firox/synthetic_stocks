// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "../core/StockRegistry.sol";
import "../core/CollateralVault.sol";
import "../oracles/OracleRouter.sol";

/**
 * @title USMarket
 * @notice Market controller for US stocks (NYSE + NASDAQ)
 * @dev Manages US-specific trading hours, holidays, and configurations
 */
contract USMarket is AccessControl, Pausable {
    // ============ Constants ============
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    uint8 public constant EXCHANGE_NYSE = 0;
    uint8 public constant EXCHANGE_NASDAQ = 1;

    // US Market Hours (Eastern Time)
    // Pre-market: 4:00 AM - 9:30 AM
    // Regular: 9:30 AM - 4:00 PM
    // After-hours: 4:00 PM - 8:00 PM
    uint256 public constant PREMARKET_OPEN = 4 * 3600; // 4:00 AM
    uint256 public constant REGULAR_OPEN = 9 * 3600 + 30 * 60; // 9:30 AM
    uint256 public constant REGULAR_CLOSE = 16 * 3600; // 4:00 PM
    uint256 public constant AFTERHOURS_CLOSE = 20 * 3600; // 8:00 PM

    // ============ State Variables ============

    /// @notice Stock registry
    StockRegistry public stockRegistry;

    /// @notice Collateral vault
    CollateralVault public collateralVault;

    /// @notice Oracle router
    OracleRouter public oracleRouter;

    /// @notice Allow trading outside market hours
    bool public extendedHoursEnabled = true;

    /// @notice Market holidays (timestamp at midnight UTC)
    mapping(uint256 => bool) public holidays;

    /// @notice Trading halts per stock
    mapping(bytes32 => bool) public tradingHalted;

    /// @notice US-specific collateral ratios
    mapping(bytes32 => uint256) public volatilityRatios;

    /// @notice Market indices
    bytes32[] public indices;
    mapping(bytes32 => bytes32[]) public indexComponents;

    // ============ Events ============

    event MarketOpened(uint256 timestamp);
    event MarketClosed(uint256 timestamp);
    event TradingHalted(bytes32 indexed symbol, string reason);
    event TradingResumed(bytes32 indexed symbol);
    event HolidayAdded(uint256 date);
    event IndexCreated(bytes32 indexed indexSymbol);

    // ============ Errors ============

    error MarketNotOpen();
    error TradingHalt(bytes32 symbol);
    error InvalidAddress();
    error NotUSStock(bytes32 symbol);

    // ============ Constructor ============

    constructor(
        address _stockRegistry,
        address _collateralVault,
        address _oracleRouter,
        address admin
    ) {
        if (_stockRegistry == address(0)) revert InvalidAddress();
        if (_collateralVault == address(0)) revert InvalidAddress();
        if (_oracleRouter == address(0)) revert InvalidAddress();

        stockRegistry = StockRegistry(_stockRegistry);
        collateralVault = CollateralVault(payable(_collateralVault));
        oracleRouter = OracleRouter(_oracleRouter);

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(OPERATOR_ROLE, admin);

        // Initialize major indices
        _initializeIndices();
    }

    // ============ External Functions ============

    /**
     * @notice Check if the US market is currently open
     */
    function isMarketOpen() public view returns (bool) {
        if (extendedHoursEnabled) {
            return !_isHoliday() && !_isWeekend();
        }
        return _isRegularHours() && !_isHoliday() && !_isWeekend();
    }

    /**
     * @notice Check if extended hours trading is available
     */
    function isExtendedHours() public view returns (bool) {
        if (_isHoliday() || _isWeekend()) return false;
        return _isPreMarket() || _isAfterHours();
    }

    /**
     * @notice Validate a trade is allowed
     */
    function validateTrade(bytes32 symbol) external view {
        if (!isMarketOpen() && !isExtendedHours()) revert MarketNotOpen();
        if (tradingHalted[symbol]) revert TradingHalt(symbol);

        // Verify it's a US stock
        IStockRegistry.StockInfo memory stock = stockRegistry.getStock(symbol);
        if (
            stock.exchange != EXCHANGE_NYSE && stock.exchange != EXCHANGE_NASDAQ
        ) {
            revert NotUSStock(symbol);
        }
    }

    /**
     * @notice Get current market session
     */
    function getCurrentSession() external view returns (string memory) {
        if (_isHoliday()) return "HOLIDAY";
        if (_isWeekend()) return "WEEKEND";
        if (_isPreMarket()) return "PRE_MARKET";
        if (_isRegularHours()) return "REGULAR";
        if (_isAfterHours()) return "AFTER_HOURS";
        return "CLOSED";
    }

    /**
     * @notice Get all S&P 500 components
     */
    function getSP500Components() external view returns (bytes32[] memory) {
        return indexComponents[keccak256("SPX")];
    }

    /**
     * @notice Get NASDAQ-100 components
     */
    function getNasdaq100Components() external view returns (bytes32[] memory) {
        return indexComponents[keccak256("NDX")];
    }

    // ============ Admin Functions ============

    /**
     * @notice Halt trading for a stock (circuit breaker)
     */
    function haltTrading(
        bytes32 symbol,
        string calldata reason
    ) external onlyRole(OPERATOR_ROLE) {
        tradingHalted[symbol] = true;
        emit TradingHalted(symbol, reason);
    }

    /**
     * @notice Resume trading for a stock
     */
    function resumeTrading(bytes32 symbol) external onlyRole(OPERATOR_ROLE) {
        tradingHalted[symbol] = false;
        emit TradingResumed(symbol);
    }

    /**
     * @notice Add a market holiday
     */
    function addHoliday(uint256 date) external onlyRole(ADMIN_ROLE) {
        holidays[date] = true;
        emit HolidayAdded(date);
    }

    /**
     * @notice Add holidays in batch
     */
    function addHolidays(
        uint256[] calldata dates
    ) external onlyRole(ADMIN_ROLE) {
        for (uint256 i = 0; i < dates.length; i++) {
            holidays[dates[i]] = true;
            emit HolidayAdded(dates[i]);
        }
    }

    /**
     * @notice Set extended hours trading
     */
    function setExtendedHours(bool enabled) external onlyRole(ADMIN_ROLE) {
        extendedHoursEnabled = enabled;
    }

    /**
     * @notice Add index components
     */
    function setIndexComponents(
        bytes32 indexSymbol,
        bytes32[] calldata components
    ) external onlyRole(ADMIN_ROLE) {
        indexComponents[indexSymbol] = components;

        bool exists = false;
        for (uint256 i = 0; i < indices.length; i++) {
            if (indices[i] == indexSymbol) {
                exists = true;
                break;
            }
        }

        if (!exists) {
            indices.push(indexSymbol);
            emit IndexCreated(indexSymbol);
        }
    }

    /**
     * @notice Pause the market
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause the market
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    // ============ View Functions ============

    /**
     * @notice Get all registered indices
     */
    function getAllIndices() external view returns (bytes32[] memory) {
        return indices;
    }

    /**
     * @notice Get time until market opens
     */
    function timeUntilOpen() external view returns (uint256) {
        if (isMarketOpen()) return 0;
        // Simplified - would need proper timezone handling in production
        return 0;
    }

    /**
     * @notice Get time until market closes
     */
    function timeUntilClose() external view returns (uint256) {
        if (!isMarketOpen()) return 0;
        // Simplified - would need proper timezone handling in production
        return 0;
    }

    // ============ Internal Functions ============

    function _initializeIndices() internal {
        // S&P 500
        indices.push(keccak256("SPX"));

        // NASDAQ-100
        indices.push(keccak256("NDX"));

        // Dow Jones
        indices.push(keccak256("DJI"));
    }

    function _isWeekend() internal view returns (bool) {
        uint256 dayOfWeek = ((block.timestamp / 86400) + 4) % 7;
        return dayOfWeek == 0 || dayOfWeek == 6; // Sunday or Saturday
    }

    function _isHoliday() internal view returns (bool) {
        uint256 today = (block.timestamp / 86400) * 86400;
        return holidays[today];
    }

    function _isPreMarket() internal view returns (bool) {
        uint256 timeOfDay = block.timestamp % 86400;
        // Adjust for Eastern Time (UTC-5)
        timeOfDay = (timeOfDay + 86400 - 5 * 3600) % 86400;
        return timeOfDay >= PREMARKET_OPEN && timeOfDay < REGULAR_OPEN;
    }

    function _isRegularHours() internal view returns (bool) {
        uint256 timeOfDay = block.timestamp % 86400;
        // Adjust for Eastern Time (UTC-5)
        timeOfDay = (timeOfDay + 86400 - 5 * 3600) % 86400;
        return timeOfDay >= REGULAR_OPEN && timeOfDay < REGULAR_CLOSE;
    }

    function _isAfterHours() internal view returns (bool) {
        uint256 timeOfDay = block.timestamp % 86400;
        // Adjust for Eastern Time (UTC-5)
        timeOfDay = (timeOfDay + 86400 - 5 * 3600) % 86400;
        return timeOfDay >= REGULAR_CLOSE && timeOfDay < AFTERHOURS_CLOSE;
    }
}

/**
 * @title BrazilMarket
 * @notice Market controller for Brazilian B3 stocks
 * @dev Manages B3-specific trading hours and configurations
 */
contract BrazilMarket is AccessControl, Pausable {
    // ============ Constants ============
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    uint8 public constant EXCHANGE_B3 = 2;

    // B3 Market Hours (Brasília Time - UTC-3)
    // Regular: 10:00 AM - 5:00 PM (local)
    // After-market: 5:30 PM - 6:00 PM (local)
    uint256 public constant REGULAR_OPEN = 10 * 3600; // 10:00 AM
    uint256 public constant REGULAR_CLOSE = 17 * 3600; // 5:00 PM
    uint256 public constant AFTERMARKET_CLOSE = 18 * 3600; // 6:00 PM

    // ============ State Variables ============

    /// @notice Stock registry
    StockRegistry public stockRegistry;

    /// @notice Collateral vault
    CollateralVault public collateralVault;

    /// @notice Oracle router
    OracleRouter public oracleRouter;

    /// @notice Market holidays
    mapping(uint256 => bool) public holidays;

    /// @notice Trading halts per stock
    mapping(bytes32 => bool) public tradingHalted;

    /// @notice Ibovespa components
    bytes32[] public ibovespaComponents;

    // ============ Events ============

    event MarketOpened(uint256 timestamp);
    event MarketClosed(uint256 timestamp);
    event TradingHalted(bytes32 indexed symbol, string reason);
    event TradingResumed(bytes32 indexed symbol);
    event HolidayAdded(uint256 date);

    // ============ Errors ============

    error MarketNotOpen();
    error TradingHalt(bytes32 symbol);
    error InvalidAddress();
    error NotB3Stock(bytes32 symbol);

    // ============ Constructor ============

    constructor(
        address _stockRegistry,
        address _collateralVault,
        address _oracleRouter,
        address admin
    ) {
        if (_stockRegistry == address(0)) revert InvalidAddress();
        if (_collateralVault == address(0)) revert InvalidAddress();
        if (_oracleRouter == address(0)) revert InvalidAddress();

        stockRegistry = StockRegistry(_stockRegistry);
        collateralVault = CollateralVault(payable(_collateralVault));
        oracleRouter = OracleRouter(_oracleRouter);

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(OPERATOR_ROLE, admin);
    }

    // ============ External Functions ============

    /**
     * @notice Check if B3 market is open
     */
    function isMarketOpen() public view returns (bool) {
        return _isRegularHours() && !_isHoliday() && !_isWeekend();
    }

    /**
     * @notice Validate a trade is allowed
     */
    function validateTrade(bytes32 symbol) external view {
        if (!isMarketOpen()) revert MarketNotOpen();
        if (tradingHalted[symbol]) revert TradingHalt(symbol);

        // Verify it's a B3 stock
        IStockRegistry.StockInfo memory stock = stockRegistry.getStock(symbol);
        if (stock.exchange != EXCHANGE_B3) {
            revert NotB3Stock(symbol);
        }
    }

    /**
     * @notice Get current market session
     */
    function getCurrentSession() external view returns (string memory) {
        if (_isHoliday()) return "HOLIDAY";
        if (_isWeekend()) return "WEEKEND";
        if (_isRegularHours()) return "REGULAR";
        return "CLOSED";
    }

    /**
     * @notice Get Ibovespa components
     */
    function getIbovespaComponents() external view returns (bytes32[] memory) {
        return ibovespaComponents;
    }

    // ============ Admin Functions ============

    /**
     * @notice Halt trading for a stock
     */
    function haltTrading(
        bytes32 symbol,
        string calldata reason
    ) external onlyRole(OPERATOR_ROLE) {
        tradingHalted[symbol] = true;
        emit TradingHalted(symbol, reason);
    }

    /**
     * @notice Resume trading
     */
    function resumeTrading(bytes32 symbol) external onlyRole(OPERATOR_ROLE) {
        tradingHalted[symbol] = false;
        emit TradingResumed(symbol);
    }

    /**
     * @notice Add holiday
     */
    function addHoliday(uint256 date) external onlyRole(ADMIN_ROLE) {
        holidays[date] = true;
        emit HolidayAdded(date);
    }

    /**
     * @notice Set Ibovespa components
     */
    function setIbovespaComponents(
        bytes32[] calldata components
    ) external onlyRole(ADMIN_ROLE) {
        ibovespaComponents = components;
    }

    /**
     * @notice Pause
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    // ============ Internal Functions ============

    function _isWeekend() internal view returns (bool) {
        uint256 dayOfWeek = ((block.timestamp / 86400) + 4) % 7;
        return dayOfWeek == 0 || dayOfWeek == 6;
    }

    function _isHoliday() internal view returns (bool) {
        uint256 today = (block.timestamp / 86400) * 86400;
        return holidays[today];
    }

    function _isRegularHours() internal view returns (bool) {
        uint256 timeOfDay = block.timestamp % 86400;
        // Adjust for Brasília Time (UTC-3)
        timeOfDay = (timeOfDay + 86400 - 3 * 3600) % 86400;
        return timeOfDay >= REGULAR_OPEN && timeOfDay < REGULAR_CLOSE;
    }
}
