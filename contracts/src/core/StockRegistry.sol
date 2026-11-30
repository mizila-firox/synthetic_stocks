// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "../interfaces/IInterfaces.sol";

/**
 * @title StockRegistry
 * @notice Central registry for all supported stocks and their configuration
 * @dev Manages stock metadata, oracle configuration, and synthetic token addresses
 */
contract StockRegistry is
    IStockRegistry,
    AccessControl,
    Pausable,
    ReentrancyGuard
{
    // ============ Constants ============
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    uint8 public constant EXCHANGE_NYSE = 0;
    uint8 public constant EXCHANGE_NASDAQ = 1;
    uint8 public constant EXCHANGE_B3 = 2;

    uint256 public constant DEFAULT_MIN_COLLATERAL_RATIO = 15000; // 150%

    // ============ State Variables ============

    /// @notice Oracle router for price feeds
    address public oracleRouter;

    /// @notice Mapping from stock symbol to stock info
    mapping(bytes32 => StockInfo) private _stocks;

    /// @notice Array of all registered stock symbols
    bytes32[] private _stockSymbols;

    /// @notice Mapping for quick symbol lookup
    mapping(bytes32 => bool) private _symbolExists;

    /// @notice Total number of active stocks
    uint256 public activeStockCount;

    /// @notice Stocks by exchange
    mapping(uint8 => bytes32[]) private _stocksByExchange;

    // ============ Events ============

    event StockRegistered(
        bytes32 indexed symbol,
        bytes32 name,
        uint8 exchange,
        address syntheticToken
    );

    event StockUpdated(
        bytes32 indexed symbol,
        address chainlinkFeed,
        bytes32 pythPriceId
    );

    event StockActivated(bytes32 indexed symbol);
    event StockDeactivated(bytes32 indexed symbol);
    event SyntheticTokenSet(bytes32 indexed symbol, address syntheticToken);
    event OracleRouterUpdated(
        address indexed oldRouter,
        address indexed newRouter
    );
    event CollateralRatioUpdated(bytes32 indexed symbol, uint256 newRatio);

    // ============ Errors ============

    error StockAlreadyExists(bytes32 symbol);
    error StockNotFound(bytes32 symbol);
    error StockNotActive(bytes32 symbol);
    error InvalidSymbol();
    error InvalidAddress();
    error InvalidExchange(uint8 exchange);
    error CollateralRatioTooLow(uint256 ratio);

    // ============ Constructor ============

    constructor(address admin) {
        if (admin == address(0)) revert InvalidAddress();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(OPERATOR_ROLE, admin);
    }

    // ============ External Functions ============

    /**
     * @notice Register a new stock
     * @param symbol Stock ticker symbol (e.g., "AAPL")
     * @param name Full company name
     * @param exchange Exchange code (0=NYSE, 1=NASDAQ, 2=B3)
     * @param chainlinkFeed Chainlink price feed address (address(0) if unavailable)
     * @param pythPriceId Pyth price ID (bytes32(0) if unavailable)
     * @param decimals Price decimals
     */
    function registerStock(
        bytes32 symbol,
        bytes32 name,
        uint8 exchange,
        address chainlinkFeed,
        bytes32 pythPriceId,
        uint8 decimals
    ) external onlyRole(ADMIN_ROLE) {
        if (symbol == bytes32(0)) revert InvalidSymbol();
        if (_symbolExists[symbol]) revert StockAlreadyExists(symbol);
        if (exchange > EXCHANGE_B3) revert InvalidExchange(exchange);

        StockInfo memory stock = StockInfo({
            symbol: symbol,
            name: name,
            exchange: exchange,
            chainlinkFeed: chainlinkFeed,
            pythPriceId: pythPriceId,
            syntheticToken: address(0),
            decimals: decimals,
            isActive: false,
            minCollateralRatio: DEFAULT_MIN_COLLATERAL_RATIO
        });

        _stocks[symbol] = stock;
        _stockSymbols.push(symbol);
        _symbolExists[symbol] = true;
        _stocksByExchange[exchange].push(symbol);

        emit StockRegistered(symbol, name, exchange, address(0));
    }

    /**
     * @notice Batch register multiple stocks
     */
    function registerStockBatch(
        bytes32[] calldata symbols,
        bytes32[] calldata names,
        uint8[] calldata exchanges,
        address[] calldata chainlinkFeeds,
        bytes32[] calldata pythPriceIds,
        uint8[] calldata decimalsArr
    ) external onlyRole(ADMIN_ROLE) {
        require(
            symbols.length == names.length &&
                symbols.length == exchanges.length &&
                symbols.length == chainlinkFeeds.length &&
                symbols.length == pythPriceIds.length &&
                symbols.length == decimalsArr.length,
            "Length mismatch"
        );

        for (uint256 i = 0; i < symbols.length; i++) {
            if (symbols[i] == bytes32(0)) continue;
            if (_symbolExists[symbols[i]]) continue;
            if (exchanges[i] > EXCHANGE_B3) continue;

            StockInfo memory stock = StockInfo({
                symbol: symbols[i],
                name: names[i],
                exchange: exchanges[i],
                chainlinkFeed: chainlinkFeeds[i],
                pythPriceId: pythPriceIds[i],
                syntheticToken: address(0),
                decimals: decimalsArr[i],
                isActive: false,
                minCollateralRatio: DEFAULT_MIN_COLLATERAL_RATIO
            });

            _stocks[symbols[i]] = stock;
            _stockSymbols.push(symbols[i]);
            _symbolExists[symbols[i]] = true;
            _stocksByExchange[exchanges[i]].push(symbols[i]);

            emit StockRegistered(
                symbols[i],
                names[i],
                exchanges[i],
                address(0)
            );
        }
    }

    /**
     * @notice Update stock oracle configuration
     */
    function updateStockOracles(
        bytes32 symbol,
        address chainlinkFeed,
        bytes32 pythPriceId
    ) external onlyRole(OPERATOR_ROLE) {
        if (!_symbolExists[symbol]) revert StockNotFound(symbol);

        _stocks[symbol].chainlinkFeed = chainlinkFeed;
        _stocks[symbol].pythPriceId = pythPriceId;

        emit StockUpdated(symbol, chainlinkFeed, pythPriceId);
    }

    /**
     * @notice Set synthetic token address for a stock
     */
    function setSyntheticToken(
        bytes32 symbol,
        address syntheticToken
    ) external onlyRole(ADMIN_ROLE) {
        if (!_symbolExists[symbol]) revert StockNotFound(symbol);
        if (syntheticToken == address(0)) revert InvalidAddress();

        _stocks[symbol].syntheticToken = syntheticToken;

        emit SyntheticTokenSet(symbol, syntheticToken);
    }

    /**
     * @notice Activate a stock for trading
     */
    function activateStock(bytes32 symbol) external onlyRole(OPERATOR_ROLE) {
        if (!_symbolExists[symbol]) revert StockNotFound(symbol);

        _stocks[symbol].isActive = true;
        activeStockCount++;

        emit StockActivated(symbol);
    }

    /**
     * @notice Deactivate a stock (halt trading)
     */
    function deactivateStock(bytes32 symbol) external onlyRole(OPERATOR_ROLE) {
        if (!_symbolExists[symbol]) revert StockNotFound(symbol);
        if (!_stocks[symbol].isActive) return;

        _stocks[symbol].isActive = false;
        activeStockCount--;

        emit StockDeactivated(symbol);
    }

    /**
     * @notice Update minimum collateral ratio for a stock
     */
    function setMinCollateralRatio(
        bytes32 symbol,
        uint256 ratio
    ) external onlyRole(ADMIN_ROLE) {
        if (!_symbolExists[symbol]) revert StockNotFound(symbol);
        if (ratio < 11000) revert CollateralRatioTooLow(ratio); // Min 110%

        _stocks[symbol].minCollateralRatio = ratio;

        emit CollateralRatioUpdated(symbol, ratio);
    }

    /**
     * @notice Set oracle router address
     */
    function setOracleRouter(
        address _oracleRouter
    ) external onlyRole(ADMIN_ROLE) {
        if (_oracleRouter == address(0)) revert InvalidAddress();

        address oldRouter = oracleRouter;
        oracleRouter = _oracleRouter;

        emit OracleRouterUpdated(oldRouter, _oracleRouter);
    }

    /**
     * @notice Pause the registry
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause the registry
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    // ============ View Functions ============

    /**
     * @notice Get stock information
     */
    function getStock(
        bytes32 symbol
    ) external view override returns (StockInfo memory) {
        if (!_symbolExists[symbol]) revert StockNotFound(symbol);
        return _stocks[symbol];
    }

    /**
     * @notice Check if a stock is active
     */
    function isStockActive(
        bytes32 symbol
    ) external view override returns (bool) {
        if (!_symbolExists[symbol]) return false;
        return _stocks[symbol].isActive;
    }

    /**
     * @notice Get synthetic token address for a stock
     */
    function getSyntheticToken(
        bytes32 symbol
    ) external view override returns (address) {
        if (!_symbolExists[symbol]) revert StockNotFound(symbol);
        return _stocks[symbol].syntheticToken;
    }

    /**
     * @notice Get current price from oracle router
     */
    function getStockPrice(
        bytes32 symbol
    ) external view override returns (uint256 price, uint256 timestamp) {
        if (!_symbolExists[symbol]) revert StockNotFound(symbol);
        if (oracleRouter == address(0)) revert InvalidAddress();

        IOracleRouter.PriceData memory priceData = IOracleRouter(oracleRouter)
            .getPrice(symbol);
        return (priceData.price, priceData.timestamp);
    }

    /**
     * @notice Check if symbol exists
     */
    function symbolExists(bytes32 symbol) external view returns (bool) {
        return _symbolExists[symbol];
    }

    /**
     * @notice Get all registered stock symbols
     */
    function getAllSymbols() external view returns (bytes32[] memory) {
        return _stockSymbols;
    }

    /**
     * @notice Get stocks by exchange
     */
    function getStocksByExchange(
        uint8 exchange
    ) external view returns (bytes32[] memory) {
        return _stocksByExchange[exchange];
    }

    /**
     * @notice Get total number of registered stocks
     */
    function totalStocks() external view returns (uint256) {
        return _stockSymbols.length;
    }

    /**
     * @notice Get paginated list of stocks
     */
    function getStocksPaginated(
        uint256 offset,
        uint256 limit
    ) external view returns (StockInfo[] memory stocks) {
        uint256 total = _stockSymbols.length;
        if (offset >= total) {
            return new StockInfo[](0);
        }

        uint256 end = offset + limit;
        if (end > total) {
            end = total;
        }

        stocks = new StockInfo[](end - offset);
        for (uint256 i = offset; i < end; i++) {
            stocks[i - offset] = _stocks[_stockSymbols[i]];
        }
    }

    /**
     * @notice Get active stocks only
     */
    function getActiveStocks() external view returns (bytes32[] memory) {
        bytes32[] memory activeSymbols = new bytes32[](activeStockCount);
        uint256 idx = 0;

        for (
            uint256 i = 0;
            i < _stockSymbols.length && idx < activeStockCount;
            i++
        ) {
            if (_stocks[_stockSymbols[i]].isActive) {
                activeSymbols[idx] = _stockSymbols[i];
                idx++;
            }
        }

        return activeSymbols;
    }

    /**
     * @notice Get stocks with oracle coverage
     */
    function getStocksWithOracles() external view returns (bytes32[] memory) {
        uint256 count = 0;

        // First pass: count
        for (uint256 i = 0; i < _stockSymbols.length; i++) {
            StockInfo storage stock = _stocks[_stockSymbols[i]];
            if (
                stock.chainlinkFeed != address(0) ||
                stock.pythPriceId != bytes32(0)
            ) {
                count++;
            }
        }

        // Second pass: populate
        bytes32[] memory symbols = new bytes32[](count);
        uint256 idx = 0;

        for (uint256 i = 0; i < _stockSymbols.length; i++) {
            StockInfo storage stock = _stocks[_stockSymbols[i]];
            if (
                stock.chainlinkFeed != address(0) ||
                stock.pythPriceId != bytes32(0)
            ) {
                symbols[idx] = _stockSymbols[i];
                idx++;
            }
        }

        return symbols;
    }
}
