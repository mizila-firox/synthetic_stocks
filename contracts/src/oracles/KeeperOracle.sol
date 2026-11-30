// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

/**
 * @title KeeperOracle
 * @notice Off-chain keeper-updated price oracle for stocks without native oracle coverage
 * @dev Provides price feeds for stocks that don't have Chainlink or Pyth support
 */
contract KeeperOracle is AccessControl, ReentrancyGuard, Pausable {
    // ============ Constants ============
    bytes32 public constant KEEPER_ROLE = keccak256("KEEPER_ROLE");
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");

    uint256 public constant PRICE_PRECISION = 1e8;
    uint256 public constant DEFAULT_MAX_AGE = 1 hours;
    uint256 public constant MAX_ALLOWED_AGE = 24 hours;
    uint256 public constant MAX_DEVIATION_BPS = 1000; // 10% max single update deviation

    // ============ State Variables ============

    /// @notice Price data storage
    mapping(bytes32 => PriceData) public prices;

    /// @notice Historical price for deviation checks
    mapping(bytes32 => uint256) public previousPrices;

    /// @notice Stock-specific max age configuration
    mapping(bytes32 => uint256) public maxAges;

    /// @notice Registered stock symbols
    bytes32[] public registeredSymbols;
    mapping(bytes32 => bool) public isRegistered;

    /// @notice Update counters for analytics
    mapping(bytes32 => uint256) public updateCounts;

    /// @notice Last keeper address to update
    mapping(bytes32 => address) public lastUpdater;

    // ============ Structs ============

    struct PriceData {
        uint256 price; // Price in 8 decimals
        uint256 timestamp; // Update timestamp
        uint256 confidence; // Confidence score (0-10000)
        uint8 source; // Data source identifier
    }

    // ============ Events ============

    event PriceUpdated(
        bytes32 indexed symbol,
        uint256 price,
        uint256 timestamp,
        address indexed keeper
    );

    event BatchPriceUpdated(
        uint256 symbolCount,
        uint256 timestamp,
        address indexed keeper
    );

    event SymbolRegistered(bytes32 indexed symbol);
    event SymbolDeregistered(bytes32 indexed symbol);
    event MaxAgeUpdated(bytes32 indexed symbol, uint256 maxAge);
    event DeviationAlert(
        bytes32 indexed symbol,
        uint256 oldPrice,
        uint256 newPrice,
        uint256 deviationBps
    );

    // ============ Errors ============

    error SymbolNotRegistered(bytes32 symbol);
    error SymbolAlreadyRegistered(bytes32 symbol);
    error InvalidPrice(uint256 price);
    error InvalidTimestamp(uint256 timestamp);
    error StalePrice(bytes32 symbol, uint256 lastUpdate);
    error DeviationTooHigh(bytes32 symbol, uint256 deviation);
    error ArrayLengthMismatch();
    error InvalidSymbol();

    // ============ Constructor ============

    constructor(address admin) {
        require(admin != address(0), "Invalid admin");

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(KEEPER_ROLE, admin);
    }

    // ============ Keeper Functions ============

    /**
     * @notice Update price for a single stock
     * @param symbol Stock symbol
     * @param price Price in 8 decimals
     * @param timestamp Price timestamp (must be <= block.timestamp)
     */
    function updatePrice(
        bytes32 symbol,
        uint256 price,
        uint256 timestamp
    ) external onlyRole(KEEPER_ROLE) whenNotPaused {
        _updatePrice(symbol, price, timestamp, 10000, 0);
    }

    /**
     * @notice Update price with confidence score
     * @param symbol Stock symbol
     * @param price Price in 8 decimals
     * @param timestamp Price timestamp
     * @param confidence Confidence score (0-10000)
     * @param source Data source identifier
     */
    function updatePriceWithMetadata(
        bytes32 symbol,
        uint256 price,
        uint256 timestamp,
        uint256 confidence,
        uint8 source
    ) external onlyRole(KEEPER_ROLE) whenNotPaused {
        _updatePrice(symbol, price, timestamp, confidence, source);
    }

    /**
     * @notice Batch update prices for multiple stocks
     * @param symbols Array of stock symbols
     * @param pricesArr Array of prices
     * @param timestamp Common timestamp for all updates
     */
    function updatePrices(
        bytes32[] calldata symbols,
        uint256[] calldata pricesArr,
        uint256 timestamp
    ) external onlyRole(KEEPER_ROLE) whenNotPaused {
        if (symbols.length != pricesArr.length) revert ArrayLengthMismatch();
        if (timestamp > block.timestamp) revert InvalidTimestamp(timestamp);

        for (uint256 i = 0; i < symbols.length; i++) {
            if (!isRegistered[symbols[i]]) continue;
            if (pricesArr[i] == 0) continue;

            _updatePriceInternal(symbols[i], pricesArr[i], timestamp, 10000, 0);
        }

        emit BatchPriceUpdated(symbols.length, timestamp, msg.sender);
    }

    /**
     * @notice Batch update prices with individual timestamps
     */
    function updatePricesWithTimestamps(
        bytes32[] calldata symbols,
        uint256[] calldata pricesArr,
        uint256[] calldata timestamps
    ) external onlyRole(KEEPER_ROLE) whenNotPaused {
        if (
            symbols.length != pricesArr.length ||
            symbols.length != timestamps.length
        ) {
            revert ArrayLengthMismatch();
        }

        for (uint256 i = 0; i < symbols.length; i++) {
            if (!isRegistered[symbols[i]]) continue;
            if (pricesArr[i] == 0) continue;
            if (timestamps[i] > block.timestamp) continue;

            _updatePriceInternal(
                symbols[i],
                pricesArr[i],
                timestamps[i],
                10000,
                0
            );
        }

        emit BatchPriceUpdated(symbols.length, block.timestamp, msg.sender);
    }

    // ============ Admin Functions ============

    /**
     * @notice Register a stock symbol
     */
    function registerSymbol(bytes32 symbol) external onlyRole(ADMIN_ROLE) {
        if (symbol == bytes32(0)) revert InvalidSymbol();
        if (isRegistered[symbol]) revert SymbolAlreadyRegistered(symbol);

        isRegistered[symbol] = true;
        registeredSymbols.push(symbol);
        maxAges[symbol] = DEFAULT_MAX_AGE;

        emit SymbolRegistered(symbol);
    }

    /**
     * @notice Batch register stock symbols
     */
    function registerSymbols(
        bytes32[] calldata symbols
    ) external onlyRole(ADMIN_ROLE) {
        for (uint256 i = 0; i < symbols.length; i++) {
            if (symbols[i] == bytes32(0)) continue;
            if (isRegistered[symbols[i]]) continue;

            isRegistered[symbols[i]] = true;
            registeredSymbols.push(symbols[i]);
            maxAges[symbols[i]] = DEFAULT_MAX_AGE;

            emit SymbolRegistered(symbols[i]);
        }
    }

    /**
     * @notice Deregister a stock symbol
     */
    function deregisterSymbol(bytes32 symbol) external onlyRole(ADMIN_ROLE) {
        if (!isRegistered[symbol]) revert SymbolNotRegistered(symbol);

        isRegistered[symbol] = false;
        delete prices[symbol];
        delete previousPrices[symbol];

        emit SymbolDeregistered(symbol);
    }

    /**
     * @notice Set max age for a symbol
     */
    function setMaxAge(
        bytes32 symbol,
        uint256 maxAge
    ) external onlyRole(ADMIN_ROLE) {
        if (!isRegistered[symbol]) revert SymbolNotRegistered(symbol);
        require(maxAge <= MAX_ALLOWED_AGE, "Max age too high");

        maxAges[symbol] = maxAge;
        emit MaxAgeUpdated(symbol, maxAge);
    }

    /**
     * @notice Add a keeper
     */
    function addKeeper(address keeper) external onlyRole(ADMIN_ROLE) {
        _grantRole(KEEPER_ROLE, keeper);
    }

    /**
     * @notice Remove a keeper
     */
    function removeKeeper(address keeper) external onlyRole(ADMIN_ROLE) {
        _revokeRole(KEEPER_ROLE, keeper);
    }

    /**
     * @notice Pause the oracle
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause the oracle
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    // ============ View Functions ============

    /**
     * @notice Get price for a symbol
     * @return price Current price
     * @return timestamp Last update timestamp
     */
    function getPrice(
        bytes32 symbol
    ) external view returns (uint256 price, uint256 timestamp) {
        if (!isRegistered[symbol]) revert SymbolNotRegistered(symbol);

        PriceData storage data = prices[symbol];
        return (data.price, data.timestamp);
    }

    /**
     * @notice Get full price data
     */
    function getPriceData(
        bytes32 symbol
    ) external view returns (PriceData memory) {
        if (!isRegistered[symbol]) revert SymbolNotRegistered(symbol);
        return prices[symbol];
    }

    /**
     * @notice Check if price is stale
     */
    function isStale(bytes32 symbol) external view returns (bool) {
        if (!isRegistered[symbol]) return true;

        PriceData storage data = prices[symbol];
        if (data.timestamp == 0) return true;

        uint256 maxAge = maxAges[symbol];
        return block.timestamp - data.timestamp > maxAge;
    }

    /**
     * @notice Get all registered symbols
     */
    function getAllSymbols() external view returns (bytes32[] memory) {
        return registeredSymbols;
    }

    /**
     * @notice Get active symbol count (with valid prices)
     */
    function getActiveSymbolCount() external view returns (uint256) {
        uint256 count = 0;
        for (uint256 i = 0; i < registeredSymbols.length; i++) {
            bytes32 symbol = registeredSymbols[i];
            if (isRegistered[symbol] && prices[symbol].price != 0) {
                count++;
            }
        }
        return count;
    }

    /**
     * @notice Get paginated prices
     */
    function getPricesPaginated(
        uint256 offset,
        uint256 limit
    )
        external
        view
        returns (
            bytes32[] memory symbols,
            uint256[] memory pricesArr,
            uint256[] memory timestamps
        )
    {
        uint256 total = registeredSymbols.length;
        if (offset >= total) {
            return (new bytes32[](0), new uint256[](0), new uint256[](0));
        }

        uint256 end = offset + limit;
        if (end > total) end = total;
        uint256 count = end - offset;

        symbols = new bytes32[](count);
        pricesArr = new uint256[](count);
        timestamps = new uint256[](count);

        for (uint256 i = 0; i < count; i++) {
            bytes32 symbol = registeredSymbols[offset + i];
            symbols[i] = symbol;
            pricesArr[i] = prices[symbol].price;
            timestamps[i] = prices[symbol].timestamp;
        }
    }

    // ============ Internal Functions ============

    function _updatePrice(
        bytes32 symbol,
        uint256 price,
        uint256 timestamp,
        uint256 confidence,
        uint8 source
    ) internal {
        if (!isRegistered[symbol]) revert SymbolNotRegistered(symbol);
        if (price == 0) revert InvalidPrice(price);
        if (timestamp > block.timestamp) revert InvalidTimestamp(timestamp);

        _updatePriceInternal(symbol, price, timestamp, confidence, source);

        emit PriceUpdated(symbol, price, timestamp, msg.sender);
    }

    function _updatePriceInternal(
        bytes32 symbol,
        uint256 price,
        uint256 timestamp,
        uint256 confidence,
        uint8 source
    ) internal {
        PriceData storage data = prices[symbol];

        // Check deviation if previous price exists
        if (data.price != 0) {
            uint256 oldPrice = data.price;
            uint256 diff = price > oldPrice
                ? price - oldPrice
                : oldPrice - price;
            uint256 deviationBps = (diff * 10000) / oldPrice;

            if (deviationBps > MAX_DEVIATION_BPS) {
                emit DeviationAlert(symbol, oldPrice, price, deviationBps);
                // Still update but emit alert
            }

            previousPrices[symbol] = oldPrice;
        }

        data.price = price;
        data.timestamp = timestamp;
        data.confidence = confidence;
        data.source = source;

        updateCounts[symbol]++;
        lastUpdater[symbol] = msg.sender;
    }
}
