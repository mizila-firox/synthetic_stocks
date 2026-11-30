// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "../interfaces/AggregatorV3Interface.sol";
import "../interfaces/IInterfaces.sol";
import "../libraries/Libraries.sol";

/**
 * @title OracleRouter
 * @notice Routes price requests to appropriate oracle sources with fallback logic
 * @dev Supports Chainlink, Pyth, and Keeper-based oracles with priority ordering
 */
contract OracleRouter is
    IOracleRouter,
    AccessControl,
    ReentrancyGuard,
    Pausable
{
    using PriceLib for uint256;
    using MathLib for uint256;

    // ============ Constants ============
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant KEEPER_ROLE = keccak256("KEEPER_ROLE");

    uint256 public constant MAX_PRICE_AGE = 1 hours;
    uint256 public constant PRICE_PRECISION = 1e8;
    uint256 public constant MAX_DEVIATION_BPS = 500; // 5%

    // ============ State Variables ============

    /// @notice Stock registry reference
    address public stockRegistry;

    /// @notice Pyth oracle address
    address public pythOracle;

    /// @notice Keeper oracle address
    address public keeperOracle;

    /// @notice Custom oracle configurations per stock
    mapping(bytes32 => OracleConfig) public oracleConfigs;

    /// @notice Last known good prices (fallback)
    mapping(bytes32 => PriceData) public lastGoodPrices;

    /// @notice Price deviation alerts
    mapping(bytes32 => bool) public priceAlerts;

    // ============ Structs ============

    struct OracleConfig {
        address chainlinkFeed; // Chainlink aggregator address
        bytes32 pythPriceId; // Pyth price ID
        OracleSource primarySource; // Primary oracle source
        uint256 maxAge; // Maximum acceptable price age
        bool useKeeperFallback; // Use keeper as fallback
    }

    // ============ Events ============

    event PriceUpdated(
        bytes32 indexed symbol,
        uint256 price,
        OracleSource source,
        uint256 timestamp
    );
    event OracleConfigured(bytes32 indexed symbol, OracleSource primarySource);
    event PriceAlert(
        bytes32 indexed symbol,
        uint256 oldPrice,
        uint256 newPrice,
        uint256 deviationBps
    );
    event StalePrice(
        bytes32 indexed symbol,
        uint256 lastUpdate,
        uint256 maxAge
    );
    event PythOracleUpdated(
        address indexed oldOracle,
        address indexed newOracle
    );
    event KeeperOracleUpdated(
        address indexed oldOracle,
        address indexed newOracle
    );

    // ============ Errors ============

    error PriceNotAvailable(bytes32 symbol);
    error PriceStale(bytes32 symbol, uint256 lastUpdate);
    error InvalidPrice(bytes32 symbol, int256 price);
    error InvalidAddress();
    error OracleNotConfigured(bytes32 symbol);
    error DeviationTooHigh(bytes32 symbol, uint256 deviation);

    // ============ Constructor ============

    constructor(address _stockRegistry, address _pythOracle, address admin) {
        if (_stockRegistry == address(0)) revert InvalidAddress();
        if (admin == address(0)) revert InvalidAddress();

        stockRegistry = _stockRegistry;
        pythOracle = _pythOracle;

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(KEEPER_ROLE, admin);
    }

    // ============ External Functions ============

    /**
     * @notice Get price for a stock symbol with full validation
     * @param symbol Stock symbol
     * @return priceData Validated price data
     */
    function getPrice(
        bytes32 symbol
    ) external view override returns (PriceData memory priceData) {
        OracleConfig storage config = oracleConfigs[symbol];

        // Try primary source first
        if (
            config.primarySource == OracleSource.CHAINLINK &&
            config.chainlinkFeed != address(0)
        ) {
            priceData = _getChainlinkPrice(config.chainlinkFeed);
            if (_isValidPrice(priceData, config.maxAge)) {
                priceData.source = OracleSource.CHAINLINK;
                return priceData;
            }
        }

        if (
            config.primarySource == OracleSource.PYTH &&
            config.pythPriceId != bytes32(0)
        ) {
            priceData = _getPythPrice(config.pythPriceId);
            if (_isValidPrice(priceData, config.maxAge)) {
                priceData.source = OracleSource.PYTH;
                return priceData;
            }
        }

        // Fallback to secondary sources
        if (
            config.chainlinkFeed != address(0) &&
            config.primarySource != OracleSource.CHAINLINK
        ) {
            priceData = _getChainlinkPrice(config.chainlinkFeed);
            if (_isValidPrice(priceData, config.maxAge)) {
                priceData.source = OracleSource.CHAINLINK;
                return priceData;
            }
        }

        if (
            config.pythPriceId != bytes32(0) &&
            config.primarySource != OracleSource.PYTH
        ) {
            priceData = _getPythPrice(config.pythPriceId);
            if (_isValidPrice(priceData, config.maxAge)) {
                priceData.source = OracleSource.PYTH;
                return priceData;
            }
        }

        // Fallback to keeper oracle
        if (config.useKeeperFallback && keeperOracle != address(0)) {
            priceData = _getKeeperPrice(symbol);
            if (_isValidPrice(priceData, config.maxAge)) {
                priceData.source = OracleSource.KEEPER;
                return priceData;
            }
        }

        // Last resort: return last good price if exists
        PriceData storage lastGood = lastGoodPrices[symbol];
        if (lastGood.price != 0) {
            return lastGood;
        }

        revert PriceNotAvailable(symbol);
    }

    /**
     * @notice Get price without validation (unsafe, for display only)
     */
    function getPriceUnsafe(
        bytes32 symbol
    ) external view override returns (uint256 price) {
        OracleConfig storage config = oracleConfigs[symbol];

        if (config.chainlinkFeed != address(0)) {
            try this._getChainlinkPriceExternal(config.chainlinkFeed) returns (
                PriceData memory data
            ) {
                return data.price;
            } catch {}
        }

        if (keeperOracle != address(0)) {
            try IKeeperOracle(keeperOracle).getPrice(symbol) returns (
                uint256 p,
                uint256
            ) {
                return p;
            } catch {}
        }

        return lastGoodPrices[symbol].price;
    }

    /**
     * @notice Validate a price against current oracle prices
     */
    function validatePrice(
        bytes32 symbol,
        uint256 price
    ) external view override returns (bool) {
        try this.getPrice(symbol) returns (PriceData memory currentPrice) {
            uint256 deviation = MathLib.exceedsDeviation(
                price,
                currentPrice.price,
                MAX_DEVIATION_BPS
            )
                ? 1
                : 0;
            return deviation == 0;
        } catch {
            return false;
        }
    }

    /**
     * @notice Configure oracle for a stock
     */
    function configureOracle(
        bytes32 symbol,
        address chainlinkFeed,
        bytes32 pythPriceId,
        OracleSource primarySource,
        uint256 maxAge,
        bool useKeeperFallback
    ) external onlyRole(ADMIN_ROLE) {
        oracleConfigs[symbol] = OracleConfig({
            chainlinkFeed: chainlinkFeed,
            pythPriceId: pythPriceId,
            primarySource: primarySource,
            maxAge: maxAge == 0 ? MAX_PRICE_AGE : maxAge,
            useKeeperFallback: useKeeperFallback
        });

        emit OracleConfigured(symbol, primarySource);
    }

    /**
     * @notice Batch configure oracles
     */
    function configureOracleBatch(
        bytes32[] calldata symbols,
        address[] calldata chainlinkFeeds,
        bytes32[] calldata pythPriceIds,
        OracleSource[] calldata primarySources
    ) external onlyRole(ADMIN_ROLE) {
        require(
            symbols.length == chainlinkFeeds.length &&
                symbols.length == pythPriceIds.length &&
                symbols.length == primarySources.length,
            "Length mismatch"
        );

        for (uint256 i = 0; i < symbols.length; i++) {
            oracleConfigs[symbols[i]] = OracleConfig({
                chainlinkFeed: chainlinkFeeds[i],
                pythPriceId: pythPriceIds[i],
                primarySource: primarySources[i],
                maxAge: MAX_PRICE_AGE,
                useKeeperFallback: true
            });

            emit OracleConfigured(symbols[i], primarySources[i]);
        }
    }

    /**
     * @notice Update last good price (called by keeper)
     */
    function updateLastGoodPrice(
        bytes32 symbol,
        uint256 price
    ) external onlyRole(KEEPER_ROLE) {
        PriceData storage lastGood = lastGoodPrices[symbol];

        // Check for deviation
        if (
            lastGood.price != 0 &&
            MathLib.exceedsDeviation(price, lastGood.price, MAX_DEVIATION_BPS)
        ) {
            uint256 deviation = MathLib.percentageRatio(
                price > lastGood.price
                    ? price - lastGood.price
                    : lastGood.price - price,
                lastGood.price
            );
            emit PriceAlert(symbol, lastGood.price, price, deviation);
            priceAlerts[symbol] = true;
        } else {
            priceAlerts[symbol] = false;
        }

        lastGood.price = price;
        lastGood.timestamp = block.timestamp;
        lastGood.source = OracleSource.KEEPER;

        emit PriceUpdated(symbol, price, OracleSource.KEEPER, block.timestamp);
    }

    /**
     * @notice Set Pyth oracle address
     */
    function setPythOracle(address _pythOracle) external onlyRole(ADMIN_ROLE) {
        address old = pythOracle;
        pythOracle = _pythOracle;
        emit PythOracleUpdated(old, _pythOracle);
    }

    /**
     * @notice Set Keeper oracle address
     */
    function setKeeperOracle(
        address _keeperOracle
    ) external onlyRole(ADMIN_ROLE) {
        address old = keeperOracle;
        keeperOracle = _keeperOracle;
        emit KeeperOracleUpdated(old, _keeperOracle);
    }

    /**
     * @notice Pause the router
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause the router
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    // ============ View Functions ============

    /**
     * @notice Get oracle configuration for a symbol
     */
    function getOracleConfig(
        bytes32 symbol
    ) external view returns (OracleConfig memory) {
        return oracleConfigs[symbol];
    }

    /**
     * @notice Check if price is stale
     */
    function isPriceStale(bytes32 symbol) external view returns (bool) {
        OracleConfig storage config = oracleConfigs[symbol];
        PriceData storage lastGood = lastGoodPrices[symbol];

        if (lastGood.timestamp == 0) return true;
        return block.timestamp - lastGood.timestamp > config.maxAge;
    }

    /**
     * @notice External wrapper for Chainlink price (for try/catch)
     */
    function _getChainlinkPriceExternal(
        address feed
    ) external view returns (PriceData memory) {
        return _getChainlinkPrice(feed);
    }

    // ============ Internal Functions ============

    /**
     * @notice Get price from Chainlink aggregator
     */
    function _getChainlinkPrice(
        address feed
    ) internal view returns (PriceData memory priceData) {
        AggregatorV3Interface aggregator = AggregatorV3Interface(feed);

        (
            uint80 roundId,
            int256 answer,
            ,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = aggregator.latestRoundData();

        // Validate round
        require(answeredInRound >= roundId, "Stale round");
        require(answer > 0, "Invalid price");

        priceData.price = uint256(answer);
        priceData.timestamp = updatedAt;
        priceData.confidence = 0; // Chainlink doesn't provide confidence
        priceData.source = OracleSource.CHAINLINK;
    }

    /**
     * @notice Get price from Pyth oracle
     * @dev This is a simplified implementation - real Pyth integration requires price update data
     */
    function _getPythPrice(
        bytes32 priceId
    ) internal view returns (PriceData memory priceData) {
        // Pyth integration requires the pyth-sdk-solidity
        // For now, return empty and rely on keeper fallback
        // In production, use: IPyth(pythOracle).getPriceNoOlderThan(priceId, maxAge)
        priceData.price = 0;
        priceData.timestamp = 0;
        priceData.source = OracleSource.PYTH;
    }

    /**
     * @notice Get price from keeper oracle
     */
    function _getKeeperPrice(
        bytes32 symbol
    ) internal view returns (PriceData memory priceData) {
        if (keeperOracle == address(0)) {
            return priceData;
        }

        (uint256 price, uint256 timestamp) = IKeeperOracle(keeperOracle)
            .getPrice(symbol);

        priceData.price = price;
        priceData.timestamp = timestamp;
        priceData.source = OracleSource.KEEPER;
    }

    /**
     * @notice Validate price data
     */
    function _isValidPrice(
        PriceData memory priceData,
        uint256 maxAge
    ) internal view returns (bool) {
        if (priceData.price == 0) return false;
        if (priceData.timestamp == 0) return false;
        if (block.timestamp - priceData.timestamp > maxAge) return false;
        return true;
    }
}
